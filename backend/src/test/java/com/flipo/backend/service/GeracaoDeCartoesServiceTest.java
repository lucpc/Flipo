package com.flipo.backend.service;

import com.flipo.backend.ia.CartaoSugerido;
import com.flipo.backend.ia.ChaveRecusadaPeloProvedorException;
import com.flipo.backend.ia.GeradorComChaveDoUsuario;
import com.flipo.backend.ia.GeradorDeCartoes;
import com.flipo.backend.ia.GeradorDeCartoesFake;
import com.flipo.backend.ia.NivelCartao;
import com.flipo.backend.model.Materia;
import com.flipo.backend.model.Usuario;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.beans.factory.ObjectProvider;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import java.util.stream.IntStream;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class GeracaoDeCartoesServiceTest {

	private static final String MENSAGEM_FALHA = "Não foi possível gerar sugestões agora. Tente novamente.";

	@Mock
	private MateriaService materiaService;

	@Mock
	private ChaveApiService chaveApiService;

	@Mock
	private ObjectProvider<GeradorDeCartoes> geradores;

	@Mock
	private GeradorComChaveDoUsuario geradorComChaveDoUsuario;

	private final GeradorDeCartoesFake gerador = new GeradorDeCartoesFake();

	private GeracaoDeCartoesService service;

	private final UUID usuarioId = UUID.randomUUID();
	private final UUID materiaId = UUID.randomUUID();

	@BeforeEach
	void setUp() {
		service = new GeracaoDeCartoesService(materiaService, chaveApiService, geradores, geradorComChaveDoUsuario);
	}

	private void comMateriaDoUsuario() {
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId))
				.thenReturn(new Materia(new Usuario("Nome", "dono@flipo.test", "hash"), "Biologia"));
	}

	/** Usuário sem chave própria e servidor com gerador: o caminho de antes do BYOK. */
	private void comMateriaDoUsuarioEGerador() {
		comMateriaDoUsuario();
		when(chaveApiService.chaveDoUsuario(usuarioId, "anthropic")).thenReturn(Optional.empty());
		when(geradores.getIfAvailable()).thenReturn(gerador);
	}

	@Test
	void gerarRepassaTextoQuantidadeENivelAoGeradorEDevolveAsSugestoes() {
		comMateriaDoUsuarioEGerador();

		List<CartaoSugerido> sugestoes = service.gerar(materiaId, usuarioId, "texto", 3, NivelCartao.APLICACAO);

		assertThat(sugestoes).extracting(CartaoSugerido::pergunta)
				.containsExactly("Pergunta 1", "Pergunta 2", "Pergunta 3");
		assertThat(gerador.chamadas())
				.containsExactly(new GeradorDeCartoesFake.Chamada("texto", 3, NivelCartao.APLICACAO));
	}

	@Test
	void gerarChecaAPosseDaMateriaAntesDeProcurarOGerador() {
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId))
				.thenThrow(new RecursoNaoEncontradoException());

		assertThatThrownBy(() -> service.gerar(materiaId, usuarioId, "texto", 10, NivelCartao.DEFINICAO))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(geradores, never()).getIfAvailable();
		verify(chaveApiService, never()).chaveDoUsuario(any(), any());
		assertThat(gerador.chamadas()).isEmpty();
	}

	@Test
	void semChaveDoUsuarioNemGeradorDoServidorLancaGeracaoIndisponivelPedindoAChaveNaConta() {
		comMateriaDoUsuario();
		when(chaveApiService.chaveDoUsuario(usuarioId, "anthropic")).thenReturn(Optional.empty());
		when(geradores.getIfAvailable()).thenReturn(null);

		assertThatThrownBy(() -> service.gerar(materiaId, usuarioId, "texto", 10, NivelCartao.DEFINICAO))
				.isInstanceOf(GeracaoIndisponivelException.class)
				.hasMessage("Para gerar cartões com IA, configure a sua chave da Anthropic na Conta.");
	}

	@Test
	void comChaveDoUsuarioEssaChaveEUsadaNoLugarDoGeradorDoServidor() {
		comMateriaDoUsuario();
		when(chaveApiService.chaveDoUsuario(usuarioId, "anthropic")).thenReturn(Optional.of("sk-ant-do-usuario"));
		when(geradorComChaveDoUsuario.gerar("sk-ant-do-usuario", "texto", 2, NivelCartao.APLICACAO))
				.thenReturn(List.of(new CartaoSugerido("p1", "r1"), new CartaoSugerido("p2", "r2")));

		List<CartaoSugerido> sugestoes = service.gerar(materiaId, usuarioId, "texto", 2, NivelCartao.APLICACAO);

		assertThat(sugestoes).extracting(CartaoSugerido::pergunta).containsExactly("p1", "p2");
		verify(geradores, never()).getIfAvailable();
		assertThat(gerador.chamadas()).isEmpty();
	}

	@Test
	void comChaveDoUsuarioGeraMesmoSemGeradorDoServidor() {
		comMateriaDoUsuario();
		when(chaveApiService.chaveDoUsuario(usuarioId, "anthropic")).thenReturn(Optional.of("sk-ant-do-usuario"));
		when(geradorComChaveDoUsuario.gerar(anyString(), anyString(), anyInt(), any()))
				.thenReturn(List.of(new CartaoSugerido("p", "r")));

		assertThat(service.gerar(materiaId, usuarioId, "texto", 10, NivelCartao.DEFINICAO)).hasSize(1);
	}

	@Test
	void semChaveDoUsuarioUsaOGeradorDoServidor() {
		comMateriaDoUsuarioEGerador();

		assertThat(service.gerar(materiaId, usuarioId, "texto", 1, NivelCartao.DEFINICAO)).hasSize(1);
		assertThat(gerador.chamadas()).hasSize(1);
		verify(geradorComChaveDoUsuario, never()).gerar(any(), any(), anyInt(), any());
	}

	@Test
	void chaveDoUsuarioRecusadaPeloProvedorLanca422SemCairParaOGeradorDoServidor() {
		comMateriaDoUsuario();
		when(chaveApiService.chaveDoUsuario(usuarioId, "anthropic")).thenReturn(Optional.of("sk-ant-revogada"));
		when(geradorComChaveDoUsuario.gerar(anyString(), anyString(), anyInt(), any()))
				.thenThrow(new ChaveRecusadaPeloProvedorException("HTTP 401"));

		assertThatThrownBy(() -> service.gerar(materiaId, usuarioId, "texto", 10, NivelCartao.DEFINICAO))
				.isInstanceOf(ChaveDoUsuarioRecusadaException.class)
				.hasMessage("A Anthropic recusou a sua chave. Confira a chave na Conta.")
				.hasNoCause();
		verify(geradores, never()).getIfAvailable();
		assertThat(gerador.chamadas()).isEmpty();
	}

	@Test
	void outraFalhaComAChaveDoUsuarioContinuaSendoAFalhaGenerica() {
		comMateriaDoUsuario();
		when(chaveApiService.chaveDoUsuario(usuarioId, "anthropic")).thenReturn(Optional.of("sk-ant-do-usuario"));
		when(geradorComChaveDoUsuario.gerar(anyString(), anyString(), anyInt(), any()))
				.thenThrow(new IllegalStateException("HTTP 500 sk-ant-do-usuario"));

		assertThatThrownBy(() -> service.gerar(materiaId, usuarioId, "texto", 10, NivelCartao.DEFINICAO))
				.isInstanceOf(FalhaNaGeracaoException.class)
				.hasMessage(MENSAGEM_FALHA)
				.hasNoCause();
	}

	@Test
	void chaveDoServidorRecusadaContinuaSendoAFalhaGenerica() {
		comMateriaDoUsuarioEGerador();
		gerador.falharCom(new ChaveRecusadaPeloProvedorException("HTTP 401"));

		assertThatThrownBy(() -> service.gerar(materiaId, usuarioId, "texto", 10, NivelCartao.DEFINICAO))
				.isInstanceOf(FalhaNaGeracaoException.class)
				.hasMessage(MENSAGEM_FALHA);
	}

	@Test
	void gerarTraduzExcecaoDoGeradorNumaFalhaGenericaSemAMensagemOriginal() {
		comMateriaDoUsuarioEGerador();
		gerador.falharCom(new IllegalStateException("HTTP 401 chave sk-ant-segredo"));

		assertThatThrownBy(() -> service.gerar(materiaId, usuarioId, "texto", 10, NivelCartao.DEFINICAO))
				.isInstanceOf(FalhaNaGeracaoException.class)
				.hasMessage(MENSAGEM_FALHA)
				.hasNoCause();
	}

	@Test
	void gerarRejeitaSaidaNulaVaziaComItemNuloOuComCampoEmBranco() {
		comMateriaDoUsuarioEGerador();

		for (List<CartaoSugerido> saida : Arrays.asList(
				null,
				List.<CartaoSugerido>of(),
				Arrays.asList(new CartaoSugerido("p", "r"), null),
				List.of(new CartaoSugerido("", "r")),
				List.of(new CartaoSugerido("p", null)))) {
			gerador.devolver(saida);
			assertThatThrownBy(() -> service.gerar(materiaId, usuarioId, "texto", 10, NivelCartao.DEFINICAO))
					.isInstanceOf(FalhaNaGeracaoException.class)
					.hasMessage(MENSAGEM_FALHA);
		}
	}

	@Test
	void gerarCortaOExcedenteQuandoOGeradorDevolveMaisDoQueOPedido() {
		comMateriaDoUsuarioEGerador();
		gerador.devolver(List.of(
				new CartaoSugerido("p1", "r1"), new CartaoSugerido("p2", "r2"), new CartaoSugerido("p3", "r3")));

		List<CartaoSugerido> sugestoes = service.gerar(materiaId, usuarioId, "texto", 2, NivelCartao.DEFINICAO);

		assertThat(sugestoes).extracting(CartaoSugerido::pergunta).containsExactly("p1", "p2");
	}

	@Test
	void gerarIgnoraItemMalformadoQueFicaForaDoCorte() {
		comMateriaDoUsuarioEGerador();
		List<CartaoSugerido> onze = new ArrayList<>(IntStream.rangeClosed(1, 10)
				.mapToObj(i -> new CartaoSugerido("p" + i, "r" + i))
				.toList());
		onze.add(new CartaoSugerido("p11", " "));
		gerador.devolver(onze);

		List<CartaoSugerido> sugestoes = service.gerar(materiaId, usuarioId, "texto", 10, NivelCartao.DEFINICAO);

		assertThat(sugestoes).hasSize(10).extracting(CartaoSugerido::pergunta).endsWith("p10");
	}

	@Test
	void gerarAceitaMenosSugestoesDoQueOPedido() {
		comMateriaDoUsuarioEGerador();
		gerador.devolver(List.of(new CartaoSugerido("p1", "r1")));

		assertThat(service.gerar(materiaId, usuarioId, "texto", 10, NivelCartao.DEFINICAO)).hasSize(1);
	}
}
