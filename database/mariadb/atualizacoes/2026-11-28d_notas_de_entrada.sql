-- =====================================================================
-- GerentAll: importação da NF-e
-- - chave de acesso com letras (CNPJ alfanumérico, a partir de 07/2026)
-- - unidade, fator de conversão e custo na unidade da loja em cada item
--
-- Para bancos criados ANTES desta versão (rode depois da 2026-11-28c).
-- Banco novo já nasce assim. Precisa de root:
--   mysql -h 127.0.0.1 -u root -p gerentall < /home/villela/projetos/My_Gerent_App/database/mariadb/atualizacoes/2026-11-28d_notas_de_entrada.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

ALTER TABLE nota_entrada
    MODIFY COLUMN chave_acesso CHAR(44) NOT NULL
        COMMENT 'Os 44 caracteres da NF-e (o CNPJ pode ter letras): impede importar duas vezes',
    DROP CONSTRAINT IF EXISTS ck_nota_chave;
ALTER TABLE nota_entrada
    ADD CONSTRAINT ck_nota_chave CHECK (BINARY chave_acesso REGEXP '^[0-9]{6}[0-9A-Z]{14}[0-9]{24}$');

ALTER TABLE nota_entrada_item
    ADD COLUMN IF NOT EXISTS unidade_comercial VARCHAR(6) NULL COMMENT 'uCom do XML (CX, UN, FD...)' AFTER gtin,
    ADD COLUMN IF NOT EXISTS fator_conversao DECIMAL(12,4) NOT NULL DEFAULT 1
        COMMENT 'Quantas unidades da loja vêm em 1 do fornecedor' AFTER valor_unitario,
    ADD COLUMN IF NOT EXISTS custo_unitario_loja DECIMAL(14,4) NULL
        COMMENT 'Custo de 1 unidade da loja, com frete, IPI e ST, menos desconto' AFTER fator_conversao,
    DROP CONSTRAINT IF EXISTS ck_nota_item_fator;
ALTER TABLE nota_entrada_item
    ADD CONSTRAINT ck_nota_item_fator CHECK (fator_conversao > 0);

SELECT 'Pronto: notas de entrada.' AS resultado;
