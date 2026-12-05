package com.flipo.backend.ia;

/**
 * Lançada por um {@link GeradorDeCartoes} quando o provedor recusa a chave usada na chamada
 * (Anthropic: HTTP 401, 402 ou 403). Com a chave do próprio usuário (BYOK), o {@code gerar-ia}
 * a traduz num 422 que pede para conferir a chave na Conta; com a chave do servidor, é uma falha
 * como outra qualquer (502). A mensagem traz só o status HTTP, nunca a chave.
 */
public class ChaveRecusadaPeloProvedorException extends RuntimeException {

	public ChaveRecusadaPeloProvedorException(String mensagem) {
		super(mensagem);
	}
}
