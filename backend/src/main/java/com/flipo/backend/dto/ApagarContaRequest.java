package com.flipo.backend.dto;

import jakarta.validation.constraints.NotBlank;

/**
 * Corpo de {@code DELETE /api/usuarios/me} (docs/03-contrato-api.md): a senha atual confirma que
 * quem apaga a conta é a dona dela, não só alguém com o token.
 */
public record ApagarContaRequest(@NotBlank String senha) {
}
