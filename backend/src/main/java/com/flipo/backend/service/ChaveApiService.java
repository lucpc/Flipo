package com.flipo.backend.service;

import com.flipo.backend.ia.ValidadorDeChave;
import com.flipo.backend.model.ChaveApi;
import com.flipo.backend.repository.ChaveApiRepository;
import com.flipo.backend.repository.UsuarioRepository;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.dao.OptimisticLockingFailureException;
import org.springframework.stereotype.Service;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

/**
 * Chaves de API do próprio usuário (BYOK; docs/03-contrato-api.md, "Chaves de API (BYOK)").
 * {@code usuarioId} vem sempre do JWT, extraído pelo controller.
 *
 * <p>A chave só existe em texto puro na memória: é criptografada pela {@link CriptografiaDeChaves}
 * antes de gravar e nunca vai para log, exceção ou resposta. Uma chave gravada que não pode mais ser
 * lida (segredo trocado ou ausente) é tratada como ausente em todo lugar: some da listagem e não é
 * usada na geração.
 *
 * <p>Sem {@code @Transactional}: o teste da chave no provedor leva até alguns segundos e não deve
 * segurar uma conexão do banco. Cada escrita é uma instrução só.
 */
@Service
public class ChaveApiService {

	private static final Logger log = LoggerFactory.getLogger(ChaveApiService.class);

	/** Único provedor por ora (docs/03-contrato-api.md). */
	public static final String PROVEDOR_ANTHROPIC = "anthropic";

	static final int TAMANHO_MAXIMO_CHAVE = 500;

	private final ChaveApiRepository chaveApiRepository;
	private final UsuarioRepository usuarioRepository;
	private final CriptografiaDeChaves criptografia;
	private final ValidadorDeChave validador;

	public ChaveApiService(
			ChaveApiRepository chaveApiRepository,
			UsuarioRepository usuarioRepository,
			CriptografiaDeChaves criptografia,
			ValidadorDeChave validador) {
		this.chaveApiRepository = chaveApiRepository;
		this.usuarioRepository = usuarioRepository;
		this.criptografia = criptografia;
		this.validador = validador;
	}

	/** As chaves de {@code usuarioId} que podem ser lidas (as ilegíveis contam como ausentes). */
	public List<ChaveApi> listar(UUID usuarioId) {
		return chaveApiRepository.findByUsuarioId(usuarioId).stream()
				.filter(chave -> criptografia.descriptografar(chave.getChaveCriptografada()).isPresent())
				.toList();
	}

	/**
	 * Testa a chave no provedor e, se aceita, a grava criptografada, substituindo a que o usuário já
	 * tinha para o mesmo provedor. Nada é gravado em nenhuma das exceções.
	 *
	 * @throws ChaveInvalidaException provedor ausente ou não suportado, chave em branco ou longa demais
	 * @throws ByokDesligadoException o servidor não tem segredo de criptografia
	 * @throws ChaveRecusadaException o provedor recusou a chave
	 * @throws FalhaAoTestarChaveException não deu para testar a chave no provedor
	 */
	public ChaveApi salvar(UUID usuarioId, String provedor, String chave) {
		if (!PROVEDOR_ANTHROPIC.equals(provedor)) {
			throw new ChaveInvalidaException("Provedor não suportado. Use \"anthropic\".");
		}
		String limpa = chave == null ? "" : chave.strip();
		if (limpa.isEmpty()) {
			throw new ChaveInvalidaException("Informe a chave.");
		}
		if (limpa.length() > TAMANHO_MAXIMO_CHAVE) {
			throw new ChaveInvalidaException("A chave passa do limite de " + TAMANHO_MAXIMO_CHAVE + " caracteres.");
		}
		if (!criptografia.habilitada()) {
			throw new ByokDesligadoException();
		}
		switch (validador.validar(limpa)) {
			case ACEITA -> {
			}
			case RECUSADA -> throw new ChaveRecusadaException();
			case INDISPONIVEL -> throw new FalhaAoTestarChaveException();
		}

		String criptografada = criptografia.criptografar(limpa);
		try {
			return gravar(usuarioId, provedor, criptografada);
		} catch (DataIntegrityViolationException | OptimisticLockingFailureException e) {
			// Outra requisição do mesmo usuário gravou (uk_chaves_api_usuario_provedor) ou apagou a
			// chave deste provedor entre a leitura e a escrita. A chave nova já foi testada: ela
			// substitui o que houver agora. Uma tentativa a mais só; falhando de novo, a exceção sobe.
			return gravar(usuarioId, provedor, criptografada);
		}
	}

	/** Atualiza a chave do provedor, se o usuário já tem uma, ou insere uma nova. */
	private ChaveApi gravar(UUID usuarioId, String provedor, String criptografada) {
		Optional<ChaveApi> existente = chaveApiRepository.findByUsuarioIdAndProvedor(usuarioId, provedor);
		if (existente.isPresent()) {
			existente.get().setChaveCriptografada(criptografada);
			return chaveApiRepository.save(existente.get());
		}
		return chaveApiRepository.save(
				new ChaveApi(usuarioRepository.getReferenceById(usuarioId), provedor, criptografada));
	}

	/**
	 * Apaga a chave {@code id} de {@code usuarioId}.
	 *
	 * @throws RecursoNaoEncontradoException chave inexistente ou de outro usuário
	 */
	public void apagar(UUID usuarioId, UUID id) {
		ChaveApi chave = chaveApiRepository.findByIdAndUsuarioId(id, usuarioId)
				.orElseThrow(RecursoNaoEncontradoException::new);
		chaveApiRepository.delete(chave);
	}

	/**
	 * A chave de {@code provedor} de {@code usuarioId}, em texto puro, para a geração. Vazio se o
	 * usuário não configurou uma ou se a gravada não pode ser lida (registrado em log, sem a chave).
	 */
	public Optional<String> chaveDoUsuario(UUID usuarioId, String provedor) {
		Optional<ChaveApi> gravada = chaveApiRepository.findByUsuarioIdAndProvedor(usuarioId, provedor);
		if (gravada.isEmpty()) {
			return Optional.empty();
		}
		Optional<String> chave = criptografia.descriptografar(gravada.get().getChaveCriptografada());
		if (chave.isEmpty()) {
			log.warn("A chave de API {} não pôde ser lida (segredo de criptografia ausente ou trocado); "
					+ "tratada como ausente", gravada.get().getId());
		}
		return chave;
	}
}
