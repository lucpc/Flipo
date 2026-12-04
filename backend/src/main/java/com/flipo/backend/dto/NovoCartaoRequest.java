package com.flipo.backend.dto;

import jakarta.validation.constraints.NotBlank;

import java.util.UUID;

/**
 * Corpo de {@code POST /api/materias/{materiaId}/cartoes} (docs/03-contrato-api.md): a mesma
 * validação de {@link CartaoRequest} mais o {@code topicoId} opcional (ausente ou null = direto na
 * matéria). Separado de {@link CartaoRequest} para o {@code PATCH} de conteúdo não ter
 * {@code topicoId}: um app que não o manda tiraria o cartão do tópico a cada edição de texto.
 */
public record NovoCartaoRequest(

		@NotBlank
		String pergunta,

		@NotBlank
		String resposta,

		UUID topicoId) {
}
