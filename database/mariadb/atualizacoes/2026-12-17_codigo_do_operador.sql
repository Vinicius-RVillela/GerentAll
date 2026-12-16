-- =====================================================================
-- GerentAll: Código do Operador no PDV
-- - usuario.codigo_pdv: o Operador entra no PDV só com o código (0001 a 9999)
-- - usuario.email passa a aceitar NULL (o Operador pode não ter e-mail)
-- - Operadores que já existem ganham um código, em ordem de cadastro
--
-- Para bancos criados ANTES desta versão:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-17_codigo_do_operador.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

ALTER TABLE usuario
    MODIFY COLUMN email VARCHAR(254) NULL COMMENT 'Sempre minúsculo e sem espaços; o Operador pode não ter',
    ADD COLUMN IF NOT EXISTS codigo_pdv SMALLINT UNSIGNED NULL
        COMMENT 'Código do Operador no PDV (0001 a 9999), em sequência' AFTER email;

-- Os Operadores sem código ganham o próximo, na ordem em que foram cadastrados.
SET @ultimo := (SELECT COALESCE(MAX(codigo_pdv), 0) FROM usuario);
UPDATE usuario u
JOIN (SELECT id, ROW_NUMBER() OVER (ORDER BY criado_em, id) AS n
      FROM usuario WHERE perfil_id = 3 AND codigo_pdv IS NULL) novos ON novos.id = u.id
SET u.codigo_pdv = @ultimo + novos.n;

-- Índice e CHECKs só se ainda não existem (rodar de novo não dá erro).
SET @tem := (SELECT COUNT(*) FROM information_schema.STATISTICS
             WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'usuario' AND INDEX_NAME = 'uq_usuario_codigo_pdv');
SET @sql := IF(@tem = 0, 'ALTER TABLE usuario ADD UNIQUE KEY uq_usuario_codigo_pdv (codigo_pdv)', 'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;

SET @tem := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
             WHERE CONSTRAINT_SCHEMA = DATABASE() AND TABLE_NAME = 'usuario' AND CONSTRAINT_NAME = 'ck_usuario_email_ou_operador');
SET @sql := IF(@tem = 0,
    'ALTER TABLE usuario ADD CONSTRAINT ck_usuario_email_ou_operador CHECK (email IS NOT NULL OR perfil_id = 3)',
    'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;

SET @tem := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
             WHERE CONSTRAINT_SCHEMA = DATABASE() AND TABLE_NAME = 'usuario' AND CONSTRAINT_NAME = 'ck_usuario_codigo_pdv');
SET @sql := IF(@tem = 0,
    'ALTER TABLE usuario ADD CONSTRAINT ck_usuario_codigo_pdv CHECK (codigo_pdv IS NULL OR (perfil_id = 3 AND codigo_pdv BETWEEN 1 AND 9999))',
    'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;

CREATE TABLE IF NOT EXISTS atualizacao_banco (
    arquivo      VARCHAR(120) NOT NULL PRIMARY KEY,
    aplicada_em  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

INSERT IGNORE INTO atualizacao_banco (arquivo) VALUES ('2026-12-17_codigo_do_operador.sql');

-- Os códigos dos Operadores, para o Admin passar a cada um.
SELECT LPAD(codigo_pdv, 4, '0') AS codigo, nome, IF(ativo, 'ativo', 'desativado') AS situacao
FROM usuario WHERE perfil_id = 3 ORDER BY codigo_pdv;

SELECT 'Pronto: código do Operador no PDV.' AS resultado;
