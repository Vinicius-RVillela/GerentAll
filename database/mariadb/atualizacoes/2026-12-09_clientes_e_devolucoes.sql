-- =====================================================================
-- GerentAll: cadastro de clientes e devolução de cliente com ressarcimento
-- - cliente: nome, endereço, CPF (opcional), bloqueio por motivo
--   financeiro, desconto e um código curto e aleatório (ex.: K7QM) para
--   achar o cliente no balcão e, mais tarde, no PDV
-- - devolucao_cliente: uma devolução de uma venda, com como o cliente foi
--   ressarcido e quanto; cada produto devolvido é uma linha do
--   movimentacao_estoque que aponta para ela
--
-- Para bancos criados ANTES desta versão (rode depois da 2026-12-04).
-- Banco novo já nasce assim. Como root:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-09_clientes_e_devolucoes.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

CREATE TABLE IF NOT EXISTS cliente (
    id                   UUID          NOT NULL DEFAULT UUID(),
    codigo               CHAR(4)       NOT NULL COMMENT 'Aleatório, sem 0/O e 1/I: K7QM. Para achar no balcão e no PDV',
    nome                 VARCHAR(150)  NOT NULL,
    cpf                  CHAR(11)      NULL COMMENT 'Opcional. Só os números',
    cep                  CHAR(8)       NOT NULL,
    logradouro           VARCHAR(150)  NOT NULL,
    numero               VARCHAR(10)   NOT NULL COMMENT 'S/N quando não tem número',
    complemento          VARCHAR(60)   NULL,
    bairro               VARCHAR(80)   NOT NULL,
    municipio            VARCHAR(60)   NOT NULL,
    uf                   CHAR(2)       NOT NULL,
    bloqueado            BOOLEAN       NOT NULL DEFAULT FALSE COMMENT 'Bloqueado por motivo financeiro',
    motivo_bloqueio      VARCHAR(200)  NULL,
    desconto_percentual  DECIMAL(5,2)  NOT NULL DEFAULT 0 COMMENT '0 = sem desconto; 10, 15, 20 ou outro',
    criado_em            DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (id),
    UNIQUE KEY uq_cliente_codigo (codigo),
    UNIQUE KEY uq_cliente_cpf (cpf),
    KEY ix_cliente_nome (nome),
    CONSTRAINT ck_cliente_codigo   CHECK (BINARY codigo REGEXP '^[2-9A-HJ-NP-Z]{4}$'),
    CONSTRAINT ck_cliente_nome     CHECK (CHAR_LENGTH(TRIM(nome)) > 0),
    CONSTRAINT ck_cliente_cpf      CHECK (cpf IS NULL OR cpf REGEXP '^[0-9]{11}$'),
    CONSTRAINT ck_cliente_cep      CHECK (cep REGEXP '^[0-9]{8}$'),
    CONSTRAINT ck_cliente_uf       CHECK (BINARY uf REGEXP '^[A-Z]{2}$'),
    -- Bloqueado sempre com o motivo; liberado, sem motivo.
    CONSTRAINT ck_cliente_bloqueio CHECK (IF(bloqueado,
        COALESCE(CHAR_LENGTH(TRIM(motivo_bloqueio)), 0) > 0, motivo_bloqueio IS NULL)),
    CONSTRAINT ck_cliente_desconto CHECK (desconto_percentual >= 0 AND desconto_percentual < 100)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS devolucao_cliente (
    id              UUID          NOT NULL DEFAULT UUID(),
    numero          INT UNSIGNED  NOT NULL AUTO_INCREMENT COMMENT 'Número para as pessoas: Devolução nº 12',
    venda_id        UUID          NOT NULL,
    ressarcimento   VARCHAR(10)   NOT NULL COMMENT 'Dinheiro, Pix, Troca ou Credito (vale)',
    valor           DECIMAL(12,2) NOT NULL COMMENT 'Quanto voltou para o cliente: o que ele pagou pelos itens',
    motivo          VARCHAR(200)  NOT NULL,
    usuario_id      UUID          NOT NULL,
    ocorrida_em     DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (id),
    UNIQUE KEY uq_devolucao_cliente_numero (numero),
    KEY ix_devolucao_cliente_data (ocorrida_em),
    KEY ix_devolucao_cliente_venda (venda_id),
    CONSTRAINT fk_devolucao_cliente_venda   FOREIGN KEY (venda_id)   REFERENCES venda (id),
    CONSTRAINT fk_devolucao_cliente_usuario FOREIGN KEY (usuario_id) REFERENCES usuario (id),
    CONSTRAINT ck_devolucao_cliente_ressarcimento CHECK (ressarcimento IN ('Dinheiro','Pix','Troca','Credito')),
    CONSTRAINT ck_devolucao_cliente_valor  CHECK (valor >= 0),
    CONSTRAINT ck_devolucao_cliente_motivo CHECK (CHAR_LENGTH(TRIM(motivo)) > 0)
) ENGINE=InnoDB;

ALTER TABLE movimentacao_estoque
    ADD COLUMN IF NOT EXISTS devolucao_cliente_id UUID NULL
        COMMENT 'A devolução de cliente desta linha (as antigas, de antes dela existir, ficam vazias)' AFTER venda_id,
    ADD KEY IF NOT EXISTS ix_mov_devolucao_cliente (devolucao_cliente_id);

ALTER TABLE movimentacao_estoque DROP FOREIGN KEY IF EXISTS fk_mov_devolucao_cliente;
ALTER TABLE movimentacao_estoque
    ADD CONSTRAINT fk_mov_devolucao_cliente FOREIGN KEY (devolucao_cliente_id) REFERENCES devolucao_cliente (id);

SELECT 'Pronto: clientes e devoluções de cliente.' AS resultado;
