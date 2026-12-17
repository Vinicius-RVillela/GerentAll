-- =====================================================================
-- GerentAll 2.0, fase 6 (parte da mesma base): PDV com API reserva
-- - venda, sangria_caixa e suprimento_caixa: chave de idempotência (gerada
--   no PDV). Reenviar a mesma venda depois de uma queda da API não duplica.
-- - terminal_pdv: computadores registrados para abrir caixa (código de
--   pareamento de 6 dígitos e token, só o SHA-256 de cada um fica aqui)
-- - gatilhos de auditoria dos terminais
--
-- Para bancos criados ANTES desta versão:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-21_pdv_terminais_e_chaves.sql
-- Pode rodar de novo sem estragar nada. As vendas de antes ficam sem chave.
-- =====================================================================

USE gerentall;

ALTER TABLE venda
    ADD COLUMN IF NOT EXISTS chave_idempotencia UUID NULL
        COMMENT 'Gerada no PDV: reenviar a mesma venda (queda da API) não duplica' AFTER cliente_id,
    ADD COLUMN IF NOT EXISTS chave_conteudo CHAR(64) NULL
        COMMENT 'SHA-256 do que foi pedido; a mesma chave com outro conteúdo é recusada' AFTER chave_idempotencia;
SET @tem := (SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'venda' AND INDEX_NAME = 'uq_venda_chave');
SET @sql := IF(@tem = 0, 'ALTER TABLE venda ADD UNIQUE KEY uq_venda_chave (chave_idempotencia)', 'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;
SET @tem := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS WHERE CONSTRAINT_SCHEMA = DATABASE() AND TABLE_NAME = 'venda' AND CONSTRAINT_NAME = 'ck_venda_chave');
SET @sql := IF(@tem = 0, 'ALTER TABLE venda ADD CONSTRAINT ck_venda_chave CHECK ((chave_idempotencia IS NULL) = (chave_conteudo IS NULL))', 'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;

ALTER TABLE sangria_caixa
    ADD COLUMN IF NOT EXISTS chave_idempotencia UUID NULL
        COMMENT 'Gerada no PDV: reenviar a sangria não duplica';
ALTER TABLE suprimento_caixa
    ADD COLUMN IF NOT EXISTS chave_idempotencia UUID NULL
        COMMENT 'Gerada no PDV: reenviar o suprimento não duplica';
SET @tem := (SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sangria_caixa' AND INDEX_NAME = 'uq_sangria_chave');
SET @sql := IF(@tem = 0, 'ALTER TABLE sangria_caixa ADD UNIQUE KEY uq_sangria_chave (chave_idempotencia)', 'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;
SET @tem := (SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'suprimento_caixa' AND INDEX_NAME = 'uq_suprimento_chave');
SET @sql := IF(@tem = 0, 'ALTER TABLE suprimento_caixa ADD UNIQUE KEY uq_suprimento_chave (chave_idempotencia)', 'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;

-- Terminais do PDV (fase 6, RN-6.1): só um computador registrado abre caixa.
-- O Admin gera um código de 6 dígitos (vale 10 minutos, uma vez só); o PDV
-- troca o código por um token. O banco guarda só o SHA-256 dos dois.
CREATE TABLE IF NOT EXISTS terminal_pdv (
    id                UUID             NOT NULL DEFAULT UUID(),
    nome              VARCHAR(60)      NOT NULL COMMENT 'Como o Admin reconhece o computador: Caixa da frente',
    caixa_id          TINYINT UNSIGNED NOT NULL COMMENT 'O caixa que este terminal representa',
    codigo_hash       CHAR(64)         NULL COMMENT 'SHA-256 do código de pareamento; some ao parear ou revogar',
    codigo_expira_em  DATETIME(3)      NULL,
    token_hash        CHAR(64)         NULL COMMENT 'SHA-256 do token do terminal; o token em si nunca fica aqui',
    criado_por        UUID             NOT NULL,
    criado_em         DATETIME(3)      NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    pareado_em        DATETIME(3)      NULL,
    revogado_em       DATETIME(3)      NULL,
    revogado_por      UUID             NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uq_terminal_codigo (codigo_hash),
    UNIQUE KEY uq_terminal_token (token_hash),
    CONSTRAINT fk_terminal_caixa    FOREIGN KEY (caixa_id)     REFERENCES caixa (id),
    CONSTRAINT fk_terminal_criou    FOREIGN KEY (criado_por)   REFERENCES usuario (id),
    CONSTRAINT fk_terminal_revogou  FOREIGN KEY (revogado_por) REFERENCES usuario (id),
    CONSTRAINT ck_terminal_nome     CHECK (CHAR_LENGTH(TRIM(nome)) > 0),
    CONSTRAINT ck_terminal_hashes   CHECK ((codigo_hash IS NULL OR codigo_hash REGEXP '^[0-9a-f]{64}$')
                                       AND (token_hash IS NULL OR token_hash REGEXP '^[0-9a-f]{64}$')),
    CONSTRAINT ck_terminal_codigo   CHECK ((codigo_hash IS NULL) = (codigo_expira_em IS NULL)),
    CONSTRAINT ck_terminal_pareado  CHECK ((pareado_em IS NULL) = (token_hash IS NULL)),
    CONSTRAINT ck_terminal_revogado CHECK ((revogado_em IS NULL) = (revogado_por IS NULL))
) ENGINE=InnoDB COMMENT='Computadores registrados para abrir caixa (a revogação não apaga a linha)';

DELIMITER $$

-- Terminais do PDV: código gerado, pareado e revogado. Nunca o código nem o token.
DROP TRIGGER IF EXISTS tg_aud_terminal_novo$$
CREATE TRIGGER tg_aud_terminal_novo AFTER INSERT ON terminal_pdv
FOR EACH ROW
BEGIN
    CALL sp_auditar('SISTEMA', 'TERMINAL_CRIADO', 'terminal_pdv', NEW.id, NULL,
        JSON_OBJECT('nome', NEW.nome, 'caixa_id', NEW.caixa_id), NEW.criado_por);
END$$

DROP TRIGGER IF EXISTS tg_aud_terminal$$
CREATE TRIGGER tg_aud_terminal AFTER UPDATE ON terminal_pdv
FOR EACH ROW
BEGIN
    IF OLD.pareado_em IS NULL AND NEW.pareado_em IS NOT NULL THEN
        CALL sp_auditar('SISTEMA', 'TERMINAL_PAREADO', 'terminal_pdv', NEW.id, NULL,
            JSON_OBJECT('nome', NEW.nome), NULL);
    END IF;
    IF OLD.revogado_em IS NULL AND NEW.revogado_em IS NOT NULL THEN
        CALL sp_auditar('SISTEMA', 'TERMINAL_REVOGADO', 'terminal_pdv', NEW.id, NULL,
            JSON_OBJECT('nome', NEW.nome, 'estava_pareado', OLD.pareado_em IS NOT NULL), NEW.revogado_por);
    END IF;
END$$

DELIMITER ;

INSERT IGNORE INTO atualizacao_banco (arquivo) VALUES ('2026-12-21_pdv_terminais_e_chaves.sql');
SELECT 'Pronto: chaves de idempotência e terminais do PDV.' AS resultado;
