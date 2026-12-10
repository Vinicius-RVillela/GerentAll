-- =====================================================================
-- GerentAll: pedidos de compra ao fornecedor, e conta a pagar ligada a um
-- pedido ou a uma nota já importada.
--
-- Para bancos criados ANTES desta versão (rode depois da
-- 2026-12-05_contas_a_pagar_e_devolucoes). Banco novo já nasce assim. Como root:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-05b_pedidos_de_compra.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

-- Pedido de compra: o que a loja pede ao fornecedor, com o preço da última
-- compra como referência. Quando a nota do pedido é importada, ele fica
-- RECEBIDO e as contas dele passam para a nota.
CREATE TABLE IF NOT EXISTS pedido_compra (
    id                UUID          NOT NULL DEFAULT UUID(),
    numero            INT UNSIGNED  NOT NULL AUTO_INCREMENT COMMENT 'Número do pedido: 1, 2, 3...',
    fornecedor_id     UUID          NOT NULL,
    status            ENUM('RASCUNHO','ENVIADO','RECEBIDO','CANCELADO') NOT NULL DEFAULT 'RASCUNHO',
    previsao_entrega  DATE          NULL,
    observacao        VARCHAR(500)  NULL,
    nota_entrada_id   UUID          NULL COMMENT 'A NF-e que atendeu o pedido',
    criado_em         DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    criado_por        UUID          NOT NULL,
    enviado_em        DATETIME(3)   NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uq_pedido_numero (numero),
    UNIQUE KEY uq_pedido_nota (nota_entrada_id),
    KEY ix_pedido_fornecedor (fornecedor_id, status),
    CONSTRAINT fk_pedido_fornecedor FOREIGN KEY (fornecedor_id)   REFERENCES fornecedor (id),
    CONSTRAINT fk_pedido_nota       FOREIGN KEY (nota_entrada_id) REFERENCES nota_entrada (id),
    CONSTRAINT fk_pedido_criou      FOREIGN KEY (criado_por)      REFERENCES usuario (id),
    CONSTRAINT ck_pedido_recebido   CHECK ((status = 'RECEBIDO') = (nota_entrada_id IS NOT NULL))
) ENGINE=InnoDB;

-- Item do pedido, na unidade do fornecedor (CX, FD...) da última nota.
CREATE TABLE IF NOT EXISTS pedido_compra_item (
    id                BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    pedido_compra_id  UUID          NOT NULL,
    produto_id        UUID          NOT NULL,
    descricao         VARCHAR(200)  NOT NULL COMMENT 'Como o fornecedor chama (xProd da última nota) ou o nome do produto',
    codigo_fornecedor VARCHAR(60)   NULL COMMENT 'cProd da última nota',
    unidade           VARCHAR(6)    NULL COMMENT 'uCom da última nota; NULL = unidade da loja',
    fator_conversao   DECIMAL(12,4) NOT NULL DEFAULT 1 COMMENT 'Quantas unidades da loja vêm em 1 do fornecedor',
    quantidade        DECIMAL(12,3) NOT NULL COMMENT 'Na unidade do fornecedor',
    preco_estimado    DECIMAL(14,4) NOT NULL COMMENT 'De 1 unidade do fornecedor; pode ter mudado',
    PRIMARY KEY (id),
    UNIQUE KEY uq_pedido_item_produto (pedido_compra_id, produto_id),
    CONSTRAINT fk_pedido_item_pedido  FOREIGN KEY (pedido_compra_id) REFERENCES pedido_compra (id) ON DELETE CASCADE,
    CONSTRAINT fk_pedido_item_produto FOREIGN KEY (produto_id)       REFERENCES produto (id),
    CONSTRAINT ck_pedido_item_valores CHECK (quantidade > 0 AND preco_estimado >= 0 AND fator_conversao > 0)
) ENGINE=InnoDB;

-- Conta a pagar: de qual pedido veio, e se foi a importação da nota que a criou
-- (essa fica presa à nota; a lançada à mão pode ser ligada a uma nota e desligada).
ALTER TABLE conta_pagar
    ADD COLUMN IF NOT EXISTS pedido_compra_id UUID NULL COMMENT 'Lançada para um pedido de compra' AFTER nota_entrada_id,
    ADD COLUMN IF NOT EXISTS criada_pela_nota BOOLEAN NOT NULL DEFAULT FALSE
        COMMENT 'Parcela criada na importação da nota' AFTER pedido_compra_id;

-- Antes desta versão, só a importação ligava conta a nota.
UPDATE conta_pagar SET criada_pela_nota = TRUE
WHERE nota_entrada_id IS NOT NULL AND pedido_compra_id IS NULL AND criada_pela_nota = FALSE;

ALTER TABLE conta_pagar ADD KEY IF NOT EXISTS ix_conta_pedido (pedido_compra_id);

SET @fk := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
            WHERE CONSTRAINT_SCHEMA = DATABASE() AND TABLE_NAME = 'conta_pagar'
              AND CONSTRAINT_NAME = 'fk_conta_pedido');
SET @sql := IF(@fk = 0,
    'ALTER TABLE conta_pagar ADD CONSTRAINT fk_conta_pedido FOREIGN KEY (pedido_compra_id) REFERENCES pedido_compra (id)',
    'DO 0');
PREPARE passo FROM @sql;
EXECUTE passo;
DEALLOCATE PREPARE passo;

SELECT 'Pronto: pedidos de compra.' AS resultado;
