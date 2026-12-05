package com.flipo.backend.controller;

import com.flipo.backend.ia.CartaoSugerido;
import com.flipo.backend.ia.ChaveRecusadaPeloProvedorException;
import com.flipo.backend.ia.GeradorComChaveDoUsuario;
import com.flipo.backend.ia.GeradorDeCartoesFake;
import com.flipo.backend.ia.NivelCartao;
import com.flipo.backend.ia.ValidadorDeChave;
import com.flipo.backend.ia.ValidadorDeChave.Resultado;
import com.flipo.backend.repository.ChaveApiRepository;
import com.flipo.backend.service.CriptografiaDeChaves;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.ResultActions;

import tools.jackson.databind.ObjectMapper;

import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * Qual chave o {@code gerar-ia} usa (docs/03-contrato-api.md), de ponta a ponta: a chave é
 * configurada pelo endpoint (validador simulado), gravada criptografada no Postgres real e lida de
 * volta na geração. O {@link GeradorDeCartoesFake} faz o papel do gerador do servidor e o
 * {@link GeradorComChaveDoUsuario} simulado o da chave do usuário.
 *
 * <p>Sem {@code @Transactional}: os usuários criados são apagados no {@link #limpar()}.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Import(GeradorDeCartoesFake.class)
class GerarIaComChaveDoUsuarioTest {

	private static final String CHAVE = "sk-ant-api03-chave-do-usuario";

	@Autowired
	private MockMvc mockMvc;

	@Autowired
	private ObjectMapper objectMapper;

	@Autowired
	private JdbcTemplate jdbcTemplate;

	@Autowired
	private GeradorDeCartoesFake geradorDoServidor;

	@MockitoBean
	private ValidadorDeChave validador;

	@MockitoBean
	private GeradorComChaveDoUsuario geradorComChaveDoUsuario;

	/** Não usado aqui: só deixa este contexto igual ao do {@code ChaveApiControllerTest} (um pool a menos). */
	@MockitoSpyBean
	private ChaveApiRepository chaveApiRepository;

	private final List<String> emailsCriados = new ArrayList<>();

	@BeforeEach
	void preparar() {
		geradorDoServidor.reiniciar();
		when(validador.validar(anyString())).thenReturn(Resultado.ACEITA);
	}

	@AfterEach
	void limpar() {
		for (String email : emailsCriados) {
			jdbcTemplate.update("DELETE FROM usuarios WHERE email = ?", email);
		}
	}

	@Test
	void comChavePropriaUsaAChaveDoUsuarioENaoADoServidor() throws Exception {
		String token = registrarEObterToken();
		configurarChave(token, CHAVE);
		String materiaId = criarMateria(token);
		when(geradorComChaveDoUsuario.gerar(CHAVE, "Texto qualquer.", 2, NivelCartao.APLICACAO))
				.thenReturn(List.of(new CartaoSugerido("Pergunta do usuário", "Resposta do usuário")));

		gerarIa(token, materiaId, "{\"texto\": \"Texto qualquer.\", \"quantidade\": 2, \"nivel\": \"aplicacao\"}")
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.length()").value(1))
				.andExpect(jsonPath("$[0].pergunta").value("Pergunta do usuário"));

		assertThat(geradorDoServidor.chamadas()).isEmpty();
	}

	@Test
	void semChavePropriaUsaOGeradorDoServidor() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token);

		gerarIa(token, materiaId, "{\"texto\": \"Texto qualquer.\", \"quantidade\": 2}")
				.andExpect(status().isOk())
				.andExpect(jsonPath("$[0].pergunta").value("Pergunta 1"));

		assertThat(geradorDoServidor.chamadas()).hasSize(1);
		verify(geradorComChaveDoUsuario, never()).gerar(any(), any(), anyInt(), any());
	}

	@Test
	void chaveDoUsuarioRecusadaNaGeracaoDevolve422SemCairParaOServidorESemGravar() throws Exception {
		String token = registrarEObterToken();
		configurarChave(token, CHAVE);
		String materiaId = criarMateria(token);
		when(geradorComChaveDoUsuario.gerar(anyString(), anyString(), anyInt(), any()))
				.thenThrow(new ChaveRecusadaPeloProvedorException("A API da Anthropic recusou a chave: HTTP 401"));

		MvcResult resultado = gerarIa(token, materiaId, "{\"texto\": \"Texto qualquer.\"}")
				.andExpect(status().isUnprocessableContent())
				.andExpect(jsonPath("$.mensagem").value("A Anthropic recusou a sua chave. Confira a chave na Conta."))
				.andReturn();

		assertThat(resultado.getResponse().getContentAsString()).doesNotContain(CHAVE);
		assertThat(geradorDoServidor.chamadas()).isEmpty();
		assertThat(jdbcTemplate.queryForObject(
				"SELECT count(*) FROM cartoes WHERE materia_id = ?", Long.class, UUID.fromString(materiaId)))
				.isZero();
	}

	@Test
	void chaveDoUsuarioIlegivelContaComoAusenteEUsaOServidor() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token);
		UUID usuarioId = UUID.fromString(jdbcTemplate.queryForObject(
				"SELECT id FROM usuarios WHERE email = ?", String.class, emailsCriados.getLast()));
		String outroSegredo = Base64.getEncoder().encodeToString(new byte[32]);
		jdbcTemplate.update("INSERT INTO chaves_api (usuario_id, provedor, chave_criptografada) VALUES (?, ?, ?)",
				usuarioId, "anthropic", new CriptografiaDeChaves(outroSegredo).criptografar(CHAVE));

		gerarIa(token, materiaId, "{\"texto\": \"Texto qualquer.\", \"quantidade\": 1}")
				.andExpect(status().isOk());

		assertThat(geradorDoServidor.chamadas()).hasSize(1);
		verify(geradorComChaveDoUsuario, never()).gerar(any(), any(), anyInt(), any());
	}

	// ---------------------------------------------------------------- apoio

	private ResultActions gerarIa(String token, String materiaId, String corpo) throws Exception {
		return mockMvc.perform(post("/api/materias/" + materiaId + "/cartoes/gerar-ia")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(corpo));
	}

	private void configurarChave(String token, String chave) throws Exception {
		mockMvc.perform(post("/api/usuarios/me/chaves")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(Map.of("provedor", "anthropic", "chave", chave))))
				.andExpect(status().isCreated());
	}

	private String registrarEObterToken() throws Exception {
		String email = "gerar-ia-byok-" + UUID.randomUUID() + "@flipo.test";
		emailsCriados.add(email);
		mockMvc.perform(post("/api/auth/registro")
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(
						Map.of("nome", "Usuária", "email", email, "senha", "senha12345"))))
				.andExpect(status().isCreated());
		MvcResult resultado = mockMvc.perform(post("/api/auth/login")
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(Map.of("email", email, "senha", "senha12345"))))
				.andExpect(status().isOk())
				.andReturn();
		return objectMapper.readTree(resultado.getResponse().getContentAsString()).get("token").asString();
	}

	private String criarMateria(String token) throws Exception {
		MvcResult resultado = mockMvc.perform(post("/api/materias")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(Map.of("nome", "Biologia"))))
				.andExpect(status().isCreated())
				.andReturn();
		return objectMapper.readTree(resultado.getResponse().getContentAsString()).get("id").asString();
	}
}
