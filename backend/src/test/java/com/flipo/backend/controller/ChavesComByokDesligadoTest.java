package com.flipo.backend.controller;

import com.flipo.backend.ia.GeradorComChaveDoUsuario;
import com.flipo.backend.ia.ValidadorDeChave;
import com.flipo.backend.service.CriptografiaDeChaves;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;

import tools.jackson.databind.ObjectMapper;

import java.util.Base64;
import java.util.Map;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * Servidor sem {@code FLIPO_CHAVES_SEGREDO} e sem {@code ANTHROPIC_API_KEY} (as duas vazias): a
 * aplicação sobe, o BYOK fica desligado ({@code POST} 503, chaves já gravadas contam como ausentes)
 * e o {@code gerar-ia} responde 503 pedindo a chave na Conta.
 */
@SpringBootTest(properties = {"flipo.chaves.segredo=", "flipo.ia.anthropic.api-key="})
@AutoConfigureMockMvc
class ChavesComByokDesligadoTest {

	private static final String CHAVE = "sk-ant-api03-chave-de-teste";

	@Autowired
	private MockMvc mockMvc;

	@Autowired
	private ObjectMapper objectMapper;

	@Autowired
	private JdbcTemplate jdbcTemplate;

	@Autowired
	private CriptografiaDeChaves criptografia;

	@MockitoBean
	private ValidadorDeChave validador;

	@MockitoBean
	private GeradorComChaveDoUsuario geradorComChaveDoUsuario;

	private final String email = "byok-desligado-" + UUID.randomUUID() + "@flipo.test";

	@AfterEach
	void limpar() {
		jdbcTemplate.update("DELETE FROM usuarios WHERE email = ?", email);
	}

	@Test
	void postDevolve503SemTestarNemGravar() throws Exception {
		assertThat(criptografia.habilitada()).isFalse();
		String token = registrarEObterToken();

		mockMvc.perform(post("/api/usuarios/me/chaves")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(Map.of("provedor", "anthropic", "chave", CHAVE))))
				.andExpect(status().isServiceUnavailable())
				.andExpect(jsonPath("$.mensagem").value("Este servidor não está configurado para guardar chaves de IA."));

		verify(validador, never()).validar(anyString());
		assertThat(jdbcTemplate.queryForObject(
				"SELECT count(*) FROM chaves_api WHERE usuario_id = ?", Long.class, usuarioId())).isZero();
	}

	@Test
	void chaveJaGravadaNaoApareceNaListaENaoEUsadaNaGeracao() throws Exception {
		String token = registrarEObterToken();
		String segredoAntigo = Base64.getEncoder().encodeToString(new byte[32]);
		jdbcTemplate.update("INSERT INTO chaves_api (usuario_id, provedor, chave_criptografada) VALUES (?, ?, ?)",
				usuarioId(), "anthropic", new CriptografiaDeChaves(segredoAntigo).criptografar(CHAVE));

		mockMvc.perform(get("/api/usuarios/me/chaves").header("Authorization", "Bearer " + token))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.length()").value(0));

		MvcResult materia = mockMvc.perform(post("/api/materias")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(Map.of("nome", "Biologia"))))
				.andExpect(status().isCreated())
				.andReturn();
		String materiaId = objectMapper.readTree(materia.getResponse().getContentAsString()).get("id").asString();
		mockMvc.perform(post("/api/materias/" + materiaId + "/cartoes/gerar-ia")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content("{\"texto\": \"Texto qualquer.\"}"))
				.andExpect(status().isServiceUnavailable())
				.andExpect(jsonPath("$.mensagem")
						.value("Para gerar cartões com IA, configure a sua chave da Anthropic na Conta."));

		verify(geradorComChaveDoUsuario, never()).gerar(any(), any(), anyInt(), any());
	}

	private UUID usuarioId() {
		return UUID.fromString(jdbcTemplate.queryForObject("SELECT id FROM usuarios WHERE email = ?", String.class, email));
	}

	private String registrarEObterToken() throws Exception {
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
}
