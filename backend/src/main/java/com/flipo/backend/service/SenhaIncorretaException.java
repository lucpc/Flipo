package com.flipo.backend.service;

/**
 * Lançada por {@link UsuarioService#apagar} quando a senha de confirmação não confere com a do
 * usuário autenticado. Vira 403, não 401: no app, um 401 encerra a sessão (docs/03-contrato-api.md,
 * seção Usuário).
 */
public class SenhaIncorretaException extends RuntimeException {

	public SenhaIncorretaException() {
		super("Senha incorreta.");
	}
}
