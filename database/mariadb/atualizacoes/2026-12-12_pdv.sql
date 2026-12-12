-- =====================================================================
-- GerentAll: PDV (frente de caixa)
-- - venda.cliente_id: o cliente identificado no caixa (pelo código ou CPF),
--   para o desconto dele. Apagar o cliente deixa a venda sem ele.
-- - garante o "Caixa 1" (a API também cria, se faltar)
--
-- Para bancos criados ANTES desta versão (rode depois da 2026-12-11).
-- Banco novo já nasce assim. Como root:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-12_pdv.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

ALTER TABLE venda
    ADD COLUMN IF NOT EXISTS cliente_id UUID NULL COMMENT 'Cliente identificado no caixa (opcional)' AFTER usuario_id,
    ADD KEY IF NOT EXISTS ix_venda_cliente (cliente_id);

ALTER TABLE venda DROP FOREIGN KEY IF EXISTS fk_venda_cliente;
ALTER TABLE venda
    ADD CONSTRAINT fk_venda_cliente FOREIGN KEY (cliente_id) REFERENCES cliente (id) ON DELETE SET NULL;

INSERT IGNORE INTO caixa (nome) VALUES ('Caixa 1');

SELECT 'Pronto: PDV (cliente na venda e o Caixa 1).' AS resultado;
