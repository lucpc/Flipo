package com.flipo.backend.ia;

import com.anthropic.client.AnthropicClient;
import com.anthropic.client.okhttp.AnthropicOkHttpClient;
import com.anthropic.core.LogLevel;
import com.anthropic.errors.AnthropicServiceException;
import com.anthropic.models.models.ModelListParams;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;

import java.time.Duration;
import java.util.function.Function;

/**
 * {@link ValidadorDeChave} pela Anthropic: lista um modelo ({@code GET /v1/models}), chamada que não
 * gasta saldo. 401, 402 e 403 são recusa da chave; qualquer outra falha (rede, timeout, 5xx, 429)
 * é {@link Resultado#INDISPONIVEL}. Sem retentativa e com prazo curto: o usuário está esperando
 * na tela e pode tentar de novo.
 *
 * <p>Uma chave com caractere fora do ASCII visível (ex: quebra de linha colada junto) é recusada sem
 * chamar a API: nenhuma chave da Anthropic tem esses caracteres, e o OkHttp rejeitaria o cabeçalho
 * com uma exceção que, conforme o cabeçalho usado pela versão do SDK ({@code x-api-key}), cita o
 * valor, ou seja, a chave.
 */
@Component
public class ValidadorDeChaveAnthropic implements ValidadorDeChave {

	private static final Logger log = LoggerFactory.getLogger(ValidadorDeChaveAnthropic.class);

	static final Duration TIMEOUT = Duration.ofSeconds(10);

	private final Function<String, AnthropicClient> clientes;

	public ValidadorDeChaveAnthropic() {
		this(chave -> AnthropicOkHttpClient.builder()
				.apiKey(chave)
				.timeout(TIMEOUT)
				.maxRetries(0)
				.logLevel(LogLevel.OFF)
				.build());
	}

	/** Para os testes apontarem o cliente para um servidor local. */
	ValidadorDeChaveAnthropic(Function<String, AnthropicClient> clientes) {
		this.clientes = clientes;
	}

	@Override
	public Resultado validar(String chave) {
		if (!chave.chars().allMatch(c -> c >= 0x21 && c <= 0x7E)) {
			return Resultado.RECUSADA;
		}
		AnthropicClient cliente = clientes.apply(chave);
		try {
			cliente.models().list(ModelListParams.builder().limit(1L).build());
			return Resultado.ACEITA;
		} catch (AnthropicServiceException e) {
			// authentication_error, billing_error ou permission_error. Saldo esgotado vem como 400
			// invalid_request_error, e listar modelos nem gasta saldo: não é detectado aqui.
			if (e.statusCode() == 401 || e.statusCode() == 402 || e.statusCode() == 403) {
				return Resultado.RECUSADA;
			}
			log.warn("Teste da chave na Anthropic falhou: HTTP {}", e.statusCode());
			return Resultado.INDISPONIVEL;
		} catch (RuntimeException e) {
			// Só o tipo: a mensagem pode trazer detalhes da requisição.
			log.warn("Teste da chave na Anthropic falhou: {}", e.getClass().getName());
			return Resultado.INDISPONIVEL;
		} finally {
			cliente.close();
		}
	}
}
