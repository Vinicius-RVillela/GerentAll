using Mercadinho.Application.Comum;
using Mercadinho.Application.Estoque;
using Mercadinho.Domain.Estoque;
using Microsoft.EntityFrameworkCore;

namespace Mercadinho.Infrastructure.Persistence.Repositorios;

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

    // Os erros do banco (trigger, índice único) o AppDbContext já traduz.
    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}
