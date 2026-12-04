package com.flipo.backend.dto;

import jakarta.validation.constraints.NotBlank;

/**
 * Corpo de {@code PATCH /api/cartoes/{id}} e de cada cartão do {@code lote}
 * (docs/03-contrato-api.md); o {@code POST .../cartoes} usa {@link NovoCartaoRequest}, com o
 * tópico. Sem {@code @Size} — {@code pergunta}/{@code resposta} são colunas
 * {@code text}, não {@code varchar(255)}.
 */
public record CartaoRequest(

		@NotBlank
		String pergunta,

		@NotBlank
		String resposta) {
}
