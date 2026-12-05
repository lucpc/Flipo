package com.flipo.backend.controller;

import com.flipo.backend.ia.GeradorComChaveDoUsuario;
import com.flipo.backend.ia.GeradorDeCartoesFake;
import com.flipo.backend.ia.ValidadorDeChave;
import com.flipo.backend.ia.ValidadorDeChave.Resultado;
import com.flipo.backend.repository.ChaveApiRepository;
import com.flipo.backend.service.CriptografiaDeChaves;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mockito;
import org.mockito.stubbing.Answer;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.ResultActions;

import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

import java.util.ArrayList;
import java.util.Base64;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicBoolean;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * {@code /api/usuarios/me/chaves} de ponta a ponta contra o Postgres real, com o
 * {@link ValidadorDeChave} simulado (nenhum teste chama a Anthropic). O repositório é espionado
 * para simular a corrida entre duas gravações. O {@link GeradorComChaveDoUsuario} simulado e o
 * {@link GeradorDeCartoesFake} estão aqui só para este contexto ser o mesmo do
 * {@code GerarIaComChaveDoUsuarioTest}: cada contexto a mais é mais um pool de conexões aberto
 * durante a suíte.
 *
 * <p>Sem {@code @Transactional}, como o {@code GerarIaELoteControllerTest}: cada requisição faz
 * commit, então a leitura direta do banco mostra o que foi gravado de verdade. Os usuários criados
 * são apagados no {@link #limpar()} (chaves em cascata).
 */
@SpringBootTest
@AutoConfigureMockMvc
@Import(GeradorDeCartoesFake.class)
@ExtendWith(OutputCaptureExtension.class)
class ChaveApiControllerTest {

	private static final String CHAVE = "sk-ant-api03-chave-de-teste-que-nao-pode-vazar";
	private static final String OUTRA_CHAVE = "sk-ant-api03-outra-chave-de-teste-que-nao-pode-vazar";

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

	@MockitoSpyBean
	private ChaveApiRepository chaveApiRepository;

	private final List<String> emailsCriados = new ArrayList<>();

	@BeforeEach
	void validadorAceitaPorPadrao() {
		when(validador.validar(anyString())).thenReturn(Resultado.ACEITA);
	}

	@AfterEach
	void limpar() {
		for (String email : emailsCriados) {
			jdbcTemplate.update("DELETE FROM usuarios WHERE email = ?", email);
		}
	}

	// ---------------------------------------------------------------- POST

	@Test
	void postTestaAChaveGravaCriptografadaEDevolve201SoComIdEProvedor() throws Exception {
		Conta ana = registrar();

		MvcResult resultado = salvar(ana.token(), "anthropic", CHAVE)
				.andExpect(status().isCreated())
				.andExpect(jsonPath("$.provedor").value("anthropic"))
				.andReturn();

		JsonNode corpo = lerCorpo(resultado);
		assertThat(nomesDosCampos(corpo)).containsExactlyInAnyOrder("id", "provedor");
		assertThat(resultado.getResponse().getContentAsString()).doesNotContain(CHAVE);
		verify(validador).validar(CHAVE);

		Map<String, Object> linha = jdbcTemplate.queryForMap(
				"SELECT id, provedor, chave_criptografada FROM chaves_api WHERE usuario_id = ?", ana.id());
		assertThat(linha.get("id").toString()).isEqualTo(corpo.get("id").asString());
		String gravada = (String) linha.get("chave_criptografada");
		assertThat(gravada).startsWith("v1:").doesNotContain(CHAVE).doesNotContain("sk-ant");
		assertThat(criptografia.descriptografar(gravada)).contains(CHAVE);
	}

	@Test
	void postTiraOsEspacosDasPontasAntesDeTestarEGravar() throws Exception {
		Conta ana = registrar();

		salvar(ana.token(), "anthropic", "  " + CHAVE + "\n").andExpect(status().isCreated());

		verify(validador).validar(CHAVE);
		assertThat(criptografia.descriptografar(chaveGravada(ana.id()))).contains(CHAVE);
	}

	@Test
	void postComChaveDoMesmoProvedorSubstituiAAnterior() throws Exception {
		Conta ana = registrar();
		String primeiroId = lerCorpo(salvar(ana.token(), "anthropic", CHAVE)
				.andExpect(status().isCreated()).andReturn()).get("id").asString();

		MvcResult segunda = salvar(ana.token(), "anthropic", OUTRA_CHAVE)
				.andExpect(status().isCreated())
				.andExpect(jsonPath("$.provedor").value("anthropic"))
				.andReturn();

		assertThat(contarChaves(ana.id())).isEqualTo(1);
		assertThat(lerCorpo(segunda).get("id").asString()).isEqualTo(primeiroId);
		assertThat(criptografia.descriptografar(chaveGravada(ana.id()))).contains(OUTRA_CHAVE);
	}

	@Test
	void postInvalidoDevolve400SemTestarNemGravarNemEcoarAChave() throws Exception {
		Conta ana = registrar();

		salvar(ana.token(), null, CHAVE)
				.andExpect(status().isBadRequest())
				.andExpect(jsonPath("$.mensagem").value("Provedor não suportado. Use \"anthropic\"."));
		salvar(ana.token(), "groq", CHAVE)
				.andExpect(status().isBadRequest())
				.andExpect(jsonPath("$.mensagem").value("Provedor não suportado. Use \"anthropic\"."));
		for (String emBranco : new String[] {null, "", "   \n"}) {
			salvar(ana.token(), "anthropic", emBranco)
					.andExpect(status().isBadRequest())
					.andExpect(jsonPath("$.mensagem").value("Informe a chave."));
		}
		String longaDemais = "sk-ant-" + "x".repeat(494);
		MvcResult longa = salvar(ana.token(), "anthropic", longaDemais)
				.andExpect(status().isBadRequest())
				.andExpect(jsonPath("$.mensagem").value("A chave passa do limite de 500 caracteres."))
				.andReturn();
		assertThat(longa.getResponse().getContentAsString()).doesNotContain(longaDemais);
		mockMvc.perform(post("/api/usuarios/me/chaves").header("Authorization", "Bearer " + ana.token()))
				.andExpect(status().isBadRequest())
				.andExpect(jsonPath("$.mensagem").value("Corpo da requisição inválido."));

		verify(validador, never()).validar(anyString());
		assertThat(contarChaves(ana.id())).isZero();
	}

	@Test
	void postCom500CaracteresDepoisDeTirarOsEspacosEAceito() throws Exception {
		Conta ana = registrar();

		salvar(ana.token(), "anthropic", " " + "k".repeat(500) + " ").andExpect(status().isCreated());
	}

	@Test
	void chaveRecusadaPeloProvedorDevolve422ENaoGravaNemTrocaAAnterior() throws Exception {
		Conta ana = registrar();
		salvar(ana.token(), "anthropic", CHAVE).andExpect(status().isCreated());
		when(validador.validar(OUTRA_CHAVE)).thenReturn(Resultado.RECUSADA);

		MvcResult resultado = salvar(ana.token(), "anthropic", OUTRA_CHAVE)
				.andExpect(status().isUnprocessableContent())
				.andExpect(jsonPath("$.mensagem").value("A Anthropic recusou esta chave."))
				.andReturn();

		assertThat(resultado.getResponse().getContentAsString()).doesNotContain(OUTRA_CHAVE);
		assertThat(contarChaves(ana.id())).isEqualTo(1);
		assertThat(criptografia.descriptografar(chaveGravada(ana.id()))).contains(CHAVE);
	}

	@Test
	void chaveRecusadaSemChaveAnteriorNaoGravaNada() throws Exception {
		Conta ana = registrar();
		when(validador.validar(CHAVE)).thenReturn(Resultado.RECUSADA);

		salvar(ana.token(), "anthropic", CHAVE).andExpect(status().isUnprocessableContent());

		assertThat(contarChaves(ana.id())).isZero();
	}

	@Test
	void provedorFora502ENaoGravaNada() throws Exception {
		Conta ana = registrar();
		when(validador.validar(CHAVE)).thenReturn(Resultado.INDISPONIVEL);

		MvcResult resultado = salvar(ana.token(), "anthropic", CHAVE)
				.andExpect(status().isBadGateway())
				.andExpect(jsonPath("$.mensagem")
						.value("Não foi possível falar com a Anthropic para testar a chave. Tente novamente."))
				.andReturn();

		assertThat(resultado.getResponse().getContentAsString()).doesNotContain(CHAVE);
		assertThat(contarChaves(ana.id())).isZero();
	}

	@Test
	void outraGravacaoDoMesmoProvedorEntreALeituraEAEscritaNaoDa500EANovaChaveFica() throws Exception {
		Conta ana = registrar();
		// A leitura não acha chave e, logo depois, "outra requisição" grava uma: o insert esbarra
		// em uk_chaves_api_usuario_provedor.
		depoisDaPrimeiraLeitura(() -> jdbcTemplate.update(
				"INSERT INTO chaves_api (usuario_id, provedor, chave_criptografada) VALUES (?, ?, ?)",
				ana.id(), "anthropic", criptografia.criptografar(CHAVE)));

		salvar(ana.token(), "anthropic", OUTRA_CHAVE).andExpect(status().isCreated());

		assertThat(contarChaves(ana.id())).isEqualTo(1);
		assertThat(criptografia.descriptografar(chaveGravada(ana.id()))).contains(OUTRA_CHAVE);
	}

	@Test
	void chaveApagadaEntreALeituraEAEscritaNaoDa500EANovaChaveFica() throws Exception {
		Conta ana = registrar();
		salvar(ana.token(), "anthropic", CHAVE).andExpect(status().isCreated());
		// A leitura acha a chave e, logo depois, um DELETE a apaga: o update não acha a linha.
		depoisDaPrimeiraLeitura(() -> jdbcTemplate.update("DELETE FROM chaves_api WHERE usuario_id = ?", ana.id()));

		salvar(ana.token(), "anthropic", OUTRA_CHAVE).andExpect(status().isCreated());

		assertThat(contarChaves(ana.id())).isEqualTo(1);
		assertThat(criptografia.descriptografar(chaveGravada(ana.id()))).contains(OUTRA_CHAVE);
	}

	// ---------------------------------------------------------------- GET

	@Test
	void getListaSoIdEProvedorDasChavesDoProprioUsuario() throws Exception {
		Conta ana = registrar();
		Conta bruno = registrar();
		String id = lerCorpo(salvar(ana.token(), "anthropic", CHAVE).andReturn()).get("id").asString();

		MvcResult daAna = listar(ana.token())
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.length()").value(1))
				.andExpect(jsonPath("$[0].id").value(id))
				.andExpect(jsonPath("$[0].provedor").value("anthropic"))
				.andReturn();
		assertThat(nomesDosCampos(lerCorpo(daAna).get(0))).containsExactlyInAnyOrder("id", "provedor");
		assertThat(daAna.getResponse().getContentAsString()).doesNotContain(CHAVE).doesNotContain("v1:");

		listar(bruno.token())
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.length()").value(0));
	}

	@Test
	void chaveGravadaComOutroSegredoNaoApareceNaLista() throws Exception {
		Conta ana = registrar();
		String outroSegredo = Base64.getEncoder().encodeToString(new byte[32]);
		jdbcTemplate.update("INSERT INTO chaves_api (usuario_id, provedor, chave_criptografada) VALUES (?, ?, ?)",
				ana.id(), "anthropic", new CriptografiaDeChaves(outroSegredo).criptografar(CHAVE));

		listar(ana.token())
				.andExpect(status().isOk())
				.andExpect(jsonPath("$.length()").value(0));

		// Configurar de novo substitui a ilegível.
		salvar(ana.token(), "anthropic", OUTRA_CHAVE).andExpect(status().isCreated());
		assertThat(contarChaves(ana.id())).isEqualTo(1);
		listar(ana.token()).andExpect(jsonPath("$.length()").value(1));
	}

	// ---------------------------------------------------------------- DELETE

	@Test
	void deleteApagaAChaveEDevolve204() throws Exception {
		Conta ana = registrar();
		String id = lerCorpo(salvar(ana.token(), "anthropic", CHAVE).andReturn()).get("id").asString();

		apagar(ana.token(), id).andExpect(status().isNoContent());

		assertThat(contarChaves(ana.id())).isZero();
		listar(ana.token()).andExpect(jsonPath("$.length()").value(0));
		apagar(ana.token(), id).andExpect(status().isNotFound());
	}

	@Test
	void deleteDeChaveDeOutroUsuarioOuInexistenteDevolve404ENaoApaga() throws Exception {
		Conta ana = registrar();
		Conta bruno = registrar();
		String idDaAna = lerCorpo(salvar(ana.token(), "anthropic", CHAVE).andReturn()).get("id").asString();

		apagar(bruno.token(), idDaAna)
				.andExpect(status().isNotFound())
				.andExpect(jsonPath("$.mensagem").value("Recurso não encontrado."));
		apagar(bruno.token(), UUID.randomUUID().toString()).andExpect(status().isNotFound());

		assertThat(contarChaves(ana.id())).isEqualTo(1);
	}

	// ---------------------------------------------------------------- autenticação e vazamento

	@Test
	void semTokenDevolve401() throws Exception {
		Conta ana = registrar();
		String id = lerCorpo(salvar(ana.token(), "anthropic", CHAVE).andReturn()).get("id").asString();

		mockMvc.perform(get("/api/usuarios/me/chaves")).andExpect(status().isUnauthorized());
		mockMvc.perform(post("/api/usuarios/me/chaves")
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(Map.of("provedor", "anthropic", "chave", OUTRA_CHAVE))))
				.andExpect(status().isUnauthorized());
		mockMvc.perform(delete("/api/usuarios/me/chaves/" + id)).andExpect(status().isUnauthorized());

		assertThat(contarChaves(ana.id())).isEqualTo(1);
		assertThat(criptografia.descriptografar(chaveGravada(ana.id()))).contains(CHAVE);
	}

	@Test
	void aChaveNuncaApareceNoLog(CapturedOutput saida) throws Exception {
		// Só a saída deste teste: getAll() traz também a dos anteriores, inclusive o dump da
		// requisição que o MockMvc imprime quando um teste falha.
		int inicio = saida.getAll().length();
		Conta ana = registrar();
		salvar(ana.token(), "anthropic", CHAVE).andExpect(status().isCreated());
		listar(ana.token()).andExpect(status().isOk());
		when(validador.validar(OUTRA_CHAVE)).thenReturn(Resultado.RECUSADA);
		salvar(ana.token(), "anthropic", OUTRA_CHAVE).andExpect(status().isUnprocessableContent());
		when(validador.validar(OUTRA_CHAVE)).thenReturn(Resultado.INDISPONIVEL);
		salvar(ana.token(), "anthropic", OUTRA_CHAVE).andExpect(status().isBadGateway());
		salvar(ana.token(), "groq", OUTRA_CHAVE).andExpect(status().isBadRequest());

		assertThat(saida.getAll().substring(inicio)).doesNotContain(CHAVE).doesNotContain(OUTRA_CHAVE);
	}

	// ---------------------------------------------------------------- apoio

	/**
	 * Roda {@code outraRequisicao} logo depois da primeira leitura da chave por usuário e provedor,
	 * simulando uma requisição concorrente entre a leitura e a escrita do {@code ChaveApiService}.
	 * O espião envolve o proxy do Spring Data, então "o método real" é a resposta padrão dele (que
	 * delega ao repositório), não {@code callRealMethod()}.
	 */
	private void depoisDaPrimeiraLeitura(Runnable outraRequisicao) {
		Answer<?> real = Mockito.mockingDetails(chaveApiRepository).getMockCreationSettings().getDefaultAnswer();
		AtomicBoolean primeira = new AtomicBoolean(true);
		doAnswer(invocacao -> {
			Object lida = real.answer(invocacao);
			if (primeira.getAndSet(false)) {
				outraRequisicao.run();
			}
			return lida;
		}).when(chaveApiRepository).findByUsuarioIdAndProvedor(any(), any());
	}

	private record Conta(UUID id, String token) {
	}

	private ResultActions salvar(String token, String provedor, String chave) throws Exception {
		Map<String, String> corpo = new HashMap<>();
		corpo.put("provedor", provedor);
		corpo.put("chave", chave);
		return mockMvc.perform(post("/api/usuarios/me/chaves")
				.header("Authorization", "Bearer " + token)
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(corpo)));
	}

	private ResultActions listar(String token) throws Exception {
		return mockMvc.perform(get("/api/usuarios/me/chaves").header("Authorization", "Bearer " + token));
	}

	private ResultActions apagar(String token, String id) throws Exception {
		return mockMvc.perform(delete("/api/usuarios/me/chaves/" + id).header("Authorization", "Bearer " + token));
	}

	private long contarChaves(UUID usuarioId) {
		return jdbcTemplate.queryForObject("SELECT count(*) FROM chaves_api WHERE usuario_id = ?", Long.class, usuarioId);
	}

	private String chaveGravada(UUID usuarioId) {
		return jdbcTemplate.queryForObject(
				"SELECT chave_criptografada FROM chaves_api WHERE usuario_id = ?", String.class, usuarioId);
	}

	private Conta registrar() throws Exception {
		String email = "chaves-" + UUID.randomUUID() + "@flipo.test";
		emailsCriados.add(email);
		MvcResult registro = mockMvc.perform(post("/api/auth/registro")
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(
						Map.of("nome", "Usuária", "email", email, "senha", "senha12345"))))
				.andExpect(status().isCreated())
				.andReturn();
		MvcResult login = mockMvc.perform(post("/api/auth/login")
				.contentType(MediaType.APPLICATION_JSON)
				.content(objectMapper.writeValueAsString(Map.of("email", email, "senha", "senha12345"))))
				.andExpect(status().isOk())
				.andReturn();
		return new Conta(UUID.fromString(lerCorpo(registro).get("id").asString()),
				lerCorpo(login).get("token").asString());
	}

	private JsonNode lerCorpo(MvcResult resultado) throws Exception {
		return objectMapper.readTree(resultado.getResponse().getContentAsString());
	}

	private static List<String> nomesDosCampos(JsonNode objeto) {
		return List.copyOf(objeto.propertyNames());
	}
}
