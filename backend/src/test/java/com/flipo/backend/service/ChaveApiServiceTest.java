package com.flipo.backend.service;

import com.flipo.backend.ia.ValidadorDeChave;
import com.flipo.backend.ia.ValidadorDeChave.Resultado;
import com.flipo.backend.model.ChaveApi;
import com.flipo.backend.repository.ChaveApiRepository;
import com.flipo.backend.repository.UsuarioRepository;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.dao.DataIntegrityViolationException;

import java.util.Base64;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * O caminho de nova tentativa do {@link ChaveApiService#salvar}. Os conflitos reais (chave única e
 * linha apagada no meio) são cobertos contra o Postgres no {@code ChaveApiControllerTest}; aqui fica
 * só o limite: uma tentativa a mais, não um laço.
 */
@ExtendWith(MockitoExtension.class)
class ChaveApiServiceTest {

	@Mock
	private ChaveApiRepository chaveApiRepository;

	@Mock
	private UsuarioRepository usuarioRepository;

	@Mock
	private ValidadorDeChave validador;

	private final CriptografiaDeChaves criptografia =
			new CriptografiaDeChaves(Base64.getEncoder().encodeToString(new byte[32]));

	@Test
	void conflitoNaNovaTentativaSobeSemTentarDeNovo() {
		ChaveApiService service = new ChaveApiService(chaveApiRepository, usuarioRepository, criptografia, validador);
		UUID usuarioId = UUID.randomUUID();
		when(validador.validar("sk-ant-chave")).thenReturn(Resultado.ACEITA);
		when(chaveApiRepository.findByUsuarioIdAndProvedor(usuarioId, "anthropic")).thenReturn(Optional.empty());
		when(chaveApiRepository.save(any(ChaveApi.class)))
				.thenThrow(new DataIntegrityViolationException("uk_chaves_api_usuario_provedor"));

		assertThatThrownBy(() -> service.salvar(usuarioId, "anthropic", "sk-ant-chave"))
				.isInstanceOf(DataIntegrityViolationException.class);
		verify(chaveApiRepository, times(2)).save(any(ChaveApi.class));
	}
}
