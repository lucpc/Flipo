package com.flipo.backend.controller;

import com.flipo.backend.model.Cartao;
import com.flipo.backend.model.Materia;
import com.flipo.backend.repository.CartaoRepository;
import com.flipo.backend.repository.MateriaRepository;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.transaction.annotation.Transactional;

import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

import java.sql.Timestamp;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.hamcrest.Matchers.blankOrNullString;
import static org.hamcrest.Matchers.not;
import static org.hamcrest.Matchers.nullValue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * Exercita {@code /api/materias/{materiaId}/cartoes} e {@code /api/cartoes} de ponta a ponta
 * (controller + service + security) contra o Postgres real do docker-compose, como
 * {@code MateriaControllerTest}. {@code @Transactional} faz cada teste dar rollback ao final, sem
 * sujar o banco.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
class CartaoControllerTest {

	@Autowired
	private MockMvc mockMvc;

	@Autowired
	private ObjectMapper objectMapper;

	@Autowired
	private MateriaRepository materiaRepository;

	@Autowired
	private CartaoRepository cartaoRepository;

	@Autowired
	private JdbcTemplate jdbcTemplate;

	private String emailUnico() {
		return "usuaria-" + UUID.randomUUID() + "@flipo.test";
	}

	/** Registra um usuário novo e devolve um token JWT válido para ele. */
	private String registrarEObterToken() throws Exception {
		String email = emailUnico();
		mockMvc.perform(post("/api/auth/registro")
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new RegistroBody("Usuária", email, "senha12345"))))
				.andExpect(status().isCreated());

		MvcResult resultado = mockMvc.perform(post("/api/auth/login")
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new LoginBody(email, "senha12345"))))
				.andExpect(status().isOk())
				.andReturn();

		JsonNode corpo = objectMapper.readTree(resultado.getResponse().getContentAsString());
		return corpo.get("token").asText();
	}

	private String criarMateria(String token, String nome) throws Exception {
		MvcResult resultado = mockMvc.perform(post("/api/materias")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new MateriaBody(nome))))
				.andExpect(status().isCreated())
				.andReturn();
		JsonNode corpo = objectMapper.readTree(resultado.getResponse().getContentAsString());
		return corpo.get("id").asText();
	}

	private String criarTopico(String token, String materiaId, String nome) throws Exception {
		MvcResult resultado = mockMvc.perform(post("/api/materias/" + materiaId + "/topicos")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new MateriaBody(nome))))
				.andExpect(status().isCreated())
				.andReturn();
		return objectMapper.readTree(resultado.getResponse().getContentAsString()).get("id").asText();
	}

	/** Cria um cartão pelo endpoint, no tópico dado ou direto na matéria ({@code topicoId} null). */
	private String criarCartaoNoTopico(String token, String materiaId, String topicoId) throws Exception {
		MvcResult resultado = mockMvc.perform(post("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new NovoCartaoBody("pergunta", "resposta", topicoId))))
				.andExpect(status().isCreated())
				.andReturn();
		return objectMapper.readTree(resultado.getResponse().getContentAsString()).get("id").asText();
	}

	private ResultActions mover(String token, String cartaoId, String topicoId) throws Exception {
		return mockMvc.perform(patch("/api/cartoes/" + cartaoId + "/topico")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new MoverBody(topicoId))));
	}

	/** Ids dos cartões que o GET .../cartoes devolve com o filtro de tópico dado. */
	private List<String> idsListados(String token, String materiaId, String topicoId, boolean arquivado)
			throws Exception {
		var requisicao = get("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + token)
				.param("arquivado", String.valueOf(arquivado));
		if (topicoId != null) {
			requisicao.param("topicoId", topicoId);
		}
		MvcResult resultado = mockMvc.perform(requisicao).andExpect(status().isOk()).andReturn();
		List<String> ids = new ArrayList<>();
		objectMapper.readTree(resultado.getResponse().getContentAsString())
				.forEach(cartao -> ids.add(cartao.get("id").asText()));
		return ids;
	}

	/** Persiste um cartão direto pelo repositório, sem passar pelo endpoint de criação. */
	private String criarCartaoDireto(String materiaId, boolean arquivado) {
		Materia materia = materiaRepository.getReferenceById(UUID.fromString(materiaId));
		Cartao cartao = new Cartao(materia, "pergunta", "resposta", Cartao.ORIGEM_MANUAL);
		cartao.setArquivado(arquivado);
		return cartaoRepository.save(cartao).getId().toString();
	}

	@Test
	void listarSemTokenDevolve401() throws Exception {
		mockMvc.perform(get("/api/materias/" + UUID.randomUUID() + "/cartoes"))
				.andExpect(status().isUnauthorized());
	}

	@Test
	void criarSemTokenDevolve401() throws Exception {
		mockMvc.perform(post("/api/materias/" + UUID.randomUUID() + "/cartoes")
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new CartaoBody("pergunta", "resposta"))))
				.andExpect(status().isUnauthorized());
	}

	@Test
	void editarSemTokenDevolve401() throws Exception {
		mockMvc.perform(patch("/api/cartoes/" + UUID.randomUUID())
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new CartaoBody("pergunta", "resposta"))))
				.andExpect(status().isUnauthorized());
	}

	@Test
	void arquivarSemTokenDevolve401() throws Exception {
		mockMvc.perform(patch("/api/cartoes/" + UUID.randomUUID() + "/arquivar"))
				.andExpect(status().isUnauthorized());
	}

	@Test
	void moverSemTokenDevolve401() throws Exception {
		mockMvc.perform(patch("/api/cartoes/" + UUID.randomUUID() + "/topico")
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new MoverBody(null))))
				.andExpect(status().isUnauthorized());
	}

	@Test
	void desarquivarSemTokenDevolve401() throws Exception {
		mockMvc.perform(patch("/api/cartoes/" + UUID.randomUUID() + "/desarquivar"))
				.andExpect(status().isUnauthorized());
	}

	@Test
	void deletarSemTokenDevolve401() throws Exception {
		mockMvc.perform(delete("/api/cartoes/" + UUID.randomUUID()))
				.andExpect(status().isUnauthorized());
	}

	@Test
	void listarComMateriaIdInexistenteDevolve404() throws Exception {
		String token = registrarEObterToken();

		mockMvc.perform(get("/api/materias/" + UUID.randomUUID() + "/cartoes")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isNotFound());
	}

	@Test
	void listarComMateriaDeOutroUsuarioDevolve404() throws Exception {
		String tokenDona = registrarEObterToken();
		String tokenInvasora = registrarEObterToken();
		String materiaId = criarMateria(tokenDona, "Matéria da dona");
		criarCartaoDireto(materiaId, false);

		mockMvc.perform(get("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + tokenInvasora))
				.andExpect(status().isNotFound());
	}

	@Test
	void listarSemFiltroDevolveApenasCartoesAtivosPorPadrao() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		criarCartaoDireto(materiaId, false);
		criarCartaoDireto(materiaId, true);

		mockMvc.perform(get("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.length()").value(1))
				.andExpect(jsonPath("$[0].arquivado").value(false));
	}

	@Test
	void listarComArquivadoTrueDevolveApenasCartoesArquivados() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		criarCartaoDireto(materiaId, false);
		criarCartaoDireto(materiaId, true);
		criarCartaoDireto(materiaId, true);

		mockMvc.perform(get("/api/materias/" + materiaId + "/cartoes")
				.param("arquivado", "true")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.length()").value(2))
				.andExpect(jsonPath("$[0].arquivado").value(true))
				.andExpect(jsonPath("$[1].arquivado").value(true));
	}

	/**
	 * Insere um cartão direto via SQL com {@code id} e {@code criado_em} escolhidos, para que a
	 * ordem física das linhas no heap seja diferente da ordem de criação. Sem isso o teste de
	 * ordenação passaria por acaso: numa tabela pequena o Postgres devolve as linhas na ordem de
	 * inserção, e editar um cartão é um update HOT que mantém a posição dele no bitmap scan.
	 */
	private UUID inserirCartaoComCriadoEm(String materiaId, UUID id, String pergunta, Instant criadoEm) {
		jdbcTemplate.update(
				"INSERT INTO cartoes (id, materia_id, pergunta, resposta, origem, arquivado, criado_em) "
						+ "VALUES (?, ?, ?, 'resposta', 'manual', false, ?)",
				id, UUID.fromString(materiaId), pergunta, Timestamp.from(criadoEm));
		return id;
	}

	/** UUID aleatório com o primeiro dígito fixo, para controlar a ordem entre dois ids. */
	private static UUID uuidComecandoCom(char primeiroDigito) {
		return UUID.fromString(primeiroDigito + UUID.randomUUID().toString().substring(1));
	}

	@Test
	void listarDevolveCartoesEmOrdemDeCriacaoComIdDeDesempateMesmoDepoisDeEditarEArquivar() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		materiaRepository.flush();

		// Ordem física de inserção: terceiro, primeiro, empate (id maior), empate (id menor).
		Instant base = Instant.parse("2026-01-01T10:00:00Z");
		UUID terceiro = inserirCartaoComCriadoEm(materiaId, UUID.randomUUID(), "terceiro", base.plusSeconds(120));
		UUID primeiro = inserirCartaoComCriadoEm(materiaId, UUID.randomUUID(), "primeiro", base);
		UUID empateIdMaior = inserirCartaoComCriadoEm(materiaId, uuidComecandoCom('f'), "empate", base.plusSeconds(60));
		UUID empateIdMenor = inserirCartaoComCriadoEm(materiaId, uuidComecandoCom('0'), "empate", base.plusSeconds(60));

		assertListaNaOrdem(token, materiaId, primeiro, empateIdMenor, empateIdMaior, terceiro);

		mockMvc.perform(patch("/api/cartoes/" + primeiro)
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new CartaoBody("primeiro editado", "resposta"))))
				.andExpect(status().isOk());

		assertListaNaOrdem(token, materiaId, primeiro, empateIdMenor, empateIdMaior, terceiro);

		mockMvc.perform(patch("/api/cartoes/" + empateIdMenor + "/arquivar")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk());
		mockMvc.perform(patch("/api/cartoes/" + empateIdMenor + "/desarquivar")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk());

		assertListaNaOrdem(token, materiaId, primeiro, empateIdMenor, empateIdMaior, terceiro);

		String topicoId = criarTopico(token, materiaId, "Tópico");
		mover(token, primeiro.toString(), topicoId).andExpect(status().isOk());
		mover(token, empateIdMenor.toString(), topicoId).andExpect(status().isOk());

		assertListaNaOrdem(token, materiaId, primeiro, empateIdMenor, empateIdMaior, terceiro);
		assertThat(idsListados(token, materiaId, topicoId, false))
				.containsExactly(primeiro.toString(), empateIdMenor.toString());
	}

	private void assertListaNaOrdem(String token, String materiaId, UUID... idsEsperados) throws Exception {
		MvcResult resultado = mockMvc.perform(get("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk())
				.andReturn();
		List<String> ids = new ArrayList<>();
		objectMapper.readTree(resultado.getResponse().getContentAsString())
				.forEach(cartao -> ids.add(cartao.get("id").asText()));
		assertThat(ids).containsExactly(Arrays.stream(idsEsperados).map(UUID::toString).toArray(String[]::new));
	}

	@Test
	void criarComSucessoDevolve201ComOrigemManualENaoArquivado() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");

		mockMvc.perform(post("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new CartaoBody("Quem descobriu o Brasil?", "Cabral"))))
				.andExpect(status().isCreated())
				.andExpect(jsonPath("$.id", not(blankOrNullString())))
				.andExpect(jsonPath("$.pergunta").value("Quem descobriu o Brasil?"))
				.andExpect(jsonPath("$.resposta").value("Cabral"))
				.andExpect(jsonPath("$.origem").value("manual"))
				.andExpect(jsonPath("$.arquivado").value(false))
				.andExpect(jsonPath("$.topicoId").value(nullValue()));
	}

	@Test
	void criarComPerguntaEmBrancoDevolve400() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");

		mockMvc.perform(post("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new CartaoBody("   ", "resposta"))))
				.andExpect(status().isBadRequest());
	}

	@Test
	void criarEmMateriaDeOutroUsuarioDevolve404ENaoCriaCartao() throws Exception {
		String tokenDona = registrarEObterToken();
		String tokenInvasora = registrarEObterToken();
		String materiaId = criarMateria(tokenDona, "Matéria da dona");

		mockMvc.perform(post("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + tokenInvasora)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new CartaoBody("pergunta", "resposta"))))
				.andExpect(status().isNotFound());

		mockMvc.perform(get("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + tokenDona))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.length()").value(0));
	}

	@Test
	void editarComSucessoAtualizaPerguntaERespostaENaoAlteraArquivado() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		String cartaoId = criarCartaoDireto(materiaId, true);

		mockMvc.perform(patch("/api/cartoes/" + cartaoId)
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new CartaoBody("pergunta editada", "resposta editada"))))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.pergunta").value("pergunta editada"))
				.andExpect(jsonPath("$.resposta").value("resposta editada"))
				.andExpect(jsonPath("$.arquivado").value(true));
	}

	@Test
	void editarComCorpoInvalidoDevolve400() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		String cartaoId = criarCartaoDireto(materiaId, false);

		mockMvc.perform(patch("/api/cartoes/" + cartaoId)
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new CartaoBody("", "resposta"))))
				.andExpect(status().isBadRequest());
	}

	@Test
	void editarCartaoDeOutroUsuarioDevolve404ENaoAltera() throws Exception {
		String tokenDona = registrarEObterToken();
		String tokenInvasora = registrarEObterToken();
		String materiaId = criarMateria(tokenDona, "Matéria da dona");
		String cartaoId = criarCartaoDireto(materiaId, false);

		mockMvc.perform(patch("/api/cartoes/" + cartaoId)
				.header("Authorization", "Bearer " + tokenInvasora)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new CartaoBody("hackeado", "hackeado"))))
				.andExpect(status().isNotFound());

		mockMvc.perform(get("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + tokenDona))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$[0].pergunta").value("pergunta"));
	}

	@Test
	void editarComCartaoIdInexistenteDevolve404() throws Exception {
		String token = registrarEObterToken();

		mockMvc.perform(patch("/api/cartoes/" + UUID.randomUUID())
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new CartaoBody("pergunta", "resposta"))))
				.andExpect(status().isNotFound());
	}

	@Test
	void arquivarComSucessoDevolve200ComArquivadoTrueENaoAlteraConteudo() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		String cartaoId = criarCartaoDireto(materiaId, false);

		mockMvc.perform(patch("/api/cartoes/" + cartaoId + "/arquivar")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.id").value(cartaoId))
				.andExpect(jsonPath("$.arquivado").value(true))
				.andExpect(jsonPath("$.pergunta").value("pergunta"))
				.andExpect(jsonPath("$.resposta").value("resposta"));

		mockMvc.perform(get("/api/materias/" + materiaId + "/cartoes")
				.param("arquivado", "true")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.length()").value(1));
	}

	@Test
	void arquivarCartaoDeOutroUsuarioDevolve404ENaoArquiva() throws Exception {
		String tokenDona = registrarEObterToken();
		String tokenInvasora = registrarEObterToken();
		String materiaId = criarMateria(tokenDona, "Matéria da dona");
		String cartaoId = criarCartaoDireto(materiaId, false);

		mockMvc.perform(patch("/api/cartoes/" + cartaoId + "/arquivar")
				.header("Authorization", "Bearer " + tokenInvasora))
				.andExpect(status().isNotFound());

		mockMvc.perform(get("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + tokenDona))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.length()").value(1));
	}

	@Test
	void desarquivarComSucessoDevolve200ComArquivadoFalseENaoAlteraConteudo() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		String cartaoId = criarCartaoDireto(materiaId, true);

		mockMvc.perform(patch("/api/cartoes/" + cartaoId + "/desarquivar")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.id").value(cartaoId))
				.andExpect(jsonPath("$.arquivado").value(false))
				.andExpect(jsonPath("$.pergunta").value("pergunta"))
				.andExpect(jsonPath("$.resposta").value("resposta"));

		mockMvc.perform(get("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.length()").value(1));
	}

	@Test
	void desarquivarComIdInexistenteDevolve404() throws Exception {
		String token = registrarEObterToken();

		mockMvc.perform(patch("/api/cartoes/" + UUID.randomUUID() + "/desarquivar")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isNotFound());
	}

	@Test
	void deletarComSucessoDevolve204ERemoveOCartao() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		String cartaoId = criarCartaoDireto(materiaId, false);

		mockMvc.perform(delete("/api/cartoes/" + cartaoId)
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isNoContent());

		mockMvc.perform(get("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.length()").value(0));
	}

	@Test
	void deletarCartaoDeOutroUsuarioDevolve404ENaoRemove() throws Exception {
		String tokenDona = registrarEObterToken();
		String tokenInvasora = registrarEObterToken();
		String materiaId = criarMateria(tokenDona, "Matéria da dona");
		String cartaoId = criarCartaoDireto(materiaId, false);

		mockMvc.perform(delete("/api/cartoes/" + cartaoId)
				.header("Authorization", "Bearer " + tokenInvasora))
				.andExpect(status().isNotFound());

		mockMvc.perform(get("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + tokenDona))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.length()").value(1));
	}

	@Test
	void deletarComIdInexistenteDevolve404() throws Exception {
		String token = registrarEObterToken();

		mockMvc.perform(delete("/api/cartoes/" + UUID.randomUUID())
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isNotFound());
	}

	// ---------------------------------------------------------------- tópicos

	@Test
	void listarComTopicoIdDevolveSoOsCartoesDoTopicoESemEleAMateriaToda() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		String scrum = criarTopico(token, materiaId, "Scrum");
		String xp = criarTopico(token, materiaId, "XP");
		String doScrum = criarCartaoNoTopico(token, materiaId, scrum);
		String arquivadoDoScrum = criarCartaoNoTopico(token, materiaId, scrum);
		mockMvc.perform(patch("/api/cartoes/" + arquivadoDoScrum + "/arquivar")
				.header("Authorization", "Bearer " + token))
				.andExpect(status().isOk());
		String doXp = criarCartaoNoTopico(token, materiaId, xp);
		String semTopico = criarCartaoNoTopico(token, materiaId, null);

		assertThat(idsListados(token, materiaId, scrum, false)).containsExactly(doScrum);
		assertThat(idsListados(token, materiaId, scrum, true)).containsExactly(arquivadoDoScrum);
		assertThat(idsListados(token, materiaId, xp, false)).containsExactly(doXp);
		assertThat(idsListados(token, materiaId, null, false)).containsExactlyInAnyOrder(doScrum, doXp, semTopico);

		mockMvc.perform(get("/api/materias/" + materiaId + "/cartoes")
				.param("topicoId", scrum)
				.header("Authorization", "Bearer " + token))
				.andExpect(jsonPath("$[0].topicoId").value(scrum));
	}

	@Test
	void listarComTopicoDeOutraMateriaOuDeOutroUsuarioOuInexistenteDevolve404() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		String outraMateria = criarMateria(token, "Outra matéria");
		String topicoDaOutraMateria = criarTopico(token, outraMateria, "Tópico da outra");
		String tokenOutra = registrarEObterToken();
		String topicoDaOutraUsuaria = criarTopico(tokenOutra, criarMateria(tokenOutra, "Dela"), "Dela");

		for (String topicoId : List.of(topicoDaOutraMateria, topicoDaOutraUsuaria, UUID.randomUUID().toString())) {
			mockMvc.perform(get("/api/materias/" + materiaId + "/cartoes")
					.param("topicoId", topicoId)
					.header("Authorization", "Bearer " + token))
					.andExpect(status().isNotFound());
		}
	}

	@Test
	void criarComTopicoDevolve201NoTopico() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		String topicoId = criarTopico(token, materiaId, "Scrum");

		mockMvc.perform(post("/api/materias/" + materiaId + "/cartoes")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new NovoCartaoBody("O que é sprint?", "Ciclo curto", topicoId))))
				.andExpect(status().isCreated())
				.andExpect(jsonPath("$.origem").value("manual"))
				.andExpect(jsonPath("$.arquivado").value(false))
				.andExpect(jsonPath("$.topicoId").value(topicoId));
	}

	@Test
	void criarComTopicoDeOutraMateriaOuDeOutroUsuarioOuInexistenteDevolve404ENaoCria() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		String topicoDaOutraMateria = criarTopico(token, criarMateria(token, "Outra matéria"), "Tópico da outra");
		String tokenOutra = registrarEObterToken();
		String topicoDaOutraUsuaria = criarTopico(tokenOutra, criarMateria(tokenOutra, "Dela"), "Dela");

		for (String topicoId : List.of(topicoDaOutraMateria, topicoDaOutraUsuaria, UUID.randomUUID().toString())) {
			mockMvc.perform(post("/api/materias/" + materiaId + "/cartoes")
					.header("Authorization", "Bearer " + token)
					.contentType(MediaType.APPLICATION_JSON)
					.content(objectMapper.writeValueAsString(new NovoCartaoBody("pergunta", "resposta", topicoId))))
					.andExpect(status().isNotFound());
		}

		assertThat(idsListados(token, materiaId, null, false)).isEmpty();
	}

	@Test
	void moverLevaOCartaoParaOTopicoEDeVoltaParaAMateriaSemMudarConteudoNemArquivado() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		String topicoId = criarTopico(token, materiaId, "Scrum");
		String cartaoId = criarCartaoDireto(materiaId, true);

		mover(token, cartaoId, topicoId)
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.id").value(cartaoId))
				.andExpect(jsonPath("$.topicoId").value(topicoId))
				.andExpect(jsonPath("$.pergunta").value("pergunta"))
				.andExpect(jsonPath("$.resposta").value("resposta"))
				.andExpect(jsonPath("$.arquivado").value(true));
		assertThat(idsListados(token, materiaId, topicoId, true)).containsExactly(cartaoId);

		mover(token, cartaoId, null)
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.topicoId").value(nullValue()))
				.andExpect(jsonPath("$.arquivado").value(true));
		assertThat(idsListados(token, materiaId, topicoId, true)).isEmpty();
		assertThat(idsListados(token, materiaId, null, true)).containsExactly(cartaoId);
	}

	@Test
	void moverComCorpoSemTopicoIdLevaOCartaoParaAMateria() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		String topicoId = criarTopico(token, materiaId, "Scrum");
		String cartaoId = criarCartaoNoTopico(token, materiaId, topicoId);

		// Contrato (docs/03): a chave ausente conta como null.
		mockMvc.perform(patch("/api/cartoes/" + cartaoId + "/topico")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content("{}"))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.topicoId").value(nullValue()));
		assertThat(idsListados(token, materiaId, topicoId, false)).isEmpty();
	}

	@Test
	void moverParaTopicoDeOutraMateriaOuDeOutroUsuarioOuInexistenteDevolve404ENaoMove() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		String topicoAtual = criarTopico(token, materiaId, "Atual");
		String cartaoId = criarCartaoNoTopico(token, materiaId, topicoAtual);
		String topicoDaOutraMateria = criarTopico(token, criarMateria(token, "Outra matéria"), "Tópico da outra");
		String tokenOutra = registrarEObterToken();
		String topicoDaOutraUsuaria = criarTopico(tokenOutra, criarMateria(tokenOutra, "Dela"), "Dela");

		for (String topicoId : List.of(topicoDaOutraMateria, topicoDaOutraUsuaria, UUID.randomUUID().toString())) {
			mover(token, cartaoId, topicoId).andExpect(status().isNotFound());
		}

		assertThat(idsListados(token, materiaId, topicoAtual, false)).containsExactly(cartaoId);
	}

	@Test
	void moverCartaoDeOutroUsuarioDevolve404ENaoMove() throws Exception {
		String tokenDona = registrarEObterToken();
		String materiaDaDona = criarMateria(tokenDona, "Matéria da dona");
		String cartaoDaDona = criarCartaoNoTopico(tokenDona, materiaDaDona, null);
		String tokenInvasora = registrarEObterToken();
		String topicoDaInvasora = criarTopico(tokenInvasora, criarMateria(tokenInvasora, "Dela"), "Dela");

		mover(tokenInvasora, cartaoDaDona, topicoDaInvasora).andExpect(status().isNotFound());
		mover(tokenInvasora, cartaoDaDona, null).andExpect(status().isNotFound());
		mover(tokenInvasora, UUID.randomUUID().toString(), null).andExpect(status().isNotFound());

		assertThat(idsListados(tokenDona, materiaDaDona, null, false)).containsExactly(cartaoDaDona);
	}

	@Test
	void editarConteudoNaoTiraOCartaoDoTopicoMesmoComTopicoIdNullNoCorpo() throws Exception {
		String token = registrarEObterToken();
		String materiaId = criarMateria(token, "Matéria");
		String topicoId = criarTopico(token, materiaId, "Scrum");
		String cartaoId = criarCartaoNoTopico(token, materiaId, topicoId);

		mockMvc.perform(patch("/api/cartoes/" + cartaoId)
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(new NovoCartaoBody("pergunta editada", "resposta", null))))
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.pergunta").value("pergunta editada"))
				.andExpect(jsonPath("$.topicoId").value(topicoId));

		assertThat(idsListados(token, materiaId, topicoId, false)).containsExactly(cartaoId);
	}

	private record RegistroBody(String nome, String email, String senha) {
	}

	private record LoginBody(String email, String senha) {
	}

	private record MateriaBody(String nome) {
	}

	private record CartaoBody(String pergunta, String resposta) {
	}

	private record NovoCartaoBody(String pergunta, String resposta, String topicoId) {
	}

	private record MoverBody(String topicoId) {
	}
}
