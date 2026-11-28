using Mercadinho.Application.Comum;
using Mercadinho.Application.Estoque;
using Mercadinho.Domain.Estoque;
using Microsoft.EntityFrameworkCore;
using MySql.Data.MySqlClient;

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

    public Task<Lote?> BuscarLoteAsync(Guid id, CancellationToken ct) =>
        db.Lotes.FirstOrDefaultAsync(l => l.Id == id, ct);

    public Task<Lote?> AcharLoteAsync(Guid produtoId, string? codigo, DateOnly? validade, CancellationToken ct) =>
        db.Lotes.FirstOrDefaultAsync(l => l.ProdutoId == produtoId && l.Codigo == codigo && l.Validade == validade, ct);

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

    public async Task SalvarAsync(CancellationToken ct)
    {
        try
        {
            await db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException e) when (e.InnerException is MySqlException { SqlState: "45000" } regra)
        {
            // SIGNAL dos triggers: a mensagem já é escrita para o usuário.
            throw new RegraDoBancoException(regra.Message);
        }
    }
}
