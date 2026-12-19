using GerentAll.Application.Comum;
using GerentAll.Application.Produtos;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.Precos;

namespace GerentAll.Application.Estoque;

public record AbrirInventarioRequest(string? Observacao = null);

/// <summary>Quanto foi contado do produto na prateleira.</summary>
public record ContarRequest(decimal Contado);

public record ItemDoInventarioDto(
    Guid ProdutoId,
    int ProdutoCodigo,
    string ProdutoNome,
    Unidade Unidade,
    decimal Contado,
    decimal SaldoNaContagem,
    // Positiva: sobrou; negativa: faltou.
    decimal Diferenca,
    // A diferença valorizada pelo custo do produto (para saber quanto a loja perdeu ou ganhou).
    decimal ValorDaDiferenca,
    DateTime ContadoEm);

public record InventarioDto(
    Guid Id,
    int Numero,
    SituacaoDoInventario Situacao,
    string? Observacao,
    string? AbertoPor,
    DateTime AbertoEm,
    string? EncerradoPor,
    DateTime? EncerradoEm,
    int ItensContados,
    int ItensComDiferenca,
    decimal ValorDaDiferenca,
    List<ItemDoInventarioDto> Itens);

public interface IInventarioRepositorio
{
    /// <summary>O inventário aberto (só pode haver um), sem os itens. Null: não há.</summary>
    Task<Inventario?> AbertoAsync(CancellationToken ct);

    /// <summary>O número do inventário aberto que já tem este produto contado. Null: nenhum.</summary>
    Task<int?> NumeroDoAbertoComProdutoAsync(Guid produtoId, CancellationToken ct);

    /// <summary>Os últimos inventários, do mais novo para o mais antigo, com os itens.</summary>
    Task<List<Inventario>> UltimosAsync(int limite, CancellationToken ct);

    Task<Inventario?> BuscarAsync(Guid id, CancellationToken ct);

    /// <summary>Os produtos pedidos, para mostrar código, nome, unidade e custo.</summary>
    Task<List<Produto>> ProdutosAsync(IReadOnlyCollection<Guid> ids, CancellationToken ct);

    Task<Dictionary<Guid, string>> NomesDosUsuariosAsync(IReadOnlyCollection<Guid> ids, CancellationToken ct);

    /// <summary>
    /// Roda a ação numa transação com o inventário e os produtos dele travados (sempre na mesma
    /// ordem): duas pessoas aplicando o mesmo inventário esperam uma pela outra, e a segunda
    /// já o encontra encerrado. A ação recebe o inventário lido DEPOIS do travamento.
    /// </summary>
    Task<T> ComInventarioTravadoAsync<T>(Guid id, Func<Inventario?, Task<T>> acao, CancellationToken ct);

    void Adicionar(Inventario inventario);
    Task SalvarAsync(CancellationToken ct);
}

