using GerentAll.Application.Estoque;
using GerentAll.Application.Produtos;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Estoque;

namespace GerentAll.Api.Tests.Estoque;

public class InventarioRepositorioEmMemoria(IProdutoRepositorio produtos) : IInventarioRepositorio
{
    public readonly List<Inventario> Dados = [];

    public Task<Inventario?> AbertoAsync(CancellationToken ct) =>
        Task.FromResult(Dados.FirstOrDefault(i => i.Situacao == SituacaoDoInventario.Aberto));

    public Task<int?> NumeroDoAbertoComProdutoAsync(Guid produtoId, CancellationToken ct) =>
        Task.FromResult(Dados.Where(i => i.Situacao == SituacaoDoInventario.Aberto && i.Itens.Any(x => x.ProdutoId == produtoId))
            .Select(i => (int?)i.Numero).FirstOrDefault());

    public Task<List<Inventario>> UltimosAsync(int limite, CancellationToken ct) =>
        Task.FromResult(Dados.OrderByDescending(i => i.Numero).Take(limite).ToList());

    public Task<Inventario?> BuscarAsync(Guid id, CancellationToken ct) =>
        Task.FromResult(Dados.FirstOrDefault(i => i.Id == id));

    public async Task<List<Produto>> ProdutosAsync(IReadOnlyCollection<Guid> ids, CancellationToken ct)
    {
        var lista = new List<Produto>();
        foreach (var id in ids)
            if (await produtos.BuscarAsync(id, ct) is { } p)
                lista.Add(p);
        return lista;
    }

    public Task<Dictionary<Guid, string>> NomesDosUsuariosAsync(IReadOnlyCollection<Guid> ids, CancellationToken ct) =>
        Task.FromResult(ids.ToDictionary(i => i, _ => "Admin de teste"));

    public async Task<T> ComInventarioTravadoAsync<T>(Guid id, Func<Inventario?, Task<T>> acao, CancellationToken ct) =>
        await acao(await BuscarAsync(id, ct));

    /// <summary>O banco dá o número ao gravar.</summary>
    public void Adicionar(Inventario inventario)
    {
        typeof(Inventario).GetProperty(nameof(Inventario.Numero))!.SetValue(inventario, Dados.Count + 1);
        Dados.Add(inventario);
    }

    public Task SalvarAsync(CancellationToken ct) => Task.CompletedTask;
}
