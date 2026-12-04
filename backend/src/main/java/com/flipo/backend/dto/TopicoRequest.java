package com.flipo.backend.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

/**
 * Corpo de {@code POST /api/materias/{materiaId}/topicos} e {@code PATCH /api/topicos/{id}}
 * (docs/03-contrato-api.md). Mesma validação do nome da matéria ({@link MateriaRequest}).
 */
public record TopicoRequest(

		@NotBlank
		@Size(max = 255)
		String nome) {
}
