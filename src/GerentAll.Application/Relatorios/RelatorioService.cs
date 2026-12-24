using GerentAll.Application.Estoque;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Precos;
using GerentAll.Domain.Relatorios;

namespace GerentAll.Application.Relatorios;

/// <summary>
/// Relatórios de gestão: vendas do período com a curva ABC, margem de cada
/// produto (já descontando imposto, cartão, perda e despesas da loja) e a
/// projeção do mês com a sugestão de compra.
///
/// Venda lançada à mão no estoque entra em tudo; como o banco não guarda o
/// preço dela, o valor é estimado pelo preço de venda atual e a resposta avisa.
/// </summary>
public class RelatorioService(
    IRelatorioRepositorio relatorios,
    IProdutoRepositorio produtos,
    IEstoqueRepositorio estoque,
    ILojaRepositorio lojas,
    TimeProvider relogio)
{
    /// <summary>Período mais longo de um relatório de vendas: dois anos.</summary>
    public const int MaximoDeDias = 731;

    public async Task<RelatorioDeVendasDto> VendasAsync(DateOnly? de, DateOnly? ate, CancellationToken ct)
    {
        var fim = ate ?? relogio.Hoje();
        var inicio = de ?? HoraDaLoja.PrimeiroDoMes(fim).AddMonths(-2);
        if (inicio > fim)
            throw new ArgumentException("A data inicial vem depois da final.", nameof(de));
        if (fim.DayNumber - inicio.DayNumber >= MaximoDeDias)
            throw new ArgumentException("Escolha um período de até 2 anos.", nameof(de));

        var deUtc = relogio.InicioEmUtc(inicio);
        var ateUtc = relogio.InicioEmUtc(fim.AddDays(1));
        var cupons = await relatorios.CuponsAsync(deUtc, ateUtc, ct);
        var itens = await relatorios.ItensVendidosAsync(deUtc, ateUtc, ct);
        var catalogo = await Catalogo(ct);

        var semCupom = itens.Where(i => i.Estimado).ToList();
        var faturamento = cupons.Sum(c => c.Total) + semCupom.Sum(i => i.Total);

        var porMes = new List<VendasDoMesDto>();
        for (var mes = HoraDaLoja.PrimeiroDoMes(inicio); mes <= fim; mes = mes.AddMonths(1))
        {
            var m = mes;
            bool NoMes(DateTime utc) => HoraDaLoja.PrimeiroDoMes(relogio.DiaDaLoja(utc)) == m;
            var doMes = cupons.Where(c => NoMes(c.FinalizadaEmUtc)).ToList();
            porMes.Add(new VendasDoMesDto(m,
                doMes.Sum(c => c.Total) + semCupom.Where(i => NoMes(i.QuandoUtc)).Sum(i => i.Total),
                doMes.Count));
        }

        var curva = CurvaAbc.Classificar(PorProduto(itens), p => p.Total)
            .Select(c =>
            {
                var produto = catalogo.GetValueOrDefault(c.Item.ProdutoId);
                var lucro = produto is null ? 0 : Arredondar.Centavos(c.Item.Total - c.Item.Quantidade * produto.PrecoCusto);
                return new ProdutoNaCurvaDto(c.Item.ProdutoId, produto?.Codigo ?? 0, produto?.Nome ?? "(produto apagado)",
                    produto?.Unidade ?? default, c.Item.Quantidade, c.Valor, c.ParticipacaoPercentual,
                    c.AcumuladoPercentual, c.Classe, lucro);
            })
            .ToList();

        return new RelatorioDeVendasDto(inicio, fim, faturamento, cupons.Count,
            cupons.Count == 0 ? 0 : Arredondar.Centavos(cupons.Sum(c => c.Total) / cupons.Count),
            curva.Sum(p => p.LucroBrutoEstimado), porMes, curva, semCupom.Count, semCupom.Count > 0);
    }

    /// <summary>Produtos ativos, do que dá menos lucro para o que dá mais: os problemas aparecem primeiro.</summary>
    public async Task<List<MargemDoProdutoDto>> MargensAsync(CancellationToken ct)
    {
        var despesas = (await lojas.BuscarAsync(ct))?.Despesas ?? ParametrosDeVenda.Nenhuma;
        var lista = await produtos.ListarAsync(new FiltroDeProdutos(), ct);
        return lista
            .Select(p =>
            {
                var conta = new CalculoDePreco(p.PrecoCusto, p.PrecoVenda, p.PerdaPercentual, despesas);
                return new MargemDoProdutoDto(p.Id, p.Codigo, p.Nome, p.Categoria?.Nome, p.PrecoCusto, p.PrecoVenda,
                    conta.LucroBruto, conta.MargemBrutaPercentual, conta.LucroLiquido, conta.MargemLiquidaPercentual,
                    conta.PrecoMinimo, conta.Situacao,
                    // Serviço pode não ter custo de verdade: só o produto conta como "sem custo".
                    SemCusto: p.PrecoCusto == 0 && p.Tipo == TipoDeItem.Produto);
            })
            .OrderBy(m => m.MargemLiquidaPercentual)
            .ThenBy(m => m.Nome)
            .ToList();
    }

    /// <summary>
    /// Projeção do mês atual para cada produto ativo, com o saldo de hoje e
    /// quanto comprar. Quem precisa comprar mais vem primeiro.
    /// </summary>
    public async Task<List<ProjecaoDoProdutoDto>> ProjecaoAsync(CancellationToken ct)
    {
        var mes = HoraDaLoja.PrimeiroDoMes(relogio.Hoje());
        var itens = await relatorios.ItensVendidosAsync(
            relogio.InicioEmUtc(mes.AddMonths(-3)), relogio.InicioEmUtc(mes), ct);
        var ativos = await produtos.ListarAsync(new FiltroDeProdutos(), ct);
        var saldos = await estoque.SaldosAsync(null, ct);

        var vendido = itens
            .GroupBy(i => (i.ProdutoId, Mes: HoraDaLoja.PrimeiroDoMes(relogio.DiaDaLoja(i.QuandoUtc))))
            .ToDictionary(g => g.Key, g => g.Sum(i => i.Quantidade));
        decimal Qtd(Guid id, int mesesAtras) => vendido.GetValueOrDefault((id, mes.AddMonths(-mesesAtras)));

        return ativos
            .Where(p => !p.EhServico)   // serviço não se compra
            .Select(p =>
            {
                var (m1, m2, m3) = (Qtd(p.Id, 1), Qtd(p.Id, 2), Qtd(p.Id, 3));
                var projecao = ProjecaoDeVenda.MediaPonderada(m1, m2, m3);
                var saldo = saldos.GetValueOrDefault(p.Id);
                return new ProjecaoDoProdutoDto(p.Id, p.Codigo, p.Nome, p.Unidade, mes, m1, m2, m3, projecao, saldo,
                    p.EstoqueMinimo, ProjecaoDeVenda.SugestaoDeCompra(projecao, p.EstoqueMinimo, saldo, p.Unidade),
                    ProjecaoDeVenda.DiasDeCobertura(saldo, projecao));
            })
            .OrderByDescending(p => p.SugestaoDeCompra > 0)
            .ThenByDescending(p => p.Projecao)
            .ThenBy(p => p.Nome)
            .ToList();
    }

    internal record VendidoDoProduto(Guid ProdutoId, decimal Quantidade, decimal Total);

    internal static IEnumerable<VendidoDoProduto> PorProduto(IEnumerable<ItemVendidoLido> itens) =>
        itens.GroupBy(i => i.ProdutoId)
            .Select(g => new VendidoDoProduto(g.Key, g.Sum(i => i.Quantidade), g.Sum(i => i.Total)));

    /// <summary>Todos os produtos, inclusive os desativados: uma venda antiga pode ser de um deles.</summary>
    internal async Task<Dictionary<Guid, Produto>> Catalogo(CancellationToken ct) =>
        (await produtos.ListarAsync(new FiltroDeProdutos(IncluirInativos: true), ct)).ToDictionary(p => p.Id);
}
