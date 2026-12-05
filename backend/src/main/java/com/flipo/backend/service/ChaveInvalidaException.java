package com.flipo.backend.service;

/**
 * Lançada pelo {@code POST /api/usuarios/me/chaves} quando o provedor está ausente ou não é
 * suportado, ou a chave está em branco ou longa demais. Vira 400 no {@code GlobalExceptionHandler}.
 * A mensagem nunca traz a chave.
 */
public class ChaveInvalidaException extends RuntimeException {

	public ChaveInvalidaException(String mensagem) {
		super(mensagem);
	}
}
