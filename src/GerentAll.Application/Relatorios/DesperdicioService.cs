using GerentAll.Application.Estoque;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Domain.Precos;
using GerentAll.Domain.Relatorios;

namespace GerentAll.Application.Relatorios;

/// <summary>
/// Anti-desperdício: os lotes que vão vencer, com a promoção que ainda paga o
/// custo, e quanto a loja perdeu por mês (vencimento, avaria e inventário).
/// </summary>
public class DesperdicioService(
    IRelatorioRepositorio relatorios,
    IEstoqueRepositorio estoque,
    IProdutoRepositorio produtos,
    ILojaRepositorio lojas,
    TimeProvider relogio)
{
    public const int DiasPadrao = PromocaoDeValidade.DiasParaDescontoLeve;
    public const int MaximoDeDias = 90;

    /// <summary>Lotes com saldo que vencem em até <paramref name="dias"/> dias (e os já vencidos), do mais urgente ao menos.</summary>
    public async Task<RelatorioDeValidadeDto> ValidadeAsync(int? dias, CancellationToken ct)
    {
        var limite = dias ?? DiasPadrao;
        if (limite is < 1 or > MaximoDeDias)
            throw new ArgumentException($"Escolha de 1 a {MaximoDeDias} dias.", nameof(dias));

        var hoje = relogio.Hoje();
        var despesas = (await lojas.BuscarAsync(ct))?.Despesas ?? ParametrosDeVenda.Nenhuma;
        var lotes = await estoque.LotesAsync(null, soComSaldo: true, ct);
        var catalogo = (await produtos.ListarAsync(new FiltroDeProdutos(IncluirInativos: true), ct)).ToDictionary(p => p.Id);

        var lista = lotes
            .Where(l => l.Lote.Validade is { } v && v.DayNumber - hoje.DayNumber <= limite && catalogo.ContainsKey(l.Lote.ProdutoId))
            .Select(l =>
            {
                var p = catalogo[l.Lote.ProdutoId];
                var validade = l.Lote.Validade!.Value;
                var faltam = validade.DayNumber - hoje.DayNumber;
                var s = PromocaoDeValidade.Sugerir(faltam, p.PrecoVenda, p.PrecoCusto, despesas);
                return new LoteParaPromocaoDto(l.Lote.Id, p.Id, p.Codigo, p.Nome, p.Unidade, l.Lote.Codigo, validade, faltam,
                    l.Saldo, p.PrecoCusto, Arredondar.Centavos(l.Saldo * p.PrecoCusto), p.PrecoVenda, s.PrecoMinimo,
                    s.PrecoSugerido, s.DescontoPercentual, s.Acao);
            })
            .OrderBy(l => l.DiasParaVencer)
            .ThenByDescending(l => l.ValorEmRisco)
            .ToList();

        return new RelatorioDeValidadeDto(limite,
            lista.Where(l => l.DiasParaVencer >= 0).Sum(l => l.ValorEmRisco),
            lista.Where(l => l.DiasParaVencer < 0).Sum(l => l.ValorEmRisco),
            lista);
    }

    /// <summary>
    /// Perdas do período em R$ (pelo custo): vencimento (avaria com "venc" no
    /// motivo, como faz o botão "Dar baixa"), avaria e diferença de inventário.
    /// Sem datas: do dia 1 de 5 meses atrás até hoje.
    /// </summary>
    public async Task<RelatorioDePerdasDto> PerdasAsync(DateOnly? de, DateOnly? ate, CancellationToken ct)
    {
        var fim = ate ?? relogio.Hoje();
        var inicio = de ?? HoraDaLoja.PrimeiroDoMes(fim).AddMonths(-5);
        if (inicio > fim)
            throw new ArgumentException("A data inicial vem depois da final.", nameof(de));
        if (fim.DayNumber - inicio.DayNumber >= RelatorioService.MaximoDeDias)
            throw new ArgumentException("Escolha um período de até 2 anos.", nameof(de));

        var (deUtc, ateUtc) = (relogio.InicioEmUtc(inicio), relogio.InicioEmUtc(fim.AddDays(1)));
        var perdas = await relatorios.PerdasAsync(deUtc, ateUtc, ct);
        var catalogo = (await produtos.ListarAsync(new FiltroDeProdutos(IncluirInativos: true), ct)).ToDictionary(p => p.Id);
        var faturamento = (await relatorios.CuponsAsync(deUtc, ateUtc, ct)).Sum(c => c.Total)
            + (await relatorios.ItensVendidosAsync(deUtc, ateUtc, ct)).Where(i => i.Estimado).Sum(i => i.Total);

        var linhas = perdas.Select(p =>
        {
            var custo = p.CustoUnitario ?? catalogo.GetValueOrDefault(p.ProdutoId)?.PrecoCusto ?? 0;
            return (Perda: p, Valor: Arredondar.Centavos(p.Quantidade * custo), Motivo: Classificar(p),
                Mes: HoraDaLoja.PrimeiroDoMes(relogio.DiaDaLoja(p.QuandoUtc)));
        }).ToList();
        decimal Soma(string motivo, IEnumerable<(PerdaLida, decimal Valor, string Motivo, DateOnly)> l) =>
            l.Where(x => x.Motivo == motivo).Sum(x => x.Valor);

        var porMes = new List<PerdasDoMesDto>();
        for (var mes = HoraDaLoja.PrimeiroDoMes(inicio); mes <= fim; mes = mes.AddMonths(1))
        {
            var doMes = linhas.Where(l => l.Mes == mes).ToList();
            porMes.Add(new PerdasDoMesDto(mes, Soma(Vencimento, doMes), Soma(Avaria, doMes), Soma(Inventario, doMes),
                doMes.Sum(l => l.Valor)));
        }

        var porProduto = linhas
            .GroupBy(l => l.Perda.ProdutoId)
            .Select(g =>
            {
                var p = catalogo.GetValueOrDefault(g.Key);
                return new ProdutoComPerdaDto(g.Key, p?.Codigo ?? 0, p?.Nome ?? "(produto apagado)", p?.Unidade ?? Domain.Enums.Unidade.UN,
                    g.Sum(l => l.Perda.Quantidade), g.Sum(l => l.Valor), g.Count());
            })
            .OrderByDescending(p => p.Valor)
            .ToList();

        var total = linhas.Sum(l => l.Valor);
        return new RelatorioDePerdasDto(inicio, fim, total, Soma(Vencimento, linhas), Soma(Avaria, linhas),
            Soma(Inventario, linhas), faturamento == 0 ? null : decimal.Round(total / faturamento * 100, 2),
            porMes, porProduto, perdas.Any(p => p.CustoUnitario is null));
    }

    private const string Vencimento = "Vencimento";
    private const string Avaria = "Avaria";
    private const string Inventario = "Inventario";

    internal static string Classificar(PerdaLida p) =>
        p.Tipo.Equals("AJUSTE", StringComparison.OrdinalIgnoreCase) ? Inventario
        : (p.Motivo ?? "").Contains("venc", StringComparison.OrdinalIgnoreCase) ? Vencimento
        : Avaria;
}
