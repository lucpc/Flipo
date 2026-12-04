package com.flipo.backend.repository;

import com.flipo.backend.model.Cartao;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

public interface CartaoRepository extends JpaRepository<Cartao, UUID> {

	// Escopado pelo dono da matéria (via Materia.usuario) — evita que um usuário liste cartões
	// de uma matéria de outro usuário adivinhando o materiaId.
	List<Cartao> findByMateriaIdAndMateria_Usuario_Id(UUID materiaId, UUID usuarioId);

	// Lista já filtrada por arquivado=true/false na própria query (GET .../cartoes?arquivado=),
	// em vez de trazer tudo e filtrar em memória. Ordem de criação, com o id como desempate para a
	// ordem ser estável: criado_em não muda ao editar, arquivar ou desarquivar o cartão.
	List<Cartao> findByMateriaIdAndMateria_Usuario_IdAndArquivadoOrderByCriadoEmAscIdAsc(
			UUID materiaId, UUID usuarioId, boolean arquivado);

	// Mesma lista, só com os cartões de um tópico (GET .../cartoes?topicoId=). Quem chama já conferiu
	// que o tópico é da matéria.
	List<Cartao> findByMateriaIdAndMateria_Usuario_IdAndTopicoIdAndArquivadoOrderByCriadoEmAscIdAsc(
			UUID materiaId, UUID usuarioId, UUID topicoId, boolean arquivado);

	// Busca por id já escopada ao dono da matéria — usar sempre no lugar de findById(id) puro
	// (herdado de JpaRepository, não escopado) quando o acesso depende de posse do usuário
	// autenticado.
	Optional<Cartao> findByIdAndMateria_Usuario_Id(UUID id, UUID usuarioId);

	// Contagem de uma única matéria (resposta de PATCH /api/materias/{id}), também escopada ao dono
	// da matéria, como as buscas acima.
	long countByMateriaIdAndMateria_Usuario_IdAndArquivado(UUID materiaId, UUID usuarioId, boolean arquivado);

	// Uma única query agregada para todas as matérias do usuário (GROUP BY materia + arquivado),
	// em vez de uma query de contagem por matéria — evita N+1 ao montar GET /api/materias.
	// Escopado por Materia.usuario, nunca por um materiaId cru vindo de fora.
	@Query("SELECT c.materia.id AS materiaId, c.arquivado AS arquivado, COUNT(c) AS total "
			+ "FROM Cartao c WHERE c.materia.usuario.id = :usuarioId "
			+ "GROUP BY c.materia.id, c.arquivado")
	List<ContagemPorMateria> contarPorMateriaEArquivadoDoUsuario(@Param("usuarioId") UUID usuarioId);

	/** Projeção do {@code GROUP BY} acima — uma linha por (matéria, arquivado) com o total. */
	interface ContagemPorMateria {
		UUID getMateriaId();

		boolean isArquivado();

		long getTotal();
	}

	// Contagem de um único tópico (resposta de PATCH /api/topicos/{id}), escopada ao dono da matéria.
	long countByTopicoIdAndMateria_Usuario_IdAndArquivado(UUID topicoId, UUID usuarioId, boolean arquivado);

	// Uma única query agregada para todos os tópicos de uma matéria (GROUP BY tópico + arquivado),
	// como a de matérias acima — evita N+1 ao montar GET /api/materias/{materiaId}/topicos. Os
	// cartões sem tópico ficam de fora.
	@Query("SELECT c.topicoId AS topicoId, c.arquivado AS arquivado, COUNT(c) AS total "
			+ "FROM Cartao c WHERE c.materia.id = :materiaId AND c.materia.usuario.id = :usuarioId "
			+ "AND c.topicoId IS NOT NULL "
			+ "GROUP BY c.topicoId, c.arquivado")
	List<ContagemPorTopico> contarPorTopicoEArquivadoDaMateria(
			@Param("materiaId") UUID materiaId, @Param("usuarioId") UUID usuarioId);

	/** Projeção do {@code GROUP BY} acima — uma linha por (tópico, arquivado) com o total. */
	interface ContagemPorTopico {
		UUID getTopicoId();

		boolean isArquivado();

		long getTotal();
	}

	// Passa para a matéria (topico_id null) os cartões de um tópico que vai ser apagado. Quem chama
	// já conferiu a posse do tópico; pela chave composta, os cartões dele são da mesma matéria.
	// flush antes, para não perder alterações pendentes; clear depois, para nenhum cartão já carregado
	// no contexto de persistência ficar com o topicoId antigo.
	@Modifying(flushAutomatically = true, clearAutomatically = true)
	@Query("UPDATE Cartao c SET c.topicoId = null WHERE c.topicoId = :topicoId")
	int tirarDoTopico(@Param("topicoId") UUID topicoId);
}
