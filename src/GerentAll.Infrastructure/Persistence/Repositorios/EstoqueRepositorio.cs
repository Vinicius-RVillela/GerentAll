using GerentAll.Application.Comum;
using GerentAll.Application.Estoque;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Estoque;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

public class EstoqueRepositorio(AppDbContext db) : IEstoqueRepositorio
{
    public async Task<Dictionary<Guid, decimal>> SaldosAsync(IReadOnlyCollection<Guid>? produtos, CancellationToken ct)
    {
        var consulta = db.Movimentacoes.AsQueryable();
        if (produtos is not null)
            consulta = consulta.Where(m => produtos.Contains(m.ProdutoId));
        return await consulta
            .GroupBy(m => m.ProdutoId)
            .Select(g => new { g.Key, Saldo = g.Sum(m => m.Quantidade) })
            .ToDictionaryAsync(x => x.Key, x => x.Saldo, ct);
    }

    public async Task<decimal> SaldoAsync(Guid produtoId, CancellationToken ct) =>
        await db.Movimentacoes.Where(m => m.ProdutoId == produtoId).SumAsync(m => (decimal?)m.Quantidade, ct) ?? 0;

    public async Task<List<LoteComSaldo>> LotesAsync(Guid? produtoId, bool soComSaldo, CancellationToken ct)
    {
        var lotes = db.Lotes.AsQueryable();
        if (produtoId is { } id)
            lotes = lotes.Where(l => l.ProdutoId == id);
        var saldos = db.Movimentacoes.Where(m => m.LoteId != null)
            .GroupBy(m => m.LoteId!.Value)
            .Select(g => new { LoteId = g.Key, Saldo = g.Sum(m => m.Quantidade) });

        var lista = await (from l in lotes
                           join s in saldos on l.Id equals s.LoteId into js
                           from s in js.DefaultIfEmpty()
                           select new { Lote = l, Saldo = s == null ? 0 : s.Saldo }).ToListAsync(ct);
        return lista.Where(x => !soComSaldo || x.Saldo > 0).Select(x => new LoteComSaldo(x.Lote, x.Saldo)).ToList();
    }

    public async Task<Dictionary<Guid, List<DateOnly>>> ValidadesComSaldoAsync(IReadOnlyCollection<Guid> produtos,
        CancellationToken ct)
    {
        var comSaldo = db.Movimentacoes.Where(m => m.LoteId != null && produtos.Contains(m.ProdutoId))
            .GroupBy(m => m.LoteId!.Value)
            .Where(g => g.Sum(m => m.Quantidade) > 0)
            .Select(g => g.Key);
        var lista = await db.Lotes.AsNoTracking()
            .Where(l => l.Validade != null && produtos.Contains(l.ProdutoId) && comSaldo.Contains(l.Id))
            .Select(l => new { l.ProdutoId, l.Validade })
            .ToListAsync(ct);
        return lista.GroupBy(x => x.ProdutoId).ToDictionary(g => g.Key, g => g.Select(x => x.Validade!.Value).ToList());
    }

    // Olha primeiro os lotes criados nesta mesma requisição (ainda não gravados):
    // dois itens da nota com o mesmo lote ficam no mesmo lote.
    public async Task<Lote?> AcharLoteAsync(Guid produtoId, string? codigo, DateOnly? validade, CancellationToken ct) =>
        db.Lotes.Local.FirstOrDefault(l => l.ProdutoId == produtoId && l.Codigo == codigo && l.Validade == validade)
        ?? await db.Lotes.FirstOrDefaultAsync(l => l.ProdutoId == produtoId && l.Codigo == codigo && l.Validade == validade, ct);

    public async Task<List<MovimentacaoLida>> MovimentacoesAsync(Guid produtoId, int limite, CancellationToken ct)
    {
        var lista = await (from m in db.Movimentacoes.Include(m => m.Lote)
                           where m.ProdutoId == produtoId
                           join u in db.Usuarios on m.UsuarioId equals u.Id into ju
                           from u in ju.DefaultIfEmpty()
                           orderby m.OcorridoEm descending, m.Id descending
                           select new { m, Nome = u == null ? null : u.Nome })
                          .Take(limite).ToListAsync(ct);
        return lista.Select(x => new MovimentacaoLida(x.m, x.Nome)).ToList();
    }

