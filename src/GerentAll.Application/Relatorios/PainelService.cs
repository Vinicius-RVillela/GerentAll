using GerentAll.Application.Estoque;
using GerentAll.Application.Produtos;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Precos;

namespace GerentAll.Application.Relatorios;

/// <summary>
/// A tela inicial: como está a loja hoje. Vendas do dia e do mês (comparadas
/// com o mesmo pedaço do mês passado), os 30 últimos dias, os mais vendidos e
/// os alertas de estoque mínimo e de validade.
/// </summary>
public class PainelService(
    IRelatorioRepositorio relatorios,
    IProdutoRepositorio produtos,
    EstoqueService estoque,
    TimeProvider relogio)
{
    public const int DiasDoGrafico = 30;
    public const int ItensPorLista = 8;
    public const int MaisVendidos = 5;

    /// <param name="ehGestao">false para o Operador: ele vê os alertas, não o faturamento nem o custo.</param>
    public async Task<PainelDto> MontarAsync(bool ehGestao, CancellationToken ct)
    {
        var hoje = relogio.Hoje();
        var saldos = (await estoque.ListarAsync(new FiltroDeEstoque(), ct)).Where(s => s.Ativo).ToList();

        var abaixo = saldos
            .Where(s => s.Situacao != SituacaoDoEstoque.Ok)
            .OrderBy(s => s.Situacao == SituacaoDoEstoque.Zerado ? 0 : 1)
            .ThenByDescending(s => s.EstoqueMinimo - s.Saldo)
            .ToList();
        var vencendo = saldos
            .Where(s => s.LotesVencendo > 0 && s.ProximaValidade is not null)
            .OrderBy(s => s.DiasParaVencer)
            .ToList();

        var resumo = new EstoqueDoPainelDto(
            ehGestao ? saldos.Sum(s => s.ValorEmEstoque ?? 0) : null,
            saldos.Count,
            abaixo.Count(s => s.Situacao == SituacaoDoEstoque.AbaixoDoMinimo),
            abaixo.Count(s => s.Situacao == SituacaoDoEstoque.Zerado),
            vencendo.Count(s => s.DiasParaVencer >= 0),
            vencendo.Count(s => s.DiasParaVencer < 0));

        return new PainelDto(
            hoje,
            ehGestao ? await VendasAsync(hoje, ct) : null,
            resumo,
            abaixo.Take(ItensPorLista)
                .Select(s => new AlertaDeMinimoDto(s.ProdutoId, s.Codigo, s.Nome, s.Unidade, s.Saldo, s.EstoqueMinimo,
                    s.Situacao == SituacaoDoEstoque.Zerado))
                .ToList(),
            vencendo.Take(ItensPorLista)
                .Select(s => new AlertaDeValidadeDto(s.ProdutoId, s.Codigo, s.Nome, s.ProximaValidade!.Value,
                    s.DiasParaVencer!.Value, s.LotesVencendo))
                .ToList());
    }

    private async Task<VendasDoPainelDto> VendasAsync(DateOnly hoje, CancellationToken ct)
    {
        var inicioDoMes = HoraDaLoja.PrimeiroDoMes(hoje);
        var mesAnterior = inicioDoMes.AddMonths(-1);
        // Mesmo pedaço do mês passado: do dia 1 até o dia de hoje (ou o fim dele, se for mais curto).
        var fimDoComparativo = new DateOnly(mesAnterior.Year, mesAnterior.Month,
            Math.Min(hoje.Day, DateTime.DaysInMonth(mesAnterior.Year, mesAnterior.Month))).AddDays(1);
        var primeiroDoGrafico = hoje.AddDays(1 - DiasDoGrafico);
        var desde = new[] { mesAnterior, primeiroDoGrafico }.Min();

        var cupons = await relatorios.CuponsAsync(relogio.InicioEmUtc(desde), relogio.InicioEmUtc(hoje.AddDays(1)), ct);
        var itens = await relatorios.ItensVendidosAsync(relogio.InicioEmUtc(desde), relogio.InicioEmUtc(hoje.AddDays(1)), ct);

        // Faturamento = cupons do caixa + vendas lançadas à mão (valor estimado).
        var lancamentos = cupons.Select(c => (Dia: relogio.DiaDaLoja(c.FinalizadaEmUtc), c.Total, Cupom: true))
            .Concat(itens.Where(i => i.Estimado).Select(i => (Dia: relogio.DiaDaLoja(i.QuandoUtc), i.Total, Cupom: false)))
            .ToList();
        decimal Faturamento(DateOnly de, DateOnly ateExclusivo) =>
            lancamentos.Where(l => l.Dia >= de && l.Dia < ateExclusivo).Sum(l => l.Total);
        int Cupons(DateOnly de, DateOnly ateExclusivo) =>
            lancamentos.Count(l => l.Cupom && l.Dia >= de && l.Dia < ateExclusivo);

        var amanha = hoje.AddDays(1);
        var faturamentoMes = Faturamento(inicioDoMes, amanha);
        var cuponsMes = Cupons(inicioDoMes, amanha);
        var comparativo = Faturamento(mesAnterior, fimDoComparativo);
        var totalDosCuponsDoMes = cupons.Where(c => relogio.DiaDaLoja(c.FinalizadaEmUtc) >= inicioDoMes).Sum(c => c.Total);

        var itensDoMes = itens.Where(i => relogio.DiaDaLoja(i.QuandoUtc) >= inicioDoMes).ToList();
        var nomes = itensDoMes.Count == 0
            ? new Dictionary<Guid, Produto>()
            : (await produtos.ListarAsync(new FiltroDeProdutos(IncluirInativos: true), ct)).ToDictionary(p => p.Id);
        var maisVendidos = RelatorioService.PorProduto(itensDoMes)
            .OrderByDescending(p => p.Total)
            .Take(MaisVendidos)
            .Select(p => nomes.GetValueOrDefault(p.ProdutoId) is { } produto
                ? new ProdutoVendidoDto(p.ProdutoId, produto.Codigo, produto.Nome, produto.Unidade, p.Quantidade, p.Total)
                : new ProdutoVendidoDto(p.ProdutoId, 0, "(produto apagado)", Domain.Enums.Unidade.UN, p.Quantidade, p.Total))
            .ToList();
        var semCupomMes = itensDoMes.Count(i => i.Estimado);

        return new VendasDoPainelDto(
            Faturamento(hoje, amanha),
            Cupons(hoje, amanha),
            faturamentoMes,
            cuponsMes,
            cuponsMes == 0 ? 0 : Arredondar.Centavos(totalDosCuponsDoMes / cuponsMes),
            comparativo,
            comparativo == 0 ? null : decimal.Round((faturamentoMes - comparativo) / comparativo * 100, 1),
            Enumerable.Range(0, DiasDoGrafico)
                .Select(d => primeiroDoGrafico.AddDays(d))
                .Select(d => new FaturamentoDoDiaDto(d, Faturamento(d, d.AddDays(1))))
                .ToList(),
            maisVendidos,
            semCupomMes,
            semCupomMes > 0);
    }
}
