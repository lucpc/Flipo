package com.flipo.backend.service;

import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.runner.ApplicationContextRunner;

import java.util.Base64;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class CriptografiaDeChavesTest {

	private static final String SEGREDO = Base64.getEncoder().encodeToString(bytes(32, 1));
	private static final String OUTRO_SEGREDO = Base64.getEncoder().encodeToString(bytes(32, 2));
	private static final String CHAVE = "sk-ant-api03-chave-de-teste-que-nao-pode-vazar";

	private final CriptografiaDeChaves criptografia = new CriptografiaDeChaves(SEGREDO);

	@Test
	void criptografaEDescriptografaDeVolta() {
		String armazenada = criptografia.criptografar(CHAVE);

		assertThat(armazenada).startsWith("v1:").doesNotContain(CHAVE);
		assertThat(criptografia.descriptografar(armazenada)).contains(CHAVE);
	}

	@Test
	void cadaCriptografiaUsaUmIvDiferente() {
		String primeira = criptografia.criptografar(CHAVE);
		String segunda = criptografia.criptografar(CHAVE);

		assertThat(primeira).isNotEqualTo(segunda);
		assertThat(ivDe(primeira)).isNotEqualTo(ivDe(segunda));
		assertThat(criptografia.descriptografar(segunda)).contains(CHAVE);
	}

	@Test
	void valorAdulteradoNaoDescriptografa() {
		String armazenada = criptografia.criptografar(CHAVE);
		byte[] bytes = Base64.getDecoder().decode(armazenada.substring(3));
		for (int posicao : new int[] {0, 12, bytes.length - 1}) {
			byte[] adulterado = bytes.clone();
			adulterado[posicao] ^= 1;

			assertThat(criptografia.descriptografar("v1:" + Base64.getEncoder().encodeToString(adulterado)))
					.as("byte %d alterado", posicao)
					.isEmpty();
		}
	}

	@Test
	void comOutroSegredoAChaveContaComoAusente() {
		String armazenada = criptografia.criptografar(CHAVE);

		assertThat(new CriptografiaDeChaves(OUTRO_SEGREDO).descriptografar(armazenada)).isEmpty();
	}

	@Test
	void valorEmFormatoDesconhecidoContaComoAusente() {
		assertThat(criptografia.descriptografar(null)).isEmpty();
		assertThat(criptografia.descriptografar(CHAVE)).isEmpty();
		assertThat(criptografia.descriptografar("v2:" + criptografia.criptografar(CHAVE).substring(3))).isEmpty();
		assertThat(criptografia.descriptografar("v1:isto não é base64")).isEmpty();
		assertThat(criptografia.descriptografar("v1:" + Base64.getEncoder().encodeToString(bytes(20, 0)))).isEmpty();
	}

	@Test
	void semSegredoOByokFicaDesligado() {
		for (String vazio : new String[] {null, "", "   "}) {
			CriptografiaDeChaves desligada = new CriptografiaDeChaves(vazio);

			assertThat(desligada.habilitada()).isFalse();
			assertThat(desligada.descriptografar(criptografia.criptografar(CHAVE))).isEmpty();
			assertThatThrownBy(() -> desligada.criptografar(CHAVE)).isInstanceOf(IllegalStateException.class);
		}
		assertThat(criptografia.habilitada()).isTrue();
	}

	@Test
	void segredoComTamanhoErradoOuQueNaoEBase64FalhaSemMostrarOValor() {
		String curto = Base64.getEncoder().encodeToString(bytes(16, 1));
		assertThatThrownBy(() -> new CriptografiaDeChaves(curto))
				.isInstanceOf(IllegalStateException.class)
				.hasMessageContaining("FLIPO_CHAVES_SEGREDO")
				.hasMessageContaining("tem 16 bytes")
				.message().doesNotContain(curto);

		String naoBase64 = "segredo-que-nao-e-base64!";
		assertThatThrownBy(() -> new CriptografiaDeChaves(naoBase64))
				.isInstanceOf(IllegalStateException.class)
				.hasMessageContaining("não é Base64")
				.hasNoCause()
				.message().doesNotContain(naoBase64);
	}

	@Test
	void aAplicacaoNaoSobeComSegredoInvalidoESobeComSegredoVazioOuAusente() {
		ApplicationContextRunner contexto = new ApplicationContextRunner()
				.withUserConfiguration(CriptografiaDeChaves.class);

		contexto.withPropertyValues("flipo.chaves.segredo=" + Base64.getEncoder().encodeToString(bytes(31, 1)))
				.run(ctx -> assertThat(ctx).hasFailed()
						.getFailure().rootCause().hasMessageContaining("FLIPO_CHAVES_SEGREDO"));
		contexto.run(ctx -> assertThat(ctx.getBean(CriptografiaDeChaves.class).habilitada()).isFalse());
		contexto.withPropertyValues("flipo.chaves.segredo=")
				.run(ctx -> assertThat(ctx.getBean(CriptografiaDeChaves.class).habilitada()).isFalse());
		contexto.withPropertyValues("flipo.chaves.segredo=" + SEGREDO)
				.run(ctx -> assertThat(ctx.getBean(CriptografiaDeChaves.class).habilitada()).isTrue());
	}

	private static byte[] ivDe(String armazenada) {
		byte[] iv = new byte[12];
		System.arraycopy(Base64.getDecoder().decode(armazenada.substring(3)), 0, iv, 0, 12);
		return iv;
	}

	private static byte[] bytes(int tamanho, int semente) {
		byte[] bytes = new byte[tamanho];
		for (int i = 0; i < tamanho; i++) {
			bytes[i] = (byte) (i * 7 + semente);
		}
		return bytes;
	}
}
