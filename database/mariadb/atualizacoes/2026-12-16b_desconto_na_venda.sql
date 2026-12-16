-- =====================================================================
-- GerentAll: Desconto na venda toda (Ctrl+D no caixa)
-- - venda.desconto_na_venda: o desconto dado na venda toda (já dentro de desconto)
-- - venda.desconto_autorizado_por: o gerente que autorizou
--
-- Para bancos criados ANTES desta versão (rode depois da 2026-12-16):
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-16b_desconto_na_venda.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

ALTER TABLE venda
    ADD COLUMN IF NOT EXISTS desconto_na_venda DECIMAL(12,2) NOT NULL DEFAULT 0
        COMMENT 'Desconto na venda toda (Ctrl+D), já dentro de desconto' AFTER desconto,
    ADD COLUMN IF NOT EXISTS desconto_autorizado_por UUID NULL
        COMMENT 'Gerente ou Admin que autorizou o desconto na venda toda' AFTER desconto_na_venda;

-- FK e CHECK só se ainda não existem (rodar de novo não dá erro).
SET @tem := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
             WHERE CONSTRAINT_SCHEMA = DATABASE() AND TABLE_NAME = 'venda' AND CONSTRAINT_NAME = 'fk_venda_autorizou');
SET @sql := IF(@tem = 0,
    'ALTER TABLE venda ADD CONSTRAINT fk_venda_autorizou FOREIGN KEY (desconto_autorizado_por) REFERENCES usuario (id)',
    'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;

SET @tem := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
             WHERE CONSTRAINT_SCHEMA = DATABASE() AND TABLE_NAME = 'venda' AND CONSTRAINT_NAME = 'ck_venda_desconto_na_venda');
SET @sql := IF(@tem = 0,
    'ALTER TABLE venda ADD CONSTRAINT ck_venda_desconto_na_venda CHECK (desconto_na_venda >= 0 AND desconto_na_venda <= desconto AND (desconto_na_venda = 0 OR desconto_autorizado_por IS NOT NULL))',
    'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;

CREATE TABLE IF NOT EXISTS atualizacao_banco (
    arquivo      VARCHAR(120) NOT NULL PRIMARY KEY,
    aplicada_em  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

INSERT IGNORE INTO atualizacao_banco (arquivo) VALUES ('2026-12-16b_desconto_na_venda.sql');

SELECT 'Pronto: desconto na venda toda.' AS resultado;