    public void Adicionar(MovimentacaoDeEstoque movimentacao) => db.Movimentacoes.Add(movimentacao);
    public void Adicionar(Lote lote) => db.Lotes.Add(lote);
    public void Adicionar(DevolucaoDeCliente devolucao) => db.DevolucoesDeCliente.Add(devolucao);

    public async Task<T> ComProdutoTravadoAsync<T>(Guid produtoId, Func<Task<T>> acao, CancellationToken ct)
    {
        if (!db.Database.IsRelational())
            return await acao();
        await using var transacao = await db.Database.BeginTransactionAsync(ct);
        // UUID como texto: o MariaDB converte, e não depende de como o conector manda Guid.
        await db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT id FROM produto WHERE id = {produtoId.ToString()} FOR UPDATE", ct);
        var resultado = await acao();
        await transacao.CommitAsync(ct);
        return resultado;
    }

    public async Task<T> ComVendaTravadaAsync<T>(Guid vendaId, Func<Task<T>> acao, CancellationToken ct)
    {
        if (!db.Database.IsRelational())
            return await acao();
        // READ COMMITTED: a devolução também trava a conta do fiado pela venda, e no isolamento padrão essa trava,
        // quando a venda não teve fiado, seguraria o intervalo do índice e bloquearia vendas novas no fiado.
        await using var transacao = await db.Database.BeginTransactionAsync(System.Data.IsolationLevel.ReadCommitted, ct);
        // UUID como texto: o MariaDB converte, e não depende de como o conector manda Guid.
        await db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT id FROM venda WHERE id = {vendaId.ToString()} FOR UPDATE", ct);
        var resultado = await acao();
        await transacao.CommitAsync(ct);
        return resultado;
    }

