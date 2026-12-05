package com.flipo.backend.service;

import com.flipo.backend.model.Usuario;
import com.flipo.backend.repository.UsuarioRepository;

import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;

import java.util.UUID;

/**
 * Dados do próprio usuário autenticado. {@code usuarioId} vem sempre do JWT, extraído pelo
 * controller — nunca de path/body (docs/04-arquitetura-tecnica.md, seção Segurança).
 */
@Service
public class UsuarioService {

	private final UsuarioRepository usuarioRepository;
	private final PasswordEncoder passwordEncoder;

	public UsuarioService(UsuarioRepository usuarioRepository, PasswordEncoder passwordEncoder) {
		this.usuarioRepository = usuarioRepository;
		this.passwordEncoder = passwordEncoder;
	}

	/**
	 * Devolve o usuário de id {@code usuarioId}. O {@code JwtAuthenticationFilter} já checou que
	 * ele existe; {@link RecursoNaoEncontradoException} só cobre a conta apagada entre o filtro e
	 * esta consulta.
	 */
	public Usuario buscarPorId(UUID usuarioId) {
		return usuarioRepository.findById(usuarioId).orElseThrow(RecursoNaoEncontradoException::new);
	}

	/**
	 * Apaga a conta de {@code usuarioId} se {@code senha} conferir com o hash guardado; senão lança
	 * {@link SenhaIncorretaException} e nada é apagado. Matérias, tópicos, cartões e chaves de API
	 * vão junto pelo {@code ON DELETE CASCADE} das migrations (V2, V3, V4, V6). Depois disso, o
	 * {@code JwtAuthenticationFilter} não autentica mais o token do usuário (ele confere se o
	 * usuário existe), e qualquer requisição com ele recebe 401.
	 *
	 * <p>Sem {@code @Transactional} de propósito: a comparação do BCrypt é lenta e não precisa
	 * segurar uma conexão do banco aberta. O apagar é uma instrução só, atômica por si.
	 */
	public void apagar(UUID usuarioId, String senha) {
		Usuario usuario = buscarPorId(usuarioId);
		if (!passwordEncoder.matches(senha, usuario.getSenhaHash())) {
			throw new SenhaIncorretaException();
		}
		usuarioRepository.deleteById(usuarioId);
	}
}
