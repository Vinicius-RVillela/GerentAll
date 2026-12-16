-- =====================================================================
-- GerentAll: Suprimento de caixa e desconto no item do PDV
-- - tabela suprimento_caixa (reforço de troco; imutável: não altera nem apaga)
-- - triggers do suprimento (só com o caixa aberto) e a da sangria passando a
--   contar os suprimentos no dinheiro disponível na gaveta
-- - venda_item.desconto_autorizado_por: o gerente que autorizou o desconto (F7)
-- - view vw_fechamento_caixa somando os suprimentos
--
-- Para bancos criados ANTES desta versão (rode depois da 2026-12-13):
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-16_suprimento_e_desconto_no_item.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

CREATE TABLE IF NOT EXISTS suprimento_caixa (
    id               UUID          NOT NULL DEFAULT UUID(),
    sessao_caixa_id  UUID          NOT NULL,
    usuario_id       UUID          NOT NULL COMMENT 'Operador ou gerente que pôs o dinheiro',
    valor            DECIMAL(12,2) NOT NULL,
    motivo           VARCHAR(200)  NOT NULL,
    ocorrida_em      DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (id),
    KEY ix_suprimento_sessao_data (sessao_caixa_id, ocorrida_em),
    CONSTRAINT fk_suprimento_sessao  FOREIGN KEY (sessao_caixa_id) REFERENCES sessao_caixa (id),
    CONSTRAINT fk_suprimento_usuario FOREIGN KEY (usuario_id)      REFERENCES usuario (id),
    CONSTRAINT ck_suprimento_valor   CHECK (valor > 0),
    CONSTRAINT ck_suprimento_motivo  CHECK (CHAR_LENGTH(TRIM(motivo)) > 0)
) ENGINE=InnoDB COMMENT='Suprimentos (reforço de troco) do caixa: só INSERT, nunca UPDATE/DELETE';

ALTER TABLE venda_item
    ADD COLUMN IF NOT EXISTS desconto_autorizado_por UUID NULL
        COMMENT 'Gerente ou Admin que autorizou o desconto no item' AFTER desconto;

-- FK e CHECK só se ainda não existem (rodar de novo não dá erro).
SET @tem_fk := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
                WHERE CONSTRAINT_SCHEMA = DATABASE() AND TABLE_NAME = 'venda_item'
                  AND CONSTRAINT_NAME = 'fk_venda_item_autorizou');
SET @sql := IF(@tem_fk = 0,
    'ALTER TABLE venda_item ADD CONSTRAINT fk_venda_item_autorizou FOREIGN KEY (desconto_autorizado_por) REFERENCES usuario (id)',
    'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;

SET @tem_ck := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
                WHERE CONSTRAINT_SCHEMA = DATABASE() AND TABLE_NAME = 'venda_item'
                  AND CONSTRAINT_NAME = 'ck_venda_item_desc_autorizado');
SET @sql := IF(@tem_ck = 0,
    'ALTER TABLE venda_item ADD CONSTRAINT ck_venda_item_desc_autorizado CHECK (desconto = 0 OR desconto_autorizado_por IS NOT NULL)',
    'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;

DELIMITER $$

DROP TRIGGER IF EXISTS tg_sangria_valida$$
CREATE TRIGGER tg_sangria_valida BEFORE INSERT ON sangria_caixa
FOR EACH ROW
BEGIN
    DECLARE v_fechada_em DATETIME(3);
    DECLARE v_abertura DECIMAL(12,2);
    DECLARE v_dinheiro_vendas DECIMAL(12,2);
    DECLARE v_total_sangrias DECIMAL(12,2);
    DECLARE v_total_suprimentos DECIMAL(12,2);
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

    SET v_disponivel = v_abertura + v_dinheiro_vendas + v_total_suprimentos - v_total_sangrias;

    IF NEW.valor > v_disponivel THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Não há dinheiro suficiente na gaveta para esta sangria.';
    END IF;
END$$

DROP TRIGGER IF EXISTS tg_suprimento_valida$$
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

DROP TRIGGER IF EXISTS tg_suprimento_sem_update$$
CREATE TRIGGER tg_suprimento_sem_update BEFORE UPDATE ON suprimento_caixa
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Suprimentos não podem ser alterados.';
END$$

DROP TRIGGER IF EXISTS tg_suprimento_sem_delete$$
CREATE TRIGGER tg_suprimento_sem_delete BEFORE DELETE ON suprimento_caixa
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Suprimentos não podem ser apagados.';
END$$

DELIMITER ;

CREATE OR REPLACE VIEW vw_fechamento_caixa AS
SELECT s.id AS sessao_caixa_id,
       cx.nome AS caixa,
       s.aberta_em,
       s.fechada_em,
       s.valor_abertura,
       COALESCE(d.dinheiro_liquido, 0)                                                  AS dinheiro_das_vendas,
       COALESCE(su.total_suprimentos, 0)                                                AS suprimentos,
       COALESCE(sg.total_sangrias, 0)                                                   AS sangrias,
       s.valor_abertura + COALESCE(d.dinheiro_liquido, 0) + COALESCE(su.total_suprimentos, 0)
         - COALESCE(sg.total_sangrias, 0)                                               AS dinheiro_esperado,
       s.valor_fechamento_informado                                                     AS dinheiro_contado,
       s.valor_fechamento_informado
         - (s.valor_abertura + COALESCE(d.dinheiro_liquido, 0) + COALESCE(su.total_suprimentos, 0)
            - COALESCE(sg.total_sangrias, 0))                                           AS diferenca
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
    SELECT sessao_caixa_id, SUM(valor) AS total_sangrias
    FROM sangria_caixa
    GROUP BY sessao_caixa_id
) sg ON sg.sessao_caixa_id = s.id;

CREATE TABLE IF NOT EXISTS atualizacao_banco (
    arquivo      VARCHAR(120) NOT NULL PRIMARY KEY,
    aplicada_em  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

INSERT IGNORE INTO atualizacao_banco (arquivo) VALUES ('2026-12-16_suprimento_e_desconto_no_item.sql');

SELECT 'Pronto: suprimento_caixa, desconto no item e view vw_fechamento_caixa atualizada.' AS resultado;
