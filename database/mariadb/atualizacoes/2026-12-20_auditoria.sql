-- =====================================================================
-- GerentAll 2.0, fase 5: auditoria
-- - auditoria: quem mudou o quê, de onde e quando; só INSERT, com cadeia de
--   hash (cada linha guarda o SHA-256 da anterior + o conteúdo)
-- - auditoria_cadeia: o último hash (trava as gravações em fila)
-- - gatilhos que registram preços, estoque, caixa, descontos, estornos,
--   usuários, bloqueio de cliente, módulos, ramo e tolerância do caixa
--
-- Para bancos criados ANTES desta versão:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-20_auditoria.sql
-- Pode rodar de novo sem estragar nada. O que aconteceu antes não entra.
-- =====================================================================

USE gerentall;


-- Só inclusão (RN-5.1). O gatilho tg_auditoria_cadeia preenche quando,
-- hash_anterior e hash: o que a aplicação mandar nesses campos é ignorado.
-- hash = SHA-256 de hash_anterior|quando|usuario|origem|grupo|acao|entidade|
-- entidade_id|SHA-256(antes)|SHA-256(depois)|ip (RN-5.2; a mesma conta do
-- RegistroDeAuditoria.cs). Sem chave estrangeira para usuario: a auditoria
-- sobrevive ao cadastro. Guarda ids, nunca CPF nem endereço (RN-5.3).
CREATE TABLE IF NOT EXISTS auditoria (
    id             BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    quando         DATETIME(6)     NOT NULL COMMENT 'UTC, posto pelo gatilho',
    usuario_id     UUID            NULL COMMENT 'Quem fez; NULL = o próprio sistema ou alguém sem login',
    origem         VARCHAR(13)     NOT NULL COMMENT 'GERENCIAMENTO, PDV, COLETOR ou SISTEMA',
    grupo          VARCHAR(10)     NOT NULL,
    acao           VARCHAR(30)     NOT NULL,
    entidade       VARCHAR(20)     NOT NULL,
    entidade_id    VARCHAR(40)     NULL,
    antes          LONGTEXT        NULL COMMENT 'JSON',
    depois         LONGTEXT        NULL COMMENT 'JSON',
    ip             VARCHAR(45)     NULL,
    hash_anterior  CHAR(64)        NOT NULL,
    hash           CHAR(64)        NOT NULL,
    PRIMARY KEY (id),
    KEY ix_auditoria_quando (quando),
    KEY ix_auditoria_usuario (usuario_id, quando),
    KEY ix_auditoria_grupo (grupo, quando),
    CONSTRAINT ck_auditoria_origem CHECK (origem IN ('GERENCIAMENTO','PDV','COLETOR','SISTEMA')),
    CONSTRAINT ck_auditoria_grupo CHECK (grupo IN ('PRODUTOS','ESTOQUE','CAIXA','DESCONTOS','PESSOAS','SISTEMA')),
    CONSTRAINT ck_auditoria_acao CHECK (BINARY acao REGEXP '^[A-Z_]+$'),
    CONSTRAINT ck_auditoria_entidade CHECK (BINARY entidade REGEXP '^[a-z_]+$'),
    CONSTRAINT ck_auditoria_entidade_id CHECK (entidade_id IS NULL OR INSTR(entidade_id, '|') = 0),
    CONSTRAINT ck_auditoria_ip CHECK (ip IS NULL OR INSTR(ip, '|') = 0),
    CONSTRAINT ck_auditoria_antes CHECK (antes IS NULL OR JSON_VALID(antes)),
    CONSTRAINT ck_auditoria_depois CHECK (depois IS NULL OR JSON_VALID(depois)),
    CONSTRAINT ck_auditoria_hash CHECK (hash REGEXP '^[0-9a-f]{64}$' AND hash_anterior REGEXP '^[0-9a-f]{64}$')
) ENGINE=InnoDB COMMENT='Auditoria: só INSERT; DELETE só do que passou de 5 anos (RN-5.4)';

-- O último hash da cadeia (uma linha só). O gatilho trava esta linha: duas
-- gravações ao mesmo tempo entram uma depois da outra, sem bifurcar a cadeia.
CREATE TABLE IF NOT EXISTS auditoria_cadeia (
    id           TINYINT UNSIGNED NOT NULL DEFAULT 1,
    ultimo_hash  CHAR(64)         NOT NULL,
    PRIMARY KEY (id),
    CONSTRAINT ck_auditoria_cadeia_linha_unica CHECK (id = 1),
    CONSTRAINT ck_auditoria_cadeia_hash CHECK (ultimo_hash REGEXP '^[0-9a-f]{64}$')
) ENGINE=InnoDB;

INSERT IGNORE INTO auditoria_cadeia (id, ultimo_hash) VALUES (1, REPEAT('0', 64));

