-- =====================================================================
-- GerentAll 2.6: inventário (contagem do estoque)
-- - inventario: uma contagem (Aberto, Aplicado ou Cancelado). Só uma pode estar aberta.
-- - item_inventario: o que foi contado de cada produto e o saldo do sistema na hora da contagem.
-- Aplicar o inventário grava um AJUSTE no livro-razão por produto com diferença
-- (já auditado pelo gatilho de movimentacao_estoque).
--
-- Para bancos criados ANTES desta versão:
--   mysql -u root -p gerentall < database/mariadb/atualizacoes/2026-12-24_inventario.sql
-- Pode rodar de novo sem estragar nada.
-- =====================================================================

USE gerentall;

CREATE TABLE IF NOT EXISTS inventario (
    id             UUID         NOT NULL DEFAULT UUID(),
    numero         INT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Número para as pessoas: Inventário nº 3',
    situacao       VARCHAR(10)  NOT NULL DEFAULT 'Aberto' COMMENT 'Aberto, Aplicado ou Cancelado',
    observacao     VARCHAR(200) NULL,
    aberto_por     UUID         NOT NULL,
    aberto_em      DATETIME(3)  NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    encerrado_por  UUID         NULL,
    encerrado_em   DATETIME(3)  NULL,
    -- 1 enquanto está aberto, NULL depois: o índice único garante um aberto só, mesmo com duas telas.
    so_um_aberto   TINYINT GENERATED ALWAYS AS (CASE WHEN situacao = 'Aberto' THEN 1 ELSE NULL END) VIRTUAL,
    PRIMARY KEY (id),
    UNIQUE KEY uq_inventario_numero (numero),
    UNIQUE KEY uq_inventario_um_aberto (so_um_aberto),
    CONSTRAINT fk_inventario_aberto_por    FOREIGN KEY (aberto_por)    REFERENCES usuario (id),
    CONSTRAINT fk_inventario_encerrado_por FOREIGN KEY (encerrado_por) REFERENCES usuario (id),
    CONSTRAINT ck_inventario_situacao CHECK (situacao IN ('Aberto','Aplicado','Cancelado')),
    CONSTRAINT ck_inventario_encerramento CHECK ((situacao = 'Aberto') = (encerrado_em IS NULL))
) ENGINE=InnoDB COMMENT='Contagem do estoque: só mexe no estoque ao ser aplicada';

CREATE TABLE IF NOT EXISTS item_inventario (
    inventario_id      UUID          NOT NULL,
    produto_id         UUID          NOT NULL,
    contado            DECIMAL(12,3) NOT NULL,
    saldo_na_contagem  DECIMAL(12,3) NOT NULL COMMENT 'O que o sistema dizia ter quando o produto foi contado',
    usuario_id         UUID          NOT NULL,
    contado_em         DATETIME(3)   NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
    PRIMARY KEY (inventario_id, produto_id),
    KEY ix_item_inventario_produto (produto_id),
    CONSTRAINT fk_item_inventario_inventario FOREIGN KEY (inventario_id) REFERENCES inventario (id) ON DELETE CASCADE,
    CONSTRAINT fk_item_inventario_produto    FOREIGN KEY (produto_id)    REFERENCES produto (id),
    CONSTRAINT fk_item_inventario_usuario    FOREIGN KEY (usuario_id)    REFERENCES usuario (id),
    CONSTRAINT ck_item_inventario_contado CHECK (contado >= 0)
) ENGINE=InnoDB;
