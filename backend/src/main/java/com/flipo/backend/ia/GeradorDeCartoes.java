package com.flipo.backend.ia;

import java.util.List;

/**
 * Abstração de geração de cartões por IA (docs/04-arquitetura-tecnica.md, "Estratégia de IA"). O
 * provedor (Anthropic, Groq, Ollama...) fica atrás desta interface: nenhum controller ou serviço
 * chama um SDK de provedor diretamente.
 *
 * <p>Para ligar um provedor, basta registrar <b>um</b> bean que implemente esta interface (ex:
 * {@code @Component} com {@code @Profile} ou {@code @ConditionalOnProperty}). Este é o gerador do
 * servidor; quem configurou a própria chave usa o {@link GeradorComChaveDoUsuario}. Sem nenhum bean,
 * quem não tem chave própria recebe 503 no {@code gerar-ia}, em vez de cair num gerador falso.
 *
 * <p>Contrato para implementações:
 * <ul>
 * <li>só gera — nunca grava no banco (quem persiste é o {@code lote}, depois da revisão);</li>
 * <li>em falha, lança uma {@link RuntimeException} qualquer: o chamador a traduz numa resposta
 * genérica e nunca repassa a mensagem ao cliente. Mesmo assim, a mensagem não deve conter chave
 * de API nem o texto do usuário. Chave recusada pelo provedor lança
 * {@link ChaveRecusadaPeloProvedorException}.</li>
 * </ul>
 */
public interface GeradorDeCartoes {

	List<CartaoSugerido> gerar(String texto, int quantidade, NivelCartao nivel);
}
