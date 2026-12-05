package com.flipo.backend.ia;

import java.util.List;

/**
 * Gera cartões com a chave de API do próprio usuário (BYOK), no lugar do {@link GeradorDeCartoes}
 * do servidor. Mesmo contrato do {@link GeradorDeCartoes} (só gera, nunca grava; falhas viram
 * exceções sem a chave nem o texto), mais: a recusa da chave pelo provedor lança
 * {@link ChaveRecusadaPeloProvedorException}.
 *
 * <p>Não estende {@link GeradorDeCartoes} de propósito: este bean sempre existe, e o gerador do
 * servidor continua sendo o único {@link GeradorDeCartoes} (opcional, só com
 * {@code ANTHROPIC_API_KEY}).
 */
public interface GeradorComChaveDoUsuario {

	List<CartaoSugerido> gerar(String chave, String texto, int quantidade, NivelCartao nivel);
}
