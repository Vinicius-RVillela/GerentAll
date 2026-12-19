-- GerentAll: o nome do arquivo de backup (até 53 caracteres) não cabia em auditoria.entidade_id (40).
USE gerentall;

ALTER TABLE auditoria MODIFY entidade_id VARCHAR(120) NULL;

DELIMITER $$

DROP PROCEDURE IF EXISTS sp_auditar$$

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

DELIMITER ;

INSERT IGNORE INTO atualizacao_banco (arquivo) VALUES ('2026-12-26_auditoria_entidade_id.sql');
