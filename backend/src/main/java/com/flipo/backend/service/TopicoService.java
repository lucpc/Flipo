package com.flipo.backend.service;

import com.flipo.backend.model.Materia;
import com.flipo.backend.model.Topico;
import com.flipo.backend.repository.CartaoRepository;
import com.flipo.backend.repository.CartaoRepository.ContagemPorTopico;
import com.flipo.backend.repository.TopicoRepository;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

/**
 * Busca/escrita de {@link Topico} sempre escopada ao usuário autenticado, via o dono da
 * {@link Materia} do tópico. {@code usuarioId} é sempre recebido explicitamente do chamador
 * (extraído do JWT pelo controller) — este serviço nunca confia num id de path/body para decidir
 * de quem é o dado (docs/04-arquitetura-tecnica.md, seção Segurança).
 */
@Service
public class TopicoService {

	private final TopicoRepository topicoRepository;
	private final MateriaService materiaService;
	private final CartaoRepository cartaoRepository;

	public TopicoService(
			TopicoRepository topicoRepository,
			MateriaService materiaService,
			CartaoRepository cartaoRepository) {
		this.topicoRepository = topicoRepository;
		this.materiaService = materiaService;
		this.cartaoRepository = cartaoRepository;
	}

	/**
	 * Devolve o tópico de id {@code topicoId} cuja matéria pertence a {@code usuarioId}. Lança
	 * {@link RecursoNaoEncontradoException} tanto se o id não existir quanto se existir mas
	 * pertencer a outro usuário — os dois casos são indistinguíveis para quem chama.
	 */
	public Topico buscarPorIdEUsuario(UUID topicoId, UUID usuarioId) {
		return topicoRepository.findByIdAndMateria_Usuario_Id(topicoId, usuarioId)
				.orElseThrow(RecursoNaoEncontradoException::new);
	}

	/**
	 * Confere que {@code topicoId}, vindo do body ou da query, é um tópico de {@code materiaId} de
	 * {@code usuarioId}. Lança {@link RecursoNaoEncontradoException} se não existir, se for de outro
	 * usuário ou se for de outra matéria do mesmo usuário.
	 */
	public void garantirQueEDaMateria(UUID topicoId, UUID materiaId, UUID usuarioId) {
		if (!topicoRepository.existsByIdAndMateriaIdAndMateria_Usuario_Id(topicoId, materiaId, usuarioId)) {
			throw new RecursoNaoEncontradoException();
		}
	}

	/**
	 * Lista os tópicos de {@code materiaId}, em ordem de criação (desempate pelo id), cada um com sua
	 * contagem de cartões ativos e arquivados. Valida a posse da matéria antes. As contagens vêm de
	 * uma única query agregada, como em {@link MateriaService#listarPorUsuario}: tópico sem cartão
	 * aparece com 0.
	 */
	public List<TopicoComContagem> listarPorMateria(UUID materiaId, UUID usuarioId) {
		materiaService.buscarPorIdEUsuario(materiaId, usuarioId);
		List<Topico> topicos = topicoRepository.findByMateriaIdAndMateria_Usuario_IdOrderByCriadoEmAscIdAsc(
				materiaId, usuarioId);

		Map<UUID, long[]> contagensPorTopico = new HashMap<>();
		for (ContagemPorTopico contagem : cartaoRepository.contarPorTopicoEArquivadoDaMateria(materiaId, usuarioId)) {
			long[] par = contagensPorTopico.computeIfAbsent(contagem.getTopicoId(), id -> new long[2]);
			if (contagem.isArquivado()) {
				par[1] = contagem.getTotal();
			} else {
				par[0] = contagem.getTotal();
			}
		}

		return topicos.stream()
				.map(topico -> {
					long[] par = contagensPorTopico.getOrDefault(topico.getId(), new long[2]);
					return new TopicoComContagem(topico, par[0], par[1]);
				})
				.toList();
	}

	/** Cria um tópico em {@code materiaId}, depois de validar a posse da matéria. */
	public Topico criar(UUID materiaId, UUID usuarioId, String nome) {
		Materia materia = materiaService.buscarPorIdEUsuario(materiaId, usuarioId);
		return topicoRepository.save(new Topico(materia, nome));
	}

	/**
	 * Renomeia o tópico de id {@code topicoId} pertencente a {@code usuarioId} e o devolve com sua
	 * contagem de cartões ativos e arquivados (o mesmo formato de {@link #listarPorMateria}).
	 */
	public TopicoComContagem renomear(UUID topicoId, UUID usuarioId, String nome) {
		Topico topico = buscarPorIdEUsuario(topicoId, usuarioId);
		topico.setNome(nome);
		Topico salvo = topicoRepository.save(topico);
		long totalAtivos = cartaoRepository.countByTopicoIdAndMateria_Usuario_IdAndArquivado(
				topicoId, usuarioId, false);
		long totalArquivados = cartaoRepository.countByTopicoIdAndMateria_Usuario_IdAndArquivado(
				topicoId, usuarioId, true);
		return new TopicoComContagem(salvo, totalAtivos, totalArquivados);
	}

	/**
	 * Apaga o tópico de id {@code topicoId} pertencente a {@code usuarioId}. Nunca apaga cartões: os
	 * do tópico passam para a matéria ({@code topicoId} null) na mesma transação, antes de o tópico
	 * sair (a chave composta do cartão não tem ação {@code ON DELETE}).
	 */
	@Transactional
	public void remover(UUID topicoId, UUID usuarioId) {
		Topico topico = buscarPorIdEUsuario(topicoId, usuarioId);
		cartaoRepository.tirarDoTopico(topicoId);
		topicoRepository.delete(topico);
	}

	/**
	 * Um {@link Topico} com sua contagem de cartões ativos e arquivados — ver
	 * {@link #listarPorMateria} e {@link #renomear}.
	 */
	public record TopicoComContagem(Topico topico, long totalAtivos, long totalArquivados) {
	}
}
