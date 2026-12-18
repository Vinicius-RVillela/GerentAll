-- =====================================================================
-- GerentAll 2.5: fiado e contas a receber
-- - cliente: fiado_liberado, limite_credito, prazo_dias, fiado_suspenso_em
-- - loja_config: multa_atraso_pct (até 2%), juros_mes_pct (até 1%), dias_tolerancia_fiado
-- - pagamento.forma ganha FIADO
-- - conta_receber e recebimento
--
-- Para bancos criados ANTES desta versão:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-23_fiado_e_contas_a_receber.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

ALTER TABLE cliente
    ADD COLUMN IF NOT EXISTS fiado_liberado BOOLEAN NOT NULL DEFAULT FALSE COMMENT 'Pode comprar no fiado (RN-3.2)',
    ADD COLUMN IF NOT EXISTS limite_credito DECIMAL(12,2) NOT NULL DEFAULT 0 COMMENT 'Quanto pode dever em aberto no fiado (R$)',
    ADD COLUMN IF NOT EXISTS prazo_dias SMALLINT UNSIGNED NOT NULL DEFAULT 30 COMMENT 'Vencimento do fiado = data da venda + prazo (1 a 120)',
    ADD COLUMN IF NOT EXISTS fiado_suspenso_em DATETIME(3) NULL COMMENT 'Preenchido pelo sistema quando há conta vencida além da tolerância (RN-3.13)';
ALTER TABLE cliente DROP CONSTRAINT IF EXISTS ck_cliente_fiado;
ALTER TABLE cliente ADD CONSTRAINT ck_cliente_fiado CHECK (limite_credito >= 0 AND prazo_dias BETWEEN 1 AND 120);

ALTER TABLE loja_config
    ADD COLUMN IF NOT EXISTS multa_atraso_pct DECIMAL(4,2) NOT NULL DEFAULT 2.00 COMMENT 'Multa única sobre o fiado pago em atraso (máx. 2%, CDC art. 52 §1º)',
    ADD COLUMN IF NOT EXISTS juros_mes_pct DECIMAL(4,2) NOT NULL DEFAULT 1.00 COMMENT 'Juros ao mês sobre o fiado pago em atraso, proporcionais aos dias (máx. 1%)',
    ADD COLUMN IF NOT EXISTS dias_tolerancia_fiado SMALLINT UNSIGNED NOT NULL DEFAULT 5 COMMENT 'Dias depois do vencimento até suspender o fiado do cliente';
ALTER TABLE loja_config DROP CONSTRAINT IF EXISTS ck_loja_config_fiado;
ALTER TABLE loja_config ADD CONSTRAINT ck_loja_config_fiado CHECK (multa_atraso_pct BETWEEN 0 AND 2 AND juros_mes_pct BETWEEN 0 AND 1);

ALTER TABLE pagamento
    MODIFY forma ENUM('DINHEIRO','PIX','DEBITO','CREDITO','VALE','FIADO') NOT NULL;
ALTER TABLE condicao_forma_pagamento
    MODIFY forma ENUM('DINHEIRO','PIX','DEBITO','CREDITO','VALE','FIADO') NOT NULL;


-- ---------------------------------------------------------------------
-- Fiado e contas a receber (2.5)
-- "Vencida" não é situação guardada: é calculada (vencimento < hoje e saldo > 0).
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS conta_receber (
    id            UUID            NOT NULL DEFAULT UUID(),
    numero        BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Número para as pessoas',
    cliente_id    UUID            NOT NULL,
    origem        ENUM('VENDA_FIADO','MANUAL') NOT NULL,
    venda_id      UUID            NULL COMMENT 'A venda do fiado (uma conta por venda); NULL no lançamento manual',
    descricao     VARCHAR(200)    NOT NULL,
    valor         DECIMAL(12,2)   NOT NULL,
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
    CONSTRAINT ck_conta_receber_descricao CHECK (CHAR_LENGTH(TRIM(descricao)) > 0),
    -- RN-3.6: o fiado da venda sempre aponta a venda; o lançamento manual nunca.
    CONSTRAINT ck_conta_receber_origem  CHECK ((origem = 'VENDA_FIADO' AND venda_id IS NOT NULL) OR (origem = 'MANUAL' AND venda_id IS NULL))
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS recebimento (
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

-- Auditoria do fiado (os gatilhos de cliente e loja_config ganham as linhas novas).
DELIMITER $$
DROP TRIGGER IF EXISTS tg_aud_cliente$$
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

DROP TRIGGER IF EXISTS tg_aud_loja$$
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

DROP TRIGGER IF EXISTS tg_aud_conta_receber$$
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

DROP TRIGGER IF EXISTS tg_aud_recebimento$$
CREATE TRIGGER tg_aud_recebimento AFTER INSERT ON recebimento
FOR EACH ROW
BEGIN
    IF NEW.desconto > 0 THEN
        CALL sp_auditar('DESCONTOS', 'ENCARGOS_DISPENSADOS', 'conta_receber', NEW.conta_id, NULL,
            JSON_OBJECT('recebimento_id', NEW.id, 'multa', NEW.multa, 'juros', NEW.juros, 'dispensado', NEW.desconto),
            NEW.recebido_por);
    END IF;
END$$

DROP TRIGGER IF EXISTS tg_aud_recebimento_estorno$$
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