/// <summary>
/// Inventário (contagem do estoque): abre, conta produto por produto, confere as diferenças e só
/// então aplica. Cada diferença vira um ajuste no livro-razão, em uma transação só.
/// Só gestão: mexe no estoque (e no valor dele).
/// </summary>
public class InventarioService(
    IInventarioRepositorio inventarios,
    IEstoqueRepositorio estoque,
    IProdutoRepositorio produtos,
    TimeProvider relogio)
{
    public const int LimiteDaLista = 30;
    public const int MaximoDeItens = 5000;

    public async Task<List<InventarioDto>> ListarAsync(CancellationToken ct)
    {
        var lista = await inventarios.UltimosAsync(LimiteDaLista, ct);
        return await Montar(lista, ct);
    }

    public async Task<InventarioDto> BuscarAsync(Guid id, CancellationToken ct) =>
        (await Montar([await Carregar(id, ct)], ct))[0];

    public async Task<InventarioDto> AbrirAsync(AbrirInventarioRequest dados, Guid usuarioId, CancellationToken ct)
    {
        if (await inventarios.AbertoAsync(ct) is { } aberto)
            throw new ConflitoException($"O inventário nº {aberto.Numero} ainda está aberto: aplique ou cancele antes de abrir outro.");
        var novo = Inventario.Abrir(usuarioId, Agora(), dados.Observacao);
        inventarios.Adicionar(novo);
        await inventarios.SalvarAsync(ct);
        return (await Montar([novo], ct))[0];
    }

    public async Task<InventarioDto> ContarAsync(Guid id, Guid produtoId, ContarRequest dados, Guid usuarioId, CancellationToken ct)
    {
        var inventario = await Carregar(id, ct);
        ExigirAberto(inventario);
        var produto = await produtos.BuscarAsync(produtoId, ct)
            ?? throw new RecursoNaoEncontradoException("Produto não encontrado.");
        if (inventario.Itens.All(i => i.ProdutoId != produtoId) && inventario.Itens.Count >= MaximoDeItens)
            throw new ArgumentException($"Um inventário aceita até {MaximoDeItens} produtos.", nameof(produtoId));

        inventario.Contar(produto, dados.Contado, await estoque.SaldoAsync(produtoId, ct), usuarioId, Agora());
        await inventarios.SalvarAsync(ct);
        return (await Montar([inventario], ct))[0];
    }

    public async Task<InventarioDto> RemoverItemAsync(Guid id, Guid produtoId, CancellationToken ct)
    {
        var inventario = await Carregar(id, ct);
        ExigirAberto(inventario);
        if (!inventario.Remover(produtoId))
            throw new RecursoNaoEncontradoException("Este produto não está na contagem.");
        await inventarios.SalvarAsync(ct);
        return (await Montar([inventario], ct))[0];
    }

    public async Task<InventarioDto> CancelarAsync(Guid id, Guid usuarioId, CancellationToken ct)
    {
        var inventario = await Carregar(id, ct);
        ExigirAberto(inventario);
        inventario.Cancelar(usuarioId, Agora());
        await inventarios.SalvarAsync(ct);
        return (await Montar([inventario], ct))[0];
    }

    /// <summary>
    /// Aplica a contagem: cada produto com diferença ganha um ajuste. O ajuste soma a diferença
    /// (contado − saldo na hora da contagem) ao saldo de AGORA, então as vendas feitas depois da
    /// contagem continuam valendo. Tudo ou nada.
    /// </summary>
    public async Task<InventarioDto> AplicarAsync(Guid id, Guid usuarioId, CancellationToken ct)
    {
        var inventario = await inventarios.ComInventarioTravadoAsync(id, async travado =>
        {
            var inv = travado ?? throw new RecursoNaoEncontradoException("Inventário não encontrado.");
            ExigirAberto(inv);
            if (inv.Itens.Count == 0)
                throw new ArgumentException("Conte pelo menos um produto antes de aplicar.", nameof(id));

            var agora = Agora();
            var porId = (await inventarios.ProdutosAsync(inv.Itens.Select(i => i.ProdutoId).ToList(), ct))
                .ToDictionary(p => p.Id);
            foreach (var item in inv.Itens.OrderBy(i => i.ProdutoId))
            {
                if (item.Diferenca == 0)
                    continue;
                var produto = porId[item.ProdutoId];
                var saldoAtual = await estoque.SaldoAsync(item.ProdutoId, ct);
                var alvo = saldoAtual + item.Diferenca;
                if (alvo < 0)
                    throw new ConflitoException(
                        $"{produto.Nome}: as vendas feitas depois da contagem passam do que foi contado. Conte de novo este produto.");
                estoque.Adicionar(MovimentacaoDeEstoque.Ajuste(
                    produto, alvo, saldoAtual, $"Inventário nº {inv.Numero}", usuarioId, agora));
            }

            inv.Aplicar(usuarioId, agora);
            await estoque.SalvarAsync(ct);
            return inv;
        }, ct);
        return (await Montar([inventario], ct))[0];
    }

    private async Task<Inventario> Carregar(Guid id, CancellationToken ct) =>
        await inventarios.BuscarAsync(id, ct) ?? throw new RecursoNaoEncontradoException("Inventário não encontrado.");

    private static void ExigirAberto(Inventario inventario)
    {
        if (inventario.Situacao != SituacaoDoInventario.Aberto)
            throw new ConflitoException($"O inventário nº {inventario.Numero} já foi encerrado.");
    }

    private async Task<List<InventarioDto>> Montar(IReadOnlyList<Inventario> lista, CancellationToken ct)
    {
        var produtosIds = lista.SelectMany(i => i.Itens).Select(i => i.ProdutoId).Distinct().ToList();
        var porId = (await inventarios.ProdutosAsync(produtosIds, ct)).ToDictionary(p => p.Id);
        var pessoas = lista.SelectMany(i => new[] { i.AbertoPor, i.EncerradoPor ?? Guid.Empty }).Where(g => g != Guid.Empty).Distinct().ToList();
        var nomes = await inventarios.NomesDosUsuariosAsync(pessoas, ct);

        return lista.Select(i =>
        {
            var itens = i.Itens
                .Where(item => porId.ContainsKey(item.ProdutoId))
                .Select(item =>
                {
                    var p = porId[item.ProdutoId];
                    return new ItemDoInventarioDto(p.Id, p.Codigo, p.Nome, p.Unidade, item.Contado, item.SaldoNaContagem,
                        item.Diferenca, Arredondar.Centavos(item.Diferenca * p.PrecoCusto), item.ContadoEm);
                })
                // As diferenças maiores primeiro; depois pelo código.
                .OrderByDescending(d => Math.Abs(d.ValorDaDiferenca)).ThenBy(d => d.ProdutoCodigo)
                .ToList();
            return new InventarioDto(i.Id, i.Numero, i.Situacao, i.Observacao,
                nomes.GetValueOrDefault(i.AbertoPor), i.AbertoEm,
                i.EncerradoPor is { } q ? nomes.GetValueOrDefault(q) : null, i.EncerradoEm,
                itens.Count, itens.Count(d => d.Diferenca != 0), itens.Sum(d => d.ValorDaDiferenca), itens);
        }).ToList();
    }

    private DateTime Agora() => relogio.GetUtcNow().UtcDateTime;
}
