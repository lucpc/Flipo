package com.flipo.backend.service;

/**
 * Lançada pelo {@code gerar-ia} quando nem o usuário tem chave própria (BYOK) nem o servidor tem um
 * {@code GeradorDeCartoes} configurado. A mensagem pede para configurar a chave na Conta. Vira 503
 * no {@code GlobalExceptionHandler}.
 */
public class GeracaoIndisponivelException extends RuntimeException {

	public GeracaoIndisponivelException() {
		super("Para gerar cartões com IA, configure a sua chave da Anthropic na Conta.");
	}
}
