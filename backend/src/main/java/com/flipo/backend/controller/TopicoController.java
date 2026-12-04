package com.flipo.backend.controller;

import com.flipo.backend.dto.TopicoRequest;
import com.flipo.backend.dto.TopicoResponse;
import com.flipo.backend.model.Topico;
import com.flipo.backend.service.TopicoService;
import com.flipo.backend.service.TopicoService.TopicoComContagem;

import jakarta.validation.Valid;

import org.springframework.http.HttpStatus;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;
import java.util.UUID;

/**
 * {@code /api/materias/{materiaId}/topicos} e {@code /api/topicos} (docs/03-contrato-api.md). Um
 * único controller sob {@code @RequestMapping("/api")} pelo mesmo motivo do
 * {@link CartaoController}: listar/criar ficam sob a matéria, renomear/remover sob o próprio
 * tópico. Todos os endpoints exigem autenticação (garantido pela {@code SecurityConfig}) e são
 * escopados ao usuário do JWT — {@code usuarioId} nunca vem de path/body, sempre do
 * {@code Authentication} populado pelo {@code JwtAuthenticationFilter}, cujo principal é o
 * {@link UUID} do usuário.
 */
@RestController
@RequestMapping("/api")
public class TopicoController {

	private final TopicoService topicoService;

	public TopicoController(TopicoService topicoService) {
		this.topicoService = topicoService;
	}

	@GetMapping("/materias/{materiaId}/topicos")
	public List<TopicoResponse> listar(@AuthenticationPrincipal UUID usuarioId, @PathVariable UUID materiaId) {
		return topicoService.listarPorMateria(materiaId, usuarioId).stream()
				.map(TopicoController::paraResponse)
				.toList();
	}

	@PostMapping("/materias/{materiaId}/topicos")
	@ResponseStatus(HttpStatus.CREATED)
	public TopicoResponse criar(
			@AuthenticationPrincipal UUID usuarioId,
			@PathVariable UUID materiaId,
			@Valid @RequestBody TopicoRequest request) {
		Topico topico = topicoService.criar(materiaId, usuarioId, request.nome());
		// Tópico recém-criado não tem cartões ainda — 0/0 sem consultar o repositório de cartões.
		return new TopicoResponse(topico.getId(), topico.getNome(), 0, 0);
	}

	@PatchMapping("/topicos/{id}")
	public TopicoResponse renomear(
			@AuthenticationPrincipal UUID usuarioId,
			@PathVariable UUID id,
			@Valid @RequestBody TopicoRequest request) {
		return paraResponse(topicoService.renomear(id, usuarioId, request.nome()));
	}

	@DeleteMapping("/topicos/{id}")
	@ResponseStatus(HttpStatus.NO_CONTENT)
	public void remover(@AuthenticationPrincipal UUID usuarioId, @PathVariable UUID id) {
		topicoService.remover(id, usuarioId);
	}

	private static TopicoResponse paraResponse(TopicoComContagem topicoComContagem) {
		Topico topico = topicoComContagem.topico();
		return new TopicoResponse(
				topico.getId(), topico.getNome(),
				topicoComContagem.totalAtivos(), topicoComContagem.totalArquivados());
	}
}
