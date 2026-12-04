package com.flipo.backend.service;

import com.flipo.backend.model.Materia;
import com.flipo.backend.model.Topico;
import com.flipo.backend.model.Usuario;
import com.flipo.backend.repository.CartaoRepository;
import com.flipo.backend.repository.CartaoRepository.ContagemPorTopico;
import com.flipo.backend.repository.TopicoRepository;
import com.flipo.backend.service.TopicoService.TopicoComContagem;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InOrder;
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
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class TopicoServiceTest {

	@Mock
	private TopicoRepository topicoRepository;

	@Mock
	private MateriaService materiaService;

	@Mock
	private CartaoRepository cartaoRepository;

	private TopicoService topicoService;

	private final UUID usuarioId = UUID.randomUUID();
	private final UUID materiaId = UUID.randomUUID();
	private final UUID topicoId = UUID.randomUUID();

	@BeforeEach
	void setUp() {
		topicoService = new TopicoService(topicoRepository, materiaService, cartaoRepository);
	}

	private static Materia materia() {
		return new Materia(new Usuario("Nome", "dono@flipo.test", "hash"), "Processos de Software");
	}

	// Topico.id só é atribuído pelo JPA ao persistir; as contagens casam pelo id, daí atribuir um aqui.
	private static Topico topicoComId(String nome) {
		Topico topico = new Topico(materia(), nome);
		ReflectionTestUtils.setField(topico, "id", UUID.randomUUID());
		return topico;
	}

	private static ContagemPorTopico contagem(UUID topicoId, boolean arquivado, long total) {
		ContagemPorTopico contagem = mock(ContagemPorTopico.class);
		when(contagem.getTopicoId()).thenReturn(topicoId);
		when(contagem.isArquivado()).thenReturn(arquivado);
		when(contagem.getTotal()).thenReturn(total);
		return contagem;
	}

	@Test
	void buscarPorIdEUsuarioLancaRecursoNaoEncontradoQuandoTopicoNaoEDoUsuario() {
		when(topicoRepository.findByIdAndMateria_Usuario_Id(topicoId, usuarioId)).thenReturn(Optional.empty());

		assertThatThrownBy(() -> topicoService.buscarPorIdEUsuario(topicoId, usuarioId))
				.isInstanceOf(RecursoNaoEncontradoException.class);
	}

	@Test
	void garantirQueEDaMateriaPassaQuandoOTopicoEDaMateriaDoUsuario() {
		when(topicoRepository.existsByIdAndMateriaIdAndMateria_Usuario_Id(topicoId, materiaId, usuarioId))
				.thenReturn(true);

		topicoService.garantirQueEDaMateria(topicoId, materiaId, usuarioId);
	}

	@Test
	void garantirQueEDaMateriaLancaRecursoNaoEncontradoQuandoOTopicoNaoEDaMateriaDoUsuario() {
		when(topicoRepository.existsByIdAndMateriaIdAndMateria_Usuario_Id(topicoId, materiaId, usuarioId))
				.thenReturn(false);

		assertThatThrownBy(() -> topicoService.garantirQueEDaMateria(topicoId, materiaId, usuarioId))
				.isInstanceOf(RecursoNaoEncontradoException.class);
	}

	@Test
	void listarPorMateriaCombinaAsContagensComOsTopicosNaOrdemDaRepository() {
		Topico rup = topicoComId("RUP");
		Topico xp = topicoComId("XP");
		Topico scrum = topicoComId("Scrum");
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId)).thenReturn(materia());
		when(topicoRepository.findByMateriaIdAndMateria_Usuario_IdOrderByCriadoEmAscIdAsc(materiaId, usuarioId))
				.thenReturn(List.of(rup, xp, scrum));
		List<ContagemPorTopico> contagens = List.of(
				contagem(rup.getId(), false, 3),
				contagem(rup.getId(), true, 1),
				contagem(scrum.getId(), true, 2));
		when(cartaoRepository.contarPorTopicoEArquivadoDaMateria(materiaId, usuarioId)).thenReturn(contagens);

		List<TopicoComContagem> resultado = topicoService.listarPorMateria(materiaId, usuarioId);

		assertThat(resultado)
				.extracting(t -> t.topico().getNome(), TopicoComContagem::totalAtivos, TopicoComContagem::totalArquivados)
				.containsExactly(tuple("RUP", 3L, 1L), tuple("XP", 0L, 0L), tuple("Scrum", 0L, 2L));
	}

	@Test
	void listarPorMateriaDeOutroUsuarioLancaRecursoNaoEncontradoENaoConsultaTopicos() {
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId)).thenThrow(new RecursoNaoEncontradoException());

		assertThatThrownBy(() -> topicoService.listarPorMateria(materiaId, usuarioId))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(topicoRepository, never()).findByMateriaIdAndMateria_Usuario_IdOrderByCriadoEmAscIdAsc(any(), any());
	}

	@Test
	void criarValidaPosseDaMateriaESalvaOTopicoNela() {
		Materia materia = materia();
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId)).thenReturn(materia);
		when(topicoRepository.save(any(Topico.class))).thenAnswer(invocation -> invocation.getArgument(0));

		Topico criado = topicoService.criar(materiaId, usuarioId, "Scrum");

		assertThat(criado.getNome()).isEqualTo("Scrum");
		assertThat(criado.getMateria()).isSameAs(materia);
	}

	@Test
	void criarEmMateriaDeOutroUsuarioLancaRecursoNaoEncontradoENaoSalva() {
		when(materiaService.buscarPorIdEUsuario(materiaId, usuarioId)).thenThrow(new RecursoNaoEncontradoException());

		assertThatThrownBy(() -> topicoService.criar(materiaId, usuarioId, "Scrum"))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(topicoRepository, never()).save(any());
	}

	@Test
	void renomearMudaONomeEDevolveAsContagensDoTopico() {
		Topico topico = topicoComId("Nome antigo");
		when(topicoRepository.findByIdAndMateria_Usuario_Id(topicoId, usuarioId)).thenReturn(Optional.of(topico));
		when(topicoRepository.save(topico)).thenReturn(topico);
		when(cartaoRepository.countByTopicoIdAndMateria_Usuario_IdAndArquivado(topicoId, usuarioId, false))
				.thenReturn(4L);
		when(cartaoRepository.countByTopicoIdAndMateria_Usuario_IdAndArquivado(topicoId, usuarioId, true))
				.thenReturn(1L);

		TopicoComContagem resultado = topicoService.renomear(topicoId, usuarioId, "Nome novo");

		assertThat(resultado.topico().getNome()).isEqualTo("Nome novo");
		assertThat(resultado.totalAtivos()).isEqualTo(4);
		assertThat(resultado.totalArquivados()).isEqualTo(1);
	}

	@Test
	void renomearTopicoDeOutroUsuarioLancaRecursoNaoEncontradoENaoSalva() {
		when(topicoRepository.findByIdAndMateria_Usuario_Id(topicoId, usuarioId)).thenReturn(Optional.empty());

		assertThatThrownBy(() -> topicoService.renomear(topicoId, usuarioId, "Nome novo"))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(topicoRepository, never()).save(any());
	}

	@Test
	void removerTiraOsCartoesDoTopicoAntesDeApagarOTopicoENuncaApagaCartoes() {
		Topico topico = topicoComId("Scrum");
		when(topicoRepository.findByIdAndMateria_Usuario_Id(topicoId, usuarioId)).thenReturn(Optional.of(topico));

		topicoService.remover(topicoId, usuarioId);

		InOrder ordem = inOrder(cartaoRepository, topicoRepository);
		ordem.verify(cartaoRepository).tirarDoTopico(topicoId);
		ordem.verify(topicoRepository).delete(topico);
		verify(cartaoRepository, never()).delete(any());
		verify(cartaoRepository, never()).deleteAll(any());
	}

	@Test
	void removerTopicoDeOutroUsuarioLancaRecursoNaoEncontradoENaoMexeEmNada() {
		when(topicoRepository.findByIdAndMateria_Usuario_Id(topicoId, usuarioId)).thenReturn(Optional.empty());

		assertThatThrownBy(() -> topicoService.remover(topicoId, usuarioId))
				.isInstanceOf(RecursoNaoEncontradoException.class);

		verify(cartaoRepository, never()).tirarDoTopico(any());
		verify(topicoRepository, never()).delete(any());
	}
}
