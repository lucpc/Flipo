package com.flipo.backend.ia;

import com.anthropic.client.okhttp.AnthropicOkHttpClient;
import com.flipo.backend.ia.ValidadorDeChave.Resultado;
import com.sun.net.httpserver.HttpServer;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * {@link ValidadorDeChaveAnthropic} contra um servidor HTTP local que imita {@code GET /v1/models}:
 * nenhum teste sai para a rede. Confere a classificação das respostas com as exceções reais do SDK.
 */
class ValidadorDeChaveAnthropicTest {

	private static final String CHAVE = "sk-ant-teste-chave-que-nao-pode-vazar";

	private HttpServer servidor;
	private ValidadorDeChaveAnthropic validador;

	private final AtomicInteger requisicoes = new AtomicInteger();
	private final AtomicReference<String> caminho = new AtomicReference<>();
	private final AtomicReference<String> autorizacao = new AtomicReference<>();
	private final AtomicReference<String> xApiKey = new AtomicReference<>();
	private volatile int statusDaResposta;
	private volatile String corpoDaResposta;

	@BeforeEach
	void subirServidor() throws IOException {
		servidor = HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0);
		servidor.createContext("/", troca -> {
			requisicoes.incrementAndGet();
			caminho.set(troca.getRequestURI().getPath());
			autorizacao.set(troca.getRequestHeaders().getFirst("Authorization"));
			xApiKey.set(troca.getRequestHeaders().getFirst("X-Api-Key"));
			byte[] resposta = corpoDaResposta.getBytes(StandardCharsets.UTF_8);
			troca.getResponseHeaders().add("Content-Type", "application/json");
			troca.sendResponseHeaders(statusDaResposta, resposta.length);
			try (OutputStream saida = troca.getResponseBody()) {
				saida.write(resposta);
			}
		});
		servidor.start();
		String baseUrl = "http://" + servidor.getAddress().getHostString() + ":" + servidor.getAddress().getPort();
		validador = new ValidadorDeChaveAnthropic(chave -> AnthropicOkHttpClient.builder()
				.apiKey(chave)
				.baseUrl(baseUrl)
				.maxRetries(0)
				.build());
	}

	@AfterEach
	void derrubarServidor() {
		servidor.stop(0);
	}

	@Test
	void chaveAceitaListandoModelosComAChaveNoCabecalho() {
		statusDaResposta = 200;
		corpoDaResposta = """
				{"data": [{"type": "model", "id": "claude-haiku-5-5", "display_name": "Claude Haiku 5.5",
				  "created_at": "2026-01-01T00:00:00Z"}],
				 "has_more": false, "first_id": "claude-haiku-5-5", "last_id": "claude-haiku-5-5"}""";

		assertThat(validador.validar(CHAVE)).isEqualTo(Resultado.ACEITA);
		assertThat(caminho.get()).isEqualTo("/v1/models");
		// O SDK manda a chave em um dos dois cabeçalhos, conforme a versão.
		assertThat(List.of(String.valueOf(autorizacao.get()), String.valueOf(xApiKey.get())))
				.containsAnyOf("Bearer " + CHAVE, CHAVE);
	}

	@Test
	void autenticacaoCobrancaOuPermissaoRecusamAChave() {
		for (int status : new int[] {401, 402, 403}) {
			statusDaResposta = status;
			corpoDaResposta = """
					{"type": "error", "error": {"type": "authentication_error", "message": "invalid x-api-key"}}""";

			assertThat(validador.validar(CHAVE)).as("HTTP %d", status).isEqualTo(Resultado.RECUSADA);
		}
	}

	@Test
	void erroDoProvedorOuLimiteNaoDizNadaSobreAChave() {
		for (int status : new int[] {429, 500, 529}) {
			statusDaResposta = status;
			corpoDaResposta = """
					{"type": "error", "error": {"type": "api_error", "message": "erro"}}""";

			assertThat(validador.validar(CHAVE)).as("HTTP %d", status).isEqualTo(Resultado.INDISPONIVEL);
		}
	}

	@Test
	void falhaDeConexaoNaoDizNadaSobreAChave() {
		servidor.stop(0);

		assertThat(validador.validar(CHAVE)).isEqualTo(Resultado.INDISPONIVEL);
	}

	@Test
	void chaveComCaractereQueNaoCabeNoCabecalhoERecusadaSemChamarOProvedor() {
		for (String chave : new String[] {"sk-ant-com\nquebra", "sk-ant-com espaço", "sk-ant-acentuação"}) {
			assertThat(validador.validar(chave)).isEqualTo(Resultado.RECUSADA);
		}
		assertThat(requisicoes.get()).isZero();
	}
}