DELIMITER $$

-- ---------------------------------------------------------------------
-- Auditoria (fase 5). Quem: o autor gravado na própria linha quando ela
-- tem um; senão @usuario_id. De onde: @origem e @ip, que a aplicação
-- define junto com @usuario_id antes de gravar.
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_auditar$$
CREATE PROCEDURE sp_auditar(p_grupo VARCHAR(10), p_acao VARCHAR(30), p_entidade VARCHAR(20),
                            p_entidade_id VARCHAR(40), p_antes LONGTEXT, p_depois LONGTEXT, p_usuario UUID)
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

-- RN-5.2: encadeia o hash. FOR UPDATE na cadeia: a próxima gravação espera
-- esta terminar (o id também sai na ordem da cadeia).
DROP TRIGGER IF EXISTS tg_auditoria_cadeia$$
CREATE TRIGGER tg_auditoria_cadeia BEFORE INSERT ON auditoria
FOR EACH ROW
BEGIN
    DECLARE anterior CHAR(64);
    SELECT ultimo_hash INTO anterior FROM auditoria_cadeia WHERE id = 1 FOR UPDATE;
    IF anterior IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A cadeia da auditoria sumiu (tabela auditoria_cadeia).';
    END IF;
    SET NEW.quando = UTC_TIMESTAMP(6);
    SET NEW.hash_anterior = anterior;
    SET NEW.hash = SHA2(CONCAT_WS('|', anterior, DATE_FORMAT(NEW.quando, '%Y-%m-%d %H:%i:%s.%f'),
        IFNULL(CAST(NEW.usuario_id AS CHAR), ''), NEW.origem, NEW.grupo, NEW.acao, NEW.entidade, IFNULL(NEW.entidade_id, ''),
        SHA2(IFNULL(NEW.antes, ''), 256), SHA2(IFNULL(NEW.depois, ''), 256), IFNULL(NEW.ip, '')), 256);
    UPDATE auditoria_cadeia SET ultimo_hash = NEW.hash WHERE id = 1;
END$$

DROP TRIGGER IF EXISTS tg_auditoria_sem_update$$
CREATE TRIGGER tg_auditoria_sem_update BEFORE UPDATE ON auditoria
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A auditoria não pode ser alterada.';
END$$

-- RN-5.4: só sai o que passou de 5 anos (a limpeza diária faz isso e registra).
DROP TRIGGER IF EXISTS tg_auditoria_sem_delete$$
CREATE TRIGGER tg_auditoria_sem_delete BEFORE DELETE ON auditoria
FOR EACH ROW
BEGIN
    IF OLD.quando >= UTC_TIMESTAMP(6) - INTERVAL 5 YEAR THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A auditoria só apaga registros com mais de 5 anos.';
    END IF;
END$$

DROP TRIGGER IF EXISTS tg_auditoria_cadeia_sem_delete$$
CREATE TRIGGER tg_auditoria_cadeia_sem_delete BEFORE DELETE ON auditoria_cadeia
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A cadeia da auditoria não pode ser apagada.';
END$$

-- Preços e produtos: preço de venda, custo, tipo, unidade e ativação.
DROP TRIGGER IF EXISTS tg_aud_produto$$
CREATE TRIGGER tg_aud_produto AFTER UPDATE ON produto
FOR EACH ROW
BEGIN
    IF NOT (OLD.preco_venda <=> NEW.preco_venda) OR NOT (OLD.preco_custo <=> NEW.preco_custo)
       OR NOT (OLD.tipo <=> NEW.tipo) OR NOT (OLD.unidade_id <=> NEW.unidade_id)
       OR NOT (OLD.ativo <=> NEW.ativo) THEN
        CALL sp_auditar('PRODUTOS', 'PRODUTO_ALTERADO', 'produto', NEW.id,
            JSON_OBJECT('preco_venda', OLD.preco_venda, 'preco_custo', OLD.preco_custo, 'tipo', OLD.tipo,
                        'unidade_id', OLD.unidade_id, 'ativo', OLD.ativo = 1),
            JSON_OBJECT('preco_venda', NEW.preco_venda, 'preco_custo', NEW.preco_custo, 'tipo', NEW.tipo,
                        'unidade_id', NEW.unidade_id, 'ativo', NEW.ativo = 1),
            NULL);
    END IF;
END$$

-- Estoque: ajuste (inclusive o do inventário) e perda.
DROP TRIGGER IF EXISTS tg_aud_estoque$$
CREATE TRIGGER tg_aud_estoque AFTER INSERT ON movimentacao_estoque
FOR EACH ROW
BEGIN
    IF NEW.tipo IN ('AJUSTE', 'AVARIA') THEN
        CALL sp_auditar('ESTOQUE', IF(NEW.tipo = 'AJUSTE', 'ESTOQUE_AJUSTE', 'ESTOQUE_PERDA'), 'produto', NEW.produto_id,
            NULL,
            JSON_OBJECT('movimentacao', NEW.id, 'lote_id', NEW.lote_id, 'quantidade', NEW.quantidade,
                        'motivo', NEW.motivo),
            NEW.usuario_id);
    END IF;
