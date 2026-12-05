package com.flipo.backend.service;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.Optional;

import javax.crypto.Cipher;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/**
 * Criptografa as chaves de API dos usuários (BYOK) antes de irem para {@code chaves_api}
 * (docs/04-arquitetura-tecnica.md, "Estratégia de IA"). AES-256-GCM com IV aleatório de 12 bytes a
 * cada criptografia; o segredo vem de {@code flipo.chaves.segredo} (variável
 * {@code FLIPO_CHAVES_SEGREDO}), fora do banco.
 *
 * <p>Formato gravado: {@code v1:} + Base64(IV || texto cifrado || tag). O prefixo de versão deixa
 * trocar o algoritmo ou o segredo depois sem confundir os formatos.
 *
 * <p>Segredo vazio desliga o BYOK ({@link #habilitada()} falso). Segredo preenchido mas inválido
 * (não é Base64 ou não tem 32 bytes) derruba a subida da aplicação, com uma mensagem que diz o que
 * corrigir e nunca traz o valor.
 */
@Component
public class CriptografiaDeChaves {

	static final String PROPRIEDADE_SEGREDO = "flipo.chaves.segredo";

	private static final String VERSAO = "v1:";
	private static final String ALGORITMO = "AES/GCM/NoPadding";
	private static final int TAMANHO_SEGREDO = 32;
	private static final int TAMANHO_IV = 12;
	private static final int TAMANHO_TAG_BITS = 128;

	private final SecureRandom aleatorio = new SecureRandom();

	/** {@code null} quando o BYOK está desligado (segredo vazio). */
	private final SecretKey segredo;

	public CriptografiaDeChaves(@Value("${" + PROPRIEDADE_SEGREDO + ":}") String segredoBase64) {
		this.segredo = lerSegredo(segredoBase64);
	}

	private static SecretKey lerSegredo(String segredoBase64) {
		if (segredoBase64 == null || segredoBase64.isBlank()) {
			return null;
		}
		String instrucao = "FLIPO_CHAVES_SEGREDO (" + PROPRIEDADE_SEGREDO + ") precisa ser "
				+ TAMANHO_SEGREDO + " bytes em Base64 (gere com: openssl rand -base64 32), ou ficar vazio "
				+ "para desligar o BYOK.";
		byte[] bytes;
		try {
			bytes = Base64.getDecoder().decode(segredoBase64.strip());
		} catch (IllegalArgumentException e) {
			// Sem a causa: a mensagem do decodificador cita um caractere do segredo.
			throw new IllegalStateException(instrucao + " O valor configurado não é Base64 válido.");
		}
		if (bytes.length != TAMANHO_SEGREDO) {
			throw new IllegalStateException(instrucao + " O valor configurado tem " + bytes.length + " bytes.");
		}
		return new SecretKeySpec(bytes, "AES");
	}

	/** Se há segredo configurado, ou seja, se o BYOK está ligado. */
	public boolean habilitada() {
		return segredo != null;
	}

	/**
	 * @throws IllegalStateException sem segredo configurado (quem chama confere
	 * {@link #habilitada()} antes)
	 */
	public String criptografar(String chave) {
		if (!habilitada()) {
			throw new IllegalStateException("BYOK desligado: não há segredo para criptografar a chave.");
		}
		byte[] iv = new byte[TAMANHO_IV];
		aleatorio.nextBytes(iv);
		try {
			Cipher cifra = Cipher.getInstance(ALGORITMO);
			cifra.init(Cipher.ENCRYPT_MODE, segredo, new GCMParameterSpec(TAMANHO_TAG_BITS, iv));
			byte[] cifrado = cifra.doFinal(chave.getBytes(StandardCharsets.UTF_8));
			byte[] ivECifrado = ByteBuffer.allocate(iv.length + cifrado.length).put(iv).put(cifrado).array();
			return VERSAO + Base64.getEncoder().encodeToString(ivECifrado);
		} catch (GeneralSecurityException e) {
			// AES-GCM faz parte de toda JVM: não acontece na prática.
			throw new IllegalStateException("Falha ao criptografar a chave de API.", e);
		}
	}

	/**
	 * A chave original, ou vazio se ela não puder ser lida: BYOK desligado, formato desconhecido,
	 * valor adulterado ou criptografado com outro segredo. Nunca lança por causa do valor gravado; quem
	 * chama trata o vazio como "sem chave".
	 */
	public Optional<String> descriptografar(String armazenada) {
		if (!habilitada() || armazenada == null || !armazenada.startsWith(VERSAO)) {
			return Optional.empty();
		}
		try {
			byte[] ivECifrado = Base64.getDecoder().decode(armazenada.substring(VERSAO.length()));
			if (ivECifrado.length < TAMANHO_IV + TAMANHO_TAG_BITS / 8) {
				return Optional.empty();
			}
			Cipher cifra = Cipher.getInstance(ALGORITMO);
			cifra.init(Cipher.DECRYPT_MODE, segredo,
					new GCMParameterSpec(TAMANHO_TAG_BITS, ivECifrado, 0, TAMANHO_IV));
			byte[] chave = cifra.doFinal(ivECifrado, TAMANHO_IV, ivECifrado.length - TAMANHO_IV);
			return Optional.of(new String(chave, StandardCharsets.UTF_8));
		} catch (GeneralSecurityException | IllegalArgumentException e) {
			return Optional.empty();
		}
	}
}
