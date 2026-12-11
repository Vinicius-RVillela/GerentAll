-- =====================================================================
-- GerentAll: dados fiscais do produto e da loja, para a NFC-e
-- - produto: NCM, CEST, origem, como o ICMS e o PIS/Cofins são tratados
--   e a alíquota de ICMS (só para loja fora do Simples). Tudo pode ficar
--   vazio: o programa avisa o que falta para emitir a nota
-- - loja_config: inscrição estadual, endereço campo a campo e a NFC-e
--   (ambiente, série e o CSC que a SEFAZ dá no credenciamento)
-- - o histórico do produto passa a registrar as mudanças fiscais
--
-- Para bancos criados ANTES desta versão (rode depois da 2026-12-09).
-- Banco novo já nasce assim. Como root:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-11_dados_fiscais.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

ALTER TABLE produto
    ADD COLUMN IF NOT EXISTS ncm CHAR(8) NULL
        COMMENT 'Nomenclatura Comum do Mercosul, 8 números' AFTER perda_percentual,
    ADD COLUMN IF NOT EXISTS cest CHAR(7) NULL
        COMMENT 'Código da substituição tributária, 7 números' AFTER ncm,
    ADD COLUMN IF NOT EXISTS origem TINYINT UNSIGNED NOT NULL DEFAULT 0
        COMMENT 'Origem da mercadoria (0 = nacional ... 8)' AFTER cest,
    ADD COLUMN IF NOT EXISTS tributacao_icms VARCHAR(25) NOT NULL DEFAULT 'Tributado'
        COMMENT 'Tributado, SubstituicaoTributaria ou Isento' AFTER origem,
    ADD COLUMN IF NOT EXISTS aliquota_icms DECIMAL(5,2) NULL
        COMMENT 'Só para loja fora do Simples, no ICMS tributado' AFTER tributacao_icms,
    ADD COLUMN IF NOT EXISTS tributacao_pis_cofins VARCHAR(15) NOT NULL DEFAULT 'Normal'
        COMMENT 'Normal, Monofasico ou AliquotaZero' AFTER aliquota_icms;

ALTER TABLE produto
    DROP CONSTRAINT IF EXISTS ck_produto_ncm,
    DROP CONSTRAINT IF EXISTS ck_produto_cest,
    DROP CONSTRAINT IF EXISTS ck_produto_origem,
    DROP CONSTRAINT IF EXISTS ck_produto_icms,
    DROP CONSTRAINT IF EXISTS ck_produto_aliquota_icms,
    DROP CONSTRAINT IF EXISTS ck_produto_pis_cofins;
ALTER TABLE produto
    ADD CONSTRAINT ck_produto_ncm    CHECK (ncm IS NULL OR (ncm REGEXP '^[0-9]{8}$' AND ncm <> '00000000')),
    ADD CONSTRAINT ck_produto_cest   CHECK (cest IS NULL OR cest REGEXP '^[0-9]{7}$'),
    ADD CONSTRAINT ck_produto_origem CHECK (origem <= 8),
    ADD CONSTRAINT ck_produto_icms   CHECK (tributacao_icms IN ('Tributado','SubstituicaoTributaria','Isento')),
    ADD CONSTRAINT ck_produto_aliquota_icms CHECK (aliquota_icms IS NULL
        OR (tributacao_icms = 'Tributado' AND aliquota_icms > 0 AND aliquota_icms <= 40)),
    ADD CONSTRAINT ck_produto_pis_cofins CHECK (tributacao_pis_cofins IN ('Normal','Monofasico','AliquotaZero'));

ALTER TABLE loja_config
    ADD COLUMN IF NOT EXISTS inscricao_estadual VARCHAR(14) NULL COMMENT 'Só números' AFTER regime,
    ADD COLUMN IF NOT EXISTS cep CHAR(8) NULL AFTER inscricao_estadual,
    ADD COLUMN IF NOT EXISTS logradouro VARCHAR(150) NULL AFTER cep,
    ADD COLUMN IF NOT EXISTS numero VARCHAR(10) NULL COMMENT 'S/N quando não tem número' AFTER logradouro,
    ADD COLUMN IF NOT EXISTS complemento VARCHAR(60) NULL AFTER numero,
    ADD COLUMN IF NOT EXISTS bairro VARCHAR(80) NULL AFTER complemento,
    ADD COLUMN IF NOT EXISTS nfce_ambiente VARCHAR(12) NOT NULL DEFAULT 'Homologacao'
        COMMENT 'Homologacao (teste) ou Producao' AFTER bairro,
    ADD COLUMN IF NOT EXISTS nfce_serie SMALLINT UNSIGNED NOT NULL DEFAULT 1 AFTER nfce_ambiente,
    ADD COLUMN IF NOT EXISTS nfce_csc_id VARCHAR(6) NULL COMMENT 'Identificador do CSC' AFTER nfce_serie,
    ADD COLUMN IF NOT EXISTS nfce_csc VARCHAR(36) NULL
        COMMENT 'Código de segurança do contribuinte: segredo da loja, a API não devolve' AFTER nfce_csc_id;

