-- =====================================================================
-- GerentAll: contas a pagar (parcelas da nota e contas lançadas à mão),
-- pagamentos parciais com a forma de pagamento, e devolução ao fornecedor
-- do que veio na nota e não chegou.
--
-- Para bancos criados ANTES desta versão (rode depois da 2026-12-01).
-- Banco novo já nasce assim. Como root:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-05_contas_a_pagar_e_devolucoes.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

-- Contas a pagar: parcelas das notas (duplicatas do XML) e contas lançadas à
-- mão (aluguel, luz...). O saldo é calculado pelos pagamentos, nunca digitado.
CREATE TABLE IF NOT EXISTS conta_pagar (
    id                UUID          NOT NULL DEFAULT UUID(),
    descricao         VARCHAR(200)  NOT NULL,
    fornecedor_id     UUID          NULL,
    nota_entrada_id   UUID          NULL COMMENT 'NULL = lançada à mão',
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
    CONSTRAINT fk_conta_fornecedor FOREIGN KEY (fornecedor_id)   REFERENCES fornecedor (id),
    CONSTRAINT fk_conta_nota       FOREIGN KEY (nota_entrada_id) REFERENCES nota_entrada (id),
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

DELIMITER $$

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

DELIMITER ;

SELECT 'Pronto: contas a pagar e devoluções.' AS resultado;
