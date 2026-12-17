-- =====================================================================
-- GerentAll 2.0, fase 2: qualquer negócio
-- - loja_config.ramo: o ramo do negócio (define os módulos ligados por padrão)
-- - modulo: módulos que a empresa liga ou desliga (sem linha = como na 1.0)
-- - unidade: casas decimais, ativa, sigla de até 6 e as unidades novas do
--   sistema (M, M2, PC, PAR, SC, H); a empresa cria as dela do id 50 em diante
-- - produto.tipo: Produto ou Servico (serviço vende sem estoque)
-- - gatilhos: casas da unidade e serviço sem estoque no livro-razão;
--   sigla, casas e apagar unidade; histórico do tipo do produto
--
-- Para bancos criados ANTES desta versão:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-18_qualquer_negocio.sql
-- Pode rodar de novo sem estragar nada. Quem vem da 1.0 vê o sistema igual a antes.
-- =====================================================================

USE gerentall;

-- Ramo do negócio --------------------------------------------------------
ALTER TABLE loja_config
    ADD COLUMN IF NOT EXISTS ramo VARCHAR(25) NOT NULL DEFAULT 'Mercado'
        COMMENT 'Ramo do negócio: define os módulos ligados por padrão' AFTER dias_relatorio_abc;

SET @tem := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
             WHERE CONSTRAINT_SCHEMA = DATABASE() AND TABLE_NAME = 'loja_config' AND CONSTRAINT_NAME = 'ck_loja_config_ramo');
SET @sql := IF(@tem = 0, 'ALTER TABLE loja_config ADD CONSTRAINT ck_loja_config_ramo CHECK (ramo IN (''Mercado'',''Varejo'',''MaterialDeConstrucao'',''Farmacia'',''Restaurante'',''Servicos'',''Distribuidora'',''Outro''))', 'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;

-- Módulos ----------------------------------------------------------------
CREATE TABLE IF NOT EXISTS modulo (
    codigo        VARCHAR(20)  NOT NULL,
    ativo         BOOLEAN      NOT NULL,
    alterado_por  UUID         NULL,
    alterado_em   DATETIME(3)  NULL,
    PRIMARY KEY (codigo),
    CONSTRAINT fk_modulo_usuario FOREIGN KEY (alterado_por) REFERENCES usuario (id),
    CONSTRAINT ck_modulo_codigo CHECK (codigo IN ('ValidadeLote','Balanca','NfeEntrada','Coletor','Pdv','Fiado','Servicos'))
) ENGINE=InnoDB;

-- Unidades ---------------------------------------------------------------
ALTER TABLE unidade
    MODIFY COLUMN sigla VARCHAR(6) NOT NULL,
    ADD COLUMN IF NOT EXISTS casas_decimais TINYINT UNSIGNED NOT NULL DEFAULT 0
        COMMENT 'Casas da quantidade: UN 0, M 2, KG 3' AFTER aceita_fracao,
    ADD COLUMN IF NOT EXISTS ativa BOOLEAN NOT NULL DEFAULT TRUE
        COMMENT 'Desativada não entra em produto novo' AFTER casas_decimais;

-- KG e L (as que aceitavam fração) ficam com 3 casas, como antes.
UPDATE unidade SET casas_decimais = 3 WHERE aceita_fracao AND casas_decimais = 0;

INSERT IGNORE INTO unidade (id, sigla, descricao, aceita_fracao, casas_decimais) VALUES
    (6,  'M',   'Metro',          TRUE,  2),
    (7,  'M2',  'Metro quadrado', TRUE,  2),
    (8,  'PC',  'Peça',           FALSE, 0),
    (9,  'PAR', 'Par',            FALSE, 0),
    (10, 'SC',  'Saco',           FALSE, 0),
    (11, 'H',   'Hora',           TRUE,  2);

SET @tem := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
             WHERE CONSTRAINT_SCHEMA = DATABASE() AND TABLE_NAME = 'unidade' AND CONSTRAINT_NAME = 'ck_unidade_sigla');
SET @sql := IF(@tem = 0, 'ALTER TABLE unidade ADD CONSTRAINT ck_unidade_sigla CHECK (BINARY sigla REGEXP ''^[A-Z][A-Z0-9]{0,5}$'')', 'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;

SET @tem := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
             WHERE CONSTRAINT_SCHEMA = DATABASE() AND TABLE_NAME = 'unidade' AND CONSTRAINT_NAME = 'ck_unidade_casas');
