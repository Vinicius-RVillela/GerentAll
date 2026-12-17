using GerentAll.Application.Produtos;
using GerentAll.Domain.Entities;
using GerentAll.Domain.ValueObjects;

namespace GerentAll.Api.Tests.Produtos;

public class ProdutoRepositorioEmMemoria : IProdutoRepositorio
{
    private readonly List<Produto> _dados = [];

    /// <summary>O que o trigger do banco teria gravado.</summary>
    public readonly List<(Guid ProdutoId, AlteracaoLida Alteracao)> Historico = [];

    public Task<List<AlteracaoLida>> HistoricoAsync(Guid produtoId, int limite, CancellationToken ct) =>
        Task.FromResult(Historico.Where(h => h.ProdutoId == produtoId)
            .Select(h => h.Alteracao).OrderByDescending(a => a.AlteradoEmUtc).Take(limite).ToList());

    public Task<List<Produto>> ListarAsync(FiltroDeProdutos filtro, CancellationToken ct)
    {
        var termo = filtro.Busca?.Trim();
        var lista = _dados
            .Where(p => filtro.IncluirInativos || p.Ativo)
            .Where(p => filtro.CategoriaId is null || p.CategoriaId == filtro.CategoriaId)
            .Where(p => filtro.FornecedorId is null || p.FornecedorId == filtro.FornecedorId)
            .Where(p => string.IsNullOrEmpty(termo)
                        || p.Nome.Contains(termo, StringComparison.OrdinalIgnoreCase)
                        || p.Codigo.ToString() == termo
                        || p.CodigoBarras?.Valor == termo)
            .OrderBy(p => p.Nome)
            .ToList();
        return Task.FromResult(lista);
    }

    public Task<Produto?> BuscarAsync(Guid id, CancellationToken ct) =>
        Task.FromResult(_dados.FirstOrDefault(p => p.Id == id));

    public Task<Produto?> BuscarPorCodigoAsync(int codigo, CancellationToken ct) =>
        Task.FromResult(_dados.FirstOrDefault(p => p.Codigo == codigo));

    public Task<bool> CodigoBarrasEmUsoAsync(CodigoBarras codigo, Guid? ignorarId, CancellationToken ct) =>
        Task.FromResult(_dados.Any(p => p.CodigoBarras == codigo && p.Id != ignorarId));

    public Task<Produto?> BuscarPorCodigoBarrasAsync(CodigoBarras codigo, CancellationToken ct) =>
        Task.FromResult(_dados.FirstOrDefault(p => p.CodigoBarras == codigo));

    public void Adicionar(Produto produto)
    {
        Sequencia.Dar(produto, _dados.Count + 1);
        _dados.Add(produto);
    }

    public Task SalvarAsync(CancellationToken ct) => Task.CompletedTask;

    /// <summary>Itens que fingem ter movimentação ou venda.</summary>
    public HashSet<Guid> ComMovimentacao { get; } = [];

    public Task<bool> TemMovimentacaoAsync(Guid produtoId, CancellationToken ct) =>
        Task.FromResult(ComMovimentacao.Contains(produtoId));
}
