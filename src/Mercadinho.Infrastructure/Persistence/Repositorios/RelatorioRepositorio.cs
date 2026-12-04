using Mercadinho.Application.Relatorios;
using Microsoft.EntityFrameworkCore;

namespace Mercadinho.Infrastructure.Persistence.Repositorios;

/// <summary>
/// Leitura das vendas para os relatórios. Venda, item e pagamento são gravados
/// pelo caixa e não têm entidade no EF: aqui vai SQL direto, só leitura.
/// UUID sai como texto (CAST ... AS CHAR) para não depender de como o conector
/// entrega o tipo uuid do MariaDB.
/// </summary>
public class RelatorioRepositorio(AppDbContext db) : IRelatorioRepositorio
{
    public async Task<List<CupomLido>> CuponsAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct)
    {
        var linhas = await db.Database.SqlQuery<LinhaDoCupom>($"""
            SELECT CAST(v.id AS CHAR(36)) AS Id, v.finalizada_em AS FinalizadaEm, v.total AS Total
            FROM venda v
            WHERE v.status = 'FINALIZADA' AND v.finalizada_em >= {deUtc} AND v.finalizada_em < {ateUtc}
            """).ToListAsync(ct);
        return linhas.Select(l => new CupomLido(Guid.Parse(l.Id), l.FinalizadaEm, l.Total ?? 0)).ToList();
    }

    public async Task<List<ItemVendidoLido>> ItensVendidosAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct)
    {
        // 1ª parte: itens do caixa. 2ª: venda lançada à mão no estoque (sem cupom),
        // com o valor estimado pelo preço de venda atual do produto.
        var linhas = await db.Database.SqlQuery<LinhaDoItem>($"""
            SELECT CAST(vi.produto_id AS CHAR(36)) AS ProdutoId, v.finalizada_em AS Quando,
                   vi.quantidade AS Quantidade, vi.total AS Total, 0 AS Estimado
            FROM venda_item vi
            JOIN venda v ON v.id = vi.venda_id
            WHERE v.status = 'FINALIZADA' AND v.finalizada_em >= {deUtc} AND v.finalizada_em < {ateUtc}
            UNION ALL
            SELECT CAST(m.produto_id AS CHAR(36)), m.ocorrido_em,
                   -m.quantidade, ROUND(-m.quantidade * p.preco_venda, 2), 1
            FROM movimentacao_estoque m
            JOIN produto p ON p.id = m.produto_id
            WHERE m.tipo = 'VENDA' AND m.venda_id IS NULL
              AND m.ocorrido_em >= {deUtc} AND m.ocorrido_em < {ateUtc}
            """).ToListAsync(ct);
        return linhas
            .Select(l => new ItemVendidoLido(Guid.Parse(l.ProdutoId), l.Quando, l.Quantidade, l.Total ?? 0, l.Estimado != 0))
            .ToList();
    }

    public async Task<List<PerdaLida>> PerdasAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct)
    {
        var linhas = await db.Database.SqlQuery<LinhaDaPerda>($"""
            SELECT CAST(m.produto_id AS CHAR(36)) AS ProdutoId, m.tipo AS Tipo, -m.quantidade AS Quantidade,
                   m.custo_unitario AS CustoUnitario, m.motivo AS Motivo, m.ocorrido_em AS Quando
            FROM movimentacao_estoque m
            WHERE m.tipo IN ('AVARIA', 'AJUSTE') AND m.quantidade < 0
              AND m.ocorrido_em >= {deUtc} AND m.ocorrido_em < {ateUtc}
            """).ToListAsync(ct);
        return linhas.Select(l => new PerdaLida(Guid.Parse(l.ProdutoId), l.Tipo, l.Quantidade, l.CustoUnitario, l.Motivo,
            l.Quando)).ToList();
    }

    public async Task<List<MudancaDePrecoLida>> MudancasDePrecoAsync(DateTime desdeUtc, CancellationToken ct)
    {
        // O gatilho tg_produto_historico grava os valores como texto ("20.00").
        var linhas = await db.Database.SqlQuery<LinhaDaMudanca>($"""
            SELECT CAST(h.produto_id AS CHAR(36)) AS ProdutoId, h.campo AS Campo,
                   h.valor_antigo AS Antigo, h.valor_novo AS Novo, h.alterado_em AS Quando
            FROM historico_produto h
            WHERE h.campo IN ('preco_custo', 'preco_venda') AND h.alterado_em >= {desdeUtc}
            """).ToListAsync(ct);
        return linhas.Select(l => new MudancaDePrecoLida(Guid.Parse(l.ProdutoId), l.Campo, Numero(l.Antigo), Numero(l.Novo),
            l.Quando)).ToList();
    }

    public async Task<List<CompraLida>> ComprasAsync(DateTime desde, CancellationToken ct)
    {
        // Nota importada antes de 28/11/2026 não tem o custo na unidade da loja: vale o
        // valor unitário da nota dividido pelo fator (sem frete e impostos, aproximado).
        var linhas = await db.Database.SqlQuery<LinhaDaCompra>($"""
            SELECT CAST(i.produto_id AS CHAR(36)) AS ProdutoId, CAST(n.fornecedor_id AS CHAR(36)) AS FornecedorId,
                   COALESCE(NULLIF(f.nome_fantasia, ''), f.razao_social) AS Fornecedor, n.data_emissao AS Emissao,
                   ROUND(COALESCE(i.custo_unitario_loja, i.valor_unitario / NULLIF(i.fator_conversao, 0)), 4) AS CustoUnitario,
                   i.quantidade * i.fator_conversao AS Quantidade
            FROM nota_entrada_item i
            JOIN nota_entrada n ON n.id = i.nota_entrada_id
            JOIN fornecedor f ON f.id = n.fornecedor_id
            WHERE i.produto_id IS NOT NULL AND i.fator_conversao > 0
              AND n.status <> 'CANCELADA' AND n.data_emissao >= {desde}
            """).ToListAsync(ct);
        return linhas.Select(l => new CompraLida(Guid.Parse(l.ProdutoId), Guid.Parse(l.FornecedorId), l.Fornecedor,
            l.Emissao, l.CustoUnitario, l.Quantidade)).ToList();
    }

    private static decimal? Numero(string? texto) =>
        decimal.TryParse(texto, System.Globalization.NumberStyles.Number, System.Globalization.CultureInfo.InvariantCulture,
            out var n) ? n : null;

    private sealed class LinhaDaPerda
    {
        public string ProdutoId { get; set; } = "";
        public string Tipo { get; set; } = "";
        public decimal Quantidade { get; set; }
        public decimal? CustoUnitario { get; set; }
        public string? Motivo { get; set; }
        public DateTime Quando { get; set; }
    }

    private sealed class LinhaDaMudanca
    {
        public string ProdutoId { get; set; } = "";
        public string Campo { get; set; } = "";
        public string? Antigo { get; set; }
        public string? Novo { get; set; }
        public DateTime Quando { get; set; }
    }

    private sealed class LinhaDaCompra
    {
        public string ProdutoId { get; set; } = "";
        public string FornecedorId { get; set; } = "";
        public string Fornecedor { get; set; } = "";
        public DateTime Emissao { get; set; }
        public decimal CustoUnitario { get; set; }
        public decimal Quantidade { get; set; }
    }

    private sealed class LinhaDoCupom
    {
        public string Id { get; set; } = "";
        public DateTime FinalizadaEm { get; set; }
        public decimal? Total { get; set; }
    }

    private sealed class LinhaDoItem
    {
        public string ProdutoId { get; set; } = "";
        public DateTime Quando { get; set; }
        public decimal Quantidade { get; set; }
        public decimal? Total { get; set; }
        public long Estimado { get; set; }
    }
}
