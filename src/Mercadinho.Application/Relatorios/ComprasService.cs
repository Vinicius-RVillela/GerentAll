using Mercadinho.Application.Lojas;
using Mercadinho.Application.Produtos;
using Mercadinho.Domain.Precos;

namespace Mercadinho.Application.Relatorios;

/// <summary>
/// O lado da compra: o custo que subiu sem o preço acompanhar (alerta de
/// margem) e o preço que cada fornecedor cobrou pelo mesmo produto.
/// </summary>
public class ComprasService(
    IRelatorioRepositorio relatorios,
    IProdutoRepositorio produtos,
    ILojaRepositorio lojas,
    TimeProvider relogio)
{
    /// <summary>Alta de custo menor que isso não vira alerta (arredondamento, centavos).</summary>
    public const decimal AltaMinimaPercentual = 1m;

    /// <summary>Olha as mudanças de custo dos últimos 90 dias.</summary>
    public const int DiasDoAlerta = 90;

    /// <summary>Histórico de compras considerado na comparação: 2 anos.</summary>
    public const int DiasDaComparacao = 730;

    /// <summary>
    /// Produtos ativos cujo custo subiu (a última mudança de custo foi para
    /// cima) e o preço de venda não mudou desde então. Os que perderam mais
    /// margem vêm primeiro.
    /// </summary>
    /// <param name="produtoIds">Só estes (ex.: os itens da nota que acabou de entrar). null = todos.</param>
    public async Task<List<AlertaDeMargemDto>> AlertasDeMargemAsync(IReadOnlyCollection<Guid>? produtoIds, CancellationToken ct)
    {
        var desde = relogio.GetUtcNow().UtcDateTime.AddDays(-DiasDoAlerta);
        var mudancas = await relatorios.MudancasDePrecoAsync(desde, ct);
        var despesas = (await lojas.BuscarAsync(ct))?.Despesas ?? ParametrosDeVenda.Nenhuma;
        var ativos = await produtos.ListarAsync(new FiltroDeProdutos(), ct);

        var alertas = new List<AlertaDeMargemDto>();
        foreach (var p in ativos.Where(p => produtoIds is null || produtoIds.Contains(p.Id)))
        {
            var doProduto = mudancas.Where(m => m.ProdutoId == p.Id).ToList();
            var custo = doProduto.Where(m => m.Campo == "preco_custo").MaxBy(m => m.QuandoUtc);
            if (custo?.Antigo is not { } antigo || custo.Novo is not { } novo || antigo <= 0 || novo <= antigo)
                continue;
            // Mexeram no preço de venda junto ou depois: o reajuste já foi feito.
            if (doProduto.Any(m => m.Campo == "preco_venda" && m.QuandoUtc >= custo.QuandoUtc))
                continue;

            var variacao = decimal.Round((p.PrecoCusto - antigo) / antigo * 100, 1);
            if (variacao < AltaMinimaPercentual)
                continue;

            var antes = new CalculoDePreco(antigo, p.PrecoVenda, p.PerdaPercentual, despesas);
            var agora = new CalculoDePreco(p.PrecoCusto, p.PrecoVenda, p.PerdaPercentual, despesas);
            // Devolve a margem de antes; se antes já não tinha lucro, ao menos não perde.
            var sugerido = antes.MargemLiquidaPercentual > 0
                ? agora.PrecoSugerido(antes.MargemLiquidaPercentual)
                : agora.PrecoMinimo;
            alertas.Add(new AlertaDeMargemDto(p.Id, p.Codigo, p.Nome, antigo, p.PrecoCusto, variacao, p.PrecoVenda,
                antes.MargemLiquidaPercentual, agora.MargemLiquidaPercentual, sugerido, agora.Situacao, custo.QuandoUtc));
        }

        return alertas
            .OrderByDescending(a => a.MargemAntesPercentual - a.MargemAgoraPercentual)
            .ToList();
    }

    /// <summary>
    /// O mesmo produto em cada fornecedor: último preço, menor, maior e médio
    /// (pela quantidade). Os que dariam mais economia vêm primeiro.
    /// </summary>
    /// <param name="todos">false: só os produtos comprados de mais de um fornecedor.</param>
    public async Task<List<ComparacaoDeFornecedoresDto>> FornecedoresAsync(bool todos, CancellationToken ct)
    {
        var compras = await relatorios.ComprasAsync(relogio.GetLocalNow().DateTime.AddDays(-DiasDaComparacao), ct);
        var catalogo = (await produtos.ListarAsync(new FiltroDeProdutos(IncluirInativos: true), ct)).ToDictionary(p => p.Id);

        var lista = new List<ComparacaoDeFornecedoresDto>();
        foreach (var doProduto in compras.GroupBy(c => c.ProdutoId))
        {
            if (!catalogo.TryGetValue(doProduto.Key, out var p))
                continue;
            var fornecedores = doProduto
                .GroupBy(c => c.FornecedorId)
                .Select(g =>
                {
                    var ordem = g.OrderBy(c => c.Emissao).ToList();
                    var quantidade = ordem.Sum(c => c.Quantidade);
                    var medio = quantidade > 0
                        ? ordem.Sum(c => c.CustoUnitario * c.Quantidade) / quantidade
                        : ordem.Average(c => c.CustoUnitario);
                    return new FornecedorDoProdutoDto(g.Key, ordem[^1].Fornecedor, ordem[^1].CustoUnitario,
                        DateOnly.FromDateTime(ordem[^1].Emissao), ordem.Min(c => c.CustoUnitario),
                        ordem.Max(c => c.CustoUnitario), Arredondar.Centavos(medio), ordem.Count,
                        ordem.Select(c => new CompraDoProdutoDto(DateOnly.FromDateTime(c.Emissao), c.CustoUnitario, c.Quantidade))
                            .ToList());
                })
                .OrderBy(f => f.UltimoCusto)
                .ToList();
            if (!todos && fornecedores.Count < 2)
                continue;

            var ultima = doProduto.MaxBy(c => c.Emissao)!;
            var melhor = fornecedores[0];
            var economia = ultima.CustoUnitario > melhor.UltimoCusto
                ? decimal.Round((ultima.CustoUnitario - melhor.UltimoCusto) / ultima.CustoUnitario * 100, 1)
                : 0;
            lista.Add(new ComparacaoDeFornecedoresDto(p.Id, p.Codigo, p.Nome, p.Unidade, ultima.Fornecedor,
                ultima.CustoUnitario, melhor.Nome, melhor.UltimoCusto, economia, fornecedores));
        }

        return lista.OrderByDescending(c => c.EconomiaPercentual).ThenBy(c => c.Nome).ToList();
    }
}
