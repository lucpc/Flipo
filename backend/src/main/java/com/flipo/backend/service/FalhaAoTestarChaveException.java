package com.flipo.backend.service;

/**
 * Lançada pelo {@code POST /api/usuarios/me/chaves} quando não deu para falar com o provedor para
 * testar a chave (rede, timeout, erro do provedor). Nada é gravado. Vira 502 no
 * {@code GlobalExceptionHandler}.
 */
public class FalhaAoTestarChaveException extends RuntimeException {

	public FalhaAoTestarChaveException() {
		super("Não foi possível falar com a Anthropic para testar a chave. Tente novamente.");
	}
}
