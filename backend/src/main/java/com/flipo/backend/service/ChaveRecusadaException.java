package com.flipo.backend.service;

/**
 * Lançada pelo {@code POST /api/usuarios/me/chaves} quando o provedor recusa a chave no teste feito
 * antes de gravar. Nada é gravado. Vira 422 no {@code GlobalExceptionHandler}.
 */
public class ChaveRecusadaException extends RuntimeException {

	public ChaveRecusadaException() {
		super("A Anthropic recusou esta chave.");
	}
}
