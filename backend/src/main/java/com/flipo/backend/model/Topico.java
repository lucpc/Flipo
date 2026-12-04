package com.flipo.backend.model;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.FetchType;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.PrePersist;
import jakarta.persistence.Table;

import java.time.Instant;
import java.util.Objects;
import java.util.UUID;

/**
 * Uma parte de uma {@link Materia} (em "Processos de Software": RUP, XP, Scrum). Opcional e de um
 * nível só: não existe tópico dentro de tópico. Pertence ao usuário da matéria
 * (docs/02-modelo-de-dados.md).
 */
@Entity
@Table(name = "topicos")
public class Topico {

	@Id
	@GeneratedValue(strategy = GenerationType.UUID)
	private UUID id;

	@ManyToOne(fetch = FetchType.LAZY, optional = false)
	@JoinColumn(name = "materia_id", nullable = false)
	private Materia materia;

	@Column(nullable = false)
	private String nome;

	@Column(name = "criado_em", nullable = false, updatable = false)
	private Instant criadoEm;

	protected Topico() {
		// exigido pelo JPA
	}

	public Topico(Materia materia, String nome) {
		this.materia = materia;
		this.nome = nome;
	}

	@PrePersist
	void prePersist() {
		if (criadoEm == null) {
			criadoEm = Instant.now();
		}
	}

	public UUID getId() {
		return id;
	}

	public Materia getMateria() {
		return materia;
	}

	public String getNome() {
		return nome;
	}

	public void setNome(String nome) {
		this.nome = nome;
	}

	public Instant getCriadoEm() {
		return criadoEm;
	}

	@Override
	public boolean equals(Object o) {
		if (this == o) {
			return true;
		}
		if (!(o instanceof Topico topico)) {
			return false;
		}
		return id != null && id.equals(topico.id);
	}

	@Override
	public int hashCode() {
		return Objects.hashCode(id);
	}

	@Override
	public String toString() {
		return "Topico{id=%s, nome='%s'}".formatted(id, nome);
	}
}
