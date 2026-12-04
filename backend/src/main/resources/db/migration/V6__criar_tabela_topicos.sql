CREATE TABLE topicos (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    materia_id UUID NOT NULL,
    nome VARCHAR(255) NOT NULL,
    criado_em TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_topicos_materia FOREIGN KEY (materia_id)
        REFERENCES materias (id) ON DELETE CASCADE,
    -- Alvo da chave composta de cartoes (abaixo).
    CONSTRAINT uk_topicos_id_materia UNIQUE (id, materia_id)
);

-- Toda listagem/checagem de tópico filtra pela matéria; o índice do UNIQUE começa pelo id e não serve.
CREATE INDEX idx_topicos_materia_id ON topicos (materia_id);

-- Opcional: null = cartão direto na matéria. Os cartões que já existem ficam com null.
ALTER TABLE cartoes ADD COLUMN topico_id UUID;

-- Chave composta para o banco garantir que o tópico do cartão é da mesma matéria dele (com
-- topico_id null a chave não é conferida). Sem ação ON DELETE: apagar um tópico passa os cartões
-- dele para a matéria no serviço (TopicoService), antes de apagar o tópico. Apagar a matéria apaga
-- tópicos e cartões na mesma instrução, e o NO ACTION só confere ao fim dela, quando os dois já foram.
-- ON DELETE SET NULL (topico_id) resolveria no banco, mas só existe a partir do Postgres 15.
ALTER TABLE cartoes ADD CONSTRAINT fk_cartoes_topico FOREIGN KEY (topico_id, materia_id)
    REFERENCES topicos (id, materia_id);

CREATE INDEX idx_cartoes_topico_id ON cartoes (topico_id);
