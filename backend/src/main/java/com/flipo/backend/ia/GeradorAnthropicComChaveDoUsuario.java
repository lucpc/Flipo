package com.flipo.backend.ia;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import java.util.List;

/**
 * {@link GeradorComChaveDoUsuario} pela Anthropic: monta um {@link GeradorAnthropic} com a chave do
 * usuário para a requisição e o fecha no fim (o cliente HTTP vai junto). Um cliente por requisição,
 * sem cache: a geração leva segundos, e montar o cliente é barato perto disso. O modelo é o mesmo do
 * gerador do servidor ({@code ANTHROPIC_MODEL}).
 */
@Component
public class GeradorAnthropicComChaveDoUsuario implements GeradorComChaveDoUsuario {

	private final String modelo;

	public GeradorAnthropicComChaveDoUsuario(@Value("${flipo.ia.anthropic.modelo}") String modelo) {
		this.modelo = modelo;
	}

	@Override
	public List<CartaoSugerido> gerar(String chave, String texto, int quantidade, NivelCartao nivel) {
		try (GeradorAnthropic gerador = new GeradorAnthropic(GeradorAnthropic.cliente(chave), modelo)) {
			return gerador.gerar(texto, quantidade, nivel);
		}
	}
}
