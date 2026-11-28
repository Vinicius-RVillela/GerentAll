-- =====================================================================
-- GerentAll: dados fiscais do fornecedor e endereço fiscal da loja
--
-- Para bancos criados ANTES de 28/11/2026. Banco novo já nasce assim
-- pelo 01_estrutura.sql: não precisa rodar este.
--
-- Precisa de um usuário com ALTER (root). O gerentall_app não tem.
--   mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-11-28_fornecedor_fiscal.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

-- ---------------------------------------------------------------------
-- Loja: UF, município e regime (o resumo fiscal do fornecedor usa)
-- ---------------------------------------------------------------------
ALTER TABLE loja_config
    ADD COLUMN IF NOT EXISTS uf               CHAR(2)     NULL AFTER endereco,
    ADD COLUMN IF NOT EXISTS municipio        VARCHAR(60) NULL AFTER uf,
    ADD COLUMN IF NOT EXISTS codigo_municipio CHAR(7)     NULL COMMENT 'Código IBGE' AFTER municipio,
    ADD COLUMN IF NOT EXISTS regime           VARCHAR(20) NULL COMMENT 'Mei, SimplesNacional, LucroPresumido, LucroReal' AFTER codigo_municipio,
    DROP CONSTRAINT IF EXISTS ck_loja_config_cnpj,
    DROP CONSTRAINT IF EXISTS ck_loja_config_regime;

ALTER TABLE loja_config
    ADD CONSTRAINT ck_loja_config_cnpj CHECK (cnpj IS NULL OR BINARY cnpj REGEXP '^[0-9A-Z]{12}[0-9]{2}$'),
    ADD CONSTRAINT ck_loja_config_regime CHECK (regime IS NULL OR regime IN ('Mei','SimplesNacional','LucroPresumido','LucroReal'));

-- ---------------------------------------------------------------------
-- Fornecedor: tipo, CPF, CNPJ alfanumérico, situação e dados fiscais
-- ---------------------------------------------------------------------
ALTER TABLE fornecedor
    DROP CONSTRAINT IF EXISTS ck_fornecedor_cnpj,
    DROP CONSTRAINT IF EXISTS ck_fornecedor_cpf,
    DROP CONSTRAINT IF EXISTS ck_fornecedor_tipo,
    DROP CONSTRAINT IF EXISTS ck_fornecedor_documento,
    DROP CONSTRAINT IF EXISTS ck_fornecedor_situacao,
    DROP CONSTRAINT IF EXISTS ck_fornecedor_regime,
    DROP CONSTRAINT IF EXISTS ck_fornecedor_contribuinte,
    DROP CONSTRAINT IF EXISTS ck_fornecedor_fornecimento,
    DROP CONSTRAINT IF EXISTS ck_fornecedor_aliquotas;

