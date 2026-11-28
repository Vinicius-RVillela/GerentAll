-- =====================================================================
-- GerentAll: código sequencial de fornecedor e produto, e o fornecedor
-- principal do produto
--
-- Para bancos criados ANTES desta versão (rode depois da
-- 2026-11-28_fornecedor_fiscal.sql). Banco novo já nasce assim.
-- Precisa de root:
--   mysql -h 127.0.0.1 -u root -p gerentall < database/mariadb/atualizacoes/2026-11-28b_codigos_e_fornecedor_do_produto.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

-- Os registros que já existem ganham 1, 2, 3... na ordem da tabela.
ALTER TABLE fornecedor
    ADD COLUMN IF NOT EXISTS codigo INT UNSIGNED NOT NULL AUTO_INCREMENT
        COMMENT 'Código para as pessoas: 1, 2, 3... (o id é para o sistema)' AFTER id,
    ADD UNIQUE KEY IF NOT EXISTS uq_fornecedor_codigo (codigo);

ALTER TABLE produto
    ADD COLUMN IF NOT EXISTS codigo INT UNSIGNED NOT NULL AUTO_INCREMENT
        COMMENT 'Código interno: 1, 2, 3... (o id é para o sistema)' AFTER id,
    ADD UNIQUE KEY IF NOT EXISTS uq_produto_codigo (codigo),
    ADD COLUMN IF NOT EXISTS fornecedor_id UUID NULL COMMENT 'Fornecedor principal' AFTER categoria_id,
    ADD KEY IF NOT EXISTS ix_produto_fornecedor (fornecedor_id);

ALTER TABLE produto DROP FOREIGN KEY IF EXISTS fk_produto_fornecedor;
ALTER TABLE produto
    ADD CONSTRAINT fk_produto_fornecedor FOREIGN KEY (fornecedor_id) REFERENCES fornecedor (id);

-- O histórico do produto passa a registrar a troca de fornecedor.
DROP TRIGGER IF EXISTS tg_produto_historico;
DELIMITER $$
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
END$$
DELIMITER ;

SELECT 'Pronto: códigos sequenciais e fornecedor do produto.' AS resultado;