END$$

-- Caixa: abertura, fechamento (pela fotografia, que traz a diferença),
-- sangria, suprimento e venda cancelada.
DROP TRIGGER IF EXISTS tg_aud_caixa_aberto$$
CREATE TRIGGER tg_aud_caixa_aberto AFTER INSERT ON sessao_caixa
FOR EACH ROW
BEGIN
    CALL sp_auditar('CAIXA', 'CAIXA_ABERTO', 'sessao_caixa', NEW.id, NULL,
        JSON_OBJECT('caixa_id', NEW.caixa_id, 'valor_abertura', NEW.valor_abertura), NEW.aberta_por);
END$$

DROP TRIGGER IF EXISTS tg_aud_caixa_fechado$$
CREATE TRIGGER tg_aud_caixa_fechado AFTER INSERT ON relatorio_fechamento
FOR EACH ROW
BEGIN
    CALL sp_auditar('CAIXA', 'CAIXA_FECHADO', 'sessao_caixa', NEW.sessao_caixa_id, NULL,
        JSON_OBJECT('esperado', CAST(JSON_VALUE(NEW.conteudo, '$.dinheiroEsperado') AS DECIMAL(12,2)),
                    'contado', CAST(JSON_VALUE(NEW.conteudo, '$.valorContado') AS DECIMAL(12,2)),
                    'diferenca', CAST(JSON_VALUE(NEW.conteudo, '$.diferenca') AS DECIMAL(12,2)),
                    'justificativa', JSON_VALUE(NEW.conteudo, '$.justificativa')),
        (SELECT fechada_por FROM sessao_caixa WHERE id = NEW.sessao_caixa_id));
END$$

DROP TRIGGER IF EXISTS tg_aud_sangria$$
CREATE TRIGGER tg_aud_sangria AFTER INSERT ON sangria_caixa
FOR EACH ROW
BEGIN
    CALL sp_auditar('CAIXA', 'CAIXA_SANGRIA', 'sessao_caixa', NEW.sessao_caixa_id, NULL,
        JSON_OBJECT('valor', NEW.valor, 'motivo', NEW.motivo), NEW.usuario_id);
END$$

DROP TRIGGER IF EXISTS tg_aud_suprimento$$
CREATE TRIGGER tg_aud_suprimento AFTER INSERT ON suprimento_caixa
FOR EACH ROW
BEGIN
    CALL sp_auditar('CAIXA', 'CAIXA_SUPRIMENTO', 'sessao_caixa', NEW.sessao_caixa_id, NULL,
        JSON_OBJECT('valor', NEW.valor, 'motivo', NEW.motivo), NEW.usuario_id);
END$$

-- Descontos: o da venda toda e o do item, com quem autorizou.
DROP TRIGGER IF EXISTS tg_aud_venda_desconto$$
CREATE TRIGGER tg_aud_venda_desconto AFTER INSERT ON venda
FOR EACH ROW
BEGIN
    IF NEW.desconto_na_venda > 0 AND NEW.desconto_autorizado_por IS NOT NULL THEN
        CALL sp_auditar('DESCONTOS', 'DESCONTO_NA_VENDA', 'venda', NEW.id, NULL,
            JSON_OBJECT('numero', NEW.numero, 'operador_id', NEW.usuario_id, 'subtotal', NEW.subtotal,
                        'desconto', NEW.desconto_na_venda),
            NEW.desconto_autorizado_por);
    END IF;
END$$

DROP TRIGGER IF EXISTS tg_aud_venda_cancelada$$
CREATE TRIGGER tg_aud_venda_cancelada AFTER UPDATE ON venda
FOR EACH ROW
BEGIN
    IF NEW.status = 'CANCELADA' AND NOT (OLD.status <=> 'CANCELADA') THEN
        CALL sp_auditar('CAIXA', 'VENDA_CANCELADA', 'venda', NEW.id, NULL,
            JSON_OBJECT('numero', NEW.numero, 'total', NEW.total, 'motivo', NEW.motivo_cancelamento),
            NEW.cancelada_por);
    END IF;
END$$

