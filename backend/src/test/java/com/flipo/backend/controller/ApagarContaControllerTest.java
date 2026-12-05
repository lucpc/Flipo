package com.flipo.backend.controller;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.ResultActions;

import tools.jackson.databind.ObjectMapper;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.hamcrest.Matchers.startsWith;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * {@code DELETE /api/usuarios/me} (apagar a conta) de ponta a ponta contra o Postgres real.
 *
 * <p>De propósito <b>sem</b> {@code @Transactional}, como {@code TopicoControllerTest}: o apagar faz
 * commit de verdade e passa pela cascata real do banco (usuário → matérias → tópicos e cartões, e
 * usuário → chaves de API), com a chave composta cartão → tópico conferida no fim da instrução. Os
 * usuários que sobram são apagados no {@link #limpar()}.
 */
@SpringBootTest
@AutoConfigureMockMvc
class ApagarContaControllerTest {

	private static final String SENHA = "senha12345";

	@Autowired
	private MockMvc mockMvc;

	@Autowired
	private ObjectMapper objectMapper;

	@Autowired
	private JdbcTemplate jdbcTemplate;

	private final List<String> emailsCriados = new ArrayList<>();

	@AfterEach
	void limpar() {
		for (String email : emailsCriados) {
			jdbcTemplate.update("DELETE FROM usuarios WHERE email = ?", email);
		}
	}

	@Test
	void comASenhaCertaDevolve204EApagaTudoDoUsuarioSemTocarNosDadosDeOutro() throws Exception {
		Conta ana = contaComDados();
		Conta bruno = contaComDados();
		Map<String, Long> linhasDaAnaAntes = contarLinhas(ana);
		Map<String, Long> linhasDoBrunoAntes = contarLinhas(bruno);
		// Confere que o cenário tem linha em todas as tabelas, senão o "zerou" abaixo não prova nada.
		assertThat(linhasDaAnaAntes.values()).allMatch(total -> total > 0);

		apagar(ana.token(), Map.of("senha", SENHA))
				.andExpect(status().isNoContent());

		assertThat(contarLinhas(ana)).allSatisfy((tabela, total) -> assertThat(total).as(tabela).isZero());
		assertThat(contarLinhas(bruno)).isEqualTo(linhasDoBrunoAntes);
	}

	@Test
	void depoisDeApagarOTokenDoUsuarioDevolve401() throws Exception {
		Conta ana = contaComDados();
		apagar(ana.token(), Map.of("senha", SENHA)).andExpect(status().isNoContent());

		// O filtro do JWT não autentica token de usuário que não existe mais: 401, não 500 nem 404.
		mockMvc.perform(get("/api/usuarios/me").header("Authorization", "Bearer " + ana.token()))
				.andExpect(status().isUnauthorized());
		mockMvc.perform(get("/api/materias").header("Authorization", "Bearer " + ana.token()))
				.andExpect(status().isUnauthorized());
		apagar(ana.token(), Map.of("senha", SENHA)).andExpect(status().isUnauthorized());
	}

	@Test
	void comASenhaErradaDevolve403ENadaEApagadoEOTokenContinuaValendo() throws Exception {
		Conta ana = contaComDados();
		Map<String, Long> antes = contarLinhas(ana);

		apagar(ana.token(), Map.of("senha", "senha-errada"))
				.andExpect(status().isForbidden())
				.andExpect(jsonPath("$.mensagem").value("Senha incorreta."));
		// Acima de 72 bytes o BCrypt não lança no matches (só no encode): é só mais uma senha errada.
		apagar(ana.token(), Map.of("senha", "ç".repeat(40)))
				.andExpect(status().isForbidden())
				.andExpect(jsonPath("$.mensagem").value("Senha incorreta."));

		assertThat(contarLinhas(ana)).isEqualTo(antes);
		mockMvc.perform(get("/api/usuarios/me").header("Authorization", "Bearer " + ana.token()))
				.andExpect(status().isOk());
	}

	@Test
	void comASenhaAusenteOuEmBrancoDevolve400ENadaEApagado() throws Exception {
		Conta ana = contaComDados();
		Map<String, Long> antes = contarLinhas(ana);

		apagar(ana.token(), Map.of("senha", "   "))
				.andExpect(status().isBadRequest())
				.andExpect(jsonPath("$.mensagem", startsWith("senha: ")));
		apagar(ana.token(), Map.of("senha", ""))
				.andExpect(status().isBadRequest())
				.andExpect(jsonPath("$.mensagem", startsWith("senha: ")));
		apagar(ana.token(), Map.of())
				.andExpect(status().isBadRequest())
				.andExpect(jsonPath("$.mensagem", startsWith("senha: ")));
		// Sem corpo nenhum: o Spring não chega a validar, e o GlobalExceptionHandler responde 400.
		mockMvc.perform(delete("/api/usuarios/me").header("Authorization", "Bearer " + ana.token()))
				.andExpect(status().isBadRequest())
				.andExpect(jsonPath("$.mensagem").value("Corpo da requisição inválido."));

		assertThat(contarLinhas(ana)).isEqualTo(antes);
	}

	@Test
	void semTokenDevolve401ENadaEApagado() throws Exception {
		Conta ana = contaComDados();
		Map<String, Long> antes = contarLinhas(ana);

		mockMvc.perform(delete("/api/usuarios/me")
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(Map.of("senha", SENHA))))
				.andExpect(status().isUnauthorized());

		assertThat(contarLinhas(ana)).isEqualTo(antes);
	}

	// ---------------------------------------------------------------- apoio

	/** Um usuário com o id, o token e as matérias dele (os cartões e tópicos são achados por elas). */
	private record Conta(UUID id, String token, List<UUID> materias) {
	}

	private ResultActions apagar(String token, Map<String, String> corpo) throws Exception {
		return mockMvc.perform(delete("/api/usuarios/me")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(corpo)));
	}

	/**
	 * Registra um usuário e enche todas as tabelas dele: duas matérias, um tópico, cartões no
	 * tópico e direto na matéria (um arquivado) e uma chave de API. A chave entra direto no banco,
	 * sem passar pelo teste no provedor do endpoint de chaves: o valor aqui não precisa ser uma chave
	 * real.
	 */
	private Conta contaComDados() throws Exception {
		String email = "apagar-conta-" + UUID.randomUUID() + "@flipo.test";
		emailsCriados.add(email);
		MvcResult registro = mockMvc.perform(post("/api/auth/registro")
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(Map.of("nome", "Usuária", "email", email, "senha", SENHA))))
				.andExpect(status().isCreated())
				.andReturn();
		UUID id = UUID.fromString(lerCampo(registro, "id"));

		MvcResult login = mockMvc.perform(post("/api/auth/login")
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(Map.of("email", email, "senha", SENHA))))
				.andExpect(status().isOk())
				.andReturn();
		String token = lerCampo(login, "token");

		String materiaComTopico = criarMateria(token);
		String outraMateria = criarMateria(token);
		String topico = criarTopico(token, materiaComTopico);
		criarCartao(token, materiaComTopico, topico);
		criarCartao(token, materiaComTopico, null);
		arquivar(token, criarCartao(token, outraMateria, null));
		jdbcTemplate.update("INSERT INTO chaves_api (usuario_id, provedor, chave_criptografada) VALUES (?, ?, ?)",
				id, "anthropic", "valor-cifrado-de-teste");

		return new Conta(id, token, List.of(UUID.fromString(materiaComTopico), UUID.fromString(outraMateria)));
	}

	/**
	 * Linhas do usuário em cada tabela, lidas direto do banco. Tópicos e cartões não têm
	 * {@code usuario_id}: são contados pelas matérias que o usuário tinha, que continuam conhecidas
	 * depois de apagadas.
	 */
	private Map<String, Long> contarLinhas(Conta conta) {
		UUID[] materias = conta.materias().toArray(UUID[]::new);
		Map<String, Long> linhas = new HashMap<>();
		linhas.put("usuarios", contar("SELECT count(*) FROM usuarios WHERE id = ?", conta.id()));
		linhas.put("materias", contar("SELECT count(*) FROM materias WHERE usuario_id = ? OR id = ANY (?)",
				conta.id(), materias));
		linhas.put("topicos", contar("SELECT count(*) FROM topicos WHERE materia_id = ANY (?)", (Object) materias));
		linhas.put("cartoes", contar("SELECT count(*) FROM cartoes WHERE materia_id = ANY (?)", (Object) materias));
		linhas.put("chaves_api", contar("SELECT count(*) FROM chaves_api WHERE usuario_id = ?", conta.id()));
		return linhas;
	}

	private long contar(String sql, Object... parametros) {
		return jdbcTemplate.queryForObject(sql, Long.class, parametros);
	}

	private String criarMateria(String token) throws Exception {
		return lerCampo(mockMvc.perform(post("/api/materias")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(Map.of("nome", "Processos de Software"))))
				.andExpect(status().isCreated())
				.andReturn(), "id");
	}

	private String criarTopico(String token, String materiaId) throws Exception {
		return lerCampo(mockMvc.perform(post("/api/materias/" + materiaId + "/topicos")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(Map.of("nome", "Scrum"))))
				.andExpect(status().isCreated())
				.andReturn(), "id");
	}

	/** Cria um cartão pelo endpoint, no tópico dado ou direto na matéria ({@code topicoId} null). */
	private String criarCartao(String token, String materiaId, String topicoId) throws Exception {
		Map<String, Object> corpo = new HashMap<>();
		corpo.put("pergunta", "pergunta");
		corpo.put("resposta", "resposta");
		corpo.put("topicoId", topicoId);
		return lerCampo(mockMvc.perform(post("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(corpo)))
				.andExpect(status().isCreated())
				.andReturn(), "id");
	}

	private void arquivar(String token, String cartaoId) throws Exception {
		mockMvc.perform(patch("/api/cartoes/" + cartaoId + "/arquivar")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk());
	}

	private String lerCampo(MvcResult resultado, String campo) throws Exception {
		return objectMapper.readTree(resultado.getResponse().getContentAsString()).get(campo).asText();
	}
}
