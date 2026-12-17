-- =====================================================================
-- GerentAll 2.0, fase 4: resultado, fluxo de caixa e fechamento
-- - loja_config.tolerancia_diferenca_caixa: diferença na gaveta aceita sem
--   justificativa (padrão R$ 2,00)
-- - sessao_caixa.justificativa_diferenca: por que a gaveta não bateu
-- - relatorio_fechamento: fotografia do fechamento (JSON + SHA-256), só INSERT
-- - condicao_forma_pagamento: taxa e prazo de repasse de cada forma do caixa
--
-- Para bancos criados ANTES desta versão:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-19_resultado_e_fechamento.sql
-- Pode rodar de novo sem estragar nada. Os caixas fechados antes ficam sem
-- fotografia (a 2ª via deles avisa isso).
-- =====================================================================

USE gerentall;

ALTER TABLE loja_config
    ADD COLUMN IF NOT EXISTS tolerancia_diferenca_caixa DECIMAL(8,2) NOT NULL DEFAULT 2.00
        COMMENT 'Diferença na gaveta aceita sem justificativa (R$)' AFTER ramo;

SET @tem := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
             WHERE CONSTRAINT_SCHEMA = DATABASE() AND TABLE_NAME = 'loja_config' AND CONSTRAINT_NAME = 'ck_loja_config_tolerancia');
SET @sql := IF(@tem = 0, 'ALTER TABLE loja_config ADD CONSTRAINT ck_loja_config_tolerancia CHECK (tolerancia_diferenca_caixa >= 0 AND tolerancia_diferenca_caixa <= 1000)', 'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;

ALTER TABLE sessao_caixa
    ADD COLUMN IF NOT EXISTS justificativa_diferenca VARCHAR(300) NULL
        COMMENT 'Por que a gaveta não bateu (diferença acima da tolerância)' AFTER valor_fechamento_informado;

CREATE TABLE IF NOT EXISTS relatorio_fechamento (
    sessao_caixa_id  UUID         NOT NULL,
    conteudo         LONGTEXT     NOT NULL COMMENT 'O relatório completo, como foi impresso',
    hash             CHAR(64)     NOT NULL COMMENT 'SHA-256 do conteúdo (UTF-8), em hexadecimal',
    gerado_em        DATETIME(3)  NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (sessao_caixa_id),
    CONSTRAINT fk_relfech_sessao FOREIGN KEY (sessao_caixa_id) REFERENCES sessao_caixa (id),
    CONSTRAINT ck_relfech_conteudo CHECK (JSON_VALID(conteudo)),
    CONSTRAINT ck_relfech_hash CHECK (hash REGEXP '^[0-9a-f]{64}$')
) ENGINE=InnoDB COMMENT='Relatório de fechamento do caixa: só INSERT, nunca UPDATE/DELETE';

CREATE TABLE IF NOT EXISTS condicao_forma_pagamento (
    forma            ENUM('DINHEIRO','PIX','DEBITO','CREDITO','VALE') NOT NULL,
    taxa_percentual  DECIMAL(5,2)      NOT NULL DEFAULT 0,
    prazo_dias       SMALLINT UNSIGNED NOT NULL DEFAULT 0,
    alterado_por     UUID              NULL,
    alterado_em      DATETIME(3)       NULL,
    PRIMARY KEY (forma),
    CONSTRAINT fk_condforma_usuario FOREIGN KEY (alterado_por) REFERENCES usuario (id),
    CONSTRAINT ck_condforma_taxa  CHECK (taxa_percentual >= 0 AND taxa_percentual <= 20),
    CONSTRAINT ck_condforma_prazo CHECK (prazo_dias <= 120)
) ENGINE=InnoDB;

DELIMITER $$

DROP TRIGGER IF EXISTS tg_relfech_valida$$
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

DROP TRIGGER IF EXISTS tg_relfech_sem_update$$
CREATE TRIGGER tg_relfech_sem_update BEFORE UPDATE ON relatorio_fechamento
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O relatório de fechamento não pode ser alterado.';
END$$

DROP TRIGGER IF EXISTS tg_relfech_sem_delete$$
CREATE TRIGGER tg_relfech_sem_delete BEFORE DELETE ON relatorio_fechamento
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O relatório de fechamento não pode ser apagado.';
END$$

DELIMITER ;

INSERT IGNORE INTO atualizacao_banco (arquivo) VALUES ('2026-12-19_resultado_e_fechamento.sql');
SELECT 'Pronto: resultado do mês, fluxo de caixa, relatório dos operadores e fotografia do fechamento.' AS resultado;
