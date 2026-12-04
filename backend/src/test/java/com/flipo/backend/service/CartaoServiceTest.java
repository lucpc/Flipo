package com.flipo.backend.service;

import com.flipo.backend.ia.CartaoSugerido;
import com.flipo.backend.model.Cartao;
import com.flipo.backend.model.Materia;
import com.flipo.backend.model.Usuario;
import com.flipo.backend.repository.CartaoRepository;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.test.util.ReflectionTestUtils;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.assertj.core.api.Assertions.tuple;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyBoolean;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class CartaoServiceTest {

	@Mock
	private CartaoRepository cartaoRepository;

	@Mock
	private MateriaService materiaService;

	@Mock
	private TopicoService topicoService;

	private CartaoService cartaoService;

	private final UUID usuarioId = UUID.randomUUID();
	private final UUID cartaoId = UUID.randomUUID();
	private final UUID materiaId = UUID.randomUUID();
	private final UUID topicoId = UUID.randomUUID();

	@BeforeEach
	void setUp() {
		cartaoService = new CartaoService(cartaoRepository, materiaService, topicoService);
	}

	private static Materia materia() {
		return new Materia(new Usuario("Nome", "dono@flipo.test", "hash"), "História");
	}

	@Test
	void buscarPorIdEUsuarioDevolveCartaoQuandoSuaMateriaPertenceAoUsuario() {
		Cartao cartao = new Cartao(materia(), "pergunta", "resposta", Cartao.ORIGEM_MANUAL);
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId))
				.thenReturn(Optional.of(cartao));

		Cartao encontrado = cartaoService.buscarPorIdEUsuario(cartaoId, usuarioId);

		assertThat(encontrado).isSameAs(cartao);
	}

	@Test
	void buscarPorIdEUsuarioLancaRecursoNaoEncontradoQuandoCartaoPertenceAMateriaDeOutroUsuario() {
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId))
				.thenReturn(Optional.empty());

		assertThatThrownBy(() -> cartaoService.buscarPorIdEUsuario(cartaoId, usuarioId))
				.isInstanceOf(RecursoNaoEncontradoException.class);
	}

	@Test
	void buscarPorIdEUsuarioLancaRecursoNaoEncontradoQuandoIdNaoExisteComAMesmaExcecaoDoCasoDeOutroDono() {
		UUID idInexistente = UUID.randomUUID();
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(idInexistente, usuarioId))
				.thenReturn(Optional.empty());

		assertThatThrownBy(() -> cartaoService.buscarPorIdEUsuario(idInexistente, usuarioId))
				.isInstanceOf(RecursoNaoEncontradoException.class)
				.hasMessage("Recurso não encontrado.");
	}

	@Test
	void listarPorMateriaEUsuarioValidaPosseDaMateriaAntesDeListar() {
		Materia materia = materia();
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId)).thenReturn(materia);
		when(cartaoRepository.findByMateriaIdAndMateria_Usuario_IdAndArquivadoOrderByCriadoEmAscIdAsc(
				materiaId, usuarioId, false))
				.thenReturn(List.of());

		cartaoService.listarPorMateriaEUsuario(materiaId, usuarioId, false, null);

		verify(materiaService).buscarPorIdEUsuario(materiaId, usuarioId);
	}

	@Test
	void listarPorMateriaEUsuarioLancaRecursoNaoEncontradoQuandoMateriaPertenceAOutroUsuarioENaoConsultaCartoes() {
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId))
				.thenThrow(new RecursoNaoEncontradoException());

		assertThatThrownBy(() -> cartaoService.listarPorMateriaEUsuario(materiaId, usuarioId, false, null))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(cartaoRepository, never())
				.findByMateriaIdAndMateria_Usuario_IdAndArquivadoOrderByCriadoEmAscIdAsc(any(), any(), anyBoolean());
	}

	@Test
	void listarPorMateriaEUsuarioRepassaOFiltroDeArquivadoParaARepository() {
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId)).thenReturn(materia());
		Cartao arquivado = new Cartao(materia(), "p", "r", Cartao.ORIGEM_MANUAL);
		arquivado.setArquivado(true);
		when(cartaoRepository.findByMateriaIdAndMateria_Usuario_IdAndArquivadoOrderByCriadoEmAscIdAsc(
				materiaId, usuarioId, true))
				.thenReturn(List.of(arquivado));

		List<Cartao> resultado = cartaoService.listarPorMateriaEUsuario(materiaId, usuarioId, true, null);

		assertThat(resultado).containsExactly(arquivado);
	}

	@Test
	void listarPorMateriaEUsuarioComTopicoConfereQueOTopicoEDaMateriaEFiltraPorEle() {
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId)).thenReturn(materia());
		Cartao doTopico = new Cartao(materia(), "p", "r", Cartao.ORIGEM_MANUAL);
		when(cartaoRepository.findByMateriaIdAndMateria_Usuario_IdAndTopicoIdAndArquivadoOrderByCriadoEmAscIdAsc(
				materiaId, usuarioId, topicoId, false))
				.thenReturn(List.of(doTopico));

		List<Cartao> resultado = cartaoService.listarPorMateriaEUsuario(materiaId, usuarioId, false, topicoId);

		assertThat(resultado).containsExactly(doTopico);
		verify(topicoService).garantirQueEDaMateria(topicoId, materiaId, usuarioId);
		verify(cartaoRepository, never())
				.findByMateriaIdAndMateria_Usuario_IdAndArquivadoOrderByCriadoEmAscIdAsc(any(), any(), anyBoolean());
	}

	@Test
	void listarPorMateriaEUsuarioComTopicoDeOutraMateriaLancaRecursoNaoEncontradoENaoConsultaCartoes() {
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId)).thenReturn(materia());
		doThrow(new RecursoNaoEncontradoException())
				.when(topicoService).garantirQueEDaMateria(topicoId, materiaId, usuarioId);

		assertThatThrownBy(() -> cartaoService.listarPorMateriaEUsuario(materiaId, usuarioId, false, topicoId))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(cartaoRepository, never())
				.findByMateriaIdAndMateria_Usuario_IdAndTopicoIdAndArquivadoOrderByCriadoEmAscIdAsc(
						any(), any(), any(), anyBoolean());
	}

	@Test
	void criarValidaPosseDaMateriaESalvaCartaoManual() {
		Materia materia = materia();
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId)).thenReturn(materia);
		when(cartaoRepository.save(any(Cartao.class))).thenAnswer(invocation -> invocation.getArgument(0));

		Cartao criado = cartaoService.criar(materiaId, usuarioId, "pergunta", "resposta", null);

		assertThat(criado.getPergunta()).isEqualTo("pergunta");
		assertThat(criado.getResposta()).isEqualTo("resposta");
		assertThat(criado.getOrigem()).isEqualTo(Cartao.ORIGEM_MANUAL);
		assertThat(criado.isArquivado()).isFalse();
		assertThat(criado.getMateria()).isSameAs(materia);
		assertThat(criado.getTopicoId()).isNull();
		verify(topicoService, never()).garantirQueEDaMateria(any(), any(), any());
	}

	@Test
	void criarComTopicoConfereQueOTopicoEDaMateriaESalvaNele() {
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId)).thenReturn(materia());
		when(cartaoRepository.save(any(Cartao.class))).thenAnswer(invocation -> invocation.getArgument(0));

		Cartao criado = cartaoService.criar(materiaId, usuarioId, "pergunta", "resposta", topicoId);

		assertThat(criado.getTopicoId()).isEqualTo(topicoId);
		verify(topicoService).garantirQueEDaMateria(topicoId, materiaId, usuarioId);
	}

	@Test
	void criarComTopicoDeOutraMateriaLancaRecursoNaoEncontradoENaoSalva() {
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId)).thenReturn(materia());
		doThrow(new RecursoNaoEncontradoException())
				.when(topicoService).garantirQueEDaMateria(topicoId, materiaId, usuarioId);

		assertThatThrownBy(() -> cartaoService.criar(materiaId, usuarioId, "pergunta", "resposta", topicoId))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(cartaoRepository, never()).save(any());
	}

	@Test
	void criarLancaRecursoNaoEncontradoENaoSalvaQuandoMateriaPertenceAOutroUsuario() {
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId))
				.thenThrow(new RecursoNaoEncontradoException());

		assertThatThrownBy(() -> cartaoService.criar(materiaId, usuarioId, "pergunta", "resposta", null))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(cartaoRepository, never()).save(any());
	}

	@Test
	void criarLoteValidaPosseDaMateriaESalvaTodosComoIaAtivosNaOrdemRecebida() {
		Materia materia = materia();
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId)).thenReturn(materia);
		when(cartaoRepository.saveAllAndFlush(anyList())).thenAnswer(invocation -> invocation.getArgument(0));

		List<Cartao> criados = cartaoService.criarLote(materiaId, usuarioId, null, List.of(
				new CartaoSugerido("p1", "r1"), new CartaoSugerido("p2", "r2")));

		assertThat(criados).extracting(Cartao::getPergunta, Cartao::getResposta)
				.containsExactly(tuple("p1", "r1"), tuple("p2", "r2"));
		assertThat(criados).allSatisfy(cartao -> {
			assertThat(cartao.getOrigem()).isEqualTo(Cartao.ORIGEM_IA);
			assertThat(cartao.isArquivado()).isFalse();
			assertThat(cartao.getMateria()).isSameAs(materia);
			assertThat(cartao.getTopicoId()).isNull();
		});
	}

	@Test
	void criarLoteComTopicoConfereQueOTopicoEDaMateriaEPoeTodosNele() {
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId)).thenReturn(materia());
		when(cartaoRepository.saveAllAndFlush(anyList())).thenAnswer(invocation -> invocation.getArgument(0));

		List<Cartao> criados = cartaoService.criarLote(materiaId, usuarioId, topicoId, List.of(
				new CartaoSugerido("p1", "r1"), new CartaoSugerido("p2", "r2")));

		assertThat(criados).extracting(Cartao::getTopicoId).containsExactly(topicoId, topicoId);
		verify(topicoService).garantirQueEDaMateria(topicoId, materiaId, usuarioId);
	}

	@Test
	void criarLoteComTopicoDeOutraMateriaLancaRecursoNaoEncontradoENaoSalva() {
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId)).thenReturn(materia());
		doThrow(new RecursoNaoEncontradoException())
				.when(topicoService).garantirQueEDaMateria(topicoId, materiaId, usuarioId);

		assertThatThrownBy(() -> cartaoService.criarLote(
				materiaId, usuarioId, topicoId, List.of(new CartaoSugerido("p", "r"))))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(cartaoRepository, never()).saveAllAndFlush(any());
	}

	@Test
	void criarLoteLancaRecursoNaoEncontradoENaoSalvaQuandoMateriaPertenceAOutroUsuario() {
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId))
				.thenThrow(new RecursoNaoEncontradoException());

		assertThatThrownBy(() -> cartaoService.criarLote(materiaId, usuarioId, null, List.of(new CartaoSugerido("p", "r"))))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(cartaoRepository, never()).saveAllAndFlush(any());
		verify(cartaoRepository, never()).save(any());
	}

	@Test
	void editarAtualizaPerguntaERespostaMasNaoAlteraArquivado() {
		Cartao cartao = new Cartao(materia(), "pergunta antiga", "resposta antiga", Cartao.ORIGEM_MANUAL);
		cartao.setArquivado(true);
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId))
				.thenReturn(Optional.of(cartao));
		when(cartaoRepository.save(any(Cartao.class))).thenAnswer(invocation -> invocation.getArgument(0));

		Cartao editado = cartaoService.editar(cartaoId, usuarioId, "pergunta nova", "resposta nova");

		assertThat(editado.getPergunta()).isEqualTo("pergunta nova");
		assertThat(editado.getResposta()).isEqualTo("resposta nova");
		assertThat(editado.isArquivado()).isTrue();
	}

	@Test
	void editarNaoTiraOCartaoDoTopico() {
		Cartao cartao = new Cartao(materia(), "pergunta antiga", "resposta antiga", Cartao.ORIGEM_MANUAL);
		cartao.setTopicoId(topicoId);
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId))
				.thenReturn(Optional.of(cartao));
		when(cartaoRepository.save(any(Cartao.class))).thenAnswer(invocation -> invocation.getArgument(0));

		Cartao editado = cartaoService.editar(cartaoId, usuarioId, "pergunta nova", "resposta nova");

		assertThat(editado.getTopicoId()).isEqualTo(topicoId);
	}

	@Test
	void editarLancaRecursoNaoEncontradoENaoSalvaQuandoCartaoPertenceAOutroUsuario() {
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId))
				.thenReturn(Optional.empty());

		assertThatThrownBy(() -> cartaoService.editar(cartaoId, usuarioId, "p", "r"))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(cartaoRepository, never()).save(any());
	}

	@Test
	void arquivarMarcaArquivadoTrueMasNaoAlteraPerguntaOuResposta() {
		Cartao cartao = new Cartao(materia(), "pergunta", "resposta", Cartao.ORIGEM_MANUAL);
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId))
				.thenReturn(Optional.of(cartao));
		when(cartaoRepository.save(any(Cartao.class))).thenAnswer(invocation -> invocation.getArgument(0));

		Cartao arquivado = cartaoService.arquivar(cartaoId, usuarioId);

		assertThat(arquivado.isArquivado()).isTrue();
		assertThat(arquivado.getPergunta()).isEqualTo("pergunta");
		assertThat(arquivado.getResposta()).isEqualTo("resposta");
	}

	@Test
	void arquivarLancaRecursoNaoEncontradoQuandoCartaoPertenceAOutroUsuario() {
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId))
				.thenReturn(Optional.empty());

		assertThatThrownBy(() -> cartaoService.arquivar(cartaoId, usuarioId))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(cartaoRepository, never()).save(any());
	}

	@Test
	void desarquivarMarcaArquivadoFalseMasNaoAlteraPerguntaOuResposta() {
		Cartao cartao = new Cartao(materia(), "pergunta", "resposta", Cartao.ORIGEM_MANUAL);
		cartao.setArquivado(true);
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId))
				.thenReturn(Optional.of(cartao));
		when(cartaoRepository.save(any(Cartao.class))).thenAnswer(invocation -> invocation.getArgument(0));

		Cartao desarquivado = cartaoService.desarquivar(cartaoId, usuarioId);

		assertThat(desarquivado.isArquivado()).isFalse();
		assertThat(desarquivado.getPergunta()).isEqualTo("pergunta");
		assertThat(desarquivado.getResposta()).isEqualTo("resposta");
	}

	@Test
	void desarquivarLancaRecursoNaoEncontradoQuandoCartaoPertenceAOutroUsuario() {
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId))
				.thenReturn(Optional.empty());

		assertThatThrownBy(() -> cartaoService.desarquivar(cartaoId, usuarioId))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(cartaoRepository, never()).save(any());
	}

	/** Matéria com id: o mover confere o tópico contra o id da matéria do cartão. */
	private Materia materiaComId() {
		Materia materia = materia();
		ReflectionTestUtils.setField(materia, "id", materiaId);
		return materia;
	}

	@Test
	void moverDeTopicoConfereQueOTopicoEDaMateriaDoCartaoEMudaSoOTopico() {
		Cartao cartao = new Cartao(materiaComId(), "pergunta", "resposta", Cartao.ORIGEM_MANUAL);
		cartao.setArquivado(true);
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId))
				.thenReturn(Optional.of(cartao));
		when(cartaoRepository.save(any(Cartao.class))).thenAnswer(invocation -> invocation.getArgument(0));

		Cartao movido = cartaoService.moverDeTopico(cartaoId, usuarioId, topicoId);

		verify(topicoService).garantirQueEDaMateria(topicoId, materiaId, usuarioId);
		assertThat(movido.getTopicoId()).isEqualTo(topicoId);
		assertThat(movido.getPergunta()).isEqualTo("pergunta");
		assertThat(movido.getResposta()).isEqualTo("resposta");
		assertThat(movido.isArquivado()).isTrue();
	}

	@Test
	void moverDeTopicoParaNullDeixaOCartaoDiretoNaMateriaSemConsultarTopico() {
		Cartao cartao = new Cartao(materiaComId(), "pergunta", "resposta", Cartao.ORIGEM_MANUAL);
		cartao.setTopicoId(topicoId);
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId))
				.thenReturn(Optional.of(cartao));
		when(cartaoRepository.save(any(Cartao.class))).thenAnswer(invocation -> invocation.getArgument(0));

		Cartao movido = cartaoService.moverDeTopico(cartaoId, usuarioId, null);

		assertThat(movido.getTopicoId()).isNull();
		verify(topicoService, never()).garantirQueEDaMateria(any(), any(), any());
	}

	@Test
	void moverDeTopicoParaTopicoDeOutraMateriaLancaRecursoNaoEncontradoENaoSalva() {
		Cartao cartao = new Cartao(materiaComId(), "pergunta", "resposta", Cartao.ORIGEM_MANUAL);
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId))
				.thenReturn(Optional.of(cartao));
		doThrow(new RecursoNaoEncontradoException())
				.when(topicoService).garantirQueEDaMateria(topicoId, materiaId, usuarioId);

		assertThatThrownBy(() -> cartaoService.moverDeTopico(cartaoId, usuarioId, topicoId))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		assertThat(cartao.getTopicoId()).isNull();
		verify(cartaoRepository, never()).save(any());
	}

	@Test
	void moverDeTopicoLancaRecursoNaoEncontradoENaoSalvaQuandoCartaoPertenceAOutroUsuario() {
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId))
				.thenReturn(Optional.empty());

		assertThatThrownBy(() -> cartaoService.moverDeTopico(cartaoId, usuarioId, topicoId))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(topicoService, never()).garantirQueEDaMateria(any(), any(), any());
		verify(cartaoRepository, never()).save(any());
	}

	@Test
	void removerDeletaOCartaoQuandoPertenceAoUsuario() {
		Cartao cartao = new Cartao(materia(), "pergunta", "resposta", Cartao.ORIGEM_MANUAL);
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId))
				.thenReturn(Optional.of(cartao));

		cartaoService.remover(cartaoId, usuarioId);

		verify(cartaoRepository).delete(cartao);
	}

	@Test
	void removerLancaRecursoNaoEncontradoENaoDeletaQuandoCartaoPertenceAOutroUsuario() {
		when(cartaoRepository.findByIdAndMateria_Usuario_Id(cartaoId, usuarioId))
				.thenReturn(Optional.empty());

		assertThatThrownBy(() -> cartaoService.remover(cartaoId, usuarioId))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(cartaoRepository, never()).delete(any());
	}
}
