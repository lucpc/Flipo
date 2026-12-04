package com.flipo.backend.dto;

import java.util.UUID;

/**
 * Resposta dos endpoints de tópicos (docs/03-contrato-api.md), no mesmo formato de
 * {@link MateriaResponse}: {@code totalAtivos}/{@code totalArquivados} contam os cartões do tópico.
 * {@code POST} devolve um tópico recém-criado, sempre 0/0.
 */
public record TopicoResponse(UUID id, String nome, long totalAtivos, long totalArquivados) {
}
