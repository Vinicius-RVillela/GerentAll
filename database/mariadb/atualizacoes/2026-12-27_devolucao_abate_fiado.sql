-- =====================================================================
-- GerentAll 2.5: a devolução de mercadoria abate o fiado da venda (RN-3.16)
-- - conta_receber.valor_devolvido: o que devoluções tiraram da dívida (não é dinheiro recebido).
-- - devolucao_cliente.abatido_no_fiado: a parte do valor devolvido que só abateu a dívida; o resto é o
--   que voltou para o cliente.
-- Devoluções registradas antes desta versão ficam como estão: confira as contas dessas vendas.
--
-- Para bancos criados ANTES desta versão:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-27_devolucao_abate_fiado.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

ALTER TABLE conta_receber
    ADD COLUMN IF NOT EXISTS valor_devolvido DECIMAL(12,2) NOT NULL DEFAULT 0
        COMMENT 'O que devoluções de mercadoria tiraram da dívida (RN-3.16)' AFTER valor;
ALTER TABLE conta_receber
    ADD CONSTRAINT IF NOT EXISTS ck_conta_receber_devolvido CHECK (valor_devolvido >= 0 AND valor_devolvido <= valor);

ALTER TABLE devolucao_cliente
    ADD COLUMN IF NOT EXISTS abatido_no_fiado DECIMAL(12,2) NOT NULL DEFAULT 0
        COMMENT 'Parte do valor que abateu o fiado em vez de voltar para o cliente (RN-3.16)' AFTER valor;
ALTER TABLE devolucao_cliente
    ADD CONSTRAINT IF NOT EXISTS ck_devolucao_cliente_abatido CHECK (abatido_no_fiado >= 0 AND abatido_no_fiado <= valor);

DROP TRIGGER IF EXISTS tg_aud_devolucao_cliente;

DELIMITER $$

CREATE TRIGGER tg_aud_devolucao_cliente AFTER INSERT ON devolucao_cliente
FOR EACH ROW
BEGIN
    CALL sp_auditar('DESCONTOS', 'DEVOLUCAO_CLIENTE', 'venda', NEW.venda_id, NULL,
        JSON_OBJECT('devolucao', NEW.numero, 'valor', NEW.valor, 'abatido_no_fiado', NEW.abatido_no_fiado,
                    'ressarcimento', NEW.ressarcimento, 'motivo', NEW.motivo),
        NEW.usuario_id);
END$$

DELIMITER ;

INSERT IGNORE INTO atualizacao_banco (arquivo) VALUES ('2026-12-27_devolucao_abate_fiado.sql');
