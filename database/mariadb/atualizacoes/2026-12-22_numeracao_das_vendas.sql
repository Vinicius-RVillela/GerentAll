-- =====================================================================
-- GerentAll 2.0, fase 6b: numeração das vendas e contingência
-- - seq_venda_numero: 1 a 899.999, as vendas normais (continua de onde o
--   AUTO_INCREMENT estava)
-- - seq_venda_contingencia: a partir de 900.000, as vendas da API reserva em
--   contingência (RN-6.8). Uma não encontra a outra: a normal para em 899.999.
-- - contingencia, conferencia_contingencia e pendencia_contingencia: o ponto de
--   partida da reserva e o que o conferidor faz na principal (9.6)
-- A coluna venda.numero deixa de ser AUTO_INCREMENT: gravar o 900000 numa
-- coluna AUTO_INCREMENT empurraria a numeração normal para depois dele.
--
-- Para bancos criados ANTES desta versão:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-22_numeracao_das_vendas.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

-- Continua do ponto em que a numeração estava (nunca volta, nunca repete).
SET @proximo := GREATEST(
    COALESCE((SELECT MAX(numero) FROM venda WHERE numero < 900000), 0) + 1,
    COALESCE((SELECT AUTO_INCREMENT FROM information_schema.TABLES
              WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'venda'), 1), 1);
SET @proximo := LEAST(@proximo, 899999);
SET @sql := CONCAT('CREATE SEQUENCE IF NOT EXISTS seq_venda_numero START WITH ', @proximo,
                   ' MINVALUE 1 MAXVALUE 899999 INCREMENT BY 1 NOCACHE NOCYCLE');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;

CREATE SEQUENCE IF NOT EXISTS seq_venda_contingencia
    START WITH 900000 MINVALUE 900000 INCREMENT BY 1 NOCACHE NOCYCLE;

ALTER TABLE venda
    MODIFY numero BIGINT UNSIGNED NOT NULL
        COMMENT 'Número para as pessoas: Venda nº 1532 (a aplicação pede NEXTVAL da sequência)';


-- =====================================================================
-- CONTINGÊNCIA (fase 6b, modo B): API reserva com banco próprio
-- =====================================================================
-- Na RESERVA: uma linha marca o ponto de partida da contingência (de onde o
-- conferidor busca o que a reserva gravou). Na réplica nova, a tabela vem vazia.
CREATE TABLE IF NOT EXISTS contingencia (
    id           UUID        NOT NULL DEFAULT UUID(),
    iniciada_em  DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    terminal_id  UUID        NULL COMMENT 'O terminal que fez a reserva entrar em uso',
    PRIMARY KEY (id),
    CONSTRAINT fk_contingencia_terminal FOREIGN KEY (terminal_id) REFERENCES terminal_pdv (id) ON DELETE SET NULL
) ENGINE=InnoDB COMMENT='Reserva com banco próprio: quando a contingência começou';

-- Na PRINCIPAL: cada vez que o conferidor roda (a mesma contingência pode ser
-- conferida de novo depois de uma falha no meio).
CREATE TABLE IF NOT EXISTS conferencia_contingencia (
    id                   UUID        NOT NULL DEFAULT UUID(),
    contingencia_id      UUID        NOT NULL COMMENT 'Da reserva (não há linha igual aqui)',
    contingencia_inicio  DATETIME(3) NOT NULL,
    conferida_em         DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    conferida_por        UUID        NOT NULL,
    backup_antes         VARCHAR(120) NULL COMMENT 'O backup da principal feito antes de conferir (ponto de retorno)',
    vendas_importadas    INT UNSIGNED NOT NULL DEFAULT 0,
    vendas_ja_existiam   INT UNSIGNED NOT NULL DEFAULT 0,
    vendas_recusadas     INT UNSIGNED NOT NULL DEFAULT 0,
    sangrias_importadas  INT UNSIGNED NOT NULL DEFAULT 0,
    suprimentos_importados INT UNSIGNED NOT NULL DEFAULT 0,
    pendencias           INT UNSIGNED NOT NULL DEFAULT 0,
    PRIMARY KEY (id),
    KEY ix_conferencia_contingencia (contingencia_id),
    CONSTRAINT fk_conferencia_usuario FOREIGN KEY (conferida_por) REFERENCES usuario (id)
) ENGINE=InnoDB COMMENT='Conferências da contingência feitas nesta API (principal)';

-- O que o conferidor não resolveu sozinho. Nada é sobrescrito em silêncio (9.6).
CREATE TABLE IF NOT EXISTS pendencia_contingencia (
    id                 BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    conferencia_id     UUID            NOT NULL,
    criada_em          DATETIME(3)     NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    tipo               ENUM('ESTOQUE','PRECO','CHAVE_CONFLITANTE','NAO_IMPORTADA','TURNO_FECHADO',
                            'FECHAMENTO_NA_RESERVA','NUMERO_REPETIDO') NOT NULL,
    gravidade          ENUM('INFO','ATENCAO','CRITICA') NOT NULL,
    venda_id           UUID            NULL,
    numero             BIGINT UNSIGNED NULL COMMENT 'O número da venda na contingência',
    chave_idempotencia UUID            NULL,
    descricao          VARCHAR(300)    NOT NULL,
    detalhes           LONGTEXT        NULL COMMENT 'JSON',
    resolvida_em       DATETIME(3)     NULL,
    resolvida_por      UUID            NULL,
    observacao         VARCHAR(200)    NULL,
    PRIMARY KEY (id),
    -- Conferir de novo não abre a mesma pendência duas vezes.
    UNIQUE KEY uq_pendencia_chave_tipo (chave_idempotencia, tipo),
    KEY ix_pendencia_abertas (resolvida_em, gravidade),
    CONSTRAINT fk_pendencia_conferencia FOREIGN KEY (conferencia_id) REFERENCES conferencia_contingencia (id),
    CONSTRAINT fk_pendencia_venda     FOREIGN KEY (venda_id) REFERENCES venda (id) ON DELETE SET NULL,
    CONSTRAINT fk_pendencia_resolveu  FOREIGN KEY (resolvida_por) REFERENCES usuario (id),
    CONSTRAINT ck_pendencia_descricao CHECK (CHAR_LENGTH(TRIM(descricao)) > 0),
    CONSTRAINT ck_pendencia_detalhes  CHECK (detalhes IS NULL OR JSON_VALID(detalhes)),
    CONSTRAINT ck_pendencia_resolvida CHECK ((resolvida_em IS NULL) = (resolvida_por IS NULL))
) ENGINE=InnoDB COMMENT='Pendências da conferência da contingência, para o Admin resolver';

INSERT IGNORE INTO atualizacao_banco (arquivo) VALUES ('2026-12-22_numeracao_das_vendas.sql');
SELECT 'Pronto: numeração das vendas e tabelas da contingência.' AS resultado;
