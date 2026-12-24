-- =====================================================================
-- GerentAll 2.5: a devolução de cliente em dinheiro sai do caixa
-- - sangria_caixa.devolucao_cliente_id: a retirada que pagou a devolução
-- - a trava da sangria passa a somar o fiado recebido em dinheiro no turno
--   (o programa já somava; o banco recusava retirar esse dinheiro)
-- - a view de fechamento mostra o fiado recebido
--
-- Para bancos criados ANTES desta versão (rode depois da 2026-12-27):
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-28_devolucao_sai_do_caixa.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

ALTER TABLE sangria_caixa
    ADD COLUMN IF NOT EXISTS devolucao_cliente_id UUID NULL
        COMMENT 'A devolução de cliente que este dinheiro pagou' AFTER chave_idempotencia;
ALTER TABLE sangria_caixa
    ADD UNIQUE KEY IF NOT EXISTS uq_sangria_devolucao (devolucao_cliente_id);
ALTER TABLE sangria_caixa
    ADD CONSTRAINT fk_sangria_devolucao FOREIGN KEY IF NOT EXISTS (devolucao_cliente_id)
        REFERENCES devolucao_cliente (id);

DROP TRIGGER IF EXISTS tg_sangria_valida;

DELIMITER $$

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

DELIMITER ;

CREATE OR REPLACE VIEW vw_fechamento_caixa AS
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

INSERT IGNORE INTO atualizacao_banco (arquivo) VALUES ('2026-12-28_devolucao_sai_do_caixa.sql');
