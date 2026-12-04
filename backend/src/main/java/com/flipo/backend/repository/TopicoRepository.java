package com.flipo.backend.repository;

import com.flipo.backend.model.Topico;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

public interface TopicoRepository extends JpaRepository<Topico, UUID> {

	// Tópicos de uma matéria, escopados ao dono dela (via Materia.usuario). Ordem de criação, com o
	// id como desempate para a ordem ser estável.
	List<Topico> findByMateriaIdAndMateria_Usuario_IdOrderByCriadoEmAscIdAsc(UUID materiaId, UUID usuarioId);

	// Busca por id já escopada ao dono da matéria — usar sempre no lugar de findById(id) puro
	// (herdado de JpaRepository, não escopado) quando o acesso depende de posse do usuário
	// autenticado.
	Optional<Topico> findByIdAndMateria_Usuario_Id(UUID id, UUID usuarioId);

	// Confere que um topicoId vindo do body/query é de uma matéria certa do usuário certo: um
	// tópico de outra matéria do mesmo usuário também não serve.
	boolean existsByIdAndMateriaIdAndMateria_Usuario_Id(UUID id, UUID materiaId, UUID usuarioId);
}
