package com.flipo.backend.dto;

/**
 * Corpo de {@code POST /api/usuarios/me/chaves} (docs/03-contrato-api.md). Sem Bean Validation de
 * propósito: a mensagem de uma {@code MethodArgumentNotValidException} traz o valor rejeitado, e o
 * valor aqui é a chave. Quem valida é o {@code ChaveApiService}, com mensagens que não a citam.
 */
public record ChaveApiRequest(String provedor, String chave) {

	/** Sem a chave: o {@code toString} gerado do record a mostraria. */
	@Override
	public String toString() {
		return "ChaveApiRequest{provedor='%s'}".formatted(provedor);
	}
}
