package com.flipo.backend.service;

/**
 * Lançada pelo {@code POST /api/usuarios/me/chaves} quando o servidor não tem segredo de
 * criptografia ({@code FLIPO_CHAVES_SEGREDO} vazio): sem ele, não há como guardar a chave. Vira 503
 * no {@code GlobalExceptionHandler}.
 */
public class ByokDesligadoException extends RuntimeException {

	public ByokDesligadoException() {
		super("Este servidor não está configurado para guardar chaves de IA.");
	}
}
