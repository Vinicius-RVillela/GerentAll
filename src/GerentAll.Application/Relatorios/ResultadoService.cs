using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.Precos;
using GerentAll.Domain.Vendas;
using FormaDaConta = GerentAll.Domain.Financeiro.FormaDePagamento;

namespace GerentAll.Application.Relatorios;

/// <summary>
/// Relatórios financeiros da 2.0: o resultado do período (DRE gerencial, por
/// competência), o fluxo de caixa (realizado e projetado, pelo dia em que o
/// dinheiro entra ou sai) e o relatório dos operadores de caixa.
/// </summary>
public class ResultadoService(
    IResultadoRepositorio repositorio,
    IRelatorioRepositorio relatorios,
    IProdutoRepositorio produtos,
    ILojaRepositorio lojas,
    CondicoesDasFormas condicoes,
    TimeProvider relogio)
{
    public const int MaximoDeDiasDoResultado = 366;
    public const int MaximoDeDiasDoRealizado = 92;
    public static readonly int[] Horizontes = [30, 60, 90];

    public const string AvisoGerencial =
        "Relatório gerencial: não substitui a contabilidade da empresa.";

    // ------------------------------------------------------------------ resultado

    public async Task<ResultadoDto> ResultadoAsync(DateOnly? de, DateOnly? ate, CancellationToken ct)
    {
        var fim = ate ?? relogio.Hoje();
        var inicio = de ?? HoraDaLoja.PrimeiroDoMes(fim);
        ConferirPeriodo(inicio, fim, MaximoDeDiasDoResultado, "Escolha um período de até 1 ano.");
        var deUtc = relogio.InicioEmUtc(inicio);
        var ateUtc = relogio.InicioEmUtc(fim.AddDays(1));

        var vendas = await repositorio.VendasAsync(deUtc, ateUtc, ct);
        var devolucoes = await repositorio.DevolucoesAsync(deUtc, ateUtc, ct);
        var itens = vendas.SelectMany(v => v.Itens).ToList();

        var receitaBruta = itens.Sum(i => i.Bruto);
        var descontosNosItens = itens.Sum(i => i.Desconto);
        var descontosNaVenda = vendas.Sum(v => v.DescontoNaVenda);
        var descontosDoCliente = vendas.Sum(v => v.Desconto - v.DescontoNaVenda);
        var descontos = descontosNosItens + descontosDoCliente + descontosNaVenda;
        var totalDevolvido = devolucoes.Sum(d => d.Valor);
        var receitaLiquida = receitaBruta - descontos - totalDevolvido;

        // Custo: o do lote baixado; sem ele, o preço de custo do cadastro naquele dia (RN-4.1).
        var custos = await CustosAsync(deUtc,
            itens.Select(i => i.LoteId).Concat(devolucoes.SelectMany(d => d.Itens).Select(i => i.LoteId)), ct);
        var doCadastro = 0;
        decimal cmv = 0;
        foreach (var venda in vendas)
            foreach (var item in venda.Itens)
            {
                var (custo, peloCadastro) = custos.Unitario(item.ProdutoId, item.LoteId, venda.FinalizadaEm ?? venda.IniciadaEm);
                cmv += Arredondar.Centavos(item.Quantidade * custo);
                if (peloCadastro)
                    doCadastro++;
            }
        foreach (var devolucao in devolucoes)
            foreach (var item in devolucao.Itens)
                cmv -= Arredondar.Centavos(item.Quantidade
                                           * custos.Unitario(item.ProdutoId, item.LoteId, devolucao.QuandoUtc).Custo);

        var lucroBruto = receitaLiquida - cmv;

        var despesas = Despesas(await repositorio.PagamentosDeContasAsync(inicio, fim, ct));
        var totalDeDespesas = despesas.Sum(d => d.Valor);

        var tabela = await condicoes.TabelaAsync(ct);
        // O fiado recebido no cartão ou no Pix também paga a taxa da forma.
        var recebimentos = await repositorio.RecebimentosAsync(deUtc, ateUtc, ct);
        var taxas = vendas.SelectMany(v => v.Pagamentos).Select(p => (p.Forma, Valor: p.Valor - p.Troco))
            .Concat(recebimentos.Select(r => (r.Forma, r.Valor)))
            .GroupBy(p => p.Forma)
            .OrderBy(g => g.Key)
            .Select(g => new TaxaDaFormaDto(g.Key, g.Sum(p => p.Valor), tabela[g.Key].TaxaPercentual,
                g.Sum(p => tabela[g.Key].Taxa(p.Valor))))
            .ToList();
        var totalDeTaxas = taxas.Sum(t => t.Taxa);
        var encargosDoFiado = recebimentos.Sum(r => r.Encargos);
        var vendidoNoFiado = vendas.SelectMany(v => v.Pagamentos)
            .Where(p => p.Forma == FormaDePagamento.Fiado).Sum(p => p.Valor - p.Troco);

        var avisos = new List<string> { AvisoGerencial };
        if (doCadastro > 0)
            avisos.Add(doCadastro == 1
                ? "1 item não tinha o custo do lote e usou o preço de custo do cadastro naquele dia."
                : $"{doCadastro} itens não tinham o custo do lote e usaram o preço de custo do cadastro naquele dia.");
        var semCupom = (await relatorios.ItensVendidosAsync(deUtc, ateUtc, ct)).Count(i => i.Estimado);
        if (semCupom > 0)
            avisos.Add(semCupom == 1
                ? "1 venda lançada à mão no estoque não entra no resultado (ela não guarda o preço)."
                : $"{semCupom} vendas lançadas à mão no estoque não entram no resultado (elas não guardam o preço).");

        return new ResultadoDto(inicio, fim, vendas.Count, receitaBruta, descontosNosItens, descontosDoCliente,
            descontosNaVenda, descontos, totalDevolvido, receitaLiquida, cmv, lucroBruto,
            receitaLiquida > 0 ? decimal.Round(lucroBruto / receitaLiquida * 100m, 2, MidpointRounding.AwayFromZero) : null,
            despesas, totalDeDespesas, taxas, totalDeTaxas,
            lucroBruto - totalDeDespesas - totalDeTaxas + encargosDoFiado, doCadastro,
            avisos, encargosDoFiado, vendidoNoFiado, recebimentos.Sum(r => r.Valor));
    }

    /// <summary>
    /// Despesas pagas no período: as contas lançadas à mão (aluguel, luz) entram
    /// inteiras; das contas de mercadoria (nota ou pedido) só os juros, porque a
    /// mercadoria já está no custo das vendas. Abatimento por devolução não é pagamento.
    /// </summary>
    private static List<DespesaDoPeriodoDto> Despesas(List<PagamentoDeContaLido> pagamentos)
    {
        const string JurosDeCompras = "Juros e multas de compras";
        return pagamentos
            .Where(p => p.Forma != FormaDaConta.Devolucao)
            .Select(p => p.DeMercadoria
                ? (Descricao: JurosDeCompras, Valor: p.Juros)
                : (Descricao: p.Descricao.Trim(), Valor: p.Valor + p.Juros))
            .Where(p => p.Valor > 0)
            .GroupBy(p => p.Descricao, StringComparer.OrdinalIgnoreCase)
            .Select(g => new DespesaDoPeriodoDto(g.First().Descricao, g.Sum(p => p.Valor)))
            .OrderByDescending(d => d.Valor).ThenBy(d => d.Descricao, StringComparer.Ordinal)
            .ToList();
    }

    // ------------------------------------------------------------------ fluxo de caixa

    public async Task<FluxoDeCaixaDto> FluxoDeCaixaAsync(DateOnly? de, DateOnly? ate, int? horizonte,
        decimal? saldoInicial, CancellationToken ct)
    {
        var hoje = relogio.Hoje();
        var fim = ate ?? hoje;
        var inicio = de ?? HoraDaLoja.PrimeiroDoMes(fim);
        if (fim > hoje)
            throw new ArgumentException("O realizado vai até hoje: o que vem depois está na projeção.", nameof(ate));
        ConferirPeriodo(inicio, fim, MaximoDeDiasDoRealizado, "Escolha um período de até 3 meses no realizado.");
        var dias = horizonte ?? 30;
        if (!Horizontes.Contains(dias))
            throw new ArgumentException("A projeção é de 30, 60 ou 90 dias.", nameof(horizonte));
        var saldo = saldoInicial ?? 0m;
        if (Math.Abs(saldo) > 1_000_000_000m || decimal.Round(saldo, 2) != saldo)
            throw new ArgumentException("Saldo inicial inválido.", nameof(saldoInicial));

        // O crédito cai até 120 dias depois: as vendas desse tempo para trás ainda entram.
        var desde = new[] { inicio, hoje }.Min().AddDays(-CondicaoDaForma.PrazoMaximo);
        var vendas = await repositorio.VendasAsync(relogio.InicioEmUtc(desde), relogio.InicioEmUtc(hoje.AddDays(1)), ct);
        var tabela = await condicoes.TabelaAsync(ct);
        var entradas = new List<LancamentoDoFluxoDto>();
        foreach (var venda in vendas)
        {
            var diaDaVenda = relogio.DiaDaLoja(venda.FinalizadaEm ?? venda.IniciadaEm);
            foreach (var p in venda.Pagamentos)
            {
                // Fiado não é dinheiro que entrou: só entra no fluxo quando o cliente paga (abaixo).
                if (p.Forma == FormaDePagamento.Fiado)
                    continue;
                var condicao = tabela[p.Forma];
                var recebido = p.Valor - p.Troco;
                entradas.Add(new LancamentoDoFluxoDto(diaDaVenda.AddDays(condicao.PrazoDias),
                    condicao.PrazoDias == 0 ? TipoDoLancamento.Venda : TipoDoLancamento.Repasse,
                    $"{Pdv.NomeDaForma(p.Forma)} da venda nº {venda.Numero}", recebido - condicao.Taxa(recebido)));
            }
        }

        // O fiado que os clientes pagaram: entra pela forma de recebimento, com a taxa e o prazo dela.
        foreach (var r in await repositorio.RecebimentosAsync(relogio.InicioEmUtc(desde), relogio.InicioEmUtc(hoje.AddDays(1)), ct))
        {
            var condicao = tabela[r.Forma];
            entradas.Add(new LancamentoDoFluxoDto(relogio.DiaDaLoja(r.QuandoUtc).AddDays(condicao.PrazoDias),
                condicao.PrazoDias == 0 ? TipoDoLancamento.Recebimento : TipoDoLancamento.Repasse,
                $"Fiado de {r.Cliente} (conta nº {r.ContaNumero}) em {Pdv.NomeDaForma(r.Forma)}", r.Valor - condicao.Taxa(r.Valor)));
        }

        // Realizado ------------------------------------------------------
        var saidas = new List<LancamentoDoFluxoDto>();
        foreach (var p in await repositorio.PagamentosDeContasAsync(inicio, fim, ct))
            if (p.Forma != FormaDaConta.Devolucao)
                saidas.Add(new LancamentoDoFluxoDto(p.PagoEm, TipoDoLancamento.ContaPaga, p.Descricao, p.Valor + p.Juros));
        foreach (var d in await repositorio.DevolucoesAsync(relogio.InicioEmUtc(inicio), relogio.InicioEmUtc(fim.AddDays(1)), ct))
            // O que abateu o fiado não saiu do caixa: só o resto voltou para o cliente.
            if (d.Ressarcimento is FormaDeRessarcimento.Dinheiro or FormaDeRessarcimento.Pix && d.Valor > d.AbatidoNoFiado)
                saidas.Add(new LancamentoDoFluxoDto(relogio.DiaDaLoja(d.QuandoUtc), TipoDoLancamento.Devolucao,
                    "Devolução de cliente", d.Valor - d.AbatidoNoFiado));
        var realizado = Dias(inicio, fim, 0m,
            entradas.Where(e => e.Dia >= inicio && e.Dia <= fim).ToList(), saidas, marcarCausa: false);

        // Projetado: de amanhã até o horizonte ----------------------------
        var amanha = hoje.AddDays(1);
        var ultimo = hoje.AddDays(dias);
        var futuras = entradas.Where(e => e.Dia >= amanha && e.Dia <= ultimo).ToList();
        // O fiado em aberto entra pelo vencimento. O que já venceu fica de fora: cobrar atrasado é incerto e
        // contar tudo no primeiro dia esconderia um dia negativo (ele aparece no resumo de Contas a receber).
        foreach (var c in (await repositorio.ContasAReceberEmAbertoAsync(ct)).OrderBy(c => c.Vencimento))
            if (c.Vencimento >= hoje && c.Vencimento <= ultimo)
                futuras.Add(new LancamentoDoFluxoDto(c.Vencimento < amanha ? amanha : c.Vencimento,
                    TipoDoLancamento.ContaAReceber, $"Fiado de {c.Cliente} (conta nº {c.Numero})", c.Saldo));
        var atrasadas = new List<LancamentoDoFluxoDto>();
        var aPagar = new List<LancamentoDoFluxoDto>();
        foreach (var c in (await repositorio.ContasEmAbertoAsync(ct)).OrderBy(c => c.Vencimento))
        {
            var descricao = c.Fornecedor is null ? c.Descricao : $"{c.Descricao} ({c.Fornecedor})";
            if (c.Vencimento < hoje)
                atrasadas.Add(new LancamentoDoFluxoDto(c.Vencimento, TipoDoLancamento.ContaAtrasada, descricao, c.Saldo));
            else if (c.Vencimento <= ultimo)
                // A de hoje ainda pode ser paga hoje; se não for, pesa no primeiro dia da projeção.
                aPagar.Add(new LancamentoDoFluxoDto(c.Vencimento < amanha ? amanha : c.Vencimento,
                    TipoDoLancamento.ContaAPagar, descricao, c.Saldo));
        }
        var saidasFuturas = atrasadas.Select(a => a with { Dia = amanha }).Concat(aPagar).ToList();
        var projetado = Dias(amanha, ultimo, saldo, futuras, saidasFuturas, marcarCausa: true);

        return new FluxoDeCaixaDto(
            new FluxoRealizadoDto(inicio, fim, realizado.Sum(d => d.Entradas), realizado.Sum(d => d.Saidas),
                realizado.Sum(d => d.Entradas) - realizado.Sum(d => d.Saidas), realizado),
            new FluxoProjetadoDto(amanha, ultimo, saldo, projetado.Sum(d => d.Entradas), projetado.Sum(d => d.Saidas),
                projetado.Count > 0 ? projetado[^1].Saldo : saldo, atrasadas, projetado,
                futuras.Concat(aPagar).OrderBy(l => l.Dia).ThenBy(l => l.Tipo).ToList(),
                projetado.FirstOrDefault(d => d.Negativo)?.Dia));
    }

    private static List<DiaDoFluxoDto> Dias(DateOnly de, DateOnly ate, decimal saldoInicial,
        List<LancamentoDoFluxoDto> entradas, List<LancamentoDoFluxoDto> saidas, bool marcarCausa)
    {
        var porDiaEntrada = entradas.GroupBy(e => e.Dia).ToDictionary(g => g.Key, g => g.Sum(e => e.Valor));
        var porDiaSaida = saidas.GroupBy(s => s.Dia).ToDictionary(g => g.Key, g => g.ToList());
        var lista = new List<DiaDoFluxoDto>();
        var saldo = saldoInicial;
        for (var dia = de; dia <= ate; dia = dia.AddDays(1))
        {
            var entrou = porDiaEntrada.GetValueOrDefault(dia);
            var saiuDoDia = porDiaSaida.GetValueOrDefault(dia) ?? [];
            var saiu = saiuDoDia.Sum(s => s.Valor);
            saldo += entrou - saiu;
            var negativo = marcarCausa && saldo < 0;
            var causa = negativo && saiuDoDia.Count > 0
                ? saiuDoDia.OrderByDescending(s => s.Valor).First().Descricao
                : null;
            lista.Add(new DiaDoFluxoDto(dia, entrou, saiu, saldo, negativo, causa));
        }
        return lista;
    }

    // ------------------------------------------------------------------ operadores

    public async Task<RelatorioDosOperadoresDto> OperadoresAsync(PeriodoDoRelatorio? periodo, DateOnly? data,
        CancellationToken ct)
    {
        var qual = periodo ?? PeriodoDoRelatorio.Dia;
        if (!Enum.IsDefined(qual))
            throw new ArgumentException("O período é dia, semana ou mês.", nameof(periodo));
        var (inicio, fim) = Intervalo(qual, data ?? relogio.Hoje());
        var tolerancia = (await lojas.BuscarAsync(ct))?.ToleranciaDiferencaCaixa ?? Loja.ToleranciaPadrao;

        var sessoes = await repositorio.SessoesAsync(relogio.InicioEmUtc(inicio), relogio.InicioEmUtc(fim.AddDays(1)), ct);
        var vendas = sessoes.Count == 0 ? [] : await repositorio.VendasDasSessoesAsync(sessoes.Select(s => s.Id).ToList(), ct);
        var porSessao = vendas.ToLookup(v => v.SessaoDeCaixaId);

        var autorizadores = vendas.SelectMany(v => v.Itens.Select(i => i.DescontoAutorizadoPor).Append(v.DescontoAutorizadoPor))
            .OfType<Guid>();
        var nomes = await repositorio.NomesDosUsuariosAsync(
            sessoes.Select(s => s.OperadorId).Concat(autorizadores).Distinct().ToList(), ct);
        string Nome(Guid id) => nomes.GetValueOrDefault(id) ?? "Usuário apagado";

        var operadores = sessoes.GroupBy(s => s.OperadorId).Select(g =>
        {
            var turnos = g.OrderBy(s => s.AbertaEmUtc).Select(s => Turno(s, porSessao[s.Id].ToList(), tolerancia)).ToList();
            var doOperador = g.SelectMany(s => porSessao[s.Id]).ToList();
            var total = doOperador.Sum(v => v.Total);

            var autorizacoes = doOperador
                .SelectMany(v => v.Itens.Where(i => i.Desconto > 0).Select(i => (Por: i.DescontoAutorizadoPor, Valor: i.Desconto))
                    .Append((Por: v.DescontoAutorizadoPor, Valor: v.DescontoNaVenda)))
                .Where(a => a.Valor > 0 && a.Por is not null)
                .GroupBy(a => a.Por!.Value)
                .Select(a => new AutorizacaoDoPeriodoDto(Nome(a.Key), a.Count(), a.Sum(x => x.Valor)))
                .OrderByDescending(a => a.Valor)
                .ToList();

            return new RelatorioDoOperadorDto(g.Key, Nome(g.Key), turnos.Count, doOperador.Count, total,
                doOperador.Count == 0 ? 0 : Arredondar.Centavos(total / doOperador.Count),
                doOperador.Count == 0 ? 0 : decimal.Round(
                    (decimal)doOperador.Sum(v => v.Itens.Select(i => i.ProdutoId).Distinct().Count()) / doOperador.Count,
                    2, MidpointRounding.AwayFromZero),
                doOperador.SelectMany(v => v.Pagamentos).GroupBy(p => p.Forma).OrderBy(p => p.Key)
                    .Select(p => new TotalPorFormaDto(p.Key, p.Sum(x => x.Valor - x.Troco))).ToList(),
                doOperador.Sum(v => v.DescontoNosItens), doOperador.Sum(v => v.Desconto - v.DescontoNaVenda),
                doOperador.Sum(v => v.DescontoNaVenda), autorizacoes,
                g.Sum(s => s.Sangrias), g.Sum(s => s.TotalSangrias), g.Sum(s => s.Suprimentos),
                g.Sum(s => s.TotalSuprimentos), turnos.Sum(t => t.Diferenca ?? 0),
                turnos.Count(t => t.AcimaDaTolerancia), turnos);
        })
        .OrderByDescending(o => o.Total).ThenBy(o => o.Operador, StringComparer.Ordinal)
        .ToList();

        return new RelatorioDosOperadoresDto(qual, inicio, fim, tolerancia, operadores);
    }

    /// <summary>Os caixas fechados entre os dois dias (pela abertura), do mais novo para o mais antigo.</summary>
    public async Task<List<FechamentoDaListaDto>> FechamentosAsync(DateOnly? de, DateOnly? ate, CancellationToken ct)
    {
        var fim = ate ?? relogio.Hoje();
        var inicio = de ?? fim.AddDays(-30);
        ConferirPeriodo(inicio, fim, MaximoDeDiasDoResultado, "Escolha um período de até 1 ano.");
        var tolerancia = (await lojas.BuscarAsync(ct))?.ToleranciaDiferencaCaixa ?? Loja.ToleranciaPadrao;

        var sessoes = (await repositorio.SessoesAsync(relogio.InicioEmUtc(inicio), relogio.InicioEmUtc(fim.AddDays(1)), ct))
            .Where(s => s.FechadaEmUtc is not null).ToList();
        var vendas = sessoes.Count == 0 ? [] : await repositorio.VendasDasSessoesAsync(sessoes.Select(s => s.Id).ToList(), ct);
        var porSessao = vendas.ToLookup(v => v.SessaoDeCaixaId);
        var nomes = await repositorio.NomesDosUsuariosAsync(sessoes.Select(s => s.OperadorId).Distinct().ToList(), ct);

        return sessoes.OrderByDescending(s => s.AbertaEmUtc).Select(s =>
        {
            var turno = Turno(s, porSessao[s.Id].ToList(), tolerancia);
            return new FechamentoDaListaDto(s.Id, s.Caixa, nomes.GetValueOrDefault(s.OperadorId) ?? "Usuário apagado",
                s.AbertaEmUtc, s.FechadaEmUtc!.Value, turno.Diferenca ?? 0, turno.AcimaDaTolerancia, s.TemFotografia);
        }).ToList();
    }

    private static SessaoDoOperadorDto Turno(SessaoLida s, List<Venda> vendas, decimal tolerancia)
    {
        decimal? esperado = null, diferenca = null;
        if (s.FechadaEmUtc is not null && s.ValorContado is { } contado)
        {
            var dinheiro = vendas.SelectMany(v => v.Pagamentos).Where(p => p.Forma == FormaDePagamento.Dinheiro)
                .Sum(p => p.Valor - p.Troco);
            // A mesma conta do PDV (Pdv.DinheiroDisponivel): inclui o fiado recebido em dinheiro no turno.
            esperado = s.ValorAbertura + dinheiro + s.RecebimentosEmDinheiro + s.TotalSuprimentos - s.TotalSangrias;
            diferenca = contado - esperado;
        }
        return new SessaoDoOperadorDto(s.Id, s.Caixa, s.AbertaEmUtc, s.FechadaEmUtc, esperado, s.ValorContado, diferenca,
            diferenca is { } d && Math.Abs(d) > tolerancia, s.Justificativa);
    }

    /// <summary>RN-4.5: a semana vai de segunda a domingo e o mês é o do calendário.</summary>
    public static (DateOnly De, DateOnly Ate) Intervalo(PeriodoDoRelatorio periodo, DateOnly dia) => periodo switch
    {
        PeriodoDoRelatorio.Semana => (dia.AddDays(-(((int)dia.DayOfWeek + 6) % 7)),
            dia.AddDays(-(((int)dia.DayOfWeek + 6) % 7) + 6)),
        PeriodoDoRelatorio.Mes => (HoraDaLoja.PrimeiroDoMes(dia), HoraDaLoja.PrimeiroDoMes(dia).AddMonths(1).AddDays(-1)),
        _ => (dia, dia),
    };

    // ------------------------------------------------------------------ apoio

    private static void ConferirPeriodo(DateOnly inicio, DateOnly fim, int maximo, string mensagem)
    {
        if (inicio > fim)
            throw new ArgumentException("A data inicial vem depois da final.", "de");
        if (fim.DayNumber - inicio.DayNumber >= maximo)
            throw new ArgumentException(mensagem, "de");
    }

    private async Task<TabelaDeCustos> CustosAsync(DateTime desdeUtc, IEnumerable<Guid?> lotes, CancellationToken ct)
    {
        var ids = lotes.OfType<Guid>().Distinct().ToList();
        var porLote = ids.Count == 0 ? [] : await repositorio.CustoDosLotesAsync(ids, ct);
        var catalogo = (await produtos.ListarAsync(new FiltroDeProdutos(IncluirInativos: true), ct)).ToDictionary(p => p.Id);
        var mudancas = (await relatorios.MudancasDePrecoAsync(desdeUtc, ct))
            .Where(m => m.Campo == "preco_custo")
            .OrderBy(m => m.QuandoUtc)
            .ToLookup(m => m.ProdutoId);
        return new TabelaDeCustos(porLote, catalogo, mudancas);
    }

    private sealed class TabelaDeCustos(
        Dictionary<Guid, decimal> porLote,
        Dictionary<Guid, Produto> catalogo,
        ILookup<Guid, MudancaDePrecoLida> mudancas)
    {
        /// <summary>O custo de uma unidade e se veio do cadastro (sem o custo do lote).</summary>
        public (decimal Custo, bool PeloCadastro) Unitario(Guid produtoId, Guid? loteId, DateTime quandoUtc)
        {
            var produto = catalogo.GetValueOrDefault(produtoId);
            if (produto is { EhServico: false } && loteId is { } lote && porLote.TryGetValue(lote, out var custo))
                return (custo, false);
            // O preço de custo que valia no dia: o "antigo" da primeira mudança depois dele.
            var depois = mudancas[produtoId].FirstOrDefault(m => m.QuandoUtc > quandoUtc);
            var doDia = depois?.Antigo ?? produto?.PrecoCusto ?? 0m;
            return (doDia, produto is not { EhServico: true });
        }
    }
}
