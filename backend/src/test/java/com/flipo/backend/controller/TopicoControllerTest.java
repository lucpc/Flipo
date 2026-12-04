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

import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

import java.sql.Timestamp;
import java.time.Instant;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.hamcrest.Matchers.blankOrNullString;
import static org.hamcrest.Matchers.not;
import static org.hamcrest.Matchers.startsWith;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * {@code /api/materias/{materiaId}/topicos} e {@code /api/topicos} de ponta a ponta contra o
 * Postgres real.
 *
 * <p>De propósito <b>sem</b> {@code @Transactional}, como {@code GerarIaELoteControllerTest}: cada
 * requisição faz commit de verdade, então apagar um tópico roda na transação do próprio serviço (e
 * a chave composta do cartão é conferida pelo banco nesse commit), e apagar a matéria passa pela
 * cascata real. Os usuários criados aqui são apagados no {@link #limpar()} (matérias, tópicos e
 * cartões vão em cascata).
 */
@SpringBootTest
@AutoConfigureMockMvc
class TopicoControllerTest {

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

	// ---------------------------------------------------------------- autenticação

	@Test
	void endpointsDeTopicoSemTokenDevolvem401() throws Exception {
		String corpo = objectMapper.writeValueAsString(Map.of("nome", "Scrum"));

		mockMvc.perform(get("/api/materias/" + UUID.randomUUID() + "/topicos"))
				.andExpect(status().isUnauthorized());
		mockMvc.perform(post("/api/materias/" + UUID.randomUUID() + "/topicos")
				.contentType(MediaType.APPLICATION_JSON).content(corpo))
				.andExpect(status().isUnauthorized());
		mockMvc.perform(patch("/api/topicos/" + UUID.randomUUID())
				.contentType(MediaType.APPLICATION_JSON).content(corpo))
				.andExpect(status().isUnauthorized());
		mockMvc.perform(delete("/api/topicos/" + UUID.randomUUID()))
				.andExpect(status().isUnauthorized());
	}

	// ---------------------------------------------------------------- criar

