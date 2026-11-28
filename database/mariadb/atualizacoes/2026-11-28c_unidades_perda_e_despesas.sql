-- =====================================================================
-- GerentAll: unidades litro e fardo, perda do produto e despesas da loja
-- (imposto sobre a venda, taxa de cartão e despesas fixas) para o
-- cálculo de lucro líquido.
--
-- Para bancos criados ANTES desta versão (rode depois da 2026-11-28b).
-- Banco novo já nasce assim. Precisa de root:
--   mysql -h 127.0.0.1 -u root -p gerentall < /home/villela/projetos/My_Gerent_App/database/mariadb/atualizacoes/2026-11-28c_unidades_perda_e_despesas.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

INSERT IGNORE INTO unidade (id, sigla, descricao, aceita_fracao) VALUES
    (4, 'L',  'Litro', TRUE),
    (5, 'FD', 'Fardo', FALSE);

ALTER TABLE produto
    ADD COLUMN IF NOT EXISTS perda_percentual DECIMAL(5,2) NOT NULL DEFAULT 0
        COMMENT 'Quanto costuma estragar ou quebrar, em %' AFTER estoque_minimo,
    DROP CONSTRAINT IF EXISTS ck_produto_perda;
ALTER TABLE produto
    ADD CONSTRAINT ck_produto_perda CHECK (perda_percentual >= 0 AND perda_percentual < 100);

ALTER TABLE loja_config
    ADD COLUMN IF NOT EXISTS imposto_venda_percentual DECIMAL(5,2) NOT NULL DEFAULT 0
        COMMENT 'Imposto sobre a venda (ex.: alíquota efetiva do DAS)' AFTER regime,
    ADD COLUMN IF NOT EXISTS taxa_cartao_percentual DECIMAL(5,2) NOT NULL DEFAULT 0
        COMMENT 'Taxa média das maquininhas' AFTER imposto_venda_percentual,
    ADD COLUMN IF NOT EXISTS despesas_fixas_percentual DECIMAL(5,2) NOT NULL DEFAULT 0
        COMMENT 'Aluguel, salários, luz... em % do faturamento' AFTER taxa_cartao_percentual,
    DROP CONSTRAINT IF EXISTS ck_loja_config_despesas;
ALTER TABLE loja_config
    ADD CONSTRAINT ck_loja_config_despesas CHECK (imposto_venda_percentual >= 0 AND taxa_cartao_percentual >= 0
        AND despesas_fixas_percentual >= 0
        AND imposto_venda_percentual + taxa_cartao_percentual + despesas_fixas_percentual < 100);

SELECT 'Pronto: litro, fardo, perda e despesas da loja.' AS resultado;
