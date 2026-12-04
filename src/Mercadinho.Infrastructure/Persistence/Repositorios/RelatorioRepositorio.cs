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
