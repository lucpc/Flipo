package com.flipo.backend.controller;

import com.flipo.backend.dto.ChaveApiRequest;
import com.flipo.backend.dto.ChaveApiResponse;
import com.flipo.backend.model.ChaveApi;
import com.flipo.backend.service.ChaveApiService;

import org.springframework.http.HttpStatus;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;
import java.util.UUID;

/**
 * {@code /api/usuarios/me/chaves} (docs/03-contrato-api.md, "Chaves de API (BYOK)"). O usuário é
 * sempre o do JWT. Nenhuma resposta traz a chave, só o id e o provedor.
 */
@RestController
@RequestMapping("/api/usuarios/me/chaves")
public class ChaveApiController {

	private final ChaveApiService chaveApiService;

	public ChaveApiController(ChaveApiService chaveApiService) {
		this.chaveApiService = chaveApiService;
	}

	@GetMapping
	public List<ChaveApiResponse> listar(@AuthenticationPrincipal UUID usuarioId) {
		return chaveApiService.listar(usuarioId).stream().map(ChaveApiController::paraResponse).toList();
	}

	@PostMapping
	@ResponseStatus(HttpStatus.CREATED)
	public ChaveApiResponse salvar(@AuthenticationPrincipal UUID usuarioId, @RequestBody ChaveApiRequest request) {
		return paraResponse(chaveApiService.salvar(usuarioId, request.provedor(), request.chave()));
	}

	@DeleteMapping("/{id}")
	@ResponseStatus(HttpStatus.NO_CONTENT)
	public void apagar(@AuthenticationPrincipal UUID usuarioId, @PathVariable UUID id) {
		chaveApiService.apagar(usuarioId, id);
	}

	private static ChaveApiResponse paraResponse(ChaveApi chave) {
		return new ChaveApiResponse(chave.getId(), chave.getProvedor());
	}
}
