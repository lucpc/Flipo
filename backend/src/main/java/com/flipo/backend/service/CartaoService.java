package com.flipo.backend.service;

import com.flipo.backend.ia.CartaoSugerido;
import com.flipo.backend.model.Cartao;
import com.flipo.backend.model.Materia;
import com.flipo.backend.repository.CartaoRepository;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.UUID;

/**
 * Busca/escrita de {@link Cartao} sempre escopada ao usuário autenticado, via o dono da
 * {@link Materia} do cartão. {@code usuarioId} é sempre recebido explicitamente do chamador
 * (extraído do JWT pelo controller) — este serviço nunca confia num id de path/body para decidir
 * de quem é o dado (docs/04-arquitetura-tecnica.md, seção Segurança).
 */
@Service
public class CartaoService {

	private final CartaoRepository cartaoRepository;
	private final MateriaService materiaService;
	private final TopicoService topicoService;

	public CartaoService(
			CartaoRepository cartaoRepository, MateriaService materiaService, TopicoService topicoService) {
		this.cartaoRepository = cartaoRepository;
		this.materiaService = materiaService;
		this.topicoService = topicoService;
	}

	/**
	 * Devolve o cartão de id {@code cartaoId} cuja matéria pertence a {@code usuarioId}. Lança
	 * {@link RecursoNaoEncontradoException} tanto se o id não existir quanto se existir mas
	 * pertencer a outro usuário — os dois casos são indistinguíveis para quem chama.
	 */
	public Cartao buscarPorIdEUsuario(UUID cartaoId, UUID usuarioId) {
		return cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId)
				.orElseThrow(RecursoNaoEncontradoException::new);
	}

	/**
	 * Lista os cartões de {@code materiaId} pertencentes a {@code usuarioId}, filtrados por
	 * {@code arquivado} já na query (sem filtrar em memória), em ordem de criação (desempate pelo
	 * id). Reusa {@link MateriaService#buscarPorIdEUsuario} pra validar a posse da matéria antes de
	 * listar — {@code materiaId} do path nunca é confiável sozinho. Com {@code topicoId} null vêm os
	 * cartões da matéria toda (com e sem tópico); com ele, só os do tópico, que precisa ser dessa
	 * matéria.
	 */
	public List<Cartao> listarPorMateriaEUsuario(UUID materiaId, UUID usuarioId, boolean arquivado, UUID topicoId) {
		materiaService.buscarPorIdEUsuario(materiaId, usuarioId);
		if (topicoId == null) {
			return cartaoRepository.findByMateriaIdAndMateria_Usuario_IdAndArquivadoOrderByCriadoEmAscIdAsc(
					materiaId, usuarioId, arquivado);
		}
		topicoService.garantirQueEDaMateria(topicoId, materiaId, usuarioId);
		return cartaoRepository.findByMateriaIdAndMateria_Usuario_IdAndTopicoIdAndArquivadoOrderByCriadoEmAscIdAsc(
				materiaId, usuarioId, topicoId, arquivado);
	}

	/**
	 * Cria um cartão manual em {@code materiaId}, pertencente a {@code usuarioId}. Valida a posse
	 * da matéria via {@link MateriaService} antes de criar; {@code origem} é sempre
	 * {@link Cartao#ORIGEM_MANUAL} — geração por IA (Épico 5) é um fluxo à parte que nunca passa
	 * por aqui. {@code topicoId} null deixa o cartão direto na matéria; senão, precisa ser um tópico
	 * dessa matéria.
	 */
	public Cartao criar(UUID materiaId, UUID usuarioId, String pergunta, String resposta, UUID topicoId) {
		Materia materia = materiaService.buscarPorIdEUsuario(materiaId, usuarioId);
		if (topicoId != null) {
			topicoService.garantirQueEDaMateria(topicoId, materiaId, usuarioId);
		}
		Cartao cartao = new Cartao(materia, pergunta, resposta, Cartao.ORIGEM_MANUAL);
		cartao.setTopicoId(topicoId);
		return cartaoRepository.save(cartao);
	}

	/**
	 * Grava de uma vez os cartões que o usuário aceitou na Revisão de uma geração por IA
	 * ({@code POST .../cartoes/lote}), em {@code materiaId} de {@code usuarioId}. Tudo ou nada: uma
	 * transação só, e se um cartão falhar no banco nenhum fica gravado. Todos entram ativos e com
	 * {@code origem} {@link Cartao#ORIGEM_IA} (cartão manual usa {@link #criar}), na ordem
	 * recebida. {@code topicoId} vale para o lote todo, como em {@link #criar}.
	 */
	@Transactional
	public List<Cartao> criarLote(UUID materiaId, UUID usuarioId, UUID topicoId, List<CartaoSugerido> aceitos) {
		Materia materia = materiaService.buscarPorIdEUsuario(materiaId, usuarioId);
		if (topicoId != null) {
			topicoService.garantirQueEDaMateria(topicoId, materiaId, usuarioId);
		}
		List<Cartao> cartoes = aceitos.stream()
				.map(aceito -> {
					Cartao cartao = new Cartao(materia, aceito.pergunta(), aceito.resposta(), Cartao.ORIGEM_IA);
					cartao.setTopicoId(topicoId);
					return cartao;
				})
				.toList();
		return cartaoRepository.saveAllAndFlush(cartoes);
	}

	/**
	 * Atualiza pergunta/resposta do cartão de id {@code cartaoId} pertencente a
	 * {@code usuarioId}. Edição de conteúdo apenas — nunca toca {@code arquivado} nem o tópico
	 * (mover é {@link #moverDeTopico}).
	 */
	public Cartao editar(UUID cartaoId, UUID usuarioId, String pergunta, String resposta) {
		Cartao cartao = buscarPorIdEUsuario(cartaoId, usuarioId);
		cartao.setPergunta(pergunta);
		cartao.setResposta(resposta);
		return cartaoRepository.save(cartao);
	}

	/**
	 * Marca o cartão de id {@code cartaoId} pertencente a {@code usuarioId} como arquivado. Ação
	 * deliberada e reversível (ver {@link #desarquivar}) — nunca disparada como efeito colateral
	 * de outra operação.
	 */
	public Cartao arquivar(UUID cartaoId, UUID usuarioId) {
		Cartao cartao = buscarPorIdEUsuario(cartaoId, usuarioId);
		cartao.setArquivado(true);
		return cartaoRepository.save(cartao);
	}

	/** Reverte {@link #arquivar} — marca o cartão como não arquivado. */
	public Cartao desarquivar(UUID cartaoId, UUID usuarioId) {
		Cartao cartao = buscarPorIdEUsuario(cartaoId, usuarioId);
		cartao.setArquivado(false);
		return cartaoRepository.save(cartao);
	}

	/**
	 * Move o cartão de id {@code cartaoId} pertencente a {@code usuarioId} para o tópico
	 * {@code topicoId}, que precisa ser da matéria do cartão, ou para a matéria ({@code topicoId}
	 * null). Não muda conteúdo, {@code arquivado} nem a posição do cartão ({@code criadoEm}).
	 * Transacional para ler a matéria do cartão (associação lazy) na mesma sessão da busca.
	 */
	@Transactional
	public Cartao moverDeTopico(UUID cartaoId, UUID usuarioId, UUID topicoId) {
		Cartao cartao = buscarPorIdEUsuario(cartaoId, usuarioId);
		if (topicoId != null) {
			topicoService.garantirQueEDaMateria(topicoId, cartao.getMateria().getId(), usuarioId);
		}
		cartao.setTopicoId(topicoId);
		return cartaoRepository.save(cartao);
	}

	/**
	 * Remove o cartão de id {@code cartaoId} pertencente a {@code usuarioId}. Reusa
	 * {@link #buscarPorIdEUsuario} pra garantir posse antes de deletar.
	 */
	public void remover(UUID cartaoId, UUID usuarioId) {
		Cartao cartao = buscarPorIdEUsuario(cartaoId, usuarioId);
		cartaoRepository.delete(cartao);
	}
}