    // Os erros do banco (trigger, índice único) o AppDbContext já traduz.
    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);

    public async Task<DadosVendaParaDevolucao?> ObterDadosVendaParaDevolucaoAsync(
        Guid vendaId, Guid produtoId, CancellationToken ct)
    {
        // UUID como texto, como no resto do repositório. Roda dentro de
        // ComVendaTravadaAsync: duas devoluções da mesma venda não contam o mesmo saldo.
        string venda = vendaId.ToString(), produto = produtoId.ToString();
        var linha = await db.Database.SqlQuery<LinhaDaVendaParaDevolucao>($"""
            SELECT v.status AS Status,
                   CAST(v.numero AS SIGNED) AS VendaNumero,
                   COUNT(vi.id) AS ItensDoProduto,
                   COALESCE(SUM(vi.quantidade), 0) AS QuantidadeVendida,
                   -- O que o cliente pagou: total dos itens menos a parte deles no desconto da venda.
                   ROUND(COALESCE(SUM(vi.total) * v.total / NULLIF(v.subtotal, 0), 0), 2) AS ValorPago,
                   GROUP_CONCAT(DISTINCT CAST(vi.lote_id AS CHAR(36))) AS LotesDaVenda,
                   COALESCE((SELECT SUM(m.quantidade)
                             FROM movimentacao_estoque m
                             WHERE m.venda_id = v.id AND m.produto_id = {produto}
                               AND m.tipo = 'DEVOLUCAO_CLIENTE'), 0) AS QuantidadeJaDevolvida
            FROM venda v
            LEFT JOIN venda_item vi ON vi.venda_id = v.id AND vi.produto_id = {produto}
            WHERE v.id = {venda}
            GROUP BY v.id, v.status, v.numero, v.total, v.subtotal
            """).SingleOrDefaultAsync(ct);

        return linha is null
            ? null
            : new DadosVendaParaDevolucao(linha.Status == "FINALIZADA", linha.ItensDoProduto > 0,
                linha.QuantidadeVendida, linha.QuantidadeJaDevolvida,
                linha.LotesDaVenda?.Split(',').Select(Guid.Parse).ToList() ?? [],
                linha.ValorPago, linha.VendaNumero);
    }

    public async Task<VendaParaDevolucaoDto?> VendaParaDevolucaoAsync(long numero, CancellationToken ct)
    {
        // Números sem sinal (BIGINT/INT UNSIGNED) vão como SIGNED: o conector não converte para long/int sozinho.
        var venda = await db.Database.SqlQuery<LinhaDaVenda>($"""
            SELECT CAST(v.id AS CHAR(36)) AS Id, CAST(v.numero AS SIGNED) AS Numero, v.status AS Status,
                   COALESCE(v.finalizada_em, v.iniciada_em) AS Data, v.total AS Total
            FROM venda v
            WHERE v.numero = {numero}
            """).SingleOrDefaultAsync(ct);
        if (venda is null)
            return null;

        // Um produto pode estar em mais de uma linha (lotes diferentes): soma tudo. O lote
        // só vem quando todas as linhas do produto são do mesmo lote.
        var itens = await db.Database.SqlQuery<LinhaDoItemDaVenda>($"""
            SELECT CAST(vi.produto_id AS CHAR(36)) AS ProdutoId, CAST(p.codigo AS SIGNED) AS ProdutoCodigo,
                   p.nome AS ProdutoNome, CAST(p.unidade_id AS SIGNED) AS UnidadeId,
                   SUM(vi.quantidade) AS Vendido,
                   ROUND(COALESCE(SUM(vi.total) * v.total / NULLIF(v.subtotal, 0), 0), 2) AS Valor,
                   COALESCE((SELECT SUM(m.quantidade)
                             FROM movimentacao_estoque m
                             WHERE m.venda_id = vi.venda_id AND m.produto_id = vi.produto_id
                               AND m.tipo = 'DEVOLUCAO_CLIENTE'), 0) AS Devolvido,
                   CASE WHEN COUNT(vi.lote_id) = COUNT(*) AND COUNT(DISTINCT vi.lote_id) = 1
                        THEN CAST(MAX(vi.lote_id) AS CHAR(36)) END AS LoteId,
                   CASE WHEN COUNT(vi.lote_id) = COUNT(*) AND COUNT(DISTINCT vi.lote_id) = 1
                        THEN MAX(l.codigo) END AS LoteCodigo,
                   CASE WHEN COUNT(vi.lote_id) = COUNT(*) AND COUNT(DISTINCT vi.lote_id) = 1
                        THEN MAX(l.validade) END AS LoteValidade
            FROM venda_item vi
            JOIN venda v ON v.id = vi.venda_id
            JOIN produto p ON p.id = vi.produto_id
            LEFT JOIN lote l ON l.id = vi.lote_id
            WHERE vi.venda_id = {venda.Id}
            GROUP BY vi.venda_id, vi.produto_id, p.codigo, p.nome, p.unidade_id, v.total, v.subtotal
            ORDER BY MIN(vi.id)
            """).ToListAsync(ct);

        return new VendaParaDevolucaoDto(
            Guid.Parse(venda.Id), venda.Numero, Enum.Parse<SituacaoDaVenda>(venda.Status, ignoreCase: true),
            DateTime.SpecifyKind(venda.Data, DateTimeKind.Utc), venda.Total,
            itens.Select(i => new ItemParaDevolucaoDto(
                Guid.Parse(i.ProdutoId), (int)i.ProdutoCodigo, i.ProdutoNome, CatalogoDeUnidades.PorId((byte)i.UnidadeId),
                i.Vendido, i.Devolvido, i.Valor, i.LoteId is null ? null : Guid.Parse(i.LoteId), i.LoteCodigo,
                i.LoteValidade is { } validade ? DateOnly.FromDateTime(validade) : null)).ToList());
    }

    public async Task<List<DevolucaoDeClienteDto>> DevolucoesAsync(DateTime de, DateTime ate, CancellationToken ct)
    {
        // Uma linha por produto devolvido; o C# junta as linhas de cada devolução.
        var linhas = await db.Database.SqlQuery<LinhaDaDevolucao>($"""
            SELECT CAST(d.id AS CHAR(36)) AS Id, CAST(d.numero AS SIGNED) AS Numero,
                   CAST(v.numero AS SIGNED) AS VendaNumero, d.ressarcimento AS Ressarcimento, d.valor AS Valor,
                   d.abatido_no_fiado AS AbatidoNoFiado,
                   d.motivo AS Motivo, u.nome AS Usuario, d.ocorrida_em AS OcorridaEm,
                   CAST(p.codigo AS SIGNED) AS ProdutoCodigo, p.nome AS ProdutoNome,
                   CAST(p.unidade_id AS SIGNED) AS UnidadeId, m.quantidade AS Quantidade, l.codigo AS LoteCodigo
            FROM devolucao_cliente d
            JOIN venda v ON v.id = d.venda_id
            LEFT JOIN usuario u ON u.id = d.usuario_id
            JOIN movimentacao_estoque m ON m.devolucao_cliente_id = d.id
            JOIN produto p ON p.id = m.produto_id
            LEFT JOIN lote l ON l.id = m.lote_id
            WHERE d.ocorrida_em >= {de} AND d.ocorrida_em < {ate}
            ORDER BY d.ocorrida_em DESC, d.numero DESC, m.id
            """).ToListAsync(ct);

        return linhas
            .GroupBy(l => l.Id)
            .Select(g =>
            {
                var d = g.First();
                return new DevolucaoDeClienteDto(
                    Guid.Parse(d.Id), (int)d.Numero, d.VendaNumero, Enum.Parse<FormaDeRessarcimento>(d.Ressarcimento),
                    d.Valor, d.Motivo, d.Usuario, DateTime.SpecifyKind(d.OcorridaEm, DateTimeKind.Utc),
                    g.Select(i => new ItemDevolvidoDto((int)i.ProdutoCodigo, i.ProdutoNome, CatalogoDeUnidades.PorId((byte)i.UnidadeId),
                        i.Quantidade, i.LoteCodigo)).ToList(), d.AbatidoNoFiado);
            })
            .ToList();
    }

    private sealed class LinhaDaDevolucao
    {
        public string Id { get; set; } = "";
        public long Numero { get; set; }
        public long VendaNumero { get; set; }
        public string Ressarcimento { get; set; } = "";
        public decimal Valor { get; set; }
        public decimal AbatidoNoFiado { get; set; }
        public string Motivo { get; set; } = "";
        public string? Usuario { get; set; }
        public DateTime OcorridaEm { get; set; }
        public long ProdutoCodigo { get; set; }
        public string ProdutoNome { get; set; } = "";
        public long UnidadeId { get; set; }
        public decimal Quantidade { get; set; }
        public string? LoteCodigo { get; set; }
    }

    private sealed class LinhaDaVenda
    {
        public string Id { get; set; } = "";
        public long Numero { get; set; }
        public string Status { get; set; } = "";
        public DateTime Data { get; set; }
        public decimal Total { get; set; }
    }

    private sealed class LinhaDoItemDaVenda
    {
        public string ProdutoId { get; set; } = "";
        public long ProdutoCodigo { get; set; }
        public string ProdutoNome { get; set; } = "";
        public long UnidadeId { get; set; }
        public decimal Vendido { get; set; }
        public decimal Valor { get; set; }
        public decimal Devolvido { get; set; }
        public string? LoteId { get; set; }
        public string? LoteCodigo { get; set; }
        public DateTime? LoteValidade { get; set; }
    }

    private sealed class LinhaDaVendaParaDevolucao
    {
        public string Status { get; set; } = "";
        public long VendaNumero { get; set; }
        public decimal ValorPago { get; set; }
        public long ItensDoProduto { get; set; }
        public decimal QuantidadeVendida { get; set; }
        public decimal QuantidadeJaDevolvida { get; set; }
        public string? LotesDaVenda { get; set; }
    }
}