ALTER TABLE loja_config
    DROP CONSTRAINT IF EXISTS ck_loja_config_ie,
    DROP CONSTRAINT IF EXISTS ck_loja_config_cep,
    DROP CONSTRAINT IF EXISTS ck_loja_config_nfce;
ALTER TABLE loja_config
    ADD CONSTRAINT ck_loja_config_ie   CHECK (inscricao_estadual IS NULL OR inscricao_estadual REGEXP '^[0-9]{2,14}$'),
    ADD CONSTRAINT ck_loja_config_cep  CHECK (cep IS NULL OR cep REGEXP '^[0-9]{8}$'),
    ADD CONSTRAINT ck_loja_config_nfce CHECK (nfce_ambiente IN ('Homologacao','Producao') AND nfce_serie <= 889
        AND (nfce_csc_id IS NULL OR nfce_csc_id REGEXP '^[0-9]{1,6}$')
        AND (nfce_csc IS NULL OR nfce_csc_id IS NOT NULL));

-- Histórico do produto: o mesmo de antes, mais os campos fiscais.
DROP TRIGGER IF EXISTS tg_produto_historico;
DELIMITER $$
CREATE TRIGGER tg_produto_historico AFTER UPDATE ON produto
FOR EACH ROW
BEGIN
    IF NOT (OLD.nome <=> NEW.nome) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'nome', OLD.nome, NEW.nome, @usuario_id);
    END IF;
    IF NOT (OLD.preco_custo <=> NEW.preco_custo) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'preco_custo', OLD.preco_custo, NEW.preco_custo, @usuario_id);
    END IF;
    IF NOT (OLD.preco_venda <=> NEW.preco_venda) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'preco_venda', OLD.preco_venda, NEW.preco_venda, @usuario_id);
    END IF;
    IF NOT (OLD.codigo_barras <=> NEW.codigo_barras) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'codigo_barras', OLD.codigo_barras, NEW.codigo_barras, @usuario_id);
    END IF;
    IF NOT (OLD.estoque_minimo <=> NEW.estoque_minimo) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'estoque_minimo', OLD.estoque_minimo, NEW.estoque_minimo, @usuario_id);
    END IF;
    IF NOT (OLD.unidade_id <=> NEW.unidade_id) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'unidade_id', OLD.unidade_id, NEW.unidade_id, @usuario_id);
    END IF;
    IF NOT (OLD.categoria_id <=> NEW.categoria_id) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'categoria_id', OLD.categoria_id, NEW.categoria_id, @usuario_id);
    END IF;
    IF NOT (OLD.fornecedor_id <=> NEW.fornecedor_id) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'fornecedor_id', OLD.fornecedor_id, NEW.fornecedor_id, @usuario_id);
    END IF;
    IF NOT (OLD.ativo <=> NEW.ativo) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'ativo', OLD.ativo, NEW.ativo, @usuario_id);
    END IF;
    IF NOT (OLD.ncm <=> NEW.ncm) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'ncm', OLD.ncm, NEW.ncm, @usuario_id);
    END IF;
    IF NOT (OLD.cest <=> NEW.cest) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'cest', OLD.cest, NEW.cest, @usuario_id);
    END IF;
    IF NOT (OLD.origem <=> NEW.origem) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'origem', OLD.origem, NEW.origem, @usuario_id);
    END IF;
    IF NOT (OLD.tributacao_icms <=> NEW.tributacao_icms) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'tributacao_icms', OLD.tributacao_icms, NEW.tributacao_icms, @usuario_id);
    END IF;
    IF NOT (OLD.aliquota_icms <=> NEW.aliquota_icms) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'aliquota_icms', OLD.aliquota_icms, NEW.aliquota_icms, @usuario_id);
    END IF;
    IF NOT (OLD.tributacao_pis_cofins <=> NEW.tributacao_pis_cofins) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'tributacao_pis_cofins', OLD.tributacao_pis_cofins, NEW.tributacao_pis_cofins, @usuario_id);
    END IF;
END$$
DELIMITER ;

SELECT 'Pronto: dados fiscais do produto e da loja.' AS resultado;
