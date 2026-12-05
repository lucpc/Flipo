package com.flipo.backend.service;

import com.flipo.backend.model.Usuario;
import com.flipo.backend.repository.UsuarioRepository;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.security.crypto.password.PasswordEncoder;

import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class UsuarioServiceTest {

	private static final UUID USUARIO_ID = UUID.randomUUID();

	@Mock
	private UsuarioRepository usuarioRepository;

	@Mock
	private PasswordEncoder passwordEncoder;

	private UsuarioService usuarioService;

	@BeforeEach
	void setUp() {
		usuarioService = new UsuarioService(usuarioRepository, passwordEncoder);
		when(usuarioRepository.findById(USUARIO_ID))
				.thenReturn(Optional.of(new Usuario("Ana", "ana@flipo.test", "hash-guardado")));
	}

	@Test
	void apagarComASenhaCertaApagaOUsuarioDoId() {
		when(passwordEncoder.matches("senha-certa", "hash-guardado")).thenReturn(true);

		usuarioService.apagar(USUARIO_ID, "senha-certa");

		verify(usuarioRepository).deleteById(USUARIO_ID);
	}

	@Test
	void apagarComASenhaErradaLancaSenhaIncorretaENaoApagaNada() {
		when(passwordEncoder.matches("senha-errada", "hash-guardado")).thenReturn(false);

		assertThatThrownBy(() -> usuarioService.apagar(USUARIO_ID, "senha-errada"))
				.isInstanceOf(SenhaIncorretaException.class)
				.hasMessage("Senha incorreta.");

		verify(usuarioRepository, never()).deleteById(any());
		verify(usuarioRepository, never()).delete(any());
	}
}
