package com.flipo.backend.dto;

import java.util.UUID;

/**
 * Corpo de {@code PATCH /api/cartoes/{id}/topico} (docs/03-contrato-api.md): o tópico de destino,
 * da mesma matéria do cartão, ou null para deixar o cartão direto na matéria.
 */
public record MoverCartaoRequest(UUID topicoId) {
}