SET @sql := IF(@tem = 0, 'ALTER TABLE unidade ADD CONSTRAINT ck_unidade_casas CHECK (casas_decimais <= 3 AND aceita_fracao = (casas_decimais > 0))', 'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;

-- Produto ou serviço -----------------------------------------------------
ALTER TABLE produto
    ADD COLUMN IF NOT EXISTS tipo VARCHAR(10) NOT NULL DEFAULT 'Produto'
        COMMENT 'Produto (tem estoque) ou Servico (vende sem estoque)' AFTER unidade_id;

SET @tem := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
             WHERE CONSTRAINT_SCHEMA = DATABASE() AND TABLE_NAME = 'produto' AND CONSTRAINT_NAME = 'ck_produto_tipo');
SET @sql := IF(@tem = 0, 'ALTER TABLE produto ADD CONSTRAINT ck_produto_tipo CHECK (tipo IN (''Produto'',''Servico'') AND (tipo = ''Produto'' OR estoque_minimo = 0))', 'SELECT 1');
PREPARE passo FROM @sql; EXECUTE passo; DEALLOCATE PREPARE passo;

-- Gatilhos (os mesmos do 01_estrutura.sql) -------------------------------
DROP TRIGGER IF EXISTS tg_unidade_valida_update;
DROP TRIGGER IF EXISTS tg_unidade_valida_delete;
DROP TRIGGER IF EXISTS tg_produto_historico;
DROP TRIGGER IF EXISTS tg_mov_valida;

DELIMITER $$

CREATE TRIGGER tg_unidade_valida_update BEFORE UPDATE ON unidade
FOR EACH ROW
BEGIN
    IF NOT (NEW.sigla <=> OLD.sigla) OR NEW.id <> OLD.id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A sigla e o id da unidade não mudam.';
    END IF;
    IF NEW.casas_decimais < OLD.casas_decimais
       AND EXISTS (SELECT 1 FROM produto WHERE unidade_id = OLD.id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Unidade em uso: as casas decimais só podem aumentar.';
    END IF;
END$$

CREATE TRIGGER tg_unidade_valida_delete BEFORE DELETE ON unidade
FOR EACH ROW
BEGIN
    IF OLD.id < 50 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Unidade do sistema não se apaga: desative.';
    END IF;
END$$

CREATE TRIGGER tg_produto_historico AFTER UPDATE ON produto
FOR EACH ROW
BEGIN
    IF NOT (OLD.nome <=> NEW.nome) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'nome', OLD.nome, NEW.nome, @usuario_id);
    END IF;
    IF NOT (OLD.preco_custo <=> NEW.preco_custo) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'preco_custo', OLD.preco_custo, NEW.preco_custo, @usuario_id);
    END IF;
    IF NOT (OLD.preco_venda <=> NEW.preco_venda) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'preco_venda', OLD.preco_venda, NEW.preco_venda, @usuario_id);
    END IF;
    IF NOT (OLD.codigo_barras <=> NEW.codigo_barras) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'codigo_barras', OLD.codigo_barras, NEW.codigo_barras, @usuario_id);
    END IF;
    IF NOT (OLD.estoque_minimo <=> NEW.estoque_minimo) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'estoque_minimo', OLD.estoque_minimo, NEW.estoque_minimo, @usuario_id);
    END IF;
    IF NOT (OLD.unidade_id <=> NEW.unidade_id) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'unidade_id', OLD.unidade_id, NEW.unidade_id, @usuario_id);
    END IF;
    IF NOT (OLD.tipo <=> NEW.tipo) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'tipo', OLD.tipo, NEW.tipo, @usuario_id);
    END IF;
    IF NOT (OLD.categoria_id <=> NEW.categoria_id) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'categoria_id', OLD.categoria_id, NEW.categoria_id, @usuario_id);
    END IF;
    IF NOT (OLD.fornecedor_id <=> NEW.fornecedor_id) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'fornecedor_id', OLD.fornecedor_id, NEW.fornecedor_id, @usuario_id);
    END IF;
    IF NOT (OLD.ativo <=> NEW.ativo) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'ativo', OLD.ativo, NEW.ativo, @usuario_id);
    END IF;
    IF NOT (OLD.ncm <=> NEW.ncm) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'ncm', OLD.ncm, NEW.ncm, @usuario_id);
    END IF;
    IF NOT (OLD.cest <=> NEW.cest) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'cest', OLD.cest, NEW.cest, @usuario_id);
    END IF;
    IF NOT (OLD.origem <=> NEW.origem) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'origem', OLD.origem, NEW.origem, @usuario_id);
    END IF;
    IF NOT (OLD.tributacao_icms <=> NEW.tributacao_icms) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'tributacao_icms', OLD.tributacao_icms, NEW.tributacao_icms, @usuario_id);
    END IF;
    IF NOT (OLD.aliquota_icms <=> NEW.aliquota_icms) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'aliquota_icms', OLD.aliquota_icms, NEW.aliquota_icms, @usuario_id);
    END IF;
    IF NOT (OLD.tributacao_pis_cofins <=> NEW.tributacao_pis_cofins) THEN
        INSERT INTO historico_produto (produto_id, campo, valor_antigo, valor_novo, usuario_id)
        VALUES (NEW.id, 'tributacao_pis_cofins', OLD.tributacao_pis_cofins, NEW.tributacao_pis_cofins, @usuario_id);
    END IF;