ALTER TABLE fornecedor
    ADD COLUMN IF NOT EXISTS tipo VARCHAR(20) NOT NULL DEFAULT 'Empresa' COMMENT 'Empresa, Mei ou PessoaFisica' AFTER id,
    MODIFY COLUMN cnpj CHAR(14) NULL COMMENT 'Empresa e MEI. Sem pontos; pode ter letras (CNPJ alfanumérico)',
    ADD COLUMN IF NOT EXISTS cpf CHAR(11) NULL COMMENT 'Pessoa física. Só os números' AFTER cnpj,
    ADD COLUMN IF NOT EXISTS situacao_cadastral     VARCHAR(10)   NULL COMMENT 'Na Receita: Ativa, Suspensa, Inapta, Baixada, Nula' AFTER ativo,
    ADD COLUMN IF NOT EXISTS situacao_consultada_em DATE          NULL AFTER situacao_cadastral,
    ADD COLUMN IF NOT EXISTS regime                 VARCHAR(20)   NULL COMMENT 'Mei, SimplesNacional, LucroPresumido, LucroReal' AFTER situacao_consultada_em,
    ADD COLUMN IF NOT EXISTS contribuinte_icms      TINYINT UNSIGNED NULL COMMENT 'indIEDest da NF-e: 1 contribuinte, 2 isento, 9 não contribuinte' AFTER regime,
    ADD COLUMN IF NOT EXISTS inscricao_estadual     VARCHAR(14)   NULL AFTER contribuinte_icms,
    ADD COLUMN IF NOT EXISTS inscricao_municipal    VARCHAR(20)   NULL AFTER inscricao_estadual,
    ADD COLUMN IF NOT EXISTS uf                     CHAR(2)       NULL AFTER inscricao_municipal,
    ADD COLUMN IF NOT EXISTS municipio              VARCHAR(60)   NULL AFTER uf,
    ADD COLUMN IF NOT EXISTS codigo_municipio       CHAR(7)       NULL COMMENT 'Código IBGE' AFTER municipio,
    ADD COLUMN IF NOT EXISTS fornecimento           VARCHAR(12)   NOT NULL DEFAULT 'Mercadorias' COMMENT 'Mercadorias, Servicos ou Ambos' AFTER codigo_municipio,
    ADD COLUMN IF NOT EXISTS aliquota_credito_icms  DECIMAL(5,2)  NULL COMMENT 'Simples: % de crédito informado na nota (LC 123, art. 23)' AFTER fornecimento,
    ADD COLUMN IF NOT EXISTS ibs_cbs_regime_regular BOOLEAN       NOT NULL DEFAULT FALSE COMMENT 'Simples que recolhe IBS/CBS por fora' AFTER aliquota_credito_icms,
    ADD COLUMN IF NOT EXISTS codigo_servico         VARCHAR(5)    NULL COMMENT 'Item da lista da LC 116, ex.: 7.10' AFTER ibs_cbs_regime_regular,
    ADD COLUMN IF NOT EXISTS aliquota_iss           DECIMAL(5,2)  NULL AFTER codigo_servico,
    ADD COLUMN IF NOT EXISTS retem_ir               BOOLEAN       NOT NULL DEFAULT FALSE AFTER aliquota_iss,
    ADD COLUMN IF NOT EXISTS retem_csrf             BOOLEAN       NOT NULL DEFAULT FALSE AFTER retem_ir,
    ADD COLUMN IF NOT EXISTS retem_inss             BOOLEAN       NOT NULL DEFAULT FALSE AFTER retem_csrf,
    ADD UNIQUE KEY IF NOT EXISTS uq_fornecedor_cpf (cpf);

ALTER TABLE fornecedor
    ADD CONSTRAINT ck_fornecedor_tipo CHECK (tipo IN ('Empresa','Mei','PessoaFisica')),
    ADD CONSTRAINT ck_fornecedor_documento CHECK (
        (tipo = 'PessoaFisica' AND cpf IS NOT NULL AND cnpj IS NULL)
        OR (tipo <> 'PessoaFisica' AND cnpj IS NOT NULL AND cpf IS NULL)),
    ADD CONSTRAINT ck_fornecedor_cnpj CHECK (cnpj IS NULL OR BINARY cnpj REGEXP '^[0-9A-Z]{12}[0-9]{2}$'),
    ADD CONSTRAINT ck_fornecedor_cpf CHECK (cpf IS NULL OR cpf REGEXP '^[0-9]{11}$'),
    ADD CONSTRAINT ck_fornecedor_situacao CHECK (situacao_cadastral IS NULL
        OR situacao_cadastral IN ('Ativa','Suspensa','Inapta','Baixada','Nula')),
    ADD CONSTRAINT ck_fornecedor_regime CHECK (regime IS NULL
        OR regime IN ('Mei','SimplesNacional','LucroPresumido','LucroReal')),
    ADD CONSTRAINT ck_fornecedor_contribuinte CHECK (contribuinte_icms IS NULL OR contribuinte_icms IN (1, 2, 9)),
    ADD CONSTRAINT ck_fornecedor_fornecimento CHECK (fornecimento IN ('Mercadorias','Servicos','Ambos')),
    ADD CONSTRAINT ck_fornecedor_aliquotas CHECK (
        (aliquota_credito_icms IS NULL OR aliquota_credito_icms BETWEEN 0 AND 18)
        AND (aliquota_iss IS NULL OR aliquota_iss BETWEEN 0 AND 5));

SELECT 'Pronto: fornecedor e loja_config atualizados.' AS resultado;
