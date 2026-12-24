-- =====================================================================
-- GerentAll — banco de dados (MariaDB 10.11+; usa UUID nativo, SEQUENCE e coluna PERSISTENT,
-- que o MySQL não tem)
-- ESTRUTURA: tabelas, regras, triggers, funções e views. O instalador (Linux e Windows) roda este
-- arquivo sozinho; os dados de exemplo ficam em 02_dados_exemplo.sql, só no repositório.
--
-- Para rodar à mão:
--   mariadb -h 127.0.0.1 -u root -p < 01_estrutura.sql      (no Windows: mariadb.exe, na pasta bin do MariaDB)
-- No DBeaver: abra o arquivo e use "Executar script" (Alt+X).
--
-- ATENÇÃO: a primeira linha APAGA o banco gerentall inteiro e cria de novo.
-- Rode só para criar do zero, nunca num banco com dados reais.
--
-- Ideias principais do modelo:
--   1. O ESTOQUE não é um número editável. O saldo é a SOMA das
--      movimentações (livro-razão). Toda mudança deixa rastro: quem, quando, por quê.
--   2. Movimentações nunca são alteradas nem apagadas: errou, lança um AJUSTE.
--   3. Datas e horas em UTC. A tela converte para o horário de Brasília.
--   4. Os ids das entidades são UUID (o C# usa Guid). Tabelas de "linhas"
--      (itens, logs, movimentações) usam número sequencial (BIGINT).
-- =====================================================================

DROP DATABASE IF EXISTS gerentall;
CREATE DATABASE gerentall CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE gerentall;

-- =====================================================================
-- 1. CONFIGURAÇÃO E TABELAS DE APOIO
-- =====================================================================

-- Uma linha só (id = 1): dados da loja e parâmetros dos alertas e relatórios.
CREATE TABLE loja_config (
    id                    TINYINT UNSIGNED NOT NULL DEFAULT 1,
    nome_loja             VARCHAR(120)     NOT NULL,
    cnpj                  CHAR(14)         NULL,
    telefone              VARCHAR(20)      NULL,
    endereco              VARCHAR(200)     NULL,
    uf                    CHAR(2)          NULL,
    municipio             VARCHAR(60)      NULL,
    codigo_municipio      CHAR(7)          NULL COMMENT 'Código IBGE',
    regime                VARCHAR(20)      NULL COMMENT 'Mei, SimplesNacional, LucroPresumido, LucroReal',
    inscricao_estadual    VARCHAR(14)      NULL COMMENT 'Só números',
    cep                   CHAR(8)          NULL,
    logradouro            VARCHAR(150)     NULL,
    numero                VARCHAR(10)      NULL COMMENT 'S/N quando não tem número',
    complemento           VARCHAR(60)      NULL,
    bairro                VARCHAR(80)      NULL,
    nfce_ambiente         VARCHAR(12)      NOT NULL DEFAULT 'Homologacao' COMMENT 'Homologacao (teste) ou Producao',
    nfce_serie            SMALLINT UNSIGNED NOT NULL DEFAULT 1,
    nfce_csc_id           VARCHAR(6)       NULL COMMENT 'Identificador do CSC',
    nfce_csc              VARCHAR(36)      NULL COMMENT 'Código de segurança do contribuinte: segredo da loja, a API não devolve',
    imposto_venda_percentual  DECIMAL(5,2) NOT NULL DEFAULT 0 COMMENT 'Imposto sobre a venda (ex.: alíquota efetiva do DAS)',
    taxa_cartao_percentual    DECIMAL(5,2) NOT NULL DEFAULT 0 COMMENT 'Taxa média das maquininhas',
    despesas_fixas_percentual DECIMAL(5,2) NOT NULL DEFAULT 0 COMMENT 'Aluguel, salários, luz... em % do faturamento',
    dias_alerta_validade  SMALLINT UNSIGNED NOT NULL DEFAULT 7,
    dias_relatorio_abc    SMALLINT UNSIGNED NOT NULL DEFAULT 90,
    ramo                  VARCHAR(25)      NOT NULL DEFAULT 'Mercado' COMMENT 'Ramo do negócio: define os módulos ligados por padrão',
    tolerancia_diferenca_caixa DECIMAL(8,2) NOT NULL DEFAULT 2.00 COMMENT 'Diferença na gaveta aceita sem justificativa (R$)',
    multa_atraso_pct      DECIMAL(4,2)     NOT NULL DEFAULT 2.00 COMMENT 'Multa única sobre o fiado pago em atraso (máx. 2%, CDC art. 52 §1º)',
    juros_mes_pct         DECIMAL(4,2)     NOT NULL DEFAULT 1.00 COMMENT 'Juros ao mês sobre o fiado pago em atraso, proporcionais aos dias (máx. 1%)',
    dias_tolerancia_fiado SMALLINT UNSIGNED NOT NULL DEFAULT 5 COMMENT 'Dias depois do vencimento até suspender o fiado do cliente',
    PRIMARY KEY (id),
    CONSTRAINT ck_loja_config_linha_unica CHECK (id = 1),
    CONSTRAINT ck_loja_config_cnpj CHECK (cnpj IS NULL OR BINARY cnpj REGEXP '^[0-9A-Z]{12}[0-9]{2}$'),
    CONSTRAINT ck_loja_config_regime CHECK (regime IS NULL OR regime IN ('Mei','SimplesNacional','LucroPresumido','LucroReal')),
    CONSTRAINT ck_loja_config_despesas CHECK (imposto_venda_percentual >= 0 AND taxa_cartao_percentual >= 0
        AND despesas_fixas_percentual >= 0
        AND imposto_venda_percentual + taxa_cartao_percentual + despesas_fixas_percentual < 100),
    CONSTRAINT ck_loja_config_ramo CHECK (ramo IN ('Mercado','Varejo','MaterialDeConstrucao','Farmacia',
        'Restaurante','Servicos','Distribuidora','Outro')),
    CONSTRAINT ck_loja_config_fiado CHECK (multa_atraso_pct BETWEEN 0 AND 2 AND juros_mes_pct BETWEEN 0 AND 1),
    CONSTRAINT ck_loja_config_tolerancia CHECK (tolerancia_diferenca_caixa >= 0 AND tolerancia_diferenca_caixa <= 1000),
    CONSTRAINT ck_loja_config_ie   CHECK (inscricao_estadual IS NULL OR inscricao_estadual REGEXP '^[0-9]{2,14}$'),
    CONSTRAINT ck_loja_config_cep  CHECK (cep IS NULL OR cep REGEXP '^[0-9]{8}$'),
    CONSTRAINT ck_loja_config_nfce CHECK (nfce_ambiente IN ('Homologacao','Producao') AND nfce_serie <= 889
        AND (nfce_csc_id IS NULL OR nfce_csc_id REGEXP '^[0-9]{1,6}$')
        AND (nfce_csc IS NULL OR nfce_csc_id IS NOT NULL))
) ENGINE=InnoDB COMMENT='Dados da loja e parâmetros (uma linha só)';

-- Os números são os mesmos do enum Perfil do C# (Admin=1, Gerente=2, Operador=3).
CREATE TABLE perfil (
    id         TINYINT UNSIGNED NOT NULL,
    nome       VARCHAR(20)      NOT NULL,
    descricao  VARCHAR(200)     NOT NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uq_perfil_nome (nome)
) ENGINE=InnoDB;

INSERT INTO perfil (id, nome, descricao) VALUES
    (1, 'Admin',    'Usuários, perfis, backup e configurações da loja'),
    (2, 'Gerente',  'Tudo do Operador + ajuste de estoque, notas e relatórios'),
    (3, 'Operador', 'Consulta produtos, registra vendas e avarias');

-- Os números são os mesmos do enum Unidade do C# (UN=1, KG=2, CX=3).
-- As do sistema têm id abaixo de 50 e são as mesmas do C# (Unidade.UN...);
-- as criadas pela empresa (ex.: ROLO) vão de 50 em diante.
CREATE TABLE unidade (
    id              TINYINT UNSIGNED NOT NULL,
    sigla           VARCHAR(6)       NOT NULL,
    descricao       VARCHAR(50)      NOT NULL,
    aceita_fracao   BOOLEAN          NOT NULL COMMENT '1 = pode vender 0,350 (ex.: KG); igual a casas_decimais > 0',
    casas_decimais  TINYINT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'Casas da quantidade: UN 0, M 2, KG 3',
    ativa           BOOLEAN          NOT NULL DEFAULT TRUE COMMENT 'Desativada não entra em produto novo',
    PRIMARY KEY (id),
    UNIQUE KEY uq_unidade_sigla (sigla),
    CONSTRAINT ck_unidade_sigla CHECK (BINARY sigla REGEXP '^[A-Z][A-Z0-9]{0,5}$'),
    CONSTRAINT ck_unidade_casas CHECK (casas_decimais <= 3 AND aceita_fracao = (casas_decimais > 0))
) ENGINE=InnoDB;

INSERT INTO unidade (id, sigla, descricao, aceita_fracao, casas_decimais) VALUES
    (1,  'UN',  'Unidade',        FALSE, 0),
    (2,  'KG',  'Quilograma',     TRUE,  3),
    (3,  'CX',  'Caixa',          FALSE, 0),
    (4,  'L',   'Litro',          TRUE,  3),
    (5,  'FD',  'Fardo',          FALSE, 0),
    (6,  'M',   'Metro',          TRUE,  2),
    (7,  'M2',  'Metro quadrado', TRUE,  2),
    (8,  'PC',  'Peça',           FALSE, 0),
    (9,  'PAR', 'Par',            FALSE, 0),
    (10, 'SC',  'Saco',           FALSE, 0),
    (11, 'H',   'Hora',           TRUE,  2);

-- =====================================================================
-- 2. USUÁRIOS E ACESSO
-- =====================================================================

CREATE TABLE usuario (
    id                 UUID             NOT NULL DEFAULT UUID(),
    nome               VARCHAR(120)     NOT NULL,
    email              VARCHAR(254)     NULL COMMENT 'Sempre minúsculo e sem espaços; o Operador pode não ter',
    codigo_pdv         SMALLINT UNSIGNED NULL COMMENT 'Código do Operador no PDV (0001 a 9999), em sequência',
    senha_hash         VARCHAR(500)     NOT NULL COMMENT 'NUNCA a senha: só o hash',
    perfil_id          TINYINT UNSIGNED NOT NULL,
    ativo              BOOLEAN          NOT NULL DEFAULT TRUE,
    criado_em          DATETIME(3)      NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    ultimo_acesso_em   DATETIME(3)      NULL,
    tentativas_falhas  TINYINT UNSIGNED NOT NULL DEFAULT 0,
    bloqueado_ate      DATETIME(3)      NULL,
    carimbo_seguranca  UUID             NOT NULL DEFAULT UUID()
                       COMMENT 'Muda ao trocar senha/perfil/ativo: derruba logins abertos',
    PRIMARY KEY (id),
    UNIQUE KEY uq_usuario_email (email),
    UNIQUE KEY uq_usuario_codigo_pdv (codigo_pdv),
    CONSTRAINT fk_usuario_perfil FOREIGN KEY (perfil_id) REFERENCES perfil (id),
    CONSTRAINT ck_usuario_nome CHECK (CHAR_LENGTH(TRIM(nome)) > 0),
    -- CAST AS BINARY: sem ele, a comparação ignora maiúsculas (collation _ci)
    -- e 'Ana@x.com' = 'ana@x.com' daria verdadeiro.
    CONSTRAINT ck_usuario_email_normalizado
        CHECK (CAST(email AS BINARY) = CAST(LOWER(TRIM(email)) AS BINARY)),
    CONSTRAINT ck_usuario_email_formato
        CHECK (email REGEXP '^[^@[:space:]]+@[^@[:space:]]+\\.[^@[:space:]]+$'),
    CONSTRAINT ck_usuario_hash CHECK (CHAR_LENGTH(senha_hash) > 0),
    -- Admin e Gerente entram com e-mail e senha; só o Operador (perfil 3) tem código do PDV.
    CONSTRAINT ck_usuario_email_ou_operador CHECK (email IS NOT NULL OR perfil_id = 3),
    CONSTRAINT ck_usuario_codigo_pdv CHECK (codigo_pdv IS NULL OR (perfil_id = 3 AND codigo_pdv BETWEEN 1 AND 9999))
) ENGINE=InnoDB;

-- Módulos que a empresa liga ou desliga. Sem linha = como era na 1.0 (tudo
-- ligado, menos Servicos e Nfce). Desligar não apaga dado nenhum: só esconde e fecha as rotas.
CREATE TABLE modulo (
    codigo        VARCHAR(20)  NOT NULL,
    ativo         BOOLEAN      NOT NULL,
    alterado_por  UUID         NULL,
    alterado_em   DATETIME(3)  NULL,
    PRIMARY KEY (codigo),
    CONSTRAINT fk_modulo_usuario FOREIGN KEY (alterado_por) REFERENCES usuario (id),
    CONSTRAINT ck_modulo_codigo CHECK (codigo IN ('ValidadeLote','Balanca','NfeEntrada','Coletor','Pdv','Fiado','Servicos','Nfce'))
) ENGINE=InnoDB;

-- Toda tentativa de login (certa ou errada). Serve para auditoria e para
-- perceber alguém "chutando" senhas.
CREATE TABLE log_acesso (
    id               BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    email_informado  VARCHAR(254)    NOT NULL,
    usuario_id       UUID            NULL COMMENT 'NULL quando o e-mail não existe',
    sucesso          BOOLEAN         NOT NULL,
    ip               VARCHAR(45)     NULL COMMENT '45 cabe um IPv6',
    ocorrido_em      DATETIME(3)     NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (id),
    KEY ix_log_acesso_email (email_informado, ocorrido_em),
    CONSTRAINT fk_log_acesso_usuario FOREIGN KEY (usuario_id)
        REFERENCES usuario (id) ON DELETE SET NULL
) ENGINE=InnoDB;

-- =====================================================================
-- 3. CADASTROS
-- =====================================================================

CREATE TABLE categoria (
    id     UUID         NOT NULL DEFAULT UUID(),
    nome   VARCHAR(80)  NOT NULL,
    ativo  BOOLEAN      NOT NULL DEFAULT TRUE,
    PRIMARY KEY (id),
    UNIQUE KEY uq_categoria_nome (nome)
) ENGINE=InnoDB;

CREATE TABLE fornecedor (
    id                     UUID          NOT NULL DEFAULT UUID(),
    codigo                 INT UNSIGNED  NOT NULL AUTO_INCREMENT COMMENT 'Código para as pessoas: 1, 2, 3... (o id é para o sistema)',
    tipo                   VARCHAR(20)   NOT NULL DEFAULT 'Empresa' COMMENT 'Empresa, Mei ou PessoaFisica',
    cnpj                   CHAR(14)      NULL COMMENT 'Empresa e MEI. Sem pontos; pode ter letras (CNPJ alfanumérico)',
    cpf                    CHAR(11)      NULL COMMENT 'Pessoa física. Só os números',
    razao_social           VARCHAR(150)  NOT NULL,
    nome_fantasia          VARCHAR(150)  NULL,
    telefone               VARCHAR(20)   NULL,
    email                  VARCHAR(254)  NULL,
    ativo                  BOOLEAN       NOT NULL DEFAULT TRUE,
    situacao_cadastral     VARCHAR(10)   NULL COMMENT 'Na Receita: Ativa, Suspensa, Inapta, Baixada, Nula',
    situacao_consultada_em DATE          NULL,
    regime                 VARCHAR(20)   NULL COMMENT 'Mei, SimplesNacional, LucroPresumido, LucroReal',
    contribuinte_icms      TINYINT UNSIGNED NULL COMMENT 'indIEDest da NF-e: 1 contribuinte, 2 isento, 9 não contribuinte',
    inscricao_estadual     VARCHAR(14)   NULL,
    inscricao_municipal    VARCHAR(20)   NULL,
    uf                     CHAR(2)       NULL,
    municipio              VARCHAR(60)   NULL,
    codigo_municipio       CHAR(7)       NULL COMMENT 'Código IBGE',
    fornecimento           VARCHAR(12)   NOT NULL DEFAULT 'Mercadorias' COMMENT 'Mercadorias, Servicos ou Ambos',
    aliquota_credito_icms  DECIMAL(5,2)  NULL COMMENT 'Simples: % de crédito informado na nota (LC 123, art. 23)',
    ibs_cbs_regime_regular BOOLEAN       NOT NULL DEFAULT FALSE COMMENT 'Simples que recolhe IBS/CBS por fora',
    codigo_servico         VARCHAR(5)    NULL COMMENT 'Item da lista da LC 116, ex.: 7.10',
    aliquota_iss           DECIMAL(5,2)  NULL,
    retem_ir               BOOLEAN       NOT NULL DEFAULT FALSE,
    retem_csrf             BOOLEAN       NOT NULL DEFAULT FALSE,
    retem_inss             BOOLEAN       NOT NULL DEFAULT FALSE,
    criado_em              DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (id),
    UNIQUE KEY uq_fornecedor_codigo (codigo),
    UNIQUE KEY uq_fornecedor_cnpj (cnpj),
    UNIQUE KEY uq_fornecedor_cpf (cpf),
    CONSTRAINT ck_fornecedor_tipo CHECK (tipo IN ('Empresa','Mei','PessoaFisica')),
    -- Empresa e MEI têm CNPJ; pessoa física tem CPF. Nunca os dois.
    CONSTRAINT ck_fornecedor_documento CHECK (
        (tipo = 'PessoaFisica' AND cpf IS NOT NULL AND cnpj IS NULL)
        OR (tipo <> 'PessoaFisica' AND cnpj IS NOT NULL AND cpf IS NULL)),
    CONSTRAINT ck_fornecedor_cnpj CHECK (cnpj IS NULL OR BINARY cnpj REGEXP '^[0-9A-Z]{12}[0-9]{2}$'),
    CONSTRAINT ck_fornecedor_cpf CHECK (cpf IS NULL OR cpf REGEXP '^[0-9]{11}$'),
    CONSTRAINT ck_fornecedor_situacao CHECK (situacao_cadastral IS NULL
        OR situacao_cadastral IN ('Ativa','Suspensa','Inapta','Baixada','Nula')),
    CONSTRAINT ck_fornecedor_regime CHECK (regime IS NULL
        OR regime IN ('Mei','SimplesNacional','LucroPresumido','LucroReal')),
    CONSTRAINT ck_fornecedor_contribuinte CHECK (contribuinte_icms IS NULL OR contribuinte_icms IN (1, 2, 9)),
    CONSTRAINT ck_fornecedor_fornecimento CHECK (fornecimento IN ('Mercadorias','Servicos','Ambos')),
    CONSTRAINT ck_fornecedor_aliquotas CHECK (
        (aliquota_credito_icms IS NULL OR aliquota_credito_icms BETWEEN 0 AND 18)
        AND (aliquota_iss IS NULL OR aliquota_iss BETWEEN 0 AND 5))
) ENGINE=InnoDB;

-- Cliente do mercadinho. O código curto e aleatório é o que se fala no
-- balcão (e se digita no PDV); o id continua sendo a chave do sistema.
CREATE TABLE cliente (
    id                   UUID          NOT NULL DEFAULT UUID(),
    codigo               CHAR(4)       NOT NULL COMMENT 'Aleatório, sem 0/O e 1/I: K7QM. Para achar no balcão e no PDV',
    nome                 VARCHAR(150)  NOT NULL,
    cpf                  CHAR(11)      NULL COMMENT 'Opcional. Só os números',
    cep                  CHAR(8)       NOT NULL,
    logradouro           VARCHAR(150)  NOT NULL,
    numero               VARCHAR(10)   NOT NULL COMMENT 'S/N quando não tem número',
    complemento          VARCHAR(60)   NULL,
    bairro               VARCHAR(80)   NOT NULL,
    municipio            VARCHAR(60)   NOT NULL,
    uf                   CHAR(2)       NOT NULL,
    bloqueado            BOOLEAN       NOT NULL DEFAULT FALSE COMMENT 'Bloqueado por motivo financeiro',
    motivo_bloqueio      VARCHAR(200)  NULL,
    desconto_percentual  DECIMAL(5,2)  NOT NULL DEFAULT 0 COMMENT '0 = sem desconto; 10, 15, 20 ou outro',
    fiado_liberado       BOOLEAN       NOT NULL DEFAULT FALSE COMMENT 'Pode comprar no fiado (RN-3.2)',
    limite_credito       DECIMAL(12,2) NOT NULL DEFAULT 0 COMMENT 'Quanto pode dever em aberto no fiado (R$)',
    prazo_dias           SMALLINT UNSIGNED NOT NULL DEFAULT 30 COMMENT 'Vencimento do fiado = data da venda + prazo (1 a 120)',
    fiado_suspenso_em    DATETIME(3)   NULL COMMENT 'Preenchido pelo sistema quando há conta vencida além da tolerância (RN-3.13)',
    criado_em            DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (id),
    UNIQUE KEY uq_cliente_codigo (codigo),
    UNIQUE KEY uq_cliente_cpf (cpf),
    KEY ix_cliente_nome (nome),
    CONSTRAINT ck_cliente_codigo   CHECK (BINARY codigo REGEXP '^[2-9A-HJ-NP-Z]{4}$'),
    CONSTRAINT ck_cliente_nome     CHECK (CHAR_LENGTH(TRIM(nome)) > 0),
    CONSTRAINT ck_cliente_cpf      CHECK (cpf IS NULL OR cpf REGEXP '^[0-9]{11}$'),
    CONSTRAINT ck_cliente_cep      CHECK (cep REGEXP '^[0-9]{8}$'),
    CONSTRAINT ck_cliente_uf       CHECK (BINARY uf REGEXP '^[A-Z]{2}$'),
    -- Bloqueado sempre com o motivo; liberado, sem motivo.
    CONSTRAINT ck_cliente_bloqueio CHECK (IF(bloqueado,
        COALESCE(CHAR_LENGTH(TRIM(motivo_bloqueio)), 0) > 0, motivo_bloqueio IS NULL)),
    CONSTRAINT ck_cliente_desconto CHECK (desconto_percentual >= 0 AND desconto_percentual < 100),
    CONSTRAINT ck_cliente_fiado    CHECK (limite_credito >= 0 AND prazo_dias BETWEEN 1 AND 120)
) ENGINE=InnoDB;

CREATE TABLE produto (
    id              UUID             NOT NULL DEFAULT UUID(),
    codigo          INT UNSIGNED     NOT NULL AUTO_INCREMENT COMMENT 'Código interno: 1, 2, 3... (o id é para o sistema)',
    nome            VARCHAR(120)     NOT NULL,
    descricao       VARCHAR(500)     NULL,
    codigo_barras   CHAR(13)         NULL COMMENT 'EAN-13; NULL para produto sem código (ex.: pesado na hora)',
    unidade_id      TINYINT UNSIGNED NOT NULL,
    tipo            VARCHAR(10)      NOT NULL DEFAULT 'Produto' COMMENT 'Produto (tem estoque) ou Servico (vende sem estoque)',
    categoria_id    UUID             NULL,
    fornecedor_id   UUID             NULL COMMENT 'Fornecedor principal',
    preco_custo     DECIMAL(12,2)    NOT NULL DEFAULT 0,
    preco_venda     DECIMAL(12,2)    NOT NULL,
    estoque_minimo  DECIMAL(12,3)    NOT NULL DEFAULT 0,
    perda_percentual DECIMAL(5,2)    NOT NULL DEFAULT 0 COMMENT 'Quanto costuma estragar ou quebrar, em %',
    ncm             CHAR(8)          NULL COMMENT 'Nomenclatura Comum do Mercosul, 8 números',
    cest            CHAR(7)          NULL COMMENT 'Código da substituição tributária, 7 números',
    origem          TINYINT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'Origem da mercadoria (0 = nacional ... 8)',
    tributacao_icms VARCHAR(25)      NOT NULL DEFAULT 'Tributado' COMMENT 'Tributado, SubstituicaoTributaria ou Isento',
    aliquota_icms   DECIMAL(5,2)     NULL COMMENT 'Só para loja fora do Simples, no ICMS tributado',
    tributacao_pis_cofins VARCHAR(15) NOT NULL DEFAULT 'Normal' COMMENT 'Normal, Monofasico ou AliquotaZero',
    ativo           BOOLEAN          NOT NULL DEFAULT TRUE,
    criado_em       DATETIME(3)      NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    atualizado_em   DATETIME(3)      NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uq_produto_codigo (codigo),
    UNIQUE KEY uq_produto_codigo_barras (codigo_barras),   -- vários NULL são permitidos
    KEY ix_produto_nome (nome),
    KEY ix_produto_categoria (categoria_id),
    KEY ix_produto_fornecedor (fornecedor_id),
    CONSTRAINT fk_produto_unidade   FOREIGN KEY (unidade_id)   REFERENCES unidade (id),
    CONSTRAINT fk_produto_categoria FOREIGN KEY (categoria_id) REFERENCES categoria (id),
    CONSTRAINT fk_produto_fornecedor FOREIGN KEY (fornecedor_id) REFERENCES fornecedor (id),
    CONSTRAINT ck_produto_nome        CHECK (CHAR_LENGTH(TRIM(nome)) > 0),
    CONSTRAINT ck_produto_ean_formato CHECK (codigo_barras IS NULL OR codigo_barras REGEXP '^[0-9]{13}$'),
    CONSTRAINT ck_produto_custo       CHECK (preco_custo >= 0),
    CONSTRAINT ck_produto_venda       CHECK (preco_venda > 0),
    CONSTRAINT ck_produto_minimo      CHECK (estoque_minimo >= 0),
    CONSTRAINT ck_produto_tipo        CHECK (tipo IN ('Produto','Servico') AND (tipo = 'Produto' OR estoque_minimo = 0)),
    CONSTRAINT ck_produto_perda       CHECK (perda_percentual >= 0 AND perda_percentual < 100),
    CONSTRAINT ck_produto_ncm         CHECK (ncm IS NULL OR (ncm REGEXP '^[0-9]{8}$' AND ncm <> '00000000')),
    CONSTRAINT ck_produto_cest        CHECK (cest IS NULL OR cest REGEXP '^[0-9]{7}$'),
    CONSTRAINT ck_produto_origem      CHECK (origem <= 8),
    CONSTRAINT ck_produto_icms        CHECK (tributacao_icms IN ('Tributado','SubstituicaoTributaria','Isento')),
    CONSTRAINT ck_produto_aliquota_icms CHECK (aliquota_icms IS NULL
        OR (tributacao_icms = 'Tributado' AND aliquota_icms > 0 AND aliquota_icms <= 40)),
    CONSTRAINT ck_produto_pis_cofins  CHECK (tributacao_pis_cofins IN ('Normal','Monofasico','AliquotaZero'))
) ENGINE=InnoDB;

-- Lote = um grupo do mesmo produto com a mesma validade.
-- Mercadinho vive de validade: o leite que vence amanhã sai primeiro.
CREATE TABLE lote (
    id          UUID         NOT NULL DEFAULT UUID(),
    produto_id  UUID         NOT NULL,
    codigo      VARCHAR(40)  NULL COMMENT 'Lote do fabricante, se houver',
    validade    DATE         NULL COMMENT 'NULL = não perecível',
    criado_em   DATETIME(3)  NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (id),
    KEY ix_lote_produto_validade (produto_id, validade),
    CONSTRAINT fk_lote_produto FOREIGN KEY (produto_id) REFERENCES produto (id)
) ENGINE=InnoDB;

-- Toda mudança em produto (preço, nome, ativo...) vira uma linha aqui.
-- Quem preenche é a trigger tg_produto_historico (seção 7).
CREATE TABLE historico_produto (
    id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    produto_id    UUID            NOT NULL,
    campo         VARCHAR(40)     NOT NULL,
    valor_antigo  VARCHAR(500)    NULL,
    valor_novo    VARCHAR(500)    NULL,
    usuario_id    UUID            NULL COMMENT 'Vem da variável @usuario_id da conexão',
    alterado_em   DATETIME(3)     NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (id),
    KEY ix_historico_produto (produto_id, alterado_em),
    CONSTRAINT fk_historico_produto FOREIGN KEY (produto_id) REFERENCES produto (id),
    CONSTRAINT fk_historico_usuario FOREIGN KEY (usuario_id) REFERENCES usuario (id)
) ENGINE=InnoDB;

-- =====================================================================
-- 4. NOTAS DE ENTRADA (NF-e importada por XML)
-- =====================================================================

CREATE TABLE nota_entrada (
    id             UUID           NOT NULL DEFAULT UUID(),
    chave_acesso   CHAR(44)       NOT NULL COMMENT 'Os 44 caracteres da NF-e (o CNPJ pode ter letras): impede importar duas vezes',
    fornecedor_id  UUID           NOT NULL,
    numero         INT UNSIGNED   NOT NULL,
    serie          SMALLINT UNSIGNED NOT NULL,
    data_emissao   DATETIME       NOT NULL,
    valor_total    DECIMAL(12,2)  NOT NULL,
    status         ENUM('IMPORTADA','EM_TRANSITO','RECEBIDA','CANCELADA') NOT NULL DEFAULT 'IMPORTADA',
    importada_em   DATETIME(3)    NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    importada_por  UUID           NOT NULL,
    recebida_em    DATETIME(3)    NULL,
    recebida_por   UUID           NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uq_nota_chave (chave_acesso),
    KEY ix_nota_status (status),
    CONSTRAINT fk_nota_fornecedor  FOREIGN KEY (fornecedor_id) REFERENCES fornecedor (id),
    CONSTRAINT fk_nota_importou    FOREIGN KEY (importada_por) REFERENCES usuario (id),
    CONSTRAINT fk_nota_recebeu     FOREIGN KEY (recebida_por)  REFERENCES usuario (id),
    CONSTRAINT ck_nota_chave       CHECK (BINARY chave_acesso REGEXP '^[0-9]{6}[0-9A-Z]{14}[0-9]{24}$'),
    CONSTRAINT ck_nota_valor       CHECK (valor_total >= 0),
    -- RECEBIDA <=> tem quem e quando recebeu
    CONSTRAINT ck_nota_recebimento CHECK ((status = 'RECEBIDA') = (recebida_em IS NOT NULL AND recebida_por IS NOT NULL))
) ENGINE=InnoDB;

CREATE TABLE nota_entrada_item (
    id                 BIGINT UNSIGNED  NOT NULL AUTO_INCREMENT,
    nota_entrada_id    UUID             NOT NULL,
    numero_item        SMALLINT UNSIGNED NOT NULL COMMENT 'nItem do XML',
    codigo_fornecedor  VARCHAR(60)      NOT NULL COMMENT 'cProd do XML',
    descricao          VARCHAR(200)     NOT NULL COMMENT 'xProd do XML',
    gtin               VARCHAR(14)      NULL COMMENT 'cEAN do XML; NULL quando vem "SEM GTIN"',
    unidade_comercial  VARCHAR(6)       NULL COMMENT 'uCom do XML (CX, UN, FD...)',
    quantidade         DECIMAL(12,3)    NOT NULL COMMENT 'qCom',
    valor_unitario     DECIMAL(14,4)    NOT NULL COMMENT 'vUnCom',
    fator_conversao    DECIMAL(12,4)    NOT NULL DEFAULT 1 COMMENT 'Quantas unidades da loja vêm em 1 do fornecedor',
    custo_unitario_loja DECIMAL(14,4)   NULL COMMENT 'Custo de 1 unidade da loja, com frete, IPI e ST, menos desconto',
    produto_id         UUID             NULL COMMENT 'Vínculo com o produto da loja (NULL = ainda não vinculado)',
    lote_codigo        VARCHAR(40)      NULL,
    validade           DATE             NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uq_nota_item (nota_entrada_id, numero_item),
    KEY ix_nota_item_codigo (codigo_fornecedor, produto_id) COMMENT 'Sugestão do produto pela nota anterior',
    CONSTRAINT fk_nota_item_nota    FOREIGN KEY (nota_entrada_id) REFERENCES nota_entrada (id) ON DELETE CASCADE,
    CONSTRAINT fk_nota_item_produto FOREIGN KEY (produto_id)      REFERENCES produto (id),
    CONSTRAINT ck_nota_item_qtd     CHECK (quantidade > 0),
    CONSTRAINT ck_nota_item_valor   CHECK (valor_unitario >= 0),
    CONSTRAINT ck_nota_item_gtin    CHECK (gtin IS NULL OR gtin REGEXP '^[0-9]{8,14}$'),
    CONSTRAINT ck_nota_item_fator   CHECK (fator_conversao > 0)
) ENGINE=InnoDB;

-- Item que veio em mais de um lote (grupo rastro da NF-e): a quantidade de
-- cada lote, para a entrada no estoque quando a mercadoria chegar.
CREATE TABLE nota_entrada_item_lote (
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

-- =====================================================================
-- 5. PDV (frente de caixa) — a NFC-e ainda não é emitida
-- =====================================================================

CREATE TABLE caixa (
    id     TINYINT UNSIGNED NOT NULL AUTO_INCREMENT,
    nome   VARCHAR(40)      NOT NULL,
    ativo  BOOLEAN          NOT NULL DEFAULT TRUE,
    PRIMARY KEY (id),
    UNIQUE KEY uq_caixa_nome (nome)
) ENGINE=InnoDB;

-- Turno do caixa: abre com um troco inicial e fecha com a contagem do dinheiro.
CREATE TABLE sessao_caixa (
    id                          UUID             NOT NULL DEFAULT UUID(),
    caixa_id                    TINYINT UNSIGNED NOT NULL,
    aberta_por                  UUID             NOT NULL,
    aberta_em                   DATETIME(3)      NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    valor_abertura              DECIMAL(12,2)    NOT NULL DEFAULT 0,
    fechada_por                 UUID             NULL,
    fechada_em                  DATETIME(3)      NULL,
    valor_fechamento_informado  DECIMAL(12,2)    NULL COMMENT 'Dinheiro contado na gaveta',
    justificativa_diferenca     VARCHAR(300)     NULL COMMENT 'Por que a gaveta não bateu (diferença acima da tolerância)',
    -- Coluna calculada: tem o número do caixa só enquanto a sessão está aberta.
    -- Com o UNIQUE abaixo, o banco impede DUAS sessões abertas no mesmo caixa.
    caixa_aberto                TINYINT UNSIGNED AS (IF(fechada_em IS NULL, caixa_id, NULL)) PERSISTENT,
    PRIMARY KEY (id),
    UNIQUE KEY uq_sessao_um_caixa_aberto (caixa_aberto),
    CONSTRAINT fk_sessao_caixa   FOREIGN KEY (caixa_id)    REFERENCES caixa (id),
    CONSTRAINT fk_sessao_abriu   FOREIGN KEY (aberta_por)  REFERENCES usuario (id),
    CONSTRAINT fk_sessao_fechou  FOREIGN KEY (fechada_por) REFERENCES usuario (id),
    CONSTRAINT ck_sessao_abertura CHECK (valor_abertura >= 0),
    CONSTRAINT ck_sessao_fechamento CHECK (
        (fechada_em IS NULL AND fechada_por IS NULL AND valor_fechamento_informado IS NULL)
        OR (fechada_em >= aberta_em AND fechada_por IS NOT NULL
            AND valor_fechamento_informado IS NOT NULL AND valor_fechamento_informado >= 0))
) ENGINE=InnoDB;

-- Numeração das vendas (Venda nº 1532). Duas faixas que nunca se encontram:
-- a normal (1 a 899.999) e a da contingência (a partir de 900.000), usada pela
-- API reserva com banco próprio (fase 6, RN-6.8). Uma sequência, e não
-- AUTO_INCREMENT, porque gravar o 900000 numa coluna AUTO_INCREMENT empurraria
-- a numeração normal para depois dele. NOCACHE: reiniciar o banco não pula números.
-- A coluna NÃO tem DEFAULT NEXTVAL: com ele, o dump do backup não restaura
-- (o INSERT sob LOCK TABLES exigiria travar a sequência também).
CREATE SEQUENCE seq_venda_numero START WITH 1 MINVALUE 1 MAXVALUE 899999 INCREMENT BY 1 NOCACHE NOCYCLE;
CREATE SEQUENCE seq_venda_contingencia START WITH 900000 MINVALUE 900000 INCREMENT BY 1 NOCACHE NOCYCLE;

CREATE TABLE venda (
    id                   UUID            NOT NULL DEFAULT UUID(),
    numero               BIGINT UNSIGNED NOT NULL COMMENT 'Número para as pessoas: Venda nº 1532 (a aplicação pede NEXTVAL da sequência)',
    sessao_caixa_id      UUID            NOT NULL,
    usuario_id           UUID            NOT NULL COMMENT 'Operador que fez a venda',
    cliente_id           UUID            NULL COMMENT 'Cliente identificado no caixa (opcional)',
    status               ENUM('ABERTA','FINALIZADA','CANCELADA') NOT NULL DEFAULT 'ABERTA',
    subtotal             DECIMAL(12,2)   NOT NULL DEFAULT 0 COMMENT 'Soma dos itens (gravada pela aplicação)',
    desconto             DECIMAL(12,2)   NOT NULL DEFAULT 0 COMMENT 'Do cliente + o da venda toda (sem os dos itens)',
    desconto_na_venda    DECIMAL(12,2)   NOT NULL DEFAULT 0 COMMENT 'Desconto na venda toda (Ctrl+D), já dentro de desconto',
    chave_idempotencia   UUID            NULL COMMENT 'Gerada no PDV: reenviar a mesma venda (queda da API) não duplica',
    chave_conteudo       CHAR(64)        NULL COMMENT 'SHA-256 do que foi pedido; a mesma chave com outro conteúdo é recusada',
    desconto_autorizado_por UUID         NULL COMMENT 'Gerente ou Admin que autorizou o desconto na venda toda',
    total                DECIMAL(12,2)   AS (subtotal - desconto) PERSISTENT,
    iniciada_em          DATETIME(3)     NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    finalizada_em        DATETIME(3)     NULL,
    cancelada_em         DATETIME(3)     NULL,
    cancelada_por        UUID            NULL,
    motivo_cancelamento  VARCHAR(200)    NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uq_venda_numero (numero),
    UNIQUE KEY uq_venda_chave (chave_idempotencia),
    KEY ix_venda_status_data (status, finalizada_em),
    KEY ix_venda_cliente (cliente_id),
    CONSTRAINT fk_venda_sessao     FOREIGN KEY (sessao_caixa_id) REFERENCES sessao_caixa (id),
    CONSTRAINT fk_venda_usuario    FOREIGN KEY (usuario_id)      REFERENCES usuario (id),
    -- Apagar o cliente (pedido do titular, LGPD) deixa a venda sem ele: a venda fica.
    CONSTRAINT fk_venda_cliente    FOREIGN KEY (cliente_id)      REFERENCES cliente (id) ON DELETE SET NULL,
    CONSTRAINT fk_venda_cancelou   FOREIGN KEY (cancelada_por)   REFERENCES usuario (id),
    CONSTRAINT fk_venda_autorizou  FOREIGN KEY (desconto_autorizado_por) REFERENCES usuario (id),
    CONSTRAINT ck_venda_desconto_na_venda CHECK (desconto_na_venda >= 0 AND desconto_na_venda <= desconto
        AND (desconto_na_venda = 0 OR desconto_autorizado_por IS NOT NULL)),
    CONSTRAINT ck_venda_valores    CHECK (subtotal >= 0 AND desconto >= 0 AND desconto <= subtotal),
    CONSTRAINT ck_venda_finalizada CHECK ((status = 'FINALIZADA') = (finalizada_em IS NOT NULL)),
    CONSTRAINT ck_venda_chave      CHECK ((chave_idempotencia IS NULL) = (chave_conteudo IS NULL)),
    CONSTRAINT ck_venda_cancelada  CHECK ((status = 'CANCELADA') =
        (cancelada_em IS NOT NULL AND cancelada_por IS NOT NULL
         AND COALESCE(CHAR_LENGTH(TRIM(motivo_cancelamento)), 0) > 0))
) ENGINE=InnoDB;

CREATE TABLE venda_item (
    id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    venda_id        UUID            NOT NULL,
    produto_id      UUID            NOT NULL,
    lote_id         UUID            NULL,
    quantidade      DECIMAL(12,3)   NOT NULL,
    preco_unitario  DECIMAL(12,2)   NOT NULL COMMENT 'Cópia do preço NA HORA da venda',
    desconto        DECIMAL(12,2)   NOT NULL DEFAULT 0 COMMENT 'Desconto no item (F7 no caixa)',
    desconto_autorizado_por UUID    NULL COMMENT 'Gerente ou Admin que autorizou o desconto no item',
    total           DECIMAL(12,2)   AS (ROUND(quantidade * preco_unitario - desconto, 2)) PERSISTENT,
    PRIMARY KEY (id),
    KEY ix_venda_item_venda (venda_id),
    KEY ix_venda_item_produto (produto_id),
    CONSTRAINT fk_venda_item_venda   FOREIGN KEY (venda_id)   REFERENCES venda (id) ON DELETE CASCADE,
    CONSTRAINT fk_venda_item_produto FOREIGN KEY (produto_id) REFERENCES produto (id),
    CONSTRAINT fk_venda_item_lote    FOREIGN KEY (lote_id)    REFERENCES lote (id),
    CONSTRAINT fk_venda_item_autorizou FOREIGN KEY (desconto_autorizado_por) REFERENCES usuario (id),
    CONSTRAINT ck_venda_item_qtd     CHECK (quantidade > 0),
    CONSTRAINT ck_venda_item_preco   CHECK (preco_unitario > 0),
    CONSTRAINT ck_venda_item_desc    CHECK (desconto >= 0 AND desconto <= quantidade * preco_unitario),
    CONSTRAINT ck_venda_item_desc_autorizado CHECK (desconto = 0 OR desconto_autorizado_por IS NOT NULL)
) ENGINE=InnoDB;

CREATE TABLE pagamento (
    id           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    venda_id     UUID            NOT NULL,
    forma        ENUM('DINHEIRO','PIX','DEBITO','CREDITO','VALE','FIADO') NOT NULL,
    valor        DECIMAL(12,2)   NOT NULL COMMENT 'Valor entregue pelo cliente',
    troco        DECIMAL(12,2)   NOT NULL DEFAULT 0,
    recebido_em  DATETIME(3)     NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (id),
    KEY ix_pagamento_venda (venda_id),
    CONSTRAINT fk_pagamento_venda FOREIGN KEY (venda_id) REFERENCES venda (id) ON DELETE CASCADE,
    CONSTRAINT ck_pagamento_valor CHECK (valor > 0),
    -- Só pagamento em dinheiro tem troco, e o troco nunca passa do valor entregue.
    CONSTRAINT ck_pagamento_troco CHECK (troco >= 0 AND troco < valor AND (troco = 0 OR forma = 'DINHEIRO'))
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- Fiado e contas a receber (2.5)
-- "Vencida" não é situação guardada: é calculada (vencimento < hoje e saldo > 0).
-- ---------------------------------------------------------------------
CREATE TABLE conta_receber (
    id            UUID            NOT NULL DEFAULT UUID(),
    numero        BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Número para as pessoas',
    cliente_id    UUID            NOT NULL,
    origem        ENUM('VENDA_FIADO','MANUAL') NOT NULL,
    venda_id      UUID            NULL COMMENT 'A venda do fiado (uma conta por venda); NULL no lançamento manual',
    descricao     VARCHAR(200)    NOT NULL,
    valor         DECIMAL(12,2)   NOT NULL,
    valor_devolvido DECIMAL(12,2) NOT NULL DEFAULT 0 COMMENT 'O que devoluções de mercadoria tiraram da dívida (RN-3.16)',
    vencimento    DATE            NOT NULL,
    situacao      ENUM('ABERTA','PARCIAL','PAGA','CANCELADA') NOT NULL DEFAULT 'ABERTA',
    autorizado_por UUID           NULL COMMENT 'Gerente que deixou passar do limite (RN-3.5)',
    criada_por    UUID            NOT NULL,
    criada_em     DATETIME(3)     NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (id),
    UNIQUE KEY uq_conta_receber_numero (numero),
    UNIQUE KEY uq_conta_receber_venda (venda_id),
    KEY ix_conta_receber_cliente (cliente_id, situacao),
    KEY ix_conta_receber_vencimento (vencimento, situacao),
    CONSTRAINT fk_conta_receber_cliente FOREIGN KEY (cliente_id) REFERENCES cliente (id),
    CONSTRAINT fk_conta_receber_venda   FOREIGN KEY (venda_id)   REFERENCES venda (id),
    CONSTRAINT fk_conta_receber_autoriz FOREIGN KEY (autorizado_por) REFERENCES usuario (id),
    CONSTRAINT fk_conta_receber_criada  FOREIGN KEY (criada_por) REFERENCES usuario (id),
    CONSTRAINT ck_conta_receber_valor   CHECK (valor > 0),
    CONSTRAINT ck_conta_receber_devolvido CHECK (valor_devolvido >= 0 AND valor_devolvido <= valor),
    CONSTRAINT ck_conta_receber_descricao CHECK (CHAR_LENGTH(TRIM(descricao)) > 0),
    -- RN-3.6: o fiado da venda sempre aponta a venda; o lançamento manual nunca.
    CONSTRAINT ck_conta_receber_origem  CHECK ((origem = 'VENDA_FIADO' AND venda_id IS NOT NULL) OR (origem = 'MANUAL' AND venda_id IS NULL))
) ENGINE=InnoDB;

CREATE TABLE recebimento (
    id               UUID          NOT NULL DEFAULT UUID(),
    conta_id         UUID          NOT NULL,
    valor_principal  DECIMAL(12,2) NOT NULL COMMENT 'O quanto da dívida este recebimento abate',
    multa            DECIMAL(12,2) NOT NULL DEFAULT 0,
    juros            DECIMAL(12,2) NOT NULL DEFAULT 0,
    desconto         DECIMAL(12,2) NOT NULL DEFAULT 0 COMMENT 'Multa/juros dispensados pelo gerente (RN-3.10)',
    forma            ENUM('DINHEIRO','PIX','DEBITO','CREDITO') NOT NULL,
    sessao_caixa_id  UUID          NULL COMMENT 'Preenchido quando o dinheiro entra pela gaveta do caixa (RN-3.11)',
    recebido_por     UUID          NOT NULL,
    recebido_em      DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    estornado_em     DATETIME(3)   NULL,
    estornado_por    UUID          NULL,
    motivo_estorno   VARCHAR(200)  NULL,
    PRIMARY KEY (id),
    KEY ix_recebimento_conta (conta_id),
    KEY ix_recebimento_data (recebido_em),
    CONSTRAINT fk_recebimento_conta   FOREIGN KEY (conta_id)        REFERENCES conta_receber (id),
    CONSTRAINT fk_recebimento_sessao  FOREIGN KEY (sessao_caixa_id) REFERENCES sessao_caixa (id),
    CONSTRAINT fk_recebimento_por     FOREIGN KEY (recebido_por)    REFERENCES usuario (id),
    CONSTRAINT fk_recebimento_estorno FOREIGN KEY (estornado_por)   REFERENCES usuario (id),
    CONSTRAINT ck_recebimento_valores CHECK (valor_principal > 0 AND multa >= 0 AND juros >= 0 AND desconto >= 0 AND desconto <= multa + juros),
    CONSTRAINT ck_recebimento_estorno CHECK ((estornado_em IS NULL AND estornado_por IS NULL AND motivo_estorno IS NULL)
        OR (estornado_em IS NOT NULL AND estornado_por IS NOT NULL AND COALESCE(CHAR_LENGTH(TRIM(motivo_estorno)), 0) > 0))
) ENGINE=InnoDB;


CREATE TABLE sangria_caixa (
    id               UUID          NOT NULL DEFAULT UUID(),
    sessao_caixa_id  UUID          NOT NULL,
    usuario_id       UUID          NOT NULL COMMENT 'Operador ou gerente que fez a retirada',
    valor            DECIMAL(12,2) NOT NULL,
    motivo           VARCHAR(200)  NOT NULL,
    ocorrida_em      DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    chave_idempotencia UUID        NULL COMMENT 'Gerada no PDV: reenviar a sangria não duplica',
    devolucao_cliente_id UUID      NULL COMMENT 'A devolução de cliente que este dinheiro pagou',
    PRIMARY KEY (id),
    UNIQUE KEY uq_sangria_chave (chave_idempotencia),
    UNIQUE KEY uq_sangria_devolucao (devolucao_cliente_id),
    KEY ix_sangria_sessao_data (sessao_caixa_id, ocorrida_em),
    CONSTRAINT fk_sangria_sessao  FOREIGN KEY (sessao_caixa_id) REFERENCES sessao_caixa (id),
    CONSTRAINT fk_sangria_usuario FOREIGN KEY (usuario_id)      REFERENCES usuario (id),
    CONSTRAINT ck_sangria_valor   CHECK (valor > 0),
    CONSTRAINT ck_sangria_motivo  CHECK (CHAR_LENGTH(TRIM(motivo)) > 0)
) ENGINE=InnoDB COMMENT='Sangrias (retiradas) do caixa: só INSERT, nunca UPDATE/DELETE';

CREATE TABLE suprimento_caixa (
    id               UUID          NOT NULL DEFAULT UUID(),
    sessao_caixa_id  UUID          NOT NULL,
    usuario_id       UUID          NOT NULL COMMENT 'Operador ou gerente que pôs o dinheiro',
    valor            DECIMAL(12,2) NOT NULL,
    motivo           VARCHAR(200)  NOT NULL,
    ocorrida_em      DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    chave_idempotencia UUID        NULL COMMENT 'Gerada no PDV: reenviar o suprimento não duplica',
    PRIMARY KEY (id),
    UNIQUE KEY uq_suprimento_chave (chave_idempotencia),
    KEY ix_suprimento_sessao_data (sessao_caixa_id, ocorrida_em),
    CONSTRAINT fk_suprimento_sessao  FOREIGN KEY (sessao_caixa_id) REFERENCES sessao_caixa (id),
    CONSTRAINT fk_suprimento_usuario FOREIGN KEY (usuario_id)      REFERENCES usuario (id),
    CONSTRAINT ck_suprimento_valor   CHECK (valor > 0),
    CONSTRAINT ck_suprimento_motivo  CHECK (CHAR_LENGTH(TRIM(motivo)) > 0)
) ENGINE=InnoDB COMMENT='Suprimentos (reforço de troco) do caixa: só INSERT, nunca UPDATE/DELETE';

-- Fotografia do fechamento do caixa: o relatório em JSON e o SHA-256 dele,
-- gravados junto com o fechamento. Só INSERT (gatilhos abaixo).
CREATE TABLE relatorio_fechamento (
    sessao_caixa_id  UUID         NOT NULL,
    conteudo         LONGTEXT     NOT NULL COMMENT 'O relatório completo, como foi impresso',
    hash             CHAR(64)     NOT NULL COMMENT 'SHA-256 do conteúdo (UTF-8), em hexadecimal',
    gerado_em        DATETIME(3)  NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (sessao_caixa_id),
    CONSTRAINT fk_relfech_sessao FOREIGN KEY (sessao_caixa_id) REFERENCES sessao_caixa (id),
    CONSTRAINT ck_relfech_conteudo CHECK (JSON_VALID(conteudo)),
    CONSTRAINT ck_relfech_hash CHECK (hash REGEXP '^[0-9a-f]{64}$')
) ENGINE=InnoDB COMMENT='Relatório de fechamento do caixa: só INSERT, nunca UPDATE/DELETE';

-- Taxa e prazo de repasse de cada forma de pagamento do caixa.
-- Sem linha: dinheiro, Pix e vale sem taxa e na hora; débito D+1 e crédito
-- D+30 com a taxa média do cartão (loja_config.taxa_cartao_percentual).
CREATE TABLE condicao_forma_pagamento (
    forma            ENUM('DINHEIRO','PIX','DEBITO','CREDITO','VALE','FIADO') NOT NULL,
    taxa_percentual  DECIMAL(5,2)      NOT NULL DEFAULT 0,
    prazo_dias       SMALLINT UNSIGNED NOT NULL DEFAULT 0,
    alterado_por     UUID              NULL,
    alterado_em      DATETIME(3)       NULL,
    PRIMARY KEY (forma),
    CONSTRAINT fk_condforma_usuario FOREIGN KEY (alterado_por) REFERENCES usuario (id),
    CONSTRAINT ck_condforma_taxa  CHECK (taxa_percentual >= 0 AND taxa_percentual <= 20),
    CONSTRAINT ck_condforma_prazo CHECK (prazo_dias <= 120)
) ENGINE=InnoDB;

-- Terminais do PDV (fase 6, RN-6.1): só um computador registrado abre caixa.
-- O Admin gera um código de 6 dígitos (vale 10 minutos, uma vez só); o PDV
-- troca o código por um token. O banco guarda só o SHA-256 dos dois.
CREATE TABLE terminal_pdv (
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

-- =====================================================================
-- CONTINGÊNCIA (fase 6b, modo B): API reserva com banco próprio
-- =====================================================================
-- Na RESERVA: uma linha marca o ponto de partida da contingência (de onde o
-- conferidor busca o que a reserva gravou). Na réplica nova, a tabela vem vazia.
CREATE TABLE contingencia (
    id           UUID        NOT NULL DEFAULT UUID(),
    iniciada_em  DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    terminal_id  UUID        NULL COMMENT 'O terminal que fez a reserva entrar em uso',
    PRIMARY KEY (id),
    CONSTRAINT fk_contingencia_terminal FOREIGN KEY (terminal_id) REFERENCES terminal_pdv (id) ON DELETE SET NULL
) ENGINE=InnoDB COMMENT='Reserva com banco próprio: quando a contingência começou';

-- Na PRINCIPAL: cada vez que o conferidor roda (a mesma contingência pode ser
-- conferida de novo depois de uma falha no meio).
CREATE TABLE conferencia_contingencia (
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
CREATE TABLE pendencia_contingencia (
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


-- Devolução de cliente: a venda de onde saiu, como o cliente foi
-- ressarcido e quanto. Cada produto devolvido é uma linha do
-- movimentacao_estoque com devolucao_cliente_id apontando para cá.
CREATE TABLE devolucao_cliente (
    id              UUID          NOT NULL DEFAULT UUID(),
    numero          INT UNSIGNED  NOT NULL AUTO_INCREMENT COMMENT 'Número para as pessoas: Devolução nº 12',
    venda_id        UUID          NOT NULL,
    ressarcimento   VARCHAR(10)   NOT NULL COMMENT 'Dinheiro, Pix, Troca ou Credito (vale)',
    valor           DECIMAL(12,2) NOT NULL COMMENT 'O que o cliente pagou (ou ficou devendo) pelos itens devolvidos',
    abatido_no_fiado DECIMAL(12,2) NOT NULL DEFAULT 0 COMMENT 'Parte do valor que abateu o fiado (RN-3.16)',
    motivo          VARCHAR(200)  NOT NULL,
    usuario_id      UUID          NOT NULL,
    ocorrida_em     DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (id),
    UNIQUE KEY uq_devolucao_cliente_numero (numero),
    KEY ix_devolucao_cliente_data (ocorrida_em),
    KEY ix_devolucao_cliente_venda (venda_id),
    CONSTRAINT fk_devolucao_cliente_venda   FOREIGN KEY (venda_id)   REFERENCES venda (id),
    CONSTRAINT fk_devolucao_cliente_usuario FOREIGN KEY (usuario_id) REFERENCES usuario (id),
    CONSTRAINT ck_devolucao_cliente_ressarcimento CHECK (ressarcimento IN ('Dinheiro','Pix','Troca','Credito')),
    CONSTRAINT ck_devolucao_cliente_valor  CHECK (valor >= 0),
    CONSTRAINT ck_devolucao_cliente_abatido CHECK (abatido_no_fiado >= 0 AND abatido_no_fiado <= valor),
    CONSTRAINT ck_devolucao_cliente_motivo CHECK (CHAR_LENGTH(TRIM(motivo)) > 0)
) ENGINE=InnoDB;

-- A devolução em dinheiro sai da gaveta como sangria (a tabela da sangria vem antes, por isso o ALTER).
ALTER TABLE sangria_caixa
    ADD CONSTRAINT fk_sangria_devolucao FOREIGN KEY (devolucao_cliente_id) REFERENCES devolucao_cliente (id);

-- =====================================================================
-- 6. ESTOQUE: o livro-razão (cada linha é uma entrada ou saída)
-- =====================================================================
-- quantidade COM SINAL: positiva entra, negativa sai.
-- Saldo de um produto = SUM(quantidade) das linhas dele.

CREATE TABLE movimentacao_estoque (
    id               BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    produto_id       UUID            NOT NULL,
    lote_id          UUID            NULL,
    tipo             ENUM('ENTRADA','VENDA','AVARIA','DEVOLUCAO_FORNECEDOR','DEVOLUCAO_CLIENTE','AJUSTE') NOT NULL,
    quantidade       DECIMAL(12,3)   NOT NULL,
    custo_unitario   DECIMAL(14,4)   NULL COMMENT 'Custo na entrada (para valor do estoque)',
    motivo           VARCHAR(200)    NULL,
    nota_entrada_id  UUID            NULL,
    venda_id         UUID            NULL,
    devolucao_cliente_id UUID        NULL COMMENT 'A devolução de cliente desta linha',
    usuario_id       UUID            NOT NULL,
    ocorrido_em      DATETIME(3)     NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (id),
    KEY ix_mov_produto_data (produto_id, ocorrido_em),
    KEY ix_mov_lote (lote_id),
    KEY ix_mov_tipo_data (tipo, ocorrido_em),
    KEY ix_mov_devolucao_cliente (devolucao_cliente_id),
    CONSTRAINT fk_mov_produto FOREIGN KEY (produto_id)      REFERENCES produto (id),
    CONSTRAINT fk_mov_lote    FOREIGN KEY (lote_id)         REFERENCES lote (id),
    CONSTRAINT fk_mov_nota    FOREIGN KEY (nota_entrada_id) REFERENCES nota_entrada (id),
    CONSTRAINT fk_mov_venda   FOREIGN KEY (venda_id)        REFERENCES venda (id),
    CONSTRAINT fk_mov_devolucao_cliente FOREIGN KEY (devolucao_cliente_id) REFERENCES devolucao_cliente (id),
    CONSTRAINT fk_mov_usuario FOREIGN KEY (usuario_id)      REFERENCES usuario (id),
    CONSTRAINT ck_mov_nao_zero CHECK (quantidade <> 0),
    -- O sinal tem que combinar com o tipo.
    CONSTRAINT ck_mov_sinal CHECK (CASE tipo
        WHEN 'ENTRADA'              THEN quantidade > 0
        WHEN 'DEVOLUCAO_CLIENTE'    THEN quantidade > 0
        WHEN 'VENDA'                THEN quantidade < 0
        WHEN 'AVARIA'               THEN quantidade < 0
        WHEN 'DEVOLUCAO_FORNECEDOR' THEN quantidade < 0
        ELSE TRUE END),                                      -- AJUSTE: pode ser + ou -
    -- Cada tipo exige a sua referência ou o seu motivo.
    -- VENDA pode vir sem venda_id: é a venda lançada à mão no estoque.
    CONSTRAINT ck_mov_referencias CHECK (CASE tipo
        WHEN 'DEVOLUCAO_CLIENTE'    THEN venda_id IS NOT NULL
        WHEN 'DEVOLUCAO_FORNECEDOR' THEN nota_entrada_id IS NOT NULL
        -- COALESCE: sem ele, motivo NULL daria NULL, e CHECK com NULL é ACEITO.
        WHEN 'AVARIA'               THEN COALESCE(CHAR_LENGTH(TRIM(motivo)), 0) > 0
        WHEN 'AJUSTE'               THEN COALESCE(CHAR_LENGTH(TRIM(motivo)), 0) > 0
        ELSE TRUE END)
) ENGINE=InnoDB COMMENT='Livro-razão do estoque: só INSERT, nunca UPDATE/DELETE';

-- Inventário (contagem do estoque): só mexe no estoque ao ser aplicado.
CREATE TABLE inventario (
    id             UUID         NOT NULL DEFAULT UUID(),
    numero         INT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Número para as pessoas: Inventário nº 3',
    situacao       VARCHAR(10)  NOT NULL DEFAULT 'Aberto' COMMENT 'Aberto, Aplicado ou Cancelado',
    observacao     VARCHAR(200) NULL,
    aberto_por     UUID         NOT NULL,
    aberto_em      DATETIME(3)  NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    encerrado_por  UUID         NULL,
    encerrado_em   DATETIME(3)  NULL,
    -- 1 enquanto está aberto, NULL depois: o índice único garante um aberto só, mesmo com duas telas.
    so_um_aberto   TINYINT GENERATED ALWAYS AS (CASE WHEN situacao = 'Aberto' THEN 1 ELSE NULL END) VIRTUAL,
    PRIMARY KEY (id),
    UNIQUE KEY uq_inventario_numero (numero),
    UNIQUE KEY uq_inventario_um_aberto (so_um_aberto),
    CONSTRAINT fk_inventario_aberto_por    FOREIGN KEY (aberto_por)    REFERENCES usuario (id),
    CONSTRAINT fk_inventario_encerrado_por FOREIGN KEY (encerrado_por) REFERENCES usuario (id),
    CONSTRAINT ck_inventario_situacao CHECK (situacao IN ('Aberto','Aplicado','Cancelado')),
    CONSTRAINT ck_inventario_encerramento CHECK ((situacao = 'Aberto') = (encerrado_em IS NULL))
) ENGINE=InnoDB COMMENT='Contagem do estoque: só mexe no estoque ao ser aplicada';

CREATE TABLE item_inventario (
    inventario_id      UUID          NOT NULL,
    produto_id         UUID          NOT NULL,
    contado            DECIMAL(12,3) NOT NULL,
    saldo_na_contagem  DECIMAL(12,3) NOT NULL COMMENT 'O que o sistema dizia ter quando o produto foi contado',
    usuario_id         UUID          NOT NULL,
    contado_em         DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (inventario_id, produto_id),
    KEY ix_item_inventario_produto (produto_id),
    CONSTRAINT fk_item_inventario_inventario FOREIGN KEY (inventario_id) REFERENCES inventario (id) ON DELETE CASCADE,
    CONSTRAINT fk_item_inventario_produto    FOREIGN KEY (produto_id)    REFERENCES produto (id),
    CONSTRAINT fk_item_inventario_usuario    FOREIGN KEY (usuario_id)    REFERENCES usuario (id),
    CONSTRAINT ck_item_inventario_contado CHECK (contado >= 0)
) ENGINE=InnoDB;

-- NFC-e: a nota de cada venda (a fila) e o contador de número. SEM transmissão para a SEFAZ nesta versão.
CREATE TABLE documento_fiscal (
    id              UUID            NOT NULL DEFAULT UUID(),
    venda_id        UUID            NOT NULL,
    venda_numero    BIGINT UNSIGNED NOT NULL COMMENT 'O número da venda para as pessoas (cópia: a venda não muda)',
    situacao        VARCHAR(12)     NOT NULL DEFAULT 'Pendente' COMMENT 'Pendente, Autorizada, Rejeitada, Cancelada ou Contingencia',
    ambiente        VARCHAR(12)     NULL COMMENT 'Homologacao ou Producao: definido ao numerar',
    serie           SMALLINT UNSIGNED NULL,
    numero          INT UNSIGNED    NULL COMMENT 'Número da nota na série: só nasce ao transmitir',
    chave           CHAR(44)        NULL COMMENT 'Chave de acesso, montada ao numerar',
    protocolo       VARCHAR(15)     NULL COMMENT 'Protocolo de autorização da SEFAZ: só existe se a SEFAZ autorizou',
    mensagem        VARCHAR(300)    NULL COMMENT 'A última resposta ou aviso',
    cpf_consumidor  CHAR(11)        NULL COMMENT 'CPF na nota, a pedido do consumidor (dado pessoal: nunca vai para log nem auditoria)',
    tentativas      INT UNSIGNED    NOT NULL DEFAULT 0,
    criado_em       DATETIME(3)     NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    atualizado_em   DATETIME(3)     NULL,
    autorizado_em   DATETIME(3)     NULL,
    cancelado_em    DATETIME(3)     NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uq_documento_fiscal_venda (venda_id),
    -- Vários NULL são permitidos: as notas ainda sem número não se atrapalham.
    UNIQUE KEY uq_documento_fiscal_numero (ambiente, serie, numero),
    UNIQUE KEY uq_documento_fiscal_chave (chave),
    KEY ix_documento_fiscal_situacao (situacao, venda_numero),
    CONSTRAINT fk_documento_fiscal_venda FOREIGN KEY (venda_id) REFERENCES venda (id),
    CONSTRAINT ck_documento_fiscal_situacao CHECK (situacao IN ('Pendente','Autorizada','Rejeitada','Cancelada','Contingencia')),
    CONSTRAINT ck_documento_fiscal_ambiente CHECK (ambiente IS NULL OR ambiente IN ('Homologacao','Producao')),
    -- Ambiente, série, número e chave nascem juntos.
    CONSTRAINT ck_documento_fiscal_numeracao CHECK (
        (ambiente IS NULL) = (serie IS NULL) AND (serie IS NULL) = (numero IS NULL) AND (numero IS NULL) = (chave IS NULL)),
    CONSTRAINT ck_documento_fiscal_serie CHECK (serie IS NULL OR (serie <= 889 AND numero >= 1)),
    CONSTRAINT ck_documento_fiscal_chave CHECK (chave IS NULL OR chave REGEXP '^[0-9]{6}[0-9A-Z]{14}[0-9]{24}$'),
    CONSTRAINT ck_documento_fiscal_protocolo CHECK (protocolo IS NULL OR protocolo REGEXP '^[0-9]{15}$'),
    -- Autorizada (e a que foi cancelada depois) tem protocolo e número; as outras não têm protocolo.
    CONSTRAINT ck_documento_fiscal_autorizacao CHECK (
        (protocolo IS NOT NULL) = (situacao IN ('Autorizada','Cancelada'))
        AND (situacao NOT IN ('Autorizada','Cancelada','Contingencia') OR numero IS NOT NULL)),
    CONSTRAINT ck_documento_fiscal_cpf CHECK (cpf_consumidor IS NULL OR cpf_consumidor REGEXP '^[0-9]{11}$')
) ENGINE=InnoDB COMMENT='NFC-e de cada venda: a fila de notas. Autorizada só com protocolo da SEFAZ';

CREATE TABLE numeracao_nfce (
    ambiente       VARCHAR(12)       NOT NULL,
    serie          SMALLINT UNSIGNED NOT NULL,
    ultimo_numero  INT UNSIGNED      NOT NULL DEFAULT 0 COMMENT 'O último número dado: o próximo é este + 1',
    PRIMARY KEY (ambiente, serie),
    CONSTRAINT ck_numeracao_nfce CHECK (ambiente IN ('Homologacao','Producao') AND serie <= 889 AND ultimo_numero < 999999999)
) ENGINE=InnoDB COMMENT='Contador de número da NFC-e por ambiente e série (um só para todos os caixas)';

-- =====================================================================
-- 7. CÁLCULOS: funções e projeções
-- =====================================================================

-- Projeções de venda salvas, para comparar métodos mês a mês
-- (média móvel ponderada agora; ML.NET depois, como no plano).
CREATE TABLE projecao_venda (
    id                   BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    produto_id           UUID            NOT NULL,
    mes_referencia       DATE            NOT NULL COMMENT 'Sempre o dia 1 do mês projetado',
    metodo               ENUM('MEDIA_MOVEL_PONDERADA','ML_SSA') NOT NULL,
    quantidade_prevista  DECIMAL(12,3)   NOT NULL,
    calculada_em         DATETIME(3)     NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (id),
    UNIQUE KEY uq_projecao (produto_id, mes_referencia, metodo),
    CONSTRAINT fk_projecao_produto FOREIGN KEY (produto_id) REFERENCES produto (id),
    CONSTRAINT ck_projecao_dia1 CHECK (DAY(mes_referencia) = 1),
    CONSTRAINT ck_projecao_qtd  CHECK (quantidade_prevista >= 0)
) ENGINE=InnoDB;

-- Pedido de compra: o que a loja pede ao fornecedor, com o preço da última
-- compra como referência. Quando a nota do pedido é importada, ele fica
-- RECEBIDO e as contas dele passam para a nota.
CREATE TABLE IF NOT EXISTS pedido_compra (
    id                UUID          NOT NULL DEFAULT UUID(),
    numero            INT UNSIGNED  NOT NULL AUTO_INCREMENT COMMENT 'Número do pedido: 1, 2, 3...',
    fornecedor_id     UUID          NOT NULL,
    status            ENUM('RASCUNHO','ENVIADO','RECEBIDO','CANCELADO') NOT NULL DEFAULT 'RASCUNHO',
    previsao_entrega  DATE          NULL,
    observacao        VARCHAR(500)  NULL,
    nota_entrada_id   UUID          NULL COMMENT 'A NF-e que atendeu o pedido',
    criado_em         DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    criado_por        UUID          NOT NULL,
    enviado_em        DATETIME(3)   NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uq_pedido_numero (numero),
    UNIQUE KEY uq_pedido_nota (nota_entrada_id),
    KEY ix_pedido_fornecedor (fornecedor_id, status),
    CONSTRAINT fk_pedido_fornecedor FOREIGN KEY (fornecedor_id)   REFERENCES fornecedor (id),
    CONSTRAINT fk_pedido_nota       FOREIGN KEY (nota_entrada_id) REFERENCES nota_entrada (id),
    CONSTRAINT fk_pedido_criou      FOREIGN KEY (criado_por)      REFERENCES usuario (id),
    CONSTRAINT ck_pedido_recebido   CHECK ((status = 'RECEBIDO') = (nota_entrada_id IS NOT NULL))
) ENGINE=InnoDB;

-- Item do pedido, na unidade do fornecedor (CX, FD...) da última nota.
CREATE TABLE IF NOT EXISTS pedido_compra_item (
    id                BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    pedido_compra_id  UUID          NOT NULL,
    produto_id        UUID          NOT NULL,
    descricao         VARCHAR(200)  NOT NULL COMMENT 'Como o fornecedor chama (xProd da última nota) ou o nome do produto',
    codigo_fornecedor VARCHAR(60)   NULL COMMENT 'cProd da última nota',
    unidade           VARCHAR(6)    NULL COMMENT 'uCom da última nota; NULL = unidade da loja',
    fator_conversao   DECIMAL(12,4) NOT NULL DEFAULT 1 COMMENT 'Quantas unidades da loja vêm em 1 do fornecedor',
    quantidade        DECIMAL(12,3) NOT NULL COMMENT 'Na unidade do fornecedor',
    preco_estimado    DECIMAL(14,4) NOT NULL COMMENT 'De 1 unidade do fornecedor; pode ter mudado',
    PRIMARY KEY (id),
    UNIQUE KEY uq_pedido_item_produto (pedido_compra_id, produto_id),
    CONSTRAINT fk_pedido_item_pedido  FOREIGN KEY (pedido_compra_id) REFERENCES pedido_compra (id) ON DELETE CASCADE,
    CONSTRAINT fk_pedido_item_produto FOREIGN KEY (produto_id)       REFERENCES produto (id),
    CONSTRAINT ck_pedido_item_valores CHECK (quantidade > 0 AND preco_estimado >= 0 AND fator_conversao > 0)
) ENGINE=InnoDB;

-- Contas a pagar: parcelas das notas (duplicatas do XML) e contas lançadas à
-- mão (aluguel, luz...). O saldo é calculado pelos pagamentos, nunca digitado.
CREATE TABLE IF NOT EXISTS conta_pagar (
    id                UUID          NOT NULL DEFAULT UUID(),
    descricao         VARCHAR(200)  NOT NULL,
    fornecedor_id     UUID          NULL,
    nota_entrada_id   UUID          NULL COMMENT 'NULL = lançada à mão',
    pedido_compra_id  UUID          NULL COMMENT 'Lançada para um pedido de compra',
    criada_pela_nota  BOOLEAN       NOT NULL DEFAULT FALSE COMMENT 'Parcela criada na importação da nota',
    parcela           VARCHAR(60)   NULL COMMENT 'nDup do XML (001, 002...) ou o que o gestor escrever',
    vencimento        DATE          NOT NULL,
    valor             DECIMAL(12,2) NOT NULL,
    forma_pagamento   ENUM('DINHEIRO','CHEQUE','CARTAO_CREDITO','CARTAO_DEBITO','BOLETO','PIX','TRANSFERENCIA',
                           'DEPOSITO','CREDITO_LOJA','DEVOLUCAO','OUTRO') NULL COMMENT 'Como vai ser paga (tPag do XML ou escolhida)',
    codigo_pagamento  VARCHAR(500)  NULL COMMENT 'Linha digitável do boleto ou PIX copia e cola',
    observacao        VARCHAR(500)  NULL,
    criada_em         DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    criada_por        UUID          NOT NULL,
    PRIMARY KEY (id),
    KEY ix_conta_vencimento (vencimento),
    KEY ix_conta_nota (nota_entrada_id),
    KEY ix_conta_pedido (pedido_compra_id),
    CONSTRAINT fk_conta_fornecedor FOREIGN KEY (fornecedor_id)    REFERENCES fornecedor (id),
    CONSTRAINT fk_conta_nota       FOREIGN KEY (nota_entrada_id)  REFERENCES nota_entrada (id),
    CONSTRAINT fk_conta_pedido     FOREIGN KEY (pedido_compra_id) REFERENCES pedido_compra (id),
    CONSTRAINT fk_conta_criou      FOREIGN KEY (criada_por)      REFERENCES usuario (id),
    CONSTRAINT ck_conta_valor      CHECK (valor > 0),
    CONSTRAINT ck_conta_descricao  CHECK (CHAR_LENGTH(TRIM(descricao)) > 0)
) ENGINE=InnoDB;

-- Devolução ao fornecedor do que veio na nota e não chegou (ou foi recusado).
-- Não é a NF-e de devolução: é o documento para emiti-la; o número da nota
-- emitida fica em numero_nota/chave_acesso.
CREATE TABLE IF NOT EXISTS devolucao (
    id               UUID          NOT NULL DEFAULT UUID(),
    nota_entrada_id  UUID          NOT NULL,
    fornecedor_id    UUID          NOT NULL,
    status           ENUM('A_EMITIR','EMITIDA','CANCELADA') NOT NULL DEFAULT 'A_EMITIR',
    motivo           VARCHAR(200)  NOT NULL,
    valor_total      DECIMAL(12,2) NOT NULL,
    numero_nota      INT UNSIGNED  NULL COMMENT 'Número da NF-e de devolução emitida',
    chave_acesso     CHAR(44)      NULL COMMENT 'Chave da NF-e de devolução emitida',
    criada_em        DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    criada_por       UUID          NOT NULL,
    emitida_em       DATETIME(3)   NULL,
    emitida_por      UUID          NULL,
    PRIMARY KEY (id),
    KEY ix_devolucao_nota (nota_entrada_id),
    KEY ix_devolucao_status (status),
    CONSTRAINT fk_devolucao_nota       FOREIGN KEY (nota_entrada_id) REFERENCES nota_entrada (id),
    CONSTRAINT fk_devolucao_fornecedor FOREIGN KEY (fornecedor_id)   REFERENCES fornecedor (id),
    CONSTRAINT fk_devolucao_criou      FOREIGN KEY (criada_por)      REFERENCES usuario (id),
    CONSTRAINT fk_devolucao_emitiu     FOREIGN KEY (emitida_por)     REFERENCES usuario (id),
    CONSTRAINT ck_devolucao_valor      CHECK (valor_total >= 0),
    CONSTRAINT ck_devolucao_chave      CHECK (chave_acesso IS NULL OR BINARY chave_acesso REGEXP '^[0-9]{6}[0-9A-Z]{14}[0-9]{24}$'),
    -- EMITIDA <=> tem quem, quando e o número da nota
    CONSTRAINT ck_devolucao_emissao    CHECK ((status = 'EMITIDA') = (emitida_em IS NOT NULL AND emitida_por IS NOT NULL
                                                                      AND numero_nota IS NOT NULL))
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS devolucao_item (
    id                   BIGINT UNSIGNED   NOT NULL AUTO_INCREMENT,
    devolucao_id         UUID              NOT NULL,
    nota_entrada_item_id BIGINT UNSIGNED   NOT NULL,
    numero_item          SMALLINT UNSIGNED NOT NULL COMMENT 'nItem da nota de compra',
    codigo_fornecedor    VARCHAR(60)       NOT NULL,
    descricao            VARCHAR(200)      NOT NULL,
    gtin                 VARCHAR(14)       NULL,
    unidade_comercial    VARCHAR(6)        NULL,
    quantidade           DECIMAL(12,4)     NOT NULL COMMENT 'Na unidade do fornecedor (qCom)',
    quantidade_loja      DECIMAL(12,3)     NOT NULL COMMENT 'Na unidade da loja (o que faltou na contagem)',
    valor_unitario       DECIMAL(14,4)     NOT NULL COMMENT 'Custo de 1 unidade do fornecedor, com impostos e frete',
    valor_total          DECIMAL(12,2)     NOT NULL,
    PRIMARY KEY (id),
    CONSTRAINT fk_devitem_devolucao FOREIGN KEY (devolucao_id)         REFERENCES devolucao (id) ON DELETE CASCADE,
    CONSTRAINT fk_devitem_item      FOREIGN KEY (nota_entrada_item_id) REFERENCES nota_entrada_item (id),
    CONSTRAINT ck_devitem_qtd       CHECK (quantidade > 0 AND quantidade_loja > 0),
    CONSTRAINT ck_devitem_valor     CHECK (valor_unitario >= 0 AND valor_total >= 0)
) ENGINE=InnoDB;

-- Pagamentos de uma conta: podem ser parciais. "valor" abate a dívida;
-- "juros" é o que foi pago a mais (multa, juros). Devolução também abate.
CREATE TABLE IF NOT EXISTS pagamento_conta (
    id               BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    conta_pagar_id   UUID          NOT NULL,
    pago_em          DATE          NOT NULL,
    valor            DECIMAL(12,2) NOT NULL,
    juros            DECIMAL(12,2) NOT NULL DEFAULT 0,
    forma_pagamento  ENUM('DINHEIRO','CHEQUE','CARTAO_CREDITO','CARTAO_DEBITO','BOLETO','PIX','TRANSFERENCIA',
                          'DEPOSITO','CREDITO_LOJA','DEVOLUCAO','OUTRO') NOT NULL,
    devolucao_id     UUID          NULL COMMENT 'Abatimento por devolução ao fornecedor',
    observacao       VARCHAR(500)  NULL,
    registrado_em    DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    registrado_por   UUID          NOT NULL,
    PRIMARY KEY (id),
    KEY ix_pagconta_conta (conta_pagar_id),
    KEY ix_pagconta_data (pago_em),
    CONSTRAINT fk_pagconta_conta     FOREIGN KEY (conta_pagar_id) REFERENCES conta_pagar (id),
    CONSTRAINT fk_pagconta_devolucao FOREIGN KEY (devolucao_id)   REFERENCES devolucao (id),
    CONSTRAINT fk_pagconta_usuario   FOREIGN KEY (registrado_por) REFERENCES usuario (id),
    CONSTRAINT ck_pagconta_valor     CHECK (valor > 0 AND juros >= 0),
    CONSTRAINT ck_pagconta_devolucao CHECK ((forma_pagamento = 'DEVOLUCAO') = (devolucao_id IS NOT NULL))
) ENGINE=InnoDB;

-- =====================================================================
-- AUDITORIA (fase 5): quem mudou o quê, numa cadeia de hash
-- =====================================================================

-- Só inclusão (RN-5.1). O gatilho tg_auditoria_cadeia preenche quando,
-- hash_anterior e hash: o que a aplicação mandar nesses campos é ignorado.
-- hash = SHA-256 de hash_anterior|quando|usuario|origem|grupo|acao|entidade|
-- entidade_id|SHA-256(antes)|SHA-256(depois)|ip (RN-5.2; a mesma conta do
-- RegistroDeAuditoria.cs). Sem chave estrangeira para usuario: a auditoria
-- sobrevive ao cadastro. Guarda ids, nunca CPF nem endereço (RN-5.3).
CREATE TABLE auditoria (
    id             BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    quando         DATETIME(6)     NOT NULL COMMENT 'UTC, posto pelo gatilho',
    usuario_id     UUID            NULL COMMENT 'Quem fez; NULL = o próprio sistema ou alguém sem login',
    origem         VARCHAR(13)     NOT NULL COMMENT 'GERENCIAMENTO, PDV, COLETOR ou SISTEMA',
    grupo          VARCHAR(10)     NOT NULL,
    acao           VARCHAR(30)     NOT NULL,
    entidade       VARCHAR(20)     NOT NULL,
    entidade_id    VARCHAR(120)    NULL,
    antes          LONGTEXT        NULL COMMENT 'JSON',
    depois         LONGTEXT        NULL COMMENT 'JSON',
    ip             VARCHAR(45)     NULL,
    hash_anterior  CHAR(64)        NOT NULL,
    hash           CHAR(64)        NOT NULL,
    PRIMARY KEY (id),
    KEY ix_auditoria_quando (quando),
    KEY ix_auditoria_usuario (usuario_id, quando),
    KEY ix_auditoria_grupo (grupo, quando),
    CONSTRAINT ck_auditoria_origem CHECK (origem IN ('GERENCIAMENTO','PDV','COLETOR','SISTEMA')),
    CONSTRAINT ck_auditoria_grupo CHECK (grupo IN ('PRODUTOS','ESTOQUE','CAIXA','DESCONTOS','PESSOAS','SISTEMA')),
    CONSTRAINT ck_auditoria_acao CHECK (BINARY acao REGEXP '^[A-Z_]+$'),
    CONSTRAINT ck_auditoria_entidade CHECK (BINARY entidade REGEXP '^[a-z_]+$'),
    CONSTRAINT ck_auditoria_entidade_id CHECK (entidade_id IS NULL OR INSTR(entidade_id, '|') = 0),
    CONSTRAINT ck_auditoria_ip CHECK (ip IS NULL OR INSTR(ip, '|') = 0),
    CONSTRAINT ck_auditoria_antes CHECK (antes IS NULL OR JSON_VALID(antes)),
    CONSTRAINT ck_auditoria_depois CHECK (depois IS NULL OR JSON_VALID(depois)),
    CONSTRAINT ck_auditoria_hash CHECK (hash REGEXP '^[0-9a-f]{64}$' AND hash_anterior REGEXP '^[0-9a-f]{64}$')
) ENGINE=InnoDB COMMENT='Auditoria: só INSERT; DELETE só do que passou de 5 anos (RN-5.4)';

-- O último hash da cadeia (uma linha só). O gatilho trava esta linha: duas
-- gravações ao mesmo tempo entram uma depois da outra, sem bifurcar a cadeia.
CREATE TABLE auditoria_cadeia (
    id           TINYINT UNSIGNED NOT NULL DEFAULT 1,
    ultimo_hash  CHAR(64)         NOT NULL,
    PRIMARY KEY (id),
    CONSTRAINT ck_auditoria_cadeia_linha_unica CHECK (id = 1),
    CONSTRAINT ck_auditoria_cadeia_hash CHECK (ultimo_hash REGEXP '^[0-9a-f]{64}$')
) ENGINE=InnoDB;

INSERT INTO auditoria_cadeia (id, ultimo_hash) VALUES (1, REPEAT('0', 64));

DELIMITER $$

-- Confere o dígito verificador do EAN-13 (a mesma conta do CodigoBarras.cs):
-- pesos 1 e 3 alternados; o dígito completa a soma até o próximo múltiplo de 10.
CREATE FUNCTION fn_ean13_valido(codigo VARCHAR(20)) RETURNS BOOLEAN
    DETERMINISTIC NO SQL
BEGIN
    DECLARE i INT DEFAULT 1;
    DECLARE soma INT DEFAULT 0;
    IF codigo IS NULL OR codigo NOT REGEXP '^[0-9]{13}$' THEN
        RETURN FALSE;
    END IF;
    WHILE i <= 12 DO
        SET soma = soma + CAST(SUBSTRING(codigo, i, 1) AS UNSIGNED) * IF(i % 2 = 1, 1, 3);
        SET i = i + 1;
    END WHILE;
    RETURN (10 - soma % 10) % 10 = CAST(SUBSTRING(codigo, 13, 1) AS UNSIGNED);
END$$

-- Saldo atual de um produto (soma do livro-razão).
CREATE FUNCTION fn_saldo_produto(p_produto UUID) RETURNS DECIMAL(14,3)
    READS SQL DATA
BEGIN
    RETURN (SELECT COALESCE(SUM(quantidade), 0)
            FROM movimentacao_estoque WHERE produto_id = p_produto);
END$$

-- =====================================================================
-- 8. TRIGGERS: regras que o banco garante mesmo se a aplicação esquecer
-- =====================================================================

-- Unidade: sigla e id não mudam (estão nos produtos e no histórico); as casas
-- de uma unidade em uso só aumentam; as do sistema (id < 50) não se apagam.
CREATE TRIGGER tg_unidade_valida_update BEFORE UPDATE ON unidade
FOR EACH ROW
BEGIN
    IF NOT (NEW.sigla <=> OLD.sigla) OR NEW.id <> OLD.id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A sigla e o id da unidade não mudam.';
    END IF;
    IF NEW.casas_decimais < OLD.casas_decimais
       AND EXISTS (SELECT 1 FROM produto WHERE unidade_id = OLD.id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Unidade em uso: as casas decimais só podem aumentar.';
    END IF;
END$$

CREATE TRIGGER tg_unidade_valida_delete BEFORE DELETE ON unidade
FOR EACH ROW
BEGIN
    IF OLD.id < 50 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Unidade do sistema não se apaga: desative.';
    END IF;
END$$

-- Produto: EAN com dígito verificador certo (CHECK não pode chamar função).
CREATE TRIGGER tg_produto_valida_insert BEFORE INSERT ON produto
FOR EACH ROW
BEGIN
    IF NEW.codigo_barras IS NOT NULL AND NOT fn_ean13_valido(NEW.codigo_barras) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Código de barras EAN-13 inválido (dígito verificador).';
    END IF;
END$$

CREATE TRIGGER tg_produto_valida_update BEFORE UPDATE ON produto
FOR EACH ROW
BEGIN
    IF NEW.codigo_barras IS NOT NULL AND NOT fn_ean13_valido(NEW.codigo_barras) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Código de barras EAN-13 inválido (dígito verificador).';
    END IF;
    SET NEW.atualizado_em = UTC_TIMESTAMP(3);
END$$

-- Histórico: cada campo alterado vira uma linha em historico_produto.
-- "<=>" é a comparação que entende NULL (NULL <=> NULL é verdadeiro).
-- Quem alterou vem de @usuario_id: a aplicação roda SET @usuario_id = '...'
-- no começo de cada transação (veja o README desta pasta).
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
    IF NOT (OLD.tipo <=> NEW.tipo) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'tipo', OLD.tipo, NEW.tipo, @usuario_id);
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

CREATE TRIGGER tg_produto_criado AFTER INSERT ON produto
FOR EACH ROW
BEGIN
    INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
    VALUES (NEW.id, 'cadastro', NULL, CONCAT(NEW.nome, ' | venda ', NEW.preco_venda), @usuario_id);
END$$

-- Estoque: as regras do livro-razão, antes de gravar cada movimentação.
CREATE TRIGGER tg_mov_valida BEFORE INSERT ON movimentacao_estoque
FOR EACH ROW
BEGIN
    DECLARE v_perfil TINYINT UNSIGNED;
    DECLARE v_casas TINYINT UNSIGNED;
    DECLARE v_tipo VARCHAR(10);
    DECLARE v_ativo_produto BOOLEAN;
    DECLARE v_saldo DECIMAL(14,3);
    DECLARE v_saldo_lote DECIMAL(14,3);

    -- Trava a linha do produto: duas vendas ao mesmo tempo do mesmo produto
    -- esperam uma pela outra, e as duas não "veem" o mesmo saldo antigo.
    SELECT u.casas_decimais, p.tipo, p.ativo INTO v_casas, v_tipo, v_ativo_produto
    FROM produto p JOIN unidade u ON u.id = p.unidade_id
    WHERE p.id = NEW.produto_id
    FOR UPDATE;

    -- 1) AJUSTE só por Gerente ou Admin (regra do plano).
    IF NEW.tipo = 'AJUSTE' THEN
        SELECT perfil_id INTO v_perfil FROM usuario WHERE id = NEW.usuario_id;
        IF v_perfil NOT IN (1, 2) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ajuste de estoque só pode ser feito por Gerente ou Admin.';
        END IF;
    END IF;

    -- 2) Serviço não tem estoque: nenhuma movimentação.
    IF v_tipo = 'Servico' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Serviço não tem estoque.';
    END IF;

    -- 2b) A quantidade respeita as casas da unidade (1,5 lata não; 2,50 m sim).
    IF ROUND(NEW.quantidade, v_casas) <> NEW.quantidade THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A quantidade passa das casas decimais desta unidade.';
    END IF;

    -- 3) Produto desativado não vende.
    IF NEW.tipo = 'VENDA' AND NOT v_ativo_produto THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Produto desativado não pode ser vendido.';
    END IF;

    -- 4) O lote precisa ser do mesmo produto.
    IF NEW.lote_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM lote WHERE id = NEW.lote_id AND produto_id = NEW.produto_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O lote informado é de outro produto.';
    END IF;

    -- 5) Saída não pode deixar o saldo negativo (nem do produto, nem do lote).
    IF NEW.quantidade < 0 THEN
        SET v_saldo = fn_saldo_produto(NEW.produto_id);
        IF v_saldo + NEW.quantidade < 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Estoque insuficiente para esta saída.';
        END IF;
        IF NEW.lote_id IS NOT NULL THEN
            SELECT COALESCE(SUM(quantidade), 0) INTO v_saldo_lote
            FROM movimentacao_estoque WHERE lote_id = NEW.lote_id;
            IF v_saldo_lote + NEW.quantidade < 0 THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Estoque insuficiente neste lote.';
            END IF;
        END IF;
    END IF;
END$$

-- O livro-razão é imutável: errou, lança um AJUSTE com motivo.
CREATE TRIGGER tg_mov_sem_update BEFORE UPDATE ON movimentacao_estoque
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Movimentações não podem ser alteradas. Lance um AJUSTE.';
END$$

CREATE TRIGGER tg_mov_sem_delete BEFORE DELETE ON movimentacao_estoque
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Movimentações não podem ser apagadas. Lance um AJUSTE.';
END$$

-- Conta a pagar: o que foi pago (sem os juros) nunca passa do valor da conta.
DROP TRIGGER IF EXISTS tg_pagconta_limite$$
CREATE TRIGGER tg_pagconta_limite BEFORE INSERT ON pagamento_conta
FOR EACH ROW
BEGIN
    DECLARE v_valor DECIMAL(12,2);
    DECLARE v_pago  DECIMAL(12,2);
    SELECT valor INTO v_valor FROM conta_pagar WHERE id = NEW.conta_pagar_id FOR UPDATE;
    SELECT COALESCE(SUM(valor), 0) INTO v_pago FROM pagamento_conta WHERE conta_pagar_id = NEW.conta_pagar_id;
    IF v_pago + NEW.valor > v_valor THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O pagamento passa do que falta pagar desta conta.';
    END IF;
END$$

DROP TRIGGER IF EXISTS tg_conta_valor_pago$$
CREATE TRIGGER tg_conta_valor_pago BEFORE UPDATE ON conta_pagar
FOR EACH ROW
BEGIN
    IF NEW.valor < (SELECT COALESCE(SUM(valor), 0) FROM pagamento_conta WHERE conta_pagar_id = NEW.id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O valor da conta não pode ficar menor que o já pago.';
    END IF;
END$$

-- Salva a projeção do mês atual (média móvel ponderada) para comparar depois
-- com o que realmente vendeu. Pode rodar de novo: atualiza em vez de duplicar.
CREATE PROCEDURE sp_salvar_projecao()
MODIFIES SQL DATA
BEGIN
    INSERT INTO projecao_venda (produto_id, mes_referencia, metodo, quantidade_prevista)
    SELECT produto_id, mes_projetado, 'MEDIA_MOVEL_PONDERADA', projecao
    FROM vw_projecao_mes_atual
    ON DUPLICATE KEY UPDATE
        quantidade_prevista = VALUES(quantidade_prevista),
        calculada_em = UTC_TIMESTAMP(3);
END$$
CREATE TRIGGER tg_sangria_valida BEFORE INSERT ON sangria_caixa
FOR EACH ROW
BEGIN
    DECLARE v_fechada_em DATETIME(3);
    DECLARE v_abertura DECIMAL(12,2);
    DECLARE v_dinheiro_vendas DECIMAL(12,2);
    DECLARE v_total_sangrias DECIMAL(12,2);
    DECLARE v_total_suprimentos DECIMAL(12,2);
    DECLARE v_fiado_em_dinheiro DECIMAL(12,2);
    DECLARE v_disponivel DECIMAL(12,2);

    SELECT fechada_em, valor_abertura INTO v_fechada_em, v_abertura
    FROM sessao_caixa
    WHERE id = NEW.sessao_caixa_id
    FOR UPDATE;

    IF v_fechada_em IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O caixa já está fechado.';
    END IF;

    SELECT COALESCE(SUM(pg.valor - pg.troco), 0) INTO v_dinheiro_vendas
    FROM pagamento pg
    JOIN venda v ON v.id = pg.venda_id
    WHERE v.sessao_caixa_id = NEW.sessao_caixa_id
      AND v.status = 'FINALIZADA'
      AND pg.forma = 'DINHEIRO';

    SELECT COALESCE(SUM(valor), 0) INTO v_total_sangrias
    FROM sangria_caixa
    WHERE sessao_caixa_id = NEW.sessao_caixa_id;

    SELECT COALESCE(SUM(valor), 0) INTO v_total_suprimentos
    FROM suprimento_caixa
    WHERE sessao_caixa_id = NEW.sessao_caixa_id;

    SELECT COALESCE(SUM(valor_principal + multa + juros - desconto), 0) INTO v_fiado_em_dinheiro
    FROM recebimento
    WHERE sessao_caixa_id = NEW.sessao_caixa_id AND forma = 'DINHEIRO' AND estornado_em IS NULL;

    SET v_disponivel = v_abertura + v_dinheiro_vendas + v_fiado_em_dinheiro + v_total_suprimentos - v_total_sangrias;

    IF NEW.valor > v_disponivel THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Não há dinheiro suficiente na gaveta para esta sangria.';
    END IF;
END$$

CREATE TRIGGER tg_sangria_sem_update BEFORE UPDATE ON sangria_caixa
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Sangrias não podem ser alteradas.';
END$$

CREATE TRIGGER tg_sangria_sem_delete BEFORE DELETE ON sangria_caixa
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Sangrias não podem ser apagadas.';
END$$

CREATE TRIGGER tg_suprimento_valida BEFORE INSERT ON suprimento_caixa
FOR EACH ROW
BEGIN
    DECLARE v_fechada_em DATETIME(3);

    SELECT fechada_em INTO v_fechada_em
    FROM sessao_caixa
    WHERE id = NEW.sessao_caixa_id
    FOR UPDATE;

    IF v_fechada_em IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O caixa já está fechado.';
    END IF;
END$$

CREATE TRIGGER tg_suprimento_sem_update BEFORE UPDATE ON suprimento_caixa
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Suprimentos não podem ser alterados.';
END$$

CREATE TRIGGER tg_suprimento_sem_delete BEFORE DELETE ON suprimento_caixa
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Suprimentos não podem ser apagados.';
END$$

-- Fechamento: a fotografia só nasce com o caixa fechado e nunca muda (RN-4.8).
CREATE TRIGGER tg_relfech_valida BEFORE INSERT ON relatorio_fechamento
FOR EACH ROW
BEGIN
    IF (SELECT fechada_em FROM sessao_caixa WHERE id = NEW.sessao_caixa_id) IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O relatório de fechamento só é gravado com o caixa fechado.';
    END IF;
    IF NEW.hash <> SHA2(NEW.conteudo, 256) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O hash do relatório de fechamento não confere.';
    END IF;
END$$

CREATE TRIGGER tg_relfech_sem_update BEFORE UPDATE ON relatorio_fechamento
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O relatório de fechamento não pode ser alterado.';
END$$

CREATE TRIGGER tg_relfech_sem_delete BEFORE DELETE ON relatorio_fechamento
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O relatório de fechamento não pode ser apagado.';
END$$

-- ---------------------------------------------------------------------
-- Auditoria (fase 5). Quem: o autor gravado na própria linha quando ela
-- tem um; senão @usuario_id. De onde: @origem e @ip, que a aplicação
-- define junto com @usuario_id antes de gravar.
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_auditar(p_grupo VARCHAR(10), p_acao VARCHAR(30), p_entidade VARCHAR(20),
                            p_entidade_id VARCHAR(120), p_antes LONGTEXT, p_depois LONGTEXT, p_usuario UUID)
    MODIFIES SQL DATA
BEGIN
    INSERT INTO auditoria (quando, usuario_id, origem, grupo, acao, entidade, entidade_id, antes, depois, ip,
                           hash_anterior, hash)
    VALUES (UTC_TIMESTAMP(6), COALESCE(p_usuario, @usuario_id),
            IF(@origem IN ('GERENCIAMENTO','PDV','COLETOR'), @origem, 'SISTEMA'),
            p_grupo, p_acao, p_entidade, p_entidade_id, p_antes, p_depois,
            IF(@ip IS NULL OR INSTR(@ip, '|') > 0, NULL, LEFT(@ip, 45)),
            REPEAT('0', 64), REPEAT('0', 64));
END$$

-- RN-5.2: encadeia o hash. FOR UPDATE na cadeia: a próxima gravação espera
-- esta terminar (o id também sai na ordem da cadeia).
CREATE TRIGGER tg_auditoria_cadeia BEFORE INSERT ON auditoria
FOR EACH ROW
BEGIN
    DECLARE anterior CHAR(64);
    SELECT ultimo_hash INTO anterior FROM auditoria_cadeia WHERE id = 1 FOR UPDATE;
    IF anterior IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A cadeia da auditoria sumiu (tabela auditoria_cadeia).';
    END IF;
    SET NEW.quando = UTC_TIMESTAMP(6);
    SET NEW.hash_anterior = anterior;
    SET NEW.hash = SHA2(CONCAT_WS('|', anterior, DATE_FORMAT(NEW.quando, '%Y-%m-%d %H:%i:%s.%f'),
        IFNULL(CAST(NEW.usuario_id AS CHAR), ''), NEW.origem, NEW.grupo, NEW.acao, NEW.entidade, IFNULL(NEW.entidade_id, ''),
        SHA2(IFNULL(NEW.antes, ''), 256), SHA2(IFNULL(NEW.depois, ''), 256), IFNULL(NEW.ip, '')), 256);
    UPDATE auditoria_cadeia SET ultimo_hash = NEW.hash WHERE id = 1;
END$$

CREATE TRIGGER tg_auditoria_sem_update BEFORE UPDATE ON auditoria
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A auditoria não pode ser alterada.';
END$$

-- RN-5.4: só sai o que passou de 5 anos (a limpeza diária faz isso e registra).
CREATE TRIGGER tg_auditoria_sem_delete BEFORE DELETE ON auditoria
FOR EACH ROW
BEGIN
    IF OLD.quando >= UTC_TIMESTAMP(6) - INTERVAL 5 YEAR THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A auditoria só apaga registros com mais de 5 anos.';
    END IF;
END$$

CREATE TRIGGER tg_auditoria_cadeia_sem_delete BEFORE DELETE ON auditoria_cadeia
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A cadeia da auditoria não pode ser apagada.';
END$$

-- Preços e produtos: preço de venda, custo, tipo, unidade e ativação.
CREATE TRIGGER tg_aud_produto AFTER UPDATE ON produto
FOR EACH ROW
BEGIN
    IF NOT (OLD.preco_venda <=> NEW.preco_venda) OR NOT (OLD.preco_custo <=> NEW.preco_custo)
       OR NOT (OLD.tipo <=> NEW.tipo) OR NOT (OLD.unidade_id <=> NEW.unidade_id)
       OR NOT (OLD.ativo <=> NEW.ativo) THEN
        CALL sp_auditar('PRODUTOS', 'PRODUTO_ALTERADO', 'produto', NEW.id,
            JSON_OBJECT('preco_venda', OLD.preco_venda, 'preco_custo', OLD.preco_custo, 'tipo', OLD.tipo,
                        'unidade_id', OLD.unidade_id, 'ativo', OLD.ativo = 1),
            JSON_OBJECT('preco_venda', NEW.preco_venda, 'preco_custo', NEW.preco_custo, 'tipo', NEW.tipo,
                        'unidade_id', NEW.unidade_id, 'ativo', NEW.ativo = 1),
            NULL);
    END IF;
END$$

-- Estoque: ajuste (inclusive o do inventário) e perda.
CREATE TRIGGER tg_aud_estoque AFTER INSERT ON movimentacao_estoque
FOR EACH ROW
BEGIN
    IF NEW.tipo IN ('AJUSTE', 'AVARIA') THEN
        CALL sp_auditar('ESTOQUE', IF(NEW.tipo = 'AJUSTE', 'ESTOQUE_AJUSTE', 'ESTOQUE_PERDA'), 'produto', NEW.produto_id,
            NULL,
            JSON_OBJECT('movimentacao', NEW.id, 'lote_id', NEW.lote_id, 'quantidade', NEW.quantidade,
                        'motivo', NEW.motivo),
            NEW.usuario_id);
    END IF;
END$$

-- Caixa: abertura, fechamento (pela fotografia, que traz a diferença),
-- sangria, suprimento e venda cancelada.
CREATE TRIGGER tg_aud_caixa_aberto AFTER INSERT ON sessao_caixa
FOR EACH ROW
BEGIN
    CALL sp_auditar('CAIXA', 'CAIXA_ABERTO', 'sessao_caixa', NEW.id, NULL,
        JSON_OBJECT('caixa_id', NEW.caixa_id, 'valor_abertura', NEW.valor_abertura), NEW.aberta_por);
END$$

CREATE TRIGGER tg_aud_caixa_fechado AFTER INSERT ON relatorio_fechamento
FOR EACH ROW
BEGIN
    CALL sp_auditar('CAIXA', 'CAIXA_FECHADO', 'sessao_caixa', NEW.sessao_caixa_id, NULL,
        JSON_OBJECT('esperado', CAST(JSON_VALUE(NEW.conteudo, '$.dinheiroEsperado') AS DECIMAL(12,2)),
                    'contado', CAST(JSON_VALUE(NEW.conteudo, '$.valorContado') AS DECIMAL(12,2)),
                    'diferenca', CAST(JSON_VALUE(NEW.conteudo, '$.diferenca') AS DECIMAL(12,2)),
                    'justificativa', JSON_VALUE(NEW.conteudo, '$.justificativa')),
        (SELECT fechada_por FROM sessao_caixa WHERE id = NEW.sessao_caixa_id));
END$$

CREATE TRIGGER tg_aud_sangria AFTER INSERT ON sangria_caixa
FOR EACH ROW
BEGIN
    CALL sp_auditar('CAIXA', 'CAIXA_SANGRIA', 'sessao_caixa', NEW.sessao_caixa_id, NULL,
        JSON_OBJECT('valor', NEW.valor, 'motivo', NEW.motivo), NEW.usuario_id);
END$$

CREATE TRIGGER tg_aud_suprimento AFTER INSERT ON suprimento_caixa
FOR EACH ROW
BEGIN
    CALL sp_auditar('CAIXA', 'CAIXA_SUPRIMENTO', 'sessao_caixa', NEW.sessao_caixa_id, NULL,
        JSON_OBJECT('valor', NEW.valor, 'motivo', NEW.motivo), NEW.usuario_id);
END$$

-- Descontos: o da venda toda e o do item, com quem autorizou.
CREATE TRIGGER tg_aud_venda_desconto AFTER INSERT ON venda
FOR EACH ROW
BEGIN
    IF NEW.desconto_na_venda > 0 AND NEW.desconto_autorizado_por IS NOT NULL THEN
        CALL sp_auditar('DESCONTOS', 'DESCONTO_NA_VENDA', 'venda', NEW.id, NULL,
            JSON_OBJECT('numero', NEW.numero, 'operador_id', NEW.usuario_id, 'subtotal', NEW.subtotal,
                        'desconto', NEW.desconto_na_venda),
            NEW.desconto_autorizado_por);
    END IF;
END$$

CREATE TRIGGER tg_aud_venda_cancelada AFTER UPDATE ON venda
FOR EACH ROW
BEGIN
    IF NEW.status = 'CANCELADA' AND NOT (OLD.status <=> 'CANCELADA') THEN
        CALL sp_auditar('CAIXA', 'VENDA_CANCELADA', 'venda', NEW.id, NULL,
            JSON_OBJECT('numero', NEW.numero, 'total', NEW.total, 'motivo', NEW.motivo_cancelamento),
            NEW.cancelada_por);
    END IF;
END$$

CREATE TRIGGER tg_aud_item_desconto AFTER INSERT ON venda_item
FOR EACH ROW
BEGIN
    IF NEW.desconto > 0 AND NEW.desconto_autorizado_por IS NOT NULL THEN
        CALL sp_auditar('DESCONTOS', 'DESCONTO_NO_ITEM', 'venda', NEW.venda_id, NULL,
            JSON_OBJECT('produto_id', NEW.produto_id, 'quantidade', NEW.quantidade,
                        'preco_unitario', NEW.preco_unitario, 'desconto', NEW.desconto),
            NEW.desconto_autorizado_por);
    END IF;
END$$

-- Estorno: a devolução de cliente devolve dinheiro, Pix, troca ou vale.
CREATE TRIGGER tg_aud_devolucao_cliente AFTER INSERT ON devolucao_cliente
FOR EACH ROW
BEGIN
    CALL sp_auditar('DESCONTOS', 'DEVOLUCAO_CLIENTE', 'venda', NEW.venda_id, NULL,
        JSON_OBJECT('devolucao', NEW.numero, 'valor', NEW.valor, 'abatido_no_fiado', NEW.abatido_no_fiado,
                    'ressarcimento', NEW.ressarcimento, 'motivo', NEW.motivo),
        NEW.usuario_id);
END$$

-- Pessoas: usuário criado, perfil, senha trocada (nunca o hash), ativação.
CREATE TRIGGER tg_aud_usuario_criado AFTER INSERT ON usuario
FOR EACH ROW
BEGIN
    CALL sp_auditar('PESSOAS', 'USUARIO_CRIADO', 'usuario', NEW.id, NULL,
        JSON_OBJECT('perfil_id', NEW.perfil_id, 'ativo', NEW.ativo = 1), NULL);
END$$

CREATE TRIGGER tg_aud_usuario AFTER UPDATE ON usuario
FOR EACH ROW
BEGIN
    IF NOT (OLD.perfil_id <=> NEW.perfil_id) THEN
        CALL sp_auditar('PESSOAS', 'USUARIO_PERFIL', 'usuario', NEW.id,
            JSON_OBJECT('perfil_id', OLD.perfil_id), JSON_OBJECT('perfil_id', NEW.perfil_id), NULL);
    END IF;
    IF NOT (OLD.senha_hash <=> NEW.senha_hash) THEN
        CALL sp_auditar('PESSOAS', 'USUARIO_SENHA', 'usuario', NEW.id, NULL, NULL, NULL);
    END IF;
    IF NOT (OLD.ativo <=> NEW.ativo) THEN
        CALL sp_auditar('PESSOAS', 'USUARIO_ATIVO', 'usuario', NEW.id,
            JSON_OBJECT('ativo', OLD.ativo = 1), JSON_OBJECT('ativo', NEW.ativo = 1), NULL);
    END IF;
END$$

-- Bloqueio de cliente: só o id e o sim/não (o motivo pode ter dado pessoal).
CREATE TRIGGER tg_aud_cliente AFTER UPDATE ON cliente
FOR EACH ROW
BEGIN
    IF NOT (OLD.bloqueado <=> NEW.bloqueado) THEN
        CALL sp_auditar('PESSOAS', 'CLIENTE_BLOQUEIO', 'cliente', NEW.id,
            JSON_OBJECT('bloqueado', OLD.bloqueado = 1), JSON_OBJECT('bloqueado', NEW.bloqueado = 1), NULL);
    END IF;
    -- Fiado: liberar, mudar limite ou prazo (a suspensão automática não entra: é do sistema).
    IF NOT (OLD.fiado_liberado <=> NEW.fiado_liberado) OR NOT (OLD.limite_credito <=> NEW.limite_credito)
       OR NOT (OLD.prazo_dias <=> NEW.prazo_dias) THEN
        CALL sp_auditar('PESSOAS', 'FIADO_CLIENTE', 'cliente', NEW.id,
            JSON_OBJECT('liberado', OLD.fiado_liberado = 1, 'limite', OLD.limite_credito, 'prazo_dias', OLD.prazo_dias),
            JSON_OBJECT('liberado', NEW.fiado_liberado = 1, 'limite', NEW.limite_credito, 'prazo_dias', NEW.prazo_dias), NULL);
    END IF;
END$$

-- Sistema: módulos, ramo e tolerância do caixa (RN-2.7).
CREATE TRIGGER tg_aud_modulo_novo AFTER INSERT ON modulo
FOR EACH ROW
BEGIN
    CALL sp_auditar('SISTEMA', 'MODULO', 'modulo', NEW.codigo, NULL,
        JSON_OBJECT('ativo', NEW.ativo = 1), NEW.alterado_por);
END$$

CREATE TRIGGER tg_aud_modulo AFTER UPDATE ON modulo
FOR EACH ROW
BEGIN
    IF NOT (OLD.ativo <=> NEW.ativo) THEN
        CALL sp_auditar('SISTEMA', 'MODULO', 'modulo', NEW.codigo,
            JSON_OBJECT('ativo', OLD.ativo = 1), JSON_OBJECT('ativo', NEW.ativo = 1), NEW.alterado_por);
    END IF;
END$$

CREATE TRIGGER tg_aud_loja AFTER UPDATE ON loja_config
FOR EACH ROW
BEGIN
    IF NOT (OLD.ramo <=> NEW.ramo) THEN
        CALL sp_auditar('SISTEMA', 'RAMO', 'loja', NULL,
            JSON_OBJECT('ramo', OLD.ramo), JSON_OBJECT('ramo', NEW.ramo), NULL);
    END IF;
    IF NOT (OLD.tolerancia_diferenca_caixa <=> NEW.tolerancia_diferenca_caixa) THEN
        CALL sp_auditar('SISTEMA', 'TOLERANCIA_CAIXA', 'loja', NULL,
            JSON_OBJECT('tolerancia', OLD.tolerancia_diferenca_caixa),
            JSON_OBJECT('tolerancia', NEW.tolerancia_diferenca_caixa), NULL);
    END IF;
    IF NOT (OLD.multa_atraso_pct <=> NEW.multa_atraso_pct) OR NOT (OLD.juros_mes_pct <=> NEW.juros_mes_pct)
       OR NOT (OLD.dias_tolerancia_fiado <=> NEW.dias_tolerancia_fiado) THEN
        CALL sp_auditar('SISTEMA', 'REGRAS_FIADO', 'loja', NULL,
            JSON_OBJECT('multa', OLD.multa_atraso_pct, 'juros_mes', OLD.juros_mes_pct, 'tolerancia_dias', OLD.dias_tolerancia_fiado),
            JSON_OBJECT('multa', NEW.multa_atraso_pct, 'juros_mes', NEW.juros_mes_pct, 'tolerancia_dias', NEW.dias_tolerancia_fiado), NULL);
    END IF;
END$$

-- Terminais do PDV: código gerado, pareado e revogado. Nunca o código nem o token.
CREATE TRIGGER tg_aud_terminal_novo AFTER INSERT ON terminal_pdv
FOR EACH ROW
BEGIN
    CALL sp_auditar('SISTEMA', 'TERMINAL_CRIADO', 'terminal_pdv', NEW.id, NULL,
        JSON_OBJECT('nome', NEW.nome, 'caixa_id', NEW.caixa_id), NEW.criado_por);
END$$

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

-- Fiado: passar do limite com a autorização do gerente, lançamento manual, multa/juros dispensados e estorno.
CREATE TRIGGER tg_aud_conta_receber AFTER INSERT ON conta_receber
FOR EACH ROW
BEGIN
    IF NEW.autorizado_por IS NOT NULL THEN
        CALL sp_auditar('DESCONTOS', 'FIADO_LIMITE_AUTORIZADO', 'conta_receber', NEW.id, NULL,
            JSON_OBJECT('numero', NEW.numero, 'cliente_id', NEW.cliente_id, 'valor', NEW.valor), NEW.autorizado_por);
    END IF;
    IF NEW.origem = 'MANUAL' THEN
        CALL sp_auditar('CAIXA', 'CONTA_RECEBER_MANUAL', 'conta_receber', NEW.id, NULL,
            JSON_OBJECT('numero', NEW.numero, 'cliente_id', NEW.cliente_id, 'valor', NEW.valor, 'vencimento', NEW.vencimento),
            NEW.criada_por);
    END IF;
END$$

CREATE TRIGGER tg_aud_recebimento AFTER INSERT ON recebimento
FOR EACH ROW
BEGIN
    IF NEW.desconto > 0 THEN
        CALL sp_auditar('DESCONTOS', 'ENCARGOS_DISPENSADOS', 'conta_receber', NEW.conta_id, NULL,
            JSON_OBJECT('recebimento_id', NEW.id, 'multa', NEW.multa, 'juros', NEW.juros, 'dispensado', NEW.desconto),
            NEW.recebido_por);
    END IF;
END$$

CREATE TRIGGER tg_aud_recebimento_estorno AFTER UPDATE ON recebimento
FOR EACH ROW
BEGIN
    IF NEW.estornado_em IS NOT NULL AND OLD.estornado_em IS NULL THEN
        CALL sp_auditar('CAIXA', 'RECEBIMENTO_ESTORNADO', 'conta_receber', NEW.conta_id, NULL,
            JSON_OBJECT('recebimento_id', NEW.id, 'valor_principal', NEW.valor_principal, 'motivo', NEW.motivo_estorno),
            NEW.estornado_por);
    END IF;
END$$

DELIMITER ;

-- =====================================================================
-- 9. VIEWS: consultas prontas (o "estoque" e os relatórios)
-- =====================================================================

-- ESTOQUE por produto: o saldo é calculado, nunca digitado.
CREATE VIEW vw_estoque_produto AS
SELECT p.id                                   AS produto_id,
       p.nome,
       un.sigla                               AS unidade,
       COALESCE(SUM(m.quantidade), 0)         AS saldo,
       p.estoque_minimo,
       COALESCE(SUM(m.quantidade), 0) < p.estoque_minimo AS abaixo_do_minimo,
       ROUND(COALESCE(SUM(m.quantidade), 0) * p.preco_custo, 2) AS valor_em_estoque,
       p.ativo
FROM produto p
JOIN unidade un ON un.id = p.unidade_id
LEFT JOIN movimentacao_estoque m ON m.produto_id = p.id
GROUP BY p.id, p.nome, un.sigla, p.estoque_minimo, p.preco_custo, p.ativo;

-- ESTOQUE por lote, com quantos dias faltam para vencer.
CREATE VIEW vw_estoque_lote AS
SELECT l.id                           AS lote_id,
       p.id                           AS produto_id,
       p.nome                         AS produto,
       l.codigo,
       l.validade,
       DATEDIFF(l.validade, UTC_DATE()) AS dias_para_vencer,
       COALESCE(SUM(m.quantidade), 0) AS saldo
FROM lote l
JOIN produto p ON p.id = l.produto_id
LEFT JOIN movimentacao_estoque m ON m.lote_id = l.id
GROUP BY l.id, p.id, p.nome, l.codigo, l.validade;

-- Alerta: lotes com saldo que vencem dentro do prazo da loja_config (ou já venceram).
CREATE VIEW vw_alerta_validade AS
SELECT el.*
FROM vw_estoque_lote el
CROSS JOIN loja_config c
WHERE c.id = 1
  AND el.saldo > 0
  AND el.validade IS NOT NULL
  AND el.dias_para_vencer <= c.dias_alerta_validade;

-- Alerta: produtos ativos abaixo do estoque mínimo.
CREATE VIEW vw_alerta_estoque_minimo AS
SELECT produto_id, nome, unidade, saldo, estoque_minimo,
       estoque_minimo - saldo AS falta_para_o_minimo
FROM vw_estoque_produto
WHERE ativo AND abaixo_do_minimo;

-- Margem (sobre o custo) e markup de cada produto.
CREATE VIEW vw_produto_margem AS
SELECT id AS produto_id, nome, preco_custo, preco_venda,
       preco_venda - preco_custo AS lucro_unitario,
       CASE WHEN preco_custo = 0 THEN NULL
            ELSE ROUND((preco_venda - preco_custo) / preco_custo * 100, 2) END AS margem_sobre_custo_pct,
       ROUND((preco_venda - preco_custo) / preco_venda * 100, 2) AS margem_sobre_venda_pct
FROM produto;

-- Vendas finalizadas por produto e por mês.
CREATE VIEW vw_vendas_mensais AS
SELECT vi.produto_id,
       CAST(DATE_FORMAT(v.finalizada_em, '%Y-%m-01') AS DATE) AS mes,
       SUM(vi.quantidade) AS quantidade,
       SUM(vi.total)      AS faturamento
FROM venda_item vi
JOIN venda v ON v.id = vi.venda_id
WHERE v.status = 'FINALIZADA'
GROUP BY vi.produto_id, CAST(DATE_FORMAT(v.finalizada_em, '%Y-%m-01') AS DATE);

-- Curva ABC dos últimos N dias (loja_config.dias_relatorio_abc):
-- A = produtos que somam os primeiros 80% do faturamento, B = até 95%, C = o resto.
CREATE VIEW vw_curva_abc AS
WITH faturamento AS (
    SELECT vi.produto_id, SUM(vi.total) AS valor
    FROM venda_item vi
    JOIN venda v ON v.id = vi.venda_id
    CROSS JOIN loja_config c
    WHERE c.id = 1
      AND v.status = 'FINALIZADA'
      AND v.finalizada_em >= UTC_TIMESTAMP() - INTERVAL c.dias_relatorio_abc DAY
    GROUP BY vi.produto_id
),
acumulado AS (
    SELECT produto_id, valor,
           SUM(valor) OVER (ORDER BY valor DESC, produto_id) AS acumulado,
           SUM(valor) OVER ()                                AS total
    FROM faturamento
)
SELECT a.produto_id,
       p.nome,
       a.valor                                AS faturamento,
       ROUND(a.valor / a.total * 100, 2)      AS participacao_pct,
       ROUND(a.acumulado / a.total * 100, 2)  AS acumulado_pct,
       CASE WHEN (a.acumulado - a.valor) < 0.80 * a.total THEN 'A'
            WHEN (a.acumulado - a.valor) < 0.95 * a.total THEN 'B'
            ELSE 'C' END                      AS classe
FROM acumulado a
JOIN produto p ON p.id = a.produto_id;

-- Projeção do mês atual: média móvel ponderada dos 3 meses completos anteriores.
-- Peso 3 para o mês passado, 2 para o retrasado, 1 para o de 3 meses atrás.
CREATE VIEW vw_projecao_mes_atual AS
SELECT q.produto_id,
       q.nome,
       q.mes_projetado,
       q.qtd_mes_1, q.qtd_mes_2, q.qtd_mes_3,
       ROUND((3 * q.qtd_mes_1 + 2 * q.qtd_mes_2 + 1 * q.qtd_mes_3) / 6, 3) AS projecao
FROM (
    SELECT p.id   AS produto_id,
           p.nome,
           m.inicio AS mes_projetado,
           COALESCE(SUM(CASE WHEN vm.mes = m.inicio - INTERVAL 1 MONTH THEN vm.quantidade END), 0) AS qtd_mes_1,
           COALESCE(SUM(CASE WHEN vm.mes = m.inicio - INTERVAL 2 MONTH THEN vm.quantidade END), 0) AS qtd_mes_2,
           COALESCE(SUM(CASE WHEN vm.mes = m.inicio - INTERVAL 3 MONTH THEN vm.quantidade END), 0) AS qtd_mes_3
    FROM produto p
    CROSS JOIN (SELECT CAST(DATE_FORMAT(UTC_DATE(), '%Y-%m-01') AS DATE) AS inicio) m
    LEFT JOIN vw_vendas_mensais vm
           ON vm.produto_id = p.id
          AND vm.mes >= m.inicio - INTERVAL 3 MONTH
          AND vm.mes <  m.inicio
    WHERE p.ativo
    GROUP BY p.id, p.nome, m.inicio
) q;

-- Fechamento de caixa: dinheiro esperado na gaveta x dinheiro contado.
CREATE VIEW vw_fechamento_caixa AS
SELECT s.id AS sessao_caixa_id,
       cx.nome AS caixa,
       s.aberta_em,
       s.fechada_em,
       s.valor_abertura,
       COALESCE(d.dinheiro_liquido, 0)                                                  AS dinheiro_das_vendas,
       COALESCE(su.total_suprimentos, 0)                                                AS suprimentos,
       COALESCE(rc.fiado_em_dinheiro, 0)                                                AS fiado_recebido,
       COALESCE(sg.total_sangrias, 0)                                                   AS sangrias,
       s.valor_abertura + COALESCE(d.dinheiro_liquido, 0) + COALESCE(su.total_suprimentos, 0)
         + COALESCE(rc.fiado_em_dinheiro, 0) - COALESCE(sg.total_sangrias, 0)           AS dinheiro_esperado,
       s.valor_fechamento_informado                                                     AS dinheiro_contado,
       s.valor_fechamento_informado
         - (s.valor_abertura + COALESCE(d.dinheiro_liquido, 0) + COALESCE(su.total_suprimentos, 0)
            + COALESCE(rc.fiado_em_dinheiro, 0) - COALESCE(sg.total_sangrias, 0))       AS diferenca
FROM sessao_caixa s
JOIN caixa cx ON cx.id = s.caixa_id
LEFT JOIN (
    SELECT v.sessao_caixa_id, SUM(pg.valor - pg.troco) AS dinheiro_liquido
    FROM pagamento pg
    JOIN venda v ON v.id = pg.venda_id
    WHERE pg.forma = 'DINHEIRO' AND v.status = 'FINALIZADA'
    GROUP BY v.sessao_caixa_id
) d ON d.sessao_caixa_id = s.id
LEFT JOIN (
    SELECT sessao_caixa_id, SUM(valor) AS total_suprimentos
    FROM suprimento_caixa
    GROUP BY sessao_caixa_id
) su ON su.sessao_caixa_id = s.id
LEFT JOIN (
    SELECT sessao_caixa_id, SUM(valor_principal + multa + juros - desconto) AS fiado_em_dinheiro
    FROM recebimento
    WHERE forma = 'DINHEIRO' AND estornado_em IS NULL AND sessao_caixa_id IS NOT NULL
    GROUP BY sessao_caixa_id
) rc ON rc.sessao_caixa_id = s.id
LEFT JOIN (
    SELECT sessao_caixa_id, SUM(valor) AS total_sangrias
    FROM sangria_caixa
    GROUP BY sessao_caixa_id
) sg ON sg.sessao_caixa_id = s.id;

-- Conferência: vendas cujo subtotal gravado não bate com a soma dos itens,
-- ou cujo pagamento (descontado o troco) não bate com o total.
-- Se esta view mostrar alguma linha, a aplicação tem um defeito.
CREATE VIEW vw_conferencia_venda AS
SELECT v.id AS venda_id, v.numero, v.status,
       v.subtotal                    AS subtotal_gravado,
       COALESCE(i.soma_itens, 0)     AS soma_dos_itens,
       v.total,
       COALESCE(pg.pago_liquido, 0)  AS pago_liquido
FROM venda v
LEFT JOIN (SELECT venda_id, SUM(total) AS soma_itens FROM venda_item GROUP BY venda_id) i
       ON i.venda_id = v.id
LEFT JOIN (SELECT venda_id, SUM(valor - troco) AS pago_liquido FROM pagamento GROUP BY venda_id) pg
       ON pg.venda_id = v.id
WHERE v.subtotal <> COALESCE(i.soma_itens, 0)
   OR (v.status = 'FINALIZADA' AND v.total <> COALESCE(pg.pago_liquido, 0));

-- =====================================================================
-- Scripts de atualização (database/mariadb/atualizacoes) que este esquema
-- já traz: o atualizador.sh não roda de novo num banco criado por aqui.
-- Ao mudar este arquivo junto com um script novo, ponha o nome dele aqui.
-- =====================================================================
CREATE TABLE atualizacao_banco (
    arquivo      VARCHAR(120) NOT NULL PRIMARY KEY,
    aplicada_em  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

INSERT INTO atualizacao_banco (arquivo) VALUES
    ('2026-11-28_fornecedor_fiscal.sql'),
    ('2026-11-28b_codigos_e_fornecedor_do_produto.sql'),
    ('2026-11-28c_unidades_perda_e_despesas.sql'),
    ('2026-11-28d_notas_de_entrada.sql'),
    ('2026-11-28e_lotes_do_item_da_nota.sql'),
    ('2026-12-01_venda_lancada_no_estoque.sql'),
    ('2026-12-04_log_acesso_sem_login_inexistente.sql'),
    ('2026-12-05_contas_a_pagar_e_devolucoes.sql'),
    ('2026-12-05b_pedidos_de_compra.sql'),
    ('2026-12-09_clientes_e_devolucoes.sql'),
    ('2026-12-11_dados_fiscais.sql'),
    ('2026-12-12_pdv.sql'),
    ('2026-12-13_sangria_caixa.sql'),
    ('2026-12-16_suprimento_e_desconto_no_item.sql'),
    ('2026-12-16b_desconto_na_venda.sql'),
    ('2026-12-17_codigo_do_operador.sql'),
    ('2026-12-18_qualquer_negocio.sql'),
    ('2026-12-19_resultado_e_fechamento.sql'),
    ('2026-12-20_auditoria.sql'),
    ('2026-12-21_pdv_terminais_e_chaves.sql'),
    ('2026-12-22_numeracao_das_vendas.sql'),
    ('2026-12-23_fiado_e_contas_a_receber.sql'),
    ('2026-12-24_inventario.sql'),
    ('2026-12-25_nfce_base.sql'),
    ('2026-12-26_auditoria_entidade_id.sql'),
    ('2026-12-27_devolucao_abate_fiado.sql'),
    ('2026-12-28_devolucao_sai_do_caixa.sql');
