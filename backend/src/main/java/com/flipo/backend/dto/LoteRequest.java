package com.flipo.backend.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

import java.util.List;
import java.util.UUID;

/**
 * Corpo de {@code POST /api/materias/{materiaId}/cartoes/lote} (docs/03-contrato-api.md): os
 * cartões que o usuário aceitou ou editou na Revisão. Cada um passa pela mesma validação do
 * {@code POST .../cartoes} ({@link CartaoRequest}). Sem campo {@code origem}: todo cartão do lote
 * é gravado como {@code "ia"} (um {@code origem} enviado pelo cliente é ignorado). No máximo
 * {@value GerarIaRequest#QUANTIDADE_MAXIMA} cartões, o máximo que um {@code gerar-ia} sugere.
 * {@code topicoId} é opcional e vale para o lote todo (ausente ou null = direto na matéria).
 */
public record LoteRequest(

		UUID topicoId,

		@NotEmpty
		@Size(max = GerarIaRequest.QUANTIDADE_MAXIMA)
		List<@NotNull @Valid CartaoRequest> cartoes) {
}
