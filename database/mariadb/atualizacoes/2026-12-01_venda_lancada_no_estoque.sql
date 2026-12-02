-- =====================================================================
-- GerentAll: venda lançada à mão no estoque
-- - movimentação VENDA deixa de exigir venda_id (baixa sem cupom do caixa)
-- - DEVOLUCAO_CLIENTE continua exigindo a venda de origem
--
-- Para bancos criados ANTES desta versão (rode depois da 2026-11-28e).
-- Banco novo já nasce assim. Como root:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-01_venda_lancada_no_estoque.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

ALTER TABLE movimentacao_estoque
    DROP CONSTRAINT IF EXISTS ck_mov_referencias,
    ADD CONSTRAINT ck_mov_referencias CHECK (CASE tipo
        WHEN 'DEVOLUCAO_CLIENTE'    THEN venda_id IS NOT NULL
        WHEN 'DEVOLUCAO_FORNECEDOR' THEN nota_entrada_id IS NOT NULL
        WHEN 'AVARIA'               THEN COALESCE(CHAR_LENGTH(TRIM(motivo)), 0) > 0
        WHEN 'AJUSTE'               THEN COALESCE(CHAR_LENGTH(TRIM(motivo)), 0) > 0
        ELSE TRUE END);

SELECT 'Pronto: venda lançada no estoque.' AS resultado;
