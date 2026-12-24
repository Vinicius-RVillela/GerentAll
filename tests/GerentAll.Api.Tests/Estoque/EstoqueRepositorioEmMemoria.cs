using GerentAll.Application.Comum;
using GerentAll.Application.Estoque;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Estoque;

namespace GerentAll.Api.Tests.Estoque;

public class EstoqueRepositorioEmMemoria : IEstoqueRepositorio
{
    public readonly List<MovimentacaoDeEstoque> Movimentacoes = [];
    public readonly List<Lote> Lotes = [];
    public readonly Dictionary<(Guid VendaId, Guid ProdutoId), DadosVendaParaDevolucao> VendasParaDevolucao = [];
    public readonly Dictionary<long, VendaParaDevolucaoDto> VendasPorNumero = [];
    public readonly List<DevolucaoDeCliente> Devolucoes = [];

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

    public Task<DadosVendaParaDevolucao?> ObterDadosVendaParaDevolucaoAsync(
        Guid vendaId, Guid produtoId, CancellationToken ct)
    {
        if (!VendasParaDevolucao.TryGetValue((vendaId, produtoId), out var dados))
            return Task.FromResult<DadosVendaParaDevolucao?>(null);

        var jaDevolvidaEmMemoria = Movimentacoes
            .Where(m => m.VendaId == vendaId
                     && m.ProdutoId == produtoId
                     && m.Tipo == TipoDeMovimentacao.DevolucaoCliente)
            .Sum(m => m.Quantidade);

        return Task.FromResult<DadosVendaParaDevolucao?>(
            dados with { QuantidadeJaDevolvida = dados.QuantidadeJaDevolvida + jaDevolvidaEmMemoria });
    }

    public Task<VendaParaDevolucaoDto?> VendaParaDevolucaoAsync(long numero, CancellationToken ct) =>
        Task.FromResult(VendasPorNumero.GetValueOrDefault(numero));

    public void Adicionar(MovimentacaoDeEstoque movimentacao)
    {
        typeof(MovimentacaoDeEstoque).GetProperty("Id")!.SetValue(movimentacao, (long)Movimentacoes.Count + 1);
        Movimentacoes.Add(movimentacao);
    }

    public void Adicionar(Lote lote) => Lotes.Add(lote);

    // As movimentações da devolução vão para o livro-razão, como faria o EF.
    public void Adicionar(DevolucaoDeCliente devolucao)
    {
        typeof(DevolucaoDeCliente).GetProperty("Numero")!.SetValue(devolucao, Devolucoes.Count + 1);
        Devolucoes.Add(devolucao);
        foreach (var item in devolucao.Itens)
            Adicionar(item);
    }

    // Sem tabela de produtos aqui: o nome do item é o id do produto.
    public Task<List<DevolucaoDeClienteDto>> DevolucoesAsync(DateTime de, DateTime ate, CancellationToken ct) =>
        Task.FromResult(Devolucoes
            .Where(d => d.OcorridaEm >= de && d.OcorridaEm < ate)
            .OrderByDescending(d => d.OcorridaEm)
            .Select(d => new DevolucaoDeClienteDto(d.Id, d.Numero, 0, d.Ressarcimento, d.Valor, d.Motivo,
                "Admin de teste", d.OcorridaEm,
                d.Itens.Select(i => new ItemDevolvidoDto(0, i.ProdutoId.ToString(), Unidade.UN, i.Quantidade,
                    i.Lote?.Codigo)).ToList(), d.AbatidoNoFiado))
            .ToList());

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
    public Task<T> ComVendaTravadaAsync<T>(Guid vendaId, Func<Task<T>> acao, CancellationToken ct) => acao();
}
