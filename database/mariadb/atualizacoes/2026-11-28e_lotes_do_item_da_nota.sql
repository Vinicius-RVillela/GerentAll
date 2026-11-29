-- =====================================================================
-- GerentAll: lotes de cada item da NF-e
-- - item que veio em mais de um lote (rastro) guarda a quantidade de cada
--   lote, para a entrada no estoque quando a mercadoria chegar depois
-- - índice para achar o produto da nota anterior pelo código do fornecedor
--
-- Para bancos criados ANTES desta versão (rode depois da 2026-11-28d).
-- Banco novo já nasce assim. Como root, a partir da pasta do projeto:
--   mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-11-28e_lotes_do_item_da_nota.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

CREATE TABLE IF NOT EXISTS nota_entrada_item_lote (
    id                    BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    nota_entrada_item_id  BIGINT UNSIGNED NOT NULL,
    lote_codigo           VARCHAR(40)     NULL COMMENT 'nLote do XML',
    quantidade            DECIMAL(12,3)   NOT NULL COMMENT 'qLote, na unidade do fornecedor',
    validade              DATE            NULL COMMENT 'dVal do XML',
    PRIMARY KEY (id),
    KEY ix_item_lote_item (nota_entrada_item_id),
    CONSTRAINT fk_item_lote_item FOREIGN KEY (nota_entrada_item_id) REFERENCES nota_entrada_item (id) ON DELETE CASCADE,
    CONSTRAINT ck_item_lote_qtd  CHECK (quantidade > 0)
) ENGINE=InnoDB;

ALTER TABLE nota_entrada_item
    ADD INDEX IF NOT EXISTS ix_nota_item_codigo (codigo_fornecedor, produto_id) COMMENT 'Sugestão do produto pela nota anterior';

SELECT 'Pronto: lotes dos itens da nota.' AS resultado;
