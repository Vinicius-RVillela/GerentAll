using Mercadinho.Application.Comum;
using Mercadinho.Application.Estoque;
using Mercadinho.Domain.Estoque;

namespace Mercadinho.Api.Tests.Estoque;

public class EstoqueRepositorioEmMemoria : IEstoqueRepositorio
{
    public readonly List<MovimentacaoDeEstoque> Movimentacoes = [];
    public readonly List<Lote> Lotes = [];

    /// <summary>Faz o papel do trigger do banco recusando a próxima gravação.</summary>
    public string? RecusarComMensagem { get; set; }

    public Task<Dictionary<Guid, decimal>> SaldosAsync(IReadOnlyCollection<Guid>? produtos, CancellationToken ct) =>
        Task.FromResult(Movimentacoes
            .Where(m => produtos is null || produtos.Contains(m.ProdutoId))
            .GroupBy(m => m.ProdutoId)
            .ToDictionary(g => g.Key, g => g.Sum(m => m.Quantidade)));

    public Task<decimal> SaldoAsync(Guid produtoId, CancellationToken ct) =>
        Task.FromResult(Movimentacoes.Where(m => m.ProdutoId == produtoId).Sum(m => m.Quantidade));

    public Task<List<LoteComSaldo>> LotesAsync(Guid? produtoId, bool soComSaldo, CancellationToken ct) =>
        Task.FromResult(Lotes
            .Where(l => produtoId is null || l.ProdutoId == produtoId)
            .Select(l => new LoteComSaldo(l, Movimentacoes.Where(m => m.LoteId == l.Id).Sum(m => m.Quantidade)))
            .Where(l => !soComSaldo || l.Saldo > 0)
            .ToList());

    public async Task<Dictionary<Guid, List<DateOnly>>> ValidadesComSaldoAsync(IReadOnlyCollection<Guid> produtos,
        CancellationToken ct) =>
        (await LotesAsync(null, soComSaldo: true, ct))
            .Where(l => l.Lote.Validade is not null && produtos.Contains(l.Lote.ProdutoId))
            .GroupBy(l => l.Lote.ProdutoId)
            .ToDictionary(g => g.Key, g => g.Select(l => l.Lote.Validade!.Value).ToList());

    public Task<Lote?> AcharLoteAsync(Guid produtoId, string? codigo, DateOnly? validade, CancellationToken ct) =>
        Task.FromResult(Lotes.FirstOrDefault(l => l.ProdutoId == produtoId && l.Codigo == codigo && l.Validade == validade));

    public Task<List<MovimentacaoLida>> MovimentacoesAsync(Guid produtoId, int limite, CancellationToken ct) =>
        Task.FromResult(Movimentacoes.Where(m => m.ProdutoId == produtoId)
            .OrderByDescending(m => m.OcorridoEm).ThenByDescending(m => m.Id)
            .Take(limite).Select(m => new MovimentacaoLida(m, "Admin de teste")).ToList());

    public void Adicionar(MovimentacaoDeEstoque movimentacao)
    {
        typeof(MovimentacaoDeEstoque).GetProperty("Id")!.SetValue(movimentacao, (long)Movimentacoes.Count + 1);
        Movimentacoes.Add(movimentacao);
    }

    public void Adicionar(Lote lote) => Lotes.Add(lote);

    public Task SalvarAsync(CancellationToken ct)
    {
        if (RecusarComMensagem is { } msg)
        {
            Movimentacoes.RemoveAt(Movimentacoes.Count - 1);
            throw new RegraDoBancoException(msg);
        }
        return Task.CompletedTask;
    }

    public Task<T> ComProdutoTravadoAsync<T>(Guid produtoId, Func<Task<T>> acao, CancellationToken ct) => acao();
}
