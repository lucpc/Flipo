package com.flipo.backend.service;

import com.flipo.backend.ia.CartaoSugerido;
import com.flipo.backend.ia.ChaveRecusadaPeloProvedorException;
import com.flipo.backend.ia.GeradorComChaveDoUsuario;
import com.flipo.backend.ia.GeradorDeCartoes;
import com.flipo.backend.ia.NivelCartao;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.stereotype.Service;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

/**
 * {@code gerar-ia}: pede sugestões ao {@link GeradorDeCartoes} e as devolve, sem gravar nada.
 * Este serviço de propósito não tem acesso a {@code CartaoRepository}: a única escrita do fluxo de
 * IA é o {@code lote} ({@link CartaoService#criarLote}), depois da revisão do usuário
 * (docs/03-contrato-api.md). Também não é {@code @Transactional}: a checagem de posse e a leitura da
 * chave do usuário usam e devolvem a conexão do banco antes da chamada ao provedor. Isso depende de
 * {@code spring.jpa.open-in-view=false} ({@code application.properties}); com o open-in-view ligado,
 * a conexão ficaria presa até o fim da requisição.
 */
@Service
public class GeracaoDeCartoesService {

	private static final Logger log = LoggerFactory.getLogger(GeracaoDeCartoesService.class);

	private final MateriaService materiaService;
	private final ChaveApiService chaveApiService;
	private final ObjectProvider<GeradorDeCartoes> geradores;
	private final GeradorComChaveDoUsuario geradorComChaveDoUsuario;

	/**
	 * Recebe o gerador do servidor por {@link ObjectProvider} porque ele é opcional: sem
	 * {@code ANTHROPIC_API_KEY}, não há bean, e só gera quem tem chave própria (BYOK).
	 */
	public GeracaoDeCartoesService(
			MateriaService materiaService,
			ChaveApiService chaveApiService,
			ObjectProvider<GeradorDeCartoes> geradores,
			GeradorComChaveDoUsuario geradorComChaveDoUsuario) {
		this.materiaService = materiaService;
		this.chaveApiService = chaveApiService;
		this.geradores = geradores;
		this.geradorComChaveDoUsuario = geradorComChaveDoUsuario;
	}

	/**
	 * Gera até {@code quantidade} sugestões a partir de {@code texto}, para a matéria
	 * {@code materiaId} de {@code usuarioId}. A posse da matéria é checada antes de tudo (404 para
	 * matéria de outro usuário, mesmo sem gerador configurado).
	 *
	 * <p>Qual chave (docs/03-contrato-api.md): a do próprio usuário, se ele configurou uma legível;
	 * senão, o gerador do servidor, se houver; senão, 503. Se o provedor recusar a chave do usuário,
	 * a geração para aí (422), sem cair para a chave do servidor.
	 *
	 * @throws RecursoNaoEncontradoException matéria inexistente ou de outro usuário
	 * @throws GeracaoIndisponivelException nem chave do usuário nem {@link GeradorDeCartoes} do servidor
	 * @throws ChaveDoUsuarioRecusadaException o provedor recusou a chave do usuário
	 * @throws FalhaNaGeracaoException o gerador falhou ou devolveu saída inutilizável
	 */
	public List<CartaoSugerido> gerar(
			UUID materiaId, UUID usuarioId, String texto, int quantidade, NivelCartao nivel) {
		materiaService.buscarPorIdEUsuario(materiaId, usuarioId);

		Optional<String> chaveDoUsuario = chaveApiService.chaveDoUsuario(usuarioId, ChaveApiService.PROVEDOR_ANTHROPIC);
		List<CartaoSugerido> sugestoes;
		if (chaveDoUsuario.isPresent()) {
			sugestoes = gerarComChaveDoUsuario(chaveDoUsuario.get(), texto, quantidade, nivel);
		} else {
			GeradorDeCartoes gerador = geradores.getIfAvailable();
			if (gerador == null) {
				throw new GeracaoIndisponivelException();
			}
			try {
				sugestoes = gerador.gerar(texto, quantidade, nivel);
			} catch (RuntimeException e) {
				throw falha(e);
			}
		}
		return validarSaida(sugestoes, quantidade);
	}

	private List<CartaoSugerido> gerarComChaveDoUsuario(
			String chave, String texto, int quantidade, NivelCartao nivel) {
		try {
			return geradorComChaveDoUsuario.gerar(chave, texto, quantidade, nivel);
		} catch (ChaveRecusadaPeloProvedorException e) {
			log.warn("O provedor recusou a chave do usuário na geração");
			throw new ChaveDoUsuarioRecusadaException();
		} catch (RuntimeException e) {
			throw falha(e);
		}
	}

	/**
	 * Só o tipo da exceção vai para o log: a mensagem de um provedor pode trazer o texto do usuário
	 * ou, com BYOK, detalhes da requisição.
	 */
	private static FalhaNaGeracaoException falha(RuntimeException e) {
		log.warn("Gerador de cartões falhou: {}", e.getClass().getName());
		return new FalhaNaGeracaoException();
	}

	/**
	 * Corta o excedente se o gerador devolver mais do que o pedido e só então rejeita saída que a
	 * Revisão não consegue mostrar (lista vazia ou nula, item nulo, pergunta ou resposta em branco):
	 * um item ruim que seria descartado no corte não derruba a geração.
	 */
	private static List<CartaoSugerido> validarSaida(List<CartaoSugerido> sugestoes, int quantidade) {
		if (sugestoes == null || sugestoes.isEmpty()) {
			log.warn("Gerador de cartões devolveu uma lista vazia");
			throw new FalhaNaGeracaoException();
		}
		List<CartaoSugerido> pedidas = sugestoes.subList(0, Math.min(quantidade, sugestoes.size()));
		for (CartaoSugerido sugestao : pedidas) {
			if (sugestao == null || estaEmBranco(sugestao.pergunta()) || estaEmBranco(sugestao.resposta())) {
				log.warn("Gerador de cartões devolveu uma sugestão sem pergunta ou resposta");
				throw new FalhaNaGeracaoException();
			}
		}
		return List.copyOf(pedidas);
	}

	private static boolean estaEmBranco(String valor) {
		return valor == null || valor.isBlank();
	}
}
