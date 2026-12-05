package com.flipo.backend.ia;

/**
 * Testa no provedor uma chave de API que o usuário quer configurar (BYOK), antes de ela ser gravada
 * (docs/03-contrato-api.md, {@code POST /usuarios/me/chaves}). Interface para os testes não saírem
 * para a rede.
 *
 * <p>Contrato para implementações: nunca registrar nem lançar a chave em mensagem alguma.
 */
public interface ValidadorDeChave {

	enum Resultado {
		/** O provedor aceitou a chave. */
		ACEITA,
		/** O provedor recusou a chave: autenticação, permissão ou cobrança (Anthropic: HTTP 401, 403, 402). */
		RECUSADA,
		/** Não deu para saber: falha de rede, timeout ou erro do provedor. */
		INDISPONIVEL
	}

	Resultado validar(String chave);
}
