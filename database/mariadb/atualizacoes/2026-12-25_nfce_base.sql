-- =====================================================================
-- GerentAll 2.6: base da NFC-e (nota fiscal do consumidor), SEM transmissão para a SEFAZ
-- - modulo: aceita o código 'Nfce' (módulo desligado por padrão, em todos os ramos).
-- - documento_fiscal: a nota de cada venda, na fila. Só uma resposta de autorização, com protocolo
--   de 15 números, leva a nota para 'Autorizada' (as CHECKs abaixo repetem essa regra no banco).
--   O número, a série, o ambiente e a chave só nascem na hora de transmitir.
-- - numeracao_nfce: o contador por (ambiente, série), um só para todos os caixas.
-- O CPF do consumidor na nota (cpf_consumidor) é dado pessoal: só existe aqui, a pedido do consumidor.
--
-- Para bancos criados ANTES desta versão:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-25_nfce_base.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

ALTER TABLE modulo DROP CONSTRAINT IF EXISTS ck_modulo_codigo;
ALTER TABLE modulo ADD CONSTRAINT ck_modulo_codigo
    CHECK (codigo IN ('ValidadeLote','Balanca','NfeEntrada','Coletor','Pdv','Fiado','Servicos','Nfce'));

CREATE TABLE IF NOT EXISTS documento_fiscal (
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

CREATE TABLE IF NOT EXISTS numeracao_nfce (
    ambiente       VARCHAR(12)       NOT NULL,
    serie          SMALLINT UNSIGNED NOT NULL,
    ultimo_numero  INT UNSIGNED      NOT NULL DEFAULT 0 COMMENT 'O último número dado: o próximo é este + 1',
    PRIMARY KEY (ambiente, serie),
    CONSTRAINT ck_numeracao_nfce CHECK (ambiente IN ('Homologacao','Producao') AND serie <= 889 AND ultimo_numero < 999999999)
) ENGINE=InnoDB COMMENT='Contador de número da NFC-e por ambiente e série (um só para todos os caixas)';