DROP TRIGGER IF EXISTS tg_aud_item_desconto$$
CREATE TRIGGER tg_aud_item_desconto AFTER INSERT ON venda_item
FOR EACH ROW
BEGIN
    IF NEW.desconto > 0 AND NEW.desconto_autorizado_por IS NOT NULL THEN
        CALL sp_auditar('DESCONTOS', 'DESCONTO_NO_ITEM', 'venda', NEW.venda_id, NULL,
            JSON_OBJECT('produto_id', NEW.produto_id, 'quantidade', NEW.quantidade,
                        'preco_unitario', NEW.preco_unitario, 'desconto', NEW.desconto),
            NEW.desconto_autorizado_por);
    END IF;
END$$

-- Estorno: a devolução de cliente devolve dinheiro, Pix, troca ou vale.
DROP TRIGGER IF EXISTS tg_aud_devolucao_cliente$$
CREATE TRIGGER tg_aud_devolucao_cliente AFTER INSERT ON devolucao_cliente
FOR EACH ROW
BEGIN
    CALL sp_auditar('DESCONTOS', 'DEVOLUCAO_CLIENTE', 'venda', NEW.venda_id, NULL,
        JSON_OBJECT('devolucao', NEW.numero, 'valor', NEW.valor, 'ressarcimento', NEW.ressarcimento,
                    'motivo', NEW.motivo),
        NEW.usuario_id);
END$$

-- Pessoas: usuário criado, perfil, senha trocada (nunca o hash), ativação.
DROP TRIGGER IF EXISTS tg_aud_usuario_criado$$
CREATE TRIGGER tg_aud_usuario_criado AFTER INSERT ON usuario
FOR EACH ROW
BEGIN
    CALL sp_auditar('PESSOAS', 'USUARIO_CRIADO', 'usuario', NEW.id, NULL,
        JSON_OBJECT('perfil_id', NEW.perfil_id, 'ativo', NEW.ativo = 1), NULL);
END$$

DROP TRIGGER IF EXISTS tg_aud_usuario$$
CREATE TRIGGER tg_aud_usuario AFTER UPDATE ON usuario
FOR EACH ROW
BEGIN
    IF NOT (OLD.perfil_id <=> NEW.perfil_id) THEN
        CALL sp_auditar('PESSOAS', 'USUARIO_PERFIL', 'usuario', NEW.id,
            JSON_OBJECT('perfil_id', OLD.perfil_id), JSON_OBJECT('perfil_id', NEW.perfil_id), NULL);
    END IF;
    IF NOT (OLD.senha_hash <=> NEW.senha_hash) THEN
        CALL sp_auditar('PESSOAS', 'USUARIO_SENHA', 'usuario', NEW.id, NULL, NULL, NULL);
    END IF;
    IF NOT (OLD.ativo <=> NEW.ativo) THEN
        CALL sp_auditar('PESSOAS', 'USUARIO_ATIVO', 'usuario', NEW.id,
            JSON_OBJECT('ativo', OLD.ativo = 1), JSON_OBJECT('ativo', NEW.ativo = 1), NULL);
    END IF;
END$$

-- Bloqueio de cliente: só o id e o sim/não (o motivo pode ter dado pessoal).
DROP TRIGGER IF EXISTS tg_aud_cliente$$
CREATE TRIGGER tg_aud_cliente AFTER UPDATE ON cliente
FOR EACH ROW
BEGIN
    IF NOT (OLD.bloqueado <=> NEW.bloqueado) THEN
        CALL sp_auditar('PESSOAS', 'CLIENTE_BLOQUEIO', 'cliente', NEW.id,
            JSON_OBJECT('bloqueado', OLD.bloqueado = 1), JSON_OBJECT('bloqueado', NEW.bloqueado = 1), NULL);
    END IF;
END$$

-- Sistema: módulos, ramo e tolerância do caixa (RN-2.7).
DROP TRIGGER IF EXISTS tg_aud_modulo_novo$$
CREATE TRIGGER tg_aud_modulo_novo AFTER INSERT ON modulo
FOR EACH ROW
BEGIN
    CALL sp_auditar('SISTEMA', 'MODULO', 'modulo', NEW.codigo, NULL,
        JSON_OBJECT('ativo', NEW.ativo = 1), NEW.alterado_por);
END$$

DROP TRIGGER IF EXISTS tg_aud_modulo$$
CREATE TRIGGER tg_aud_modulo AFTER UPDATE ON modulo
FOR EACH ROW
BEGIN
    IF NOT (OLD.ativo <=> NEW.ativo) THEN
        CALL sp_auditar('SISTEMA', 'MODULO', 'modulo', NEW.codigo,
            JSON_OBJECT('ativo', OLD.ativo = 1), JSON_OBJECT('ativo', NEW.ativo = 1), NEW.alterado_por);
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
END$$

DELIMITER ;

INSERT IGNORE INTO atualizacao_banco (arquivo) VALUES ('2026-12-20_auditoria.sql');
SELECT 'Pronto: auditoria com cadeia de hash.' AS resultado;