END$$

CREATE TRIGGER tg_mov_valida BEFORE INSERT ON movimentacao_estoque
FOR EACH ROW
BEGIN
    DECLARE v_perfil TINYINT UNSIGNED;
    DECLARE v_casas TINYINT UNSIGNED;
    DECLARE v_tipo VARCHAR(10);
    DECLARE v_ativo_produto BOOLEAN;
    DECLARE v_saldo DECIMAL(14,3);
    DECLARE v_saldo_lote DECIMAL(14,3);

    -- Trava a linha do produto: duas vendas ao mesmo tempo do mesmo produto
    -- esperam uma pela outra, e as duas não "veem" o mesmo saldo antigo.
    SELECT u.casas_decimais, p.tipo, p.ativo INTO v_casas, v_tipo, v_ativo_produto
    FROM produto p JOIN unidade u ON u.id = p.unidade_id
    WHERE p.id = NEW.produto_id
    FOR UPDATE;

    -- 1) AJUSTE só por Gerente ou Admin (regra do plano).
    IF NEW.tipo = 'AJUSTE' THEN
        SELECT perfil_id INTO v_perfil FROM usuario WHERE id = NEW.usuario_id;
        IF v_perfil NOT IN (1, 2) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ajuste de estoque só pode ser feito por Gerente ou Admin.';
        END IF;
    END IF;

    -- 2) Serviço não tem estoque: nenhuma movimentação.
    IF v_tipo = 'Servico' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Serviço não tem estoque.';
    END IF;

    -- 2b) A quantidade respeita as casas da unidade (1,5 lata não; 2,50 m sim).
    IF ROUND(NEW.quantidade, v_casas) <> NEW.quantidade THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A quantidade passa das casas decimais desta unidade.';
    END IF;

    -- 3) Produto desativado não vende.
    IF NEW.tipo = 'VENDA' AND NOT v_ativo_produto THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Produto desativado não pode ser vendido.';
    END IF;

    -- 4) O lote precisa ser do mesmo produto.
    IF NEW.lote_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM lote WHERE id = NEW.lote_id AND produto_id = NEW.produto_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O lote informado é de outro produto.';
    END IF;

    -- 5) Saída não pode deixar o saldo negativo (nem do produto, nem do lote).
    IF NEW.quantidade < 0 THEN
        SET v_saldo = fn_saldo_produto(NEW.produto_id);
        IF v_saldo + NEW.quantidade < 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Estoque insuficiente para esta saída.';
        END IF;
        IF NEW.lote_id IS NOT NULL THEN
            SELECT COALESCE(SUM(quantidade), 0) INTO v_saldo_lote
            FROM movimentacao_estoque WHERE lote_id = NEW.lote_id;
            IF v_saldo_lote + NEW.quantidade < 0 THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Estoque insuficiente neste lote.';
            END IF;
        END IF;
    END IF;
END$$

DELIMITER ;

CREATE TABLE IF NOT EXISTS atualizacao_banco (
    arquivo      VARCHAR(120) NOT NULL PRIMARY KEY,
    aplicada_em  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

INSERT IGNORE INTO atualizacao_banco (arquivo) VALUES ('2026-12-18_qualquer_negocio.sql');

SELECT sigla, descricao, casas_decimais, IF(ativa, 'ativa', 'desativada') AS situacao FROM unidade ORDER BY id;
SELECT 'Pronto: GerentAll para qualquer negócio (ramo, módulos, unidades e serviços).' AS resultado;
