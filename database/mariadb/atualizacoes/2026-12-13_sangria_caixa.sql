-- =====================================================================
-- GerentAll: Sangria de caixa (retirada de dinheiro da gaveta no turno)
-- - tabela sangria_caixa (imutável: não altera nem apaga)
-- - triggers impedindo sangria com caixa fechado ou acima do dinheiro
--   disponível na gaveta
-- - atualização da view vw_fechamento_caixa descontando as sangrias
--
-- Para bancos criados ANTES desta versão (rode depois da 2026-12-12):
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-13_sangria_caixa.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

CREATE TABLE IF NOT EXISTS sangria_caixa (
    id               UUID          NOT NULL DEFAULT UUID(),
    sessao_caixa_id  UUID          NOT NULL,
    usuario_id       UUID          NOT NULL COMMENT 'Operador ou gerente que fez a retirada',
    valor            DECIMAL(12,2) NOT NULL,
    motivo           VARCHAR(200)  NOT NULL,
    ocorrida_em      DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (id),
    KEY ix_sangria_sessao_data (sessao_caixa_id, ocorrida_em),
    CONSTRAINT fk_sangria_sessao  FOREIGN KEY (sessao_caixa_id) REFERENCES sessao_caixa (id),
    CONSTRAINT fk_sangria_usuario FOREIGN KEY (usuario_id)      REFERENCES usuario (id),
    CONSTRAINT ck_sangria_valor   CHECK (valor > 0),
    CONSTRAINT ck_sangria_motivo  CHECK (CHAR_LENGTH(TRIM(motivo)) > 0)
) ENGINE=InnoDB COMMENT='Sangrias (retiradas) do caixa: só INSERT, nunca UPDATE/DELETE';

DELIMITER $$

DROP TRIGGER IF EXISTS tg_sangria_valida$$
CREATE TRIGGER tg_sangria_valida BEFORE INSERT ON sangria_caixa
FOR EACH ROW
BEGIN
    DECLARE v_fechada_em DATETIME(3);
    DECLARE v_abertura DECIMAL(12,2);
    DECLARE v_dinheiro_vendas DECIMAL(12,2);
    DECLARE v_total_sangrias DECIMAL(12,2);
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

    SET v_disponivel = v_abertura + v_dinheiro_vendas - v_total_sangrias;

    IF NEW.valor > v_disponivel THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Não há dinheiro suficiente na gaveta para esta sangria.';
    END IF;
END$$

DROP TRIGGER IF EXISTS tg_sangria_sem_update$$
CREATE TRIGGER tg_sangria_sem_update BEFORE UPDATE ON sangria_caixa
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Sangrias não podem ser alteradas.';
END$$

DROP TRIGGER IF EXISTS tg_sangria_sem_delete$$
CREATE TRIGGER tg_sangria_sem_delete BEFORE DELETE ON sangria_caixa
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Sangrias não podem ser apagadas.';
END$$

DELIMITER ;

CREATE OR REPLACE VIEW vw_fechamento_caixa AS
SELECT s.id AS sessao_caixa_id,
       cx.nome AS caixa,
       s.aberta_em,
       s.fechada_em,
       s.valor_abertura,
       COALESCE(d.dinheiro_liquido, 0)                                                  AS dinheiro_das_vendas,
       COALESCE(sg.total_sangrias, 0)                                                   AS sangrias,
       s.valor_abertura + COALESCE(d.dinheiro_liquido, 0) - COALESCE(sg.total_sangrias, 0) AS dinheiro_esperado,
       s.valor_fechamento_informado                                                     AS dinheiro_contado,
       s.valor_fechamento_informado
         - (s.valor_abertura + COALESCE(d.dinheiro_liquido, 0) - COALESCE(sg.total_sangrias, 0)) AS diferenca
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
    SELECT sessao_caixa_id, SUM(valor) AS total_sangrias
    FROM sangria_caixa
    GROUP BY sessao_caixa_id
) sg ON sg.sessao_caixa_id = s.id;

CREATE TABLE IF NOT EXISTS atualizacao_banco (
    arquivo      VARCHAR(120) NOT NULL PRIMARY KEY,
    aplicada_em  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

INSERT IGNORE INTO atualizacao_banco (arquivo) VALUES ('2026-12-13_sangria_caixa.sql');

SELECT 'Pronto: sangria_caixa e view vw_fechamento_caixa atualizada.' AS resultado;