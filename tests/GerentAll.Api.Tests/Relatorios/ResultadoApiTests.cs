using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Tests.Categorias;
using GerentAll.Api.Tests.Clientes;
using GerentAll.Api.Tests.Estoque;
using GerentAll.Api.Tests.Fornecedores;
using GerentAll.Api.Tests.Produtos;
using GerentAll.Api.Tests.Vendas;
using GerentAll.Application.Categorias;
using GerentAll.Application.Clientes;
using GerentAll.Application.Estoque;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Application.Relatorios;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.Vendas;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;
using FormaDaConta = GerentAll.Domain.Financeiro.FormaDePagamento;

namespace GerentAll.Api.Tests.Relatorios;

/// <summary>
/// Resultado, fluxo de caixa, operadores e fechamento com vendas feitas pelo
/// caixa de verdade (repositórios de mentira), no relógio parado de Brasília:
/// 03/12/2026 12:00 (15:00 UTC).
/// </summary>
public class ResultadoApiTests : IDisposable
{
    private static readonly DateOnly Hoje = new(2026, 12, 3);

    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _gestao;
    private readonly HttpClient _caixa;
    private readonly HttpClient _outroOperador;
    private readonly EstoqueRepositorioEmMemoria _estoque = new();
    private readonly PdvRepositorioEmMemoria _pdv;
    private readonly ResultadoRepositorioEmMemoria _leituras;

