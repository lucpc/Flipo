package com.flipo.backend.dto;

import java.util.UUID;

/** Resposta dos endpoints de chaves (docs/03-contrato-api.md): só o provedor, nunca a chave. */
public record ChaveApiResponse(UUID id, String provedor) {
}
