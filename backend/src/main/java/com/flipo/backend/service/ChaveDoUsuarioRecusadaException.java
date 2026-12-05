package com.flipo.backend.service;

/**
 * Lançada pelo {@code gerar-ia} quando o provedor recusa a chave do próprio usuário (inválida ou
 * revogada). Não cai para a chave do servidor. Vira 422 no {@code GlobalExceptionHandler}.
 */
public class ChaveDoUsuarioRecusadaException extends RuntimeException {

	public ChaveDoUsuarioRecusadaException() {
		super("A Anthropic recusou a sua chave. Confira a chave na Conta.");
	}
}