    public ResultadoApiTests()
    {
        _pdv = new PdvRepositorioEmMemoria(_estoque);
        _leituras = new ResultadoRepositorioEmMemoria(_pdv);
        _app = _factory.WithWebHostBuilder(b => b.UseSetting("Jwt:HorasDeValidade", "100000").ConfigureTestServices(s =>
        {
            s.AddSingleton<IProdutoRepositorio, ProdutoRepositorioEmMemoria>();
            s.AddSingleton<ICategoriaRepositorio, CategoriaRepositorioEmMemoria>();
            s.AddSingleton<IFornecedorRepositorio, FornecedorRepositorioEmMemoria>();
            s.AddSingleton<ILojaRepositorio, LojaRepositorioEmMemoria>();
            s.AddSingleton<IClienteRepositorio, ClienteRepositorioEmMemoria>();
            s.AddSingleton<IEstoqueRepositorio>(_estoque);
            s.AddSingleton<IPdvRepositorio>(_pdv);
            s.AddSingleton<IRelatorioRepositorio, RelatorioRepositorioEmMemoria>();
            s.AddSingleton<IResultadoRepositorio>(_leituras);
            s.AddSingleton<ICondicaoDaFormaRepositorio, CondicaoDaFormaRepositorioEmMemoria>();
            s.AddSingleton<TimeProvider, RelogioDeBrasilia>();
        }));
        _gestao = _app.CreateClient();
        _gestao.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_app.Services);
        _caixa = _app.CreateClient();
        _caixa.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Operadora do caixa", "caixa@teste.local", "hash-qualquer", Perfil.Operador));
        _outroOperador = _app.CreateClient();
        _outroOperador.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Outro operador", "outro@teste.local", "hash-qualquer", Perfil.Operador));
    }

    public void Dispose()
    {
        _gestao.Dispose();
        _caixa.Dispose();
        _outroOperador.Dispose();
        _factory.Dispose();
    }

    private static async Task<T> Ok<T>(Task<HttpResponseMessage> chamada)
    {
        var r = await chamada;
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<T>())!;
    }

    private static async Task<string?> Detalhe(HttpResponseMessage r) =>
        (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    /// <summary>
    /// Arroz (R$ 25, custo do lote 14) e sabão (R$ 10, custo do cadastro 6, sem lote).
    /// Venda 1: 2 arroz + 1 sabão = 60, em dinheiro (entregou 100). Venda 2: 1 arroz
    /// para cliente com 10% = 22,50 no crédito. Taxa do crédito: 3,10% em D+30.
    /// </summary>
    private async Task<(ProdutoDto Arroz, ProdutoDto Sabao)> DiaDeVendas()
    {
        await Ok<List<CondicaoDaFormaDto>>(_gestao.PutAsJsonAsync("/api/loja/formas-de-pagamento",
            new AlterarCondicoesRequest([new CondicaoDaFormaDto(FormaDePagamento.Credito, 3.10m, 30)])));

        var arroz = await Ok<ProdutoDto>(_gestao.PostAsJsonAsync("/api/produtos",
            new SalvarProdutoRequest("Arroz 5kg", Unidade.UN, 25m, 15m)));
        var sabao = await Ok<ProdutoDto>(_gestao.PostAsJsonAsync("/api/produtos",
            new SalvarProdutoRequest("Sabão em pó", Unidade.UN, 10m, 6m)));
        await Ok<MovimentacaoDto>(_gestao.PostAsJsonAsync($"/api/estoque/{arroz.Id}/entrada",
            new EntradaRequest(10, 14m, LoteCodigo: "L1")));
        await Ok<MovimentacaoDto>(_gestao.PostAsJsonAsync($"/api/estoque/{sabao.Id}/entrada", new EntradaRequest(10)));
        foreach (var m in _estoque.Movimentacoes.Where(m => m.Tipo == TipoDeMovimentacao.Entrada && m.LoteId is not null))
            _leituras.CustoDosLotes[m.LoteId!.Value] = m.CustoUnitario!.Value;

        var cliente = await Ok<ClienteDto>(_gestao.PostAsJsonAsync("/api/clientes", new SalvarClienteRequest("Maria",
            null, new EnderecoDto("01001000", "Praça da Sé", "100", null, "Sé", "São Paulo", "SP"), false, null, 10)));

        await Ok<SessaoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(100)));
        await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(null,
            [new ItemDaVendaRequest(arroz.Id, 2), new ItemDaVendaRequest(sabao.Id, 1)],
            [new PagamentoRequest(FormaDePagamento.Dinheiro, 100m)])));
        await Ok<VendaFinalizadaDto>(_caixa.PostAsJsonAsync("/api/pdv/vendas", new NovaVendaRequest(cliente.Id,
            [new ItemDaVendaRequest(arroz.Id, 1)], [new PagamentoRequest(FormaDePagamento.Credito, 22.50m)])));
        return (arroz, sabao);
    }

    /// <summary>Aluguel pago (despesa), nota de mercadoria paga com juros e um abatimento por devolução.</summary>
    private void ContasDoMes()
    {
        _leituras.Pagamentos.Add(new PagamentoDeContaLido(Hoje, 20m, 0m, FormaDaConta.Pix, "Aluguel", null, false));
        _leituras.Pagamentos.Add(new PagamentoDeContaLido(Hoje.AddDays(-1), 100m, 1.50m, FormaDaConta.Boleto,
            "NF-e 123", "Atacadão", true));
        _leituras.Pagamentos.Add(new PagamentoDeContaLido(Hoje, 30m, 0m, FormaDaConta.Devolucao, "NF-e 99", null, true));
    }

    [Fact]
    public async Task Resultado_do_mes_fecha_com_a_conta_feita_a_mao()
    {
        var (_, sabao) = await DiaDeVendas();
        ContasDoMes();
        // Um sabão volta: R$ 10 em dinheiro.
        _leituras.Devolucoes.Add(new DevolucaoLida(new DateTime(2026, 12, 3, 16, 0, 0, DateTimeKind.Utc), 10m,
            FormaDeRessarcimento.Dinheiro, [new ItemDevolvidoLido(sabao.Id, 1, null)]));

        var r = await Ok<ResultadoDto>(_gestao.GetAsync("/api/relatorios/resultado?de=2026-12-01&ate=2026-12-03"));

        // Bruto 50 + 10 + 25 = 85; desconto do cliente 2,50; devolução 10 → líquida 72,50.
        Assert.Equal((2, 85m, 0m, 2.50m, 0m, 2.50m, 10m, 72.50m),
            (r.Vendas, r.ReceitaBruta, r.DescontosNosItens, r.DescontosDoCliente, r.DescontosNaVenda, r.Descontos,
                r.Devolucoes, r.ReceitaLiquida));
        // Custo: 3 arroz × 14 (lote) + 1 sabão × 6 (cadastro) − o sabão que voltou = 42.
        Assert.Equal((42m, 30.50m, 42.07m, 1), (r.CustoDasMercadorias, r.LucroBruto, r.MargemBrutaPercentual,
            r.ItensComCustoDoCadastro));
        // Despesas: aluguel inteiro e só os juros da nota; o abatimento não conta.
        Assert.Equal([("Aluguel", 20m), ("Juros e multas de compras", 1.50m)],
            r.Despesas.Select(d => (d.Descricao, d.Valor)));
        // Taxa: 3,10% de 22,50 = 0,6975 → 0,70.
        var credito = Assert.Single(r.Taxas, t => t.Forma == FormaDePagamento.Credito);
        Assert.Equal((22.50m, 3.10m, 0.70m), (credito.Recebido, credito.TaxaPercentual, credito.Taxa));
        Assert.Equal(60m, r.Taxas.Single(t => t.Forma == FormaDePagamento.Dinheiro).Recebido);
        // 30,50 − 21,50 − 0,70 = 8,30.
        Assert.Equal((21.50m, 0.70m, 8.30m), (r.TotalDeDespesas, r.TotalDeTaxas, r.Resultado));
        Assert.Equal(ResultadoService.AvisoGerencial, r.Avisos[0]);
        Assert.Contains(r.Avisos, a => a.StartsWith("1 item não tinha o custo do lote", StringComparison.Ordinal));
    }

    [Fact]
    public async Task Fiado_recebido_nao_soma_de_novo_mas_multa_e_juros_entram_e_o_cartao_paga_taxa()
    {
        var quando = new DateTime(2026, 12, 3, 15, 0, 0, DateTimeKind.Utc);
        await Ok<List<CondicaoDaFormaDto>>(_gestao.PutAsJsonAsync("/api/loja/formas-de-pagamento",
            new AlterarCondicoesRequest([new CondicaoDaFormaDto(FormaDePagamento.Credito, 3.10m, 30)])));
        // Recebido no crédito: R$ 105, dos quais R$ 5 são multa e juros.
        _leituras.Recebimentos.Add(new RecebimentoLido(quando, FormaDePagamento.Credito, 105m, 3, "Maria", 5m));

        var r = await Ok<ResultadoDto>(_gestao.GetAsync("/api/relatorios/resultado?de=2026-12-01&ate=2026-12-03"));

        var taxa = Assert.Single(r.Taxas).Taxa;
        Assert.True(taxa > 0);
        Assert.Equal((0m, 5m, 105m), (r.ReceitaBruta, r.EncargosDoFiado, r.RecebidoDoFiado));
        Assert.Equal(5m - taxa, r.Resultado);
    }

    [Fact]
    public async Task Resultado_confere_periodo_e_so_a_gestao_ve()
    {
        Assert.Equal(HttpStatusCode.BadRequest,
            (await _gestao.GetAsync("/api/relatorios/resultado?de=2026-12-05&ate=2026-12-01")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest,
            (await _gestao.GetAsync("/api/relatorios/resultado?de=2025-01-01&ate=2026-12-01")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _caixa.GetAsync("/api/relatorios/resultado")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _caixa.GetAsync("/api/relatorios/fluxo-de-caixa")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _caixa.GetAsync("/api/relatorios/operadores")).StatusCode);

        // Sem datas: do dia 1 até hoje, sem nada vendido.
        var vazio = await Ok<ResultadoDto>(_gestao.GetAsync("/api/relatorios/resultado"));
        Assert.Equal((new DateOnly(2026, 12, 1), Hoje, 0, 0m, (decimal?)null),
            (vazio.De, vazio.Ate, vazio.Vendas, vazio.Resultado, vazio.MargemBrutaPercentual));
    }

    [Fact]
    public async Task Fluxo_de_caixa_realizado_e_projecao_com_o_dia_negativo()
    {
        await DiaDeVendas();
        ContasDoMes();
        _leituras.Devolucoes.Add(new DevolucaoLida(new DateTime(2026, 12, 3, 16, 0, 0, DateTimeKind.Utc), 10m,
            FormaDeRessarcimento.Dinheiro, []));
        _leituras.Devolucoes.Add(new DevolucaoLida(new DateTime(2026, 12, 3, 16, 0, 0, DateTimeKind.Utc), 7m,
            FormaDeRessarcimento.Troca, []));   // troca não tira dinheiro do caixa
        _leituras.Devolucoes.Add(new DevolucaoLida(new DateTime(2026, 12, 3, 16, 0, 0, DateTimeKind.Utc), 25m,
            FormaDeRessarcimento.Dinheiro, [], AbatidoNoFiado: 25m));   // só abateu o fiado: nada saiu
        _leituras.ContasEmAberto.Add(new ContaEmAbertoLida(Guid.NewGuid(), "Luz", null, new DateOnly(2026, 12, 1), 30m));
        _leituras.ContasEmAberto.Add(new ContaEmAbertoLida(Guid.NewGuid(), "Internet", "Provedor", new DateOnly(2026, 12, 10), 40m));
        _leituras.ContasEmAberto.Add(new ContaEmAbertoLida(Guid.NewGuid(), "IPTU", null, new DateOnly(2027, 2, 1), 500m));

        var f = await Ok<FluxoDeCaixaDto>(_gestao.GetAsync(
            "/api/relatorios/fluxo-de-caixa?de=2026-12-01&ate=2026-12-03&horizonte=30&saldoInicial=50"));

        // Realizado: entrou o dinheiro da venda 1 (60); saíram a nota (101,50), o aluguel (20) e a devolução (10).
        Assert.Equal((60m, 131.50m, -71.50m), (f.Realizado.Entradas, f.Realizado.Saidas, f.Realizado.Saldo));
        Assert.Equal(3, f.Realizado.Dias.Count);
        Assert.Equal(101.50m, f.Realizado.Dias.Single(d => d.Dia == Hoje.AddDays(-1)).Saidas);

        // Projeção de 04/12 a 02/01: a luz atrasada pesa no primeiro dia, a internet no dia 10
        // e o crédito cai em 02/01, já sem a taxa (22,50 − 0,70). O IPTU fica para depois.
        var p = f.Projetado;
        Assert.Equal((new DateOnly(2026, 12, 4), new DateOnly(2027, 1, 2), 50m), (p.De, p.Ate, p.SaldoInicial));
        Assert.Equal("Luz", Assert.Single(p.Atrasadas).Descricao);
        Assert.Equal(20m, p.Dias[0].Saldo);
        var dia10 = p.Dias.Single(d => d.Dia == new DateOnly(2026, 12, 10));
        Assert.Equal((-20m, true, "Internet (Provedor)"), (dia10.Saldo, dia10.Negativo, dia10.Causa));
        Assert.Equal(new DateOnly(2026, 12, 10), p.PrimeiroDiaNegativo);
        var repasse = Assert.Single(p.Lancamentos, l => l.Tipo == TipoDoLancamento.Repasse);
        Assert.Equal((new DateOnly(2027, 1, 2), 21.80m), (repasse.Dia, repasse.Valor));
        Assert.Equal((21.80m, 70m, 1.80m), (p.Entradas, p.Saidas, p.SaldoFinal));
        Assert.Null(p.Dias.Single(d => d.Dia == new DateOnly(2026, 12, 11)).Causa);   // segue negativo, sem conta nova
    }

    [Fact]
    public async Task Fluxo_conta_o_fiado_recebido_e_projeta_o_fiado_em_aberto()
    {
        await DiaDeVendas();
        var dia = new DateTime(2026, 12, 3, 16, 0, 0, DateTimeKind.Utc);
        _leituras.Recebimentos.Add(new RecebimentoLido(dia, FormaDePagamento.Dinheiro, 6m, 3, "Maria"));
        _leituras.Recebimentos.Add(new RecebimentoLido(dia, FormaDePagamento.Pix, 10m, 3, "Maria"));
        _leituras.ContasAReceberEmAberto.Add(new ContaAReceberEmAbertoLida(4, "Maria", new DateOnly(2026, 12, 20), 80m));
        _leituras.ContasAReceberEmAberto.Add(new ContaAReceberEmAbertoLida(5, "Maria", new DateOnly(2027, 6, 1), 999m));
        _leituras.ContasAReceberEmAberto.Add(new ContaAReceberEmAbertoLida(6, "Maria", new DateOnly(2026, 11, 1), 2000m));

        var f = await Ok<FluxoDeCaixaDto>(_gestao.GetAsync(
            "/api/relatorios/fluxo-de-caixa?de=2026-12-01&ate=2026-12-03&horizonte=30"));

        // Entrou: o dinheiro da venda 1 (60) mais o fiado que a Maria pagou (6 + 10).
        Assert.Equal(76m, f.Realizado.Entradas);
        var conta = Assert.Single(f.Projetado.Lancamentos, l => l.Tipo == TipoDoLancamento.ContaAReceber);
        Assert.Equal((new DateOnly(2026, 12, 20), 80m), (conta.Dia, conta.Valor));   // a de junho fica fora do horizonte e a vencida em novembro não entra
    }

    [Fact]
    public void Impressao_do_fechamento_mostra_o_fiado_recebido_em_dinheiro()
    {
        var f = new FechamentoDeCaixaDto(Guid.NewGuid(), "Caixa 1", DateTime.UtcNow, DateTime.UtcNow, 100m, 1, 10m,
            [new TotalPorFormaDto(FormaDePagamento.Dinheiro, 10m)], 106m, 105m, -1m, 30m, 20m, "Joana",
            RecebimentosEmDinheiro: 6m);

        var linhas = ImpressaoDoFechamento.Linhas(f, TimeZoneInfo.Utc);

        Assert.Contains(linhas, l => l.Contains("Fiado recebido") && l.Contains("6,00"));
    }

    [Fact]
    public async Task Relatorio_de_turnos_inclui_o_fiado_recebido_em_dinheiro_no_esperado()
    {
        await DiaDeVendas();
        await Ok<FechamentoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/fechar",
            new FecharCaixaRequest(166m, "Fiado recebido")));
        _leituras.RecebidoEmDinheiroPorTurno[_pdv.Sessoes.Single().Id] = 6m;

        var r = await Ok<RelatorioDosOperadoresDto>(_gestao.GetAsync("/api/relatorios/operadores?periodo=Dia&data=2026-12-03"));

        var turno = Assert.Single(Assert.Single(r.Operadores).Turnos);
        Assert.Equal((166m, 0m), (turno.Esperado, turno.Diferenca));
        var lista = await Ok<List<FechamentoDaListaDto>>(_gestao.GetAsync("/api/relatorios/fechamentos?de=2026-12-03&ate=2026-12-03"));
        Assert.Equal(0m, Assert.Single(lista).Diferenca);
    }

    [Fact]
    public async Task Fluxo_recusa_realizado_no_futuro_e_horizonte_fora_da_lista()
    {
        Assert.Equal(HttpStatusCode.BadRequest,
            (await _gestao.GetAsync("/api/relatorios/fluxo-de-caixa?ate=2026-12-04")).StatusCode);
        var horizonte = await _gestao.GetAsync("/api/relatorios/fluxo-de-caixa?horizonte=45");
        Assert.Equal("A projeção é de 30, 60 ou 90 dias.", await Detalhe(horizonte));
    }

    [Fact]
    public async Task Fechamento_acima_da_tolerancia_pede_justificativa_e_grava_a_fotografia()
    {
        await DiaDeVendas();

        // Esperado: 100 de troco + 60 da venda em dinheiro = 160. Contou 155.
        var sem = await _caixa.PostAsJsonAsync("/api/pdv/caixa/fechar", new FecharCaixaRequest(155m));
        Assert.Equal(HttpStatusCode.BadRequest, sem.StatusCode);
        Assert.Contains("R$ 5,00 a menos", await Detalhe(sem));
        Assert.Empty(_pdv.Fotografias);

        var fechamento = await Ok<FechamentoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/fechar",
            new FecharCaixaRequest(155m, "Troco errado no fim da tarde")));
        Assert.Equal((160m, -5m, 2.50m, "Operadora do caixa", "Troco errado no fim da tarde"),
            (fechamento.DinheiroEsperado, fechamento.Diferenca, fechamento.Descontos, fechamento.Operador,
                fechamento.Justificativa));
        var impressao = fechamento.Impressao!;
        Assert.All(impressao, l => Assert.True(l.Length <= ImpressaoDoFechamento.Colunas, l));
        Assert.Contains("GERENTALL - FECHAMENTO", impressao[1]);
        Assert.Contains(impressao, l => l.Length == 40 && l.StartsWith("  Diferenca ") && l.EndsWith(" -5,00"));
        Assert.Contains(impressao, l => l.Length == 40 && l.StartsWith("  Credito ") && l.EndsWith(" 22,50"));
        var foto = Assert.Single(_pdv.Fotografias);
        Assert.True(foto.Integro);

        // 2ª via: a operadora vê o dela; outro operador não; a gestão vê todos.
        var via = await Ok<ReimpressaoDoFechamentoDto>(_caixa.GetAsync($"/api/pdv/sessoes/{fechamento.SessaoId}/relatorio"));
        Assert.True(via.Integro);
        Assert.Equal(foto.Hash, via.Hash);
        Assert.Equal("       2a VIA - 03/12/2026 12:00", via.Impressao[1]);
        Assert.Equal(impressao.Count + 1, via.Impressao.Count);
        Assert.Equal(-5m, via.Fechamento!.Diferenca);
        Assert.Equal(HttpStatusCode.Forbidden,
            (await _outroOperador.GetAsync($"/api/pdv/sessoes/{fechamento.SessaoId}/relatorio")).StatusCode);
        Assert.Equal(HttpStatusCode.OK,
            (await _gestao.GetAsync($"/api/pdv/sessoes/{fechamento.SessaoId}/relatorio")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound,
            (await _gestao.GetAsync($"/api/pdv/sessoes/{Guid.NewGuid()}/relatorio")).StatusCode);

        // Alguém mexeu no banco: a 2ª via avisa.
        typeof(RelatorioDeFechamento).GetProperty(nameof(RelatorioDeFechamento.Conteudo))!
            .SetValue(foto, foto.Conteudo.Replace("\"diferenca\":-5", "\"diferenca\":0"));
        var adulterada = await Ok<ReimpressaoDoFechamentoDto>(_gestao.GetAsync($"/api/pdv/sessoes/{fechamento.SessaoId}/relatorio"));
        Assert.False(adulterada.Integro);
        Assert.Contains("ATENCAO", adulterada.Impressao[1]);
        Assert.Equal(0m, adulterada.Fechamento!.Diferenca);   // mostra o que está lá, mas acusa

        // Lista de fechamentos da gestão.
        var lista = await Ok<List<FechamentoDaListaDto>>(_gestao.GetAsync("/api/relatorios/fechamentos"));
        var item = Assert.Single(lista);
        Assert.Equal((-5m, true, true, "Operadora do caixa"), (item.Diferenca, item.AcimaDaTolerancia, item.TemFotografia,
            item.Operador));
    }

    [Fact]
    public async Task Segunda_via_de_caixa_aberto_e_conflito()
    {
        var sessao = await Ok<SessaoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/abrir", new AbrirCaixaRequest(50)));

        Assert.Equal(HttpStatusCode.Conflict, (await _caixa.GetAsync($"/api/pdv/sessoes/{sessao.Id}/relatorio")).StatusCode);
    }

    [Fact]
    public async Task Relatorio_do_operador_no_dia_com_diferenca_e_formas()
    {
        await DiaDeVendas();
        await Ok<FechamentoDeCaixaDto>(_caixa.PostAsJsonAsync("/api/pdv/caixa/fechar",
            new FecharCaixaRequest(155m, "Troco errado")));

        var r = await Ok<RelatorioDosOperadoresDto>(_gestao.GetAsync("/api/relatorios/operadores?periodo=Dia&data=2026-12-03"));

        Assert.Equal((PeriodoDoRelatorio.Dia, Hoje, Hoje, 2m), (r.Periodo, r.De, r.Ate, r.Tolerancia));
        var o = Assert.Single(r.Operadores);
        Assert.Equal(("Operadora do caixa", 1, 2, 82.50m, 41.25m, 1.50m),
            (o.Operador, o.Sessoes, o.Vendas, o.Total, o.TicketMedio, o.ItensPorVenda));
        Assert.Equal([(FormaDePagamento.Dinheiro, 60m), (FormaDePagamento.Credito, 22.50m)],
            o.PorForma.Select(p => (p.Forma, p.Valor)));
        Assert.Equal((0m, 2.50m, 0m), (o.DescontosNosItens, o.DescontosDoCliente, o.DescontosNaVenda));
        Assert.Equal((-5m, 1), (o.Diferenca, o.SessoesAcimaDaTolerancia));
        var turno = Assert.Single(o.Turnos);
        Assert.Equal((160m, 155m, "Troco errado"), (turno.Esperado, turno.Contado, turno.Justificativa));

        // Outro dia: ninguém trabalhou.
        Assert.Empty((await Ok<RelatorioDosOperadoresDto>(
            _gestao.GetAsync("/api/relatorios/operadores?periodo=Dia&data=2026-12-02"))).Operadores);
    }

    [Theory]
    [InlineData(PeriodoDoRelatorio.Dia, "2026-12-03", "2026-12-03")]
    [InlineData(PeriodoDoRelatorio.Semana, "2026-11-30", "2026-12-06")]
    [InlineData(PeriodoDoRelatorio.Mes, "2026-12-01", "2026-12-31")]
    public void Semana_vai_de_segunda_a_domingo_e_mes_e_o_do_calendario(PeriodoDoRelatorio periodo, string de, string ate) =>
        Assert.Equal((DateOnly.Parse(de), DateOnly.Parse(ate)), ResultadoService.Intervalo(periodo, Hoje));

    [Fact]
    public async Task Formas_de_pagamento_tem_padrao_e_so_o_admin_muda()
    {
        var padrao = await Ok<List<CondicaoDaFormaDto>>(_gestao.GetAsync("/api/loja/formas-de-pagamento"));
        Assert.Equal((0m, 30), padrao.Where(c => c.Forma == FormaDePagamento.Credito).Select(c => (c.TaxaPercentual, c.PrazoDias)).Single());

        var invalida = await _gestao.PutAsJsonAsync("/api/loja/formas-de-pagamento",
            new AlterarCondicoesRequest([new CondicaoDaFormaDto(FormaDePagamento.Debito, 25m, 1)]));
        Assert.Equal(HttpStatusCode.BadRequest, invalida.StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _caixa.GetAsync("/api/loja/formas-de-pagamento")).StatusCode);

        var alteradas = await Ok<List<CondicaoDaFormaDto>>(_gestao.PutAsJsonAsync("/api/loja/formas-de-pagamento",
            new AlterarCondicoesRequest([new CondicaoDaFormaDto(FormaDePagamento.Debito, 1.20m, 1)])));
        Assert.Equal((1.20m, 1), alteradas.Where(c => c.Forma == FormaDePagamento.Debito).Select(c => (c.TaxaPercentual, c.PrazoDias)).Single());
    }
}