	@Test
	void criarDevolve201ComIdNomeETotaisZerados() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token);

		criar(token, materiaId, "Scrum")
				.andExpect(status().isCreated())
				.andExpect(jsonPath("$.id", not(blankOrNullString())))
				.andExpect(jsonPath("$.nome").value("Scrum"))
				.andExpect(jsonPath("$.totalAtivos").value(0))
				.andExpect(jsonPath("$.totalArquivados").value(0));
	}

	@Test
	void criarComNomeEmBrancoOuAcimaDe255CaracteresDevolve400ENaoCria() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token);

		criar(token, materiaId, "   ")
				.andExpect(status().isBadRequest())
				.andExpect(jsonPath("$.mensagem", startsWith("nome: ")));
		criar(token, materiaId, "a".repeat(256))
				.andExpect(status().isBadRequest())
				.andExpect(jsonPath("$.mensagem", startsWith("nome: ")));

		assertThat(topicosNoBanco(materiaId)).isEmpty();
	}

	@Test
	void criarEmMateriaDeOutroUsuarioOuInexistenteDevolve404ENaoCria() throws Exception {
		String tokenDona = registrarEObterToken();
		String materiaDaDona = criarMateria(tokenDona);
		String tokenInvasora = registrarEObterToken();

		criar(tokenInvasora, materiaDaDona, "Invasão").andExpect(status().isNotFound());
		criar(tokenInvasora, UUID.randomUUID().toString(), "Invasão").andExpect(status().isNotFound());

		assertThat(topicosNoBanco(materiaDaDona)).isEmpty();
	}

	// ---------------------------------------------------------------- listar

	@Test
	void listarDevolveOsTopicosDaMateriaEmOrdemDeCriacaoComIdDeDesempate() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token);
		String outraMateria = criarMateria(token);
		criarTopico(token, outraMateria, "De outra matéria");

		// Ordem física de inserção diferente da ordem de criação, para o teste não passar por acaso.
		Instant base = Instant.parse("2026-01-01T10:00:00Z");
		UUID terceiro = inserirTopico(materiaId, UUID.randomUUID(), "terceiro", base.plusSeconds(120));
		UUID primeiro = inserirTopico(materiaId, UUID.randomUUID(), "primeiro", base);
		UUID empateIdMaior = inserirTopico(materiaId, uuidComecandoCom('f'), "empate maior", base.plusSeconds(60));
		UUID empateIdMenor = inserirTopico(materiaId, uuidComecandoCom('0'), "empate menor", base.plusSeconds(60));

		MvcResult resultado = mockMvc.perform(get("/api/materias/" + materiaId + "/topicos")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk())
				.andReturn();

		List<String> ids = new ArrayList<>();
		objectMapper.readTree(resultado.getResponse().getContentAsString())
				.forEach(topico -> ids.add(topico.get("id").asText()));
		assertThat(ids).containsExactly(
				primeiro.toString(), empateIdMenor.toString(), empateIdMaior.toString(), terceiro.toString());
	}

	@Test
	void listarDevolveOsTotaisDeCadaTopicoEOsDaMateriaContamTodosOsCartoes() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token);
		String rup = criarTopico(token, materiaId, "RUP");
		String xp = criarTopico(token, materiaId, "XP");
		criarCartao(token, materiaId, rup);
		criarCartao(token, materiaId, rup);
		arquivar(token, criarCartao(token, materiaId, rup));
		criarCartao(token, materiaId, null);
		arquivar(token, criarCartao(token, materiaId, null));

		mockMvc.perform(get("/api/materias/" + materiaId + "/topicos")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.length()").value(2))
				.andExpect(jsonPath("$[0].id").value(rup))
				.andExpect(jsonPath("$[0].nome").value("RUP"))
				.andExpect(jsonPath("$[0].totalAtivos").value(2))
				.andExpect(jsonPath("$[0].totalArquivados").value(1))
				.andExpect(jsonPath("$[1].id").value(xp))
				.andExpect(jsonPath("$[1].totalAtivos").value(0))
				.andExpect(jsonPath("$[1].totalArquivados").value(0));

		mockMvc.perform(get("/api/materias")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$[0].totalAtivos").value(3))
				.andExpect(jsonPath("$[0].totalArquivados").value(2));
	}

	@Test
	void listarEmMateriaDeOutroUsuarioOuInexistenteDevolve404() throws Exception {
		String tokenDona = registrarEObterToken();
		String materiaDaDona = criarMateria(tokenDona);
		criarTopico(tokenDona, materiaDaDona, "Scrum");
		String tokenInvasora = registrarEObterToken();

		mockMvc.perform(get("/api/materias/" + materiaDaDona + "/topicos")
				.header("Authorization", "Bearer " + tokenInvasora))
				.andExpect(status().isNotFound());
		mockMvc.perform(get("/api/materias/" + UUID.randomUUID() + "/topicos")
				.header("Authorization", "Bearer " + tokenInvasora))
				.andExpect(status().isNotFound());
	}

	// ---------------------------------------------------------------- renomear

	@Test
	void renomearDevolve200ComNovoNomeETotaisDoTopico() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token);
		String topicoId = criarTopico(token, materiaId, "Nome antigo");
		criarCartao(token, materiaId, topicoId);
		arquivar(token, criarCartao(token, materiaId, topicoId));
		criarCartao(token, materiaId, null);

		renomear(token, topicoId, "Nome novo")
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.id").value(topicoId))
				.andExpect(jsonPath("$.nome").value("Nome novo"))
				.andExpect(jsonPath("$.totalAtivos").value(1))
				.andExpect(jsonPath("$.totalArquivados").value(1));

		assertThat(topicosNoBanco(materiaId)).containsExactly("Nome novo");
	}

	@Test
	void renomearComNomeEmBrancoDevolve400() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token);
		String topicoId = criarTopico(token, materiaId, "Nome antigo");

		renomear(token, topicoId, "  ")
				.andExpect(status().isBadRequest())
				.andExpect(jsonPath("$.mensagem", startsWith("nome: ")));

		assertThat(topicosNoBanco(materiaId)).containsExactly("Nome antigo");
	}

	@Test
	void renomearTopicoDeOutroUsuarioOuInexistenteDevolve404ENaoAltera() throws Exception {
		String tokenDona = registrarEObterToken();
		String materiaDaDona = criarMateria(tokenDona);
		String topicoDaDona = criarTopico(tokenDona, materiaDaDona, "Da dona");
		String tokenInvasora = registrarEObterToken();

		renomear(tokenInvasora, topicoDaDona, "Da invasora").andExpect(status().isNotFound());
		renomear(tokenInvasora, UUID.randomUUID().toString(), "Da invasora").andExpect(status().isNotFound());

		assertThat(topicosNoBanco(materiaDaDona)).containsExactly("Da dona");
	}

	// ---------------------------------------------------------------- remover

	@Test
	void removerApagaSoOTopicoEOsCartoesDeleVoltamParaAMateria() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token);
		String scrum = criarTopico(token, materiaId, "Scrum");
		String xp = criarTopico(token, materiaId, "XP");
		String doScrum = criarCartao(token, materiaId, scrum);
		String arquivadoDoScrum = criarCartao(token, materiaId, scrum);
		arquivar(token, arquivadoDoScrum);
		String doXp = criarCartao(token, materiaId, xp);
		String semTopico = criarCartao(token, materiaId, null);

		mockMvc.perform(delete("/api/topicos/" + scrum)
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isNoContent());

		assertThat(topicosNoBanco(materiaId)).containsExactly("XP");
		assertThat(topicoDosCartoesNoBanco(materiaId)).isEqualTo(mapaDeTopicos(
				doScrum, null, arquivadoDoScrum, null, doXp, xp, semTopico, null));
		assertThat(jdbcTemplate.queryForObject(
				"SELECT arquivado FROM cartoes WHERE id = ?", Boolean.class, UUID.fromString(arquivadoDoScrum)))
				.isTrue();

		mockMvc.perform(get("/api/materias")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$[0].totalAtivos").value(3))
				.andExpect(jsonPath("$[0].totalArquivados").value(1));
	}

	@Test
	void removerTopicoDeOutroUsuarioOuInexistenteDevolve404ENaoMexeEmNada() throws Exception {
		String tokenDona = registrarEObterToken();
		String materiaDaDona = criarMateria(tokenDona);
		String topicoDaDona = criarTopico(tokenDona, materiaDaDona, "Da dona");
		String cartaoDaDona = criarCartao(tokenDona, materiaDaDona, topicoDaDona);
		String tokenInvasora = registrarEObterToken();

		mockMvc.perform(delete("/api/topicos/" + topicoDaDona)
				.header("Authorization", "Bearer " + tokenInvasora))
				.andExpect(status().isNotFound());
		mockMvc.perform(delete("/api/topicos/" + UUID.randomUUID())
				.header("Authorization", "Bearer " + tokenInvasora))
				.andExpect(status().isNotFound());

		assertThat(topicosNoBanco(materiaDaDona)).containsExactly("Da dona");
		assertThat(topicoDosCartoesNoBanco(materiaDaDona)).isEqualTo(mapaDeTopicos(cartaoDaDona, topicoDaDona));
	}

	@Test
	void removerMateriaApagaOsTopicosEOsCartoesDelaEmCascata() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token);
		String outraMateria = criarMateria(token);
		String topicoId = criarTopico(token, materiaId, "Scrum");
		criarCartao(token, materiaId, topicoId);
		criarCartao(token, materiaId, null);
		String topicoDaOutra = criarTopico(token, outraMateria, "XP");
		String cartaoDaOutra = criarCartao(token, outraMateria, topicoDaOutra);

		mockMvc.perform(delete("/api/materias/" + materiaId)
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isNoContent());

		assertThat(topicosNoBanco(materiaId)).isEmpty();
		assertThat(topicoDosCartoesNoBanco(materiaId)).isEmpty();
		assertThat(topicosNoBanco(outraMateria)).containsExactly("XP");
		assertThat(topicoDosCartoesNoBanco(outraMateria)).isEqualTo(mapaDeTopicos(cartaoDaOutra, topicoDaOutra));
	}

	// ---------------------------------------------------------------- apoio

	private ResultActions criar(String token, String materiaId, String nome) throws Exception {
		return mockMvc.perform(post("/api/materias/" + materiaId + "/topicos")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(Map.of("nome", nome))));
	}

	private ResultActions renomear(String token, String topicoId, String nome) throws Exception {
		return mockMvc.perform(patch("/api/topicos/" + topicoId)
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(Map.of("nome", nome))));
	}

	private String criarTopico(String token, String materiaId, String nome) throws Exception {
		MvcResult resultado = criar(token, materiaId, nome)
				.andExpect(status().isCreated())
				.andReturn();
		return objectMapper.readTree(resultado.getResponse().getContentAsString()).get("id").asText();
	}

	/** Cria um cartão pelo endpoint, no tópico dado ou direto na matéria ({@code topicoId} null). */
	private String criarCartao(String token, String materiaId, String topicoId) throws Exception {
		Map<String, Object> corpo = new HashMap<>();
		corpo.put("pergunta", "pergunta");
		corpo.put("resposta", "resposta");
		corpo.put("topicoId", topicoId);
		MvcResult resultado = mockMvc.perform(post("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(corpo)))
				.andExpect(status().isCreated())
				.andReturn();
		return objectMapper.readTree(resultado.getResponse().getContentAsString()).get("id").asText();
	}

	private void arquivar(String token, String cartaoId) throws Exception {
		mockMvc.perform(patch("/api/cartoes/" + cartaoId + "/arquivar")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk());
	}

	private UUID inserirTopico(String materiaId, UUID id, String nome, Instant criadoEm) {
		jdbcTemplate.update("INSERT INTO topicos (id, materia_id, nome, criado_em) VALUES (?, ?, ?, ?)",
				id, UUID.fromString(materiaId), nome, Timestamp.from(criadoEm));
		return id;
	}

	/** UUID aleatório com o primeiro dígito fixo, para controlar a ordem entre dois ids. */
	private static UUID uuidComecandoCom(char primeiroDigito) {
		return UUID.fromString(primeiroDigito + UUID.randomUUID().toString().substring(1));
	}

	/** Nomes dos tópicos da matéria, lidos direto do banco. */
	private List<String> topicosNoBanco(String materiaId) {
		return jdbcTemplate.queryForList(
				"SELECT nome FROM topicos WHERE materia_id = ?", String.class, UUID.fromString(materiaId));
	}

	/** Id de cada cartão da matéria → id do tópico dele (null se direto na matéria), lido do banco. */
	private Map<String, String> topicoDosCartoesNoBanco(String materiaId) {
		Map<String, String> topicos = new HashMap<>();
		jdbcTemplate.queryForList("SELECT id, topico_id FROM cartoes WHERE materia_id = ?", UUID.fromString(materiaId))
				.forEach(linha -> topicos.put(
						linha.get("id").toString(),
						linha.get("topico_id") == null ? null : linha.get("topico_id").toString()));
		return topicos;
	}

	/** Monta um mapa cartão → tópico a partir de pares, aceitando tópico null (Map.of não aceita). */
	private static Map<String, String> mapaDeTopicos(String... pares) {
		Map<String, String> mapa = new HashMap<>();
		for (int i = 0; i < pares.length; i += 2) {
			mapa.put(pares[i], pares[i + 1]);
		}
		return mapa;
	}

	private String registrarEObterToken() throws Exception {
		String email = "topico-" + UUID.randomUUID() + "@flipo.test";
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
		JsonNode corpo = objectMapper.readTree(resultado.getResponse().getContentAsString());
		return corpo.get("token").asText();
	}

	private String criarMateria(String token) throws Exception {
		MvcResult resultado = mockMvc.perform(post("/api/materias")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(Map.of("nome", "Processos de Software"))))
				.andExpect(status().isCreated())
				.andReturn();
		JsonNode corpo = objectMapper.readTree(resultado.getResponse().getContentAsString());
		return corpo.get("id").asText();
	}
}
