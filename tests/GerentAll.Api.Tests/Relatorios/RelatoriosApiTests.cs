using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Tests.Categorias;
using GerentAll.Api.Tests.Estoque;
using GerentAll.Api.Tests.Fornecedores;
using GerentAll.Api.Tests.Produtos;
using GerentAll.Application.Categorias;
using GerentAll.Application.Estoque;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Application.Relatorios;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Precos;
using GerentAll.Domain.Relatorios;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Relatorios;

/// <summary>Vendas de mentira: o filtro de período é o mesmo do SQL (fim exclusivo).</summary>
public class RelatorioRepositorioEmMemoria : IRelatorioRepositorio
{
    public readonly List<CupomLido> Cupons = [];
    public readonly List<ItemVendidoLido> Itens = [];

    public Task<List<CupomLido>> CuponsAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct) =>
        Task.FromResult(Cupons.Where(c => c.FinalizadaEmUtc >= deUtc && c.FinalizadaEmUtc < ateUtc).ToList());

    public Task<List<ItemVendidoLido>> ItensVendidosAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct) =>
        Task.FromResult(Itens.Where(i => i.QuandoUtc >= deUtc && i.QuandoUtc < ateUtc).ToList());

    public readonly List<PerdaLida> Perdas = [];
    public readonly List<MudancaDePrecoLida> Mudancas = [];
    public readonly List<CompraLida> Compras = [];

    public Task<List<PerdaLida>> PerdasAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct) =>
        Task.FromResult(Perdas.Where(p => p.QuandoUtc >= deUtc && p.QuandoUtc < ateUtc).ToList());

    public Task<List<MudancaDePrecoLida>> MudancasDePrecoAsync(DateTime desdeUtc, CancellationToken ct) =>
        Task.FromResult(Mudancas.Where(m => m.QuandoUtc >= desdeUtc).ToList());

    public Task<List<CompraLida>> ComprasAsync(DateTime desde, CancellationToken ct) =>
        Task.FromResult(Compras.Where(c => c.Emissao >= desde).ToList());
}

/// <summary>Relógio parado em 03/12/2026 12:00 de Brasília (15:00 UTC), no fuso UTC−3.</summary>
public class RelogioDeBrasilia() : TimeProvider
{
    public static readonly TimeZoneInfo Fuso =
        TimeZoneInfo.CreateCustomTimeZone("Teste/Brasilia", TimeSpan.FromHours(-3), "Brasília", "Brasília");

    public override DateTimeOffset GetUtcNow() => new(2026, 12, 3, 15, 0, 0, TimeSpan.Zero);
    public override TimeZoneInfo LocalTimeZone => Fuso;
}

public class RelatoriosApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _client;
    private readonly RelatorioRepositorioEmMemoria _vendas = new();
    private readonly LojaRepositorioEmMemoria _loja = new();

    public RelatoriosApiTests()
    {
        // O token é emitido no relógio parado (uma data passada) e conferido no
        // relógio de verdade: com 8 h de validade ele já nasceria vencido.
        _app = _factory.WithWebHostBuilder(b => b.UseSetting("Jwt:HorasDeValidade", "100000").ConfigureTestServices(s =>
        {
            s.AddSingleton<IProdutoRepositorio, ProdutoRepositorioEmMemoria>();
            s.AddSingleton<ICategoriaRepositorio, CategoriaRepositorioEmMemoria>();
            s.AddSingleton<IFornecedorRepositorio, FornecedorRepositorioEmMemoria>();
            s.AddSingleton<ILojaRepositorio>(_loja);
            s.AddSingleton<IEstoqueRepositorio, EstoqueRepositorioEmMemoria>();
            s.AddSingleton<IRelatorioRepositorio>(_vendas);
            s.AddSingleton<TimeProvider, RelogioDeBrasilia>();
        }));
        _client = _app.CreateClient();
        _client.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_app.Services);
    }

    public void Dispose()
    {
        _client.Dispose();
        _factory.Dispose();
    }

    private async Task<ProdutoDto> Produto(string nome, decimal venda, decimal custo, decimal minimo = 0,
        Unidade? unidade = null)
    {
        var r = await _client.PostAsJsonAsync("/api/produtos",
            new SalvarProdutoRequest(nome, unidade ?? Unidade.UN, venda, custo, EstoqueMinimo: minimo));
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<ProdutoDto>())!;
    }

    private async Task Entrada(Guid produtoId, decimal quantidade, DateOnly? validade = null)
    {
        var r = await _client.PostAsJsonAsync($"/api/estoque/{produtoId}/entrada",
            new EntradaRequest(quantidade, LoteCodigo: validade is null ? null : "L1", Validade: validade));
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
    }

    /// <summary>Uma venda do caixa com um item só, na hora UTC dada.</summary>
    private void Cupom(DateTime utc, Guid produtoId, decimal quantidade, decimal total)
    {
        _vendas.Cupons.Add(new CupomLido(Guid.NewGuid(), utc, total));
        _vendas.Itens.Add(new ItemVendidoLido(produtoId, utc, quantidade, total, Estimado: false));
    }

    private HttpClient Operador()
    {
        var c = _app.CreateClient();
        c.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Operador de teste", "operador@teste.local", "hash-qualquer", Perfil.Operador));
        return c;
    }

    // ------------------------------------------------------------------ vendas

    [Fact]
    public async Task Relatorio_de_vendas_traz_totais_meses_e_curva_abc()
    {
        var arroz = await Produto("Arroz 5kg", venda: 30, custo: 22);
        var cafe = await Produto("Café 500g", venda: 20, custo: 15);
        var sal = await Produto("Sal 1kg", venda: 3, custo: 1);
        Cupom(new DateTime(2026, 10, 10, 13, 0, 0), arroz.Id, 10, 300);
        Cupom(new DateTime(2026, 11, 10, 13, 0, 0), cafe.Id, 5, 100);
        // Lançada à mão no estoque: sem cupom, valor estimado pelo preço atual.
        _vendas.Itens.Add(new ItemVendidoLido(sal.Id, new DateTime(2026, 11, 20, 13, 0, 0), 10, 30, Estimado: true));

        var r = await _client.GetFromJsonAsync<RelatorioDeVendasDto>("/api/relatorios/vendas?de=2026-10-01&ate=2026-11-30");

        Assert.Equal(430m, r!.Faturamento);              // 300 + 100 + 30 estimado
        Assert.Equal(2, r.Vendas);                        // cupons; a venda à mão não conta como cupom
        Assert.Equal(200m, r.TicketMedio);                // (300 + 100) ÷ 2
        Assert.Equal(1, r.VendasSemCupom);
        Assert.True(r.TemValorEstimado);
        Assert.Equal([new DateOnly(2026, 10, 1), new DateOnly(2026, 11, 1)], r.PorMes.Select(m => m.Mes));
        Assert.Equal([300m, 130m], r.PorMes.Select(m => m.Faturamento));

        Assert.Equal(["Arroz 5kg", "Café 500g", "Sal 1kg"], r.Produtos.Select(p => p.Nome));
        // Arroz 69,8%; antes do Café o acumulado é 69,8% (A); antes do Sal, 93% (B).
        Assert.Equal([ClasseAbc.A, ClasseAbc.A, ClasseAbc.B], r.Produtos.Select(p => p.Classe));
        Assert.Equal(80m, r.Produtos[0].LucroBrutoEstimado);   // 300 − 10 × 22
        Assert.Equal(80m + 25m + 20m, r.LucroBrutoEstimado);
    }

    [Fact]
    public async Task Venda_a_noite_cai_no_dia_e_no_mes_da_loja()
    {
        var arroz = await Produto("Arroz 5kg", venda: 30, custo: 22);
        // 01/11 01:30 UTC = 31/10 22:30 em Brasília: é venda de outubro.
        Cupom(new DateTime(2026, 11, 1, 1, 30, 0), arroz.Id, 1, 30);

        var r = await _client.GetFromJsonAsync<RelatorioDeVendasDto>("/api/relatorios/vendas?de=2026-10-01&ate=2026-11-30");

        Assert.Equal([30m, 0m], r!.PorMes.Select(m => m.Faturamento));
    }

    [Fact]
    public async Task Sem_datas_o_relatorio_pega_do_dia_1_de_dois_meses_atras_ate_hoje()
    {
        var r = await _client.GetFromJsonAsync<RelatorioDeVendasDto>("/api/relatorios/vendas");

        Assert.Equal(new DateOnly(2026, 10, 1), r!.De);
        Assert.Equal(new DateOnly(2026, 12, 3), r.Ate);
        Assert.Equal(3, r.PorMes.Count);
        Assert.Empty(r.Produtos);
        Assert.Equal(0m, r.TicketMedio);
    }

    [Theory]
    [InlineData("de=2026-11-10&ate=2026-11-01", "depois da final")]
    [InlineData("de=2023-01-01&ate=2026-11-30", "até 2 anos")]
    public async Task Periodo_invalido_responde_400(string consulta, string trecho)
    {
        var r = await _client.GetAsync($"/api/relatorios/vendas?{consulta}");

        Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
        Assert.Contains(trecho, await r.Content.ReadAsStringAsync());
    }

    [Theory]
    [InlineData("/api/relatorios/vendas")]
    [InlineData("/api/relatorios/margens")]
    [InlineData("/api/relatorios/projecao")]
    public async Task Operador_nao_ve_relatorios(string rota)
    {
        using var operador = Operador();

        Assert.Equal(HttpStatusCode.Forbidden, (await operador.GetAsync(rota)).StatusCode);
    }

    // ----------------------------------------------------------------- margens

    [Fact]
    public async Task Margens_descontam_as_despesas_da_loja_e_mostram_os_problemas_primeiro()
    {
        var loja = new Loja("Mercadinho Teste");
        loja.AlterarDespesas(new ParametrosDeVenda(6, 2, 7));   // 15% de cada venda
        _loja.Loja = loja;
        await Produto("Arroz 5kg", venda: 30, custo: 20);       // líquido: 30 − 20 − 4,50 = 5,50
        await Produto("Leite 1L", venda: 5, custo: 4.50m);      // líquido: 5 − 4,50 − 0,75 = −0,25

        var lista = await _client.GetFromJsonAsync<List<MargemDoProdutoDto>>("/api/relatorios/margens");

        Assert.Equal(["Leite 1L", "Arroz 5kg"], lista!.Select(m => m.Nome));
        Assert.Equal(SituacaoDoPreco.PrejuizoNasDespesas, lista![0].Situacao);
        Assert.Equal(-0.25m, lista[0].LucroLiquido);
        Assert.Equal(5.50m, lista[1].LucroLiquido);
        Assert.Equal(SituacaoDoPreco.Lucro, lista[1].Situacao);
    }

    [Fact]
    public async Task Margens_marca_o_produto_sem_preco_de_custo()
    {
        await Produto("Sem custo", venda: 10, custo: 0);
        await Produto("Com custo", venda: 10, custo: 4);

        var lista = await _client.GetFromJsonAsync<List<MargemDoProdutoDto>>("/api/relatorios/margens");

        Assert.True(lista!.Single(m => m.Nome == "Sem custo").SemCusto);
        Assert.False(lista!.Single(m => m.Nome == "Com custo").SemCusto);
    }

    // ---------------------------------------------------------------- projeção

    [Fact]
    public async Task Projecao_usa_os_tres_meses_anteriores_e_sugere_a_compra()
    {
        var arroz = await Produto("Arroz 5kg", venda: 30, custo: 22, minimo: 10);
        var sal = await Produto("Sal 1kg", venda: 3, custo: 1);
        await Entrada(arroz.Id, 20);
        Cupom(new DateTime(2026, 11, 10, 13, 0, 0), arroz.Id, 60, 1800);   // mês passado
        Cupom(new DateTime(2026, 10, 10, 13, 0, 0), arroz.Id, 30, 900);    // retrasado
        Cupom(new DateTime(2026, 9, 10, 13, 0, 0), arroz.Id, 30, 900);     // três meses atrás
        Cupom(new DateTime(2026, 8, 10, 13, 0, 0), arroz.Id, 999, 1);      // fora da janela
        Cupom(new DateTime(2026, 12, 2, 13, 0, 0), arroz.Id, 999, 1);      // mês atual: não entra

        var lista = await _client.GetFromJsonAsync<List<ProjecaoDoProdutoDto>>("/api/relatorios/projecao");

        var p = lista!.First();
        Assert.Equal("Arroz 5kg", p.Nome);
        Assert.Equal(new DateOnly(2026, 12, 1), p.Mes);
        Assert.Equal((60m, 30m, 30m), (p.QuantidadeMes1, p.QuantidadeMes2, p.QuantidadeMes3));
        Assert.Equal(45m, p.Projecao);
        Assert.Equal(35m, p.SugestaoDeCompra);    // 45 + 10 − 20
        Assert.Equal(13, p.DiasDeCobertura);       // 20 ÷ 1,5 por dia
        Assert.Equal(0m, lista!.Single(x => x.ProdutoId == sal.Id).SugestaoDeCompra);
    }

    // ------------------------------------------------------------------ painel

    [Fact]
    public async Task Painel_compara_o_mes_com_o_mesmo_pedaco_do_mes_passado()
    {
        var arroz = await Produto("Arroz 5kg", venda: 30, custo: 22);
        var cafe = await Produto("Café 500g", venda: 20, custo: 15);
        Cupom(new DateTime(2026, 12, 3, 12, 0, 0), arroz.Id, 2, 60);    // hoje, 09h
        Cupom(new DateTime(2026, 12, 1, 12, 0, 0), cafe.Id, 7, 140);    // este mês
        Cupom(new DateTime(2026, 11, 2, 12, 0, 0), arroz.Id, 5, 150);   // 1 a 3 de novembro: compara
        Cupom(new DateTime(2026, 11, 20, 12, 0, 0), arroz.Id, 9, 270);  // depois do dia 3: não compara
        _vendas.Itens.Add(new ItemVendidoLido(cafe.Id, new DateTime(2026, 12, 2, 12, 0, 0), 1, 20, Estimado: true));

        var painel = await _client.GetFromJsonAsync<PainelDto>("/api/painel");
        var v = painel!.Vendas!;

        Assert.Equal(new DateOnly(2026, 12, 3), painel.Hoje);
        Assert.Equal((60m, 1), (v.FaturamentoHoje, v.VendasHoje));
        Assert.Equal((220m, 2), (v.FaturamentoMes, v.VendasMes));    // 60 + 140 + 20 à mão
        Assert.Equal(100m, v.TicketMedioMes);                          // (60 + 140) ÷ 2 cupons
        Assert.Equal(150m, v.FaturamentoMesAnteriorAteHoje);
        Assert.Equal(46.7m, v.VariacaoPercentual);                     // 220 ÷ 150 − 1
        Assert.Equal(30, v.UltimosDias.Count);
        Assert.Equal(new DateOnly(2026, 12, 3), v.UltimosDias[^1].Dia);
        Assert.Equal(60m, v.UltimosDias[^1].Faturamento);
        Assert.Equal(["Café 500g", "Arroz 5kg"], v.MaisVendidosMes.Select(p => p.Nome));
        Assert.Equal(8m, v.MaisVendidosMes[0].Quantidade);
        Assert.Equal(1, v.VendasSemCupomMes);
        Assert.True(v.TemValorEstimado);
    }

    [Fact]
    public async Task Painel_mostra_os_alertas_de_estoque_e_de_validade()
    {
        var leite = await Produto("Leite 1L", venda: 5, custo: 4, minimo: 24);
        var acucar = await Produto("Açúcar 1kg", venda: 6, custo: 4, minimo: 5);
        var queijo = await Produto("Queijo", venda: 50, custo: 30, unidade: Unidade.KG);
        await Entrada(leite.Id, 4, validade: new DateOnly(2026, 12, 5));   // abaixo do mínimo e vencendo
        await Entrada(queijo.Id, 2, validade: new DateOnly(2026, 12, 1));  // vencido

        var painel = await _client.GetFromJsonAsync<PainelDto>("/api/painel");

        Assert.Equal(["Açúcar 1kg", "Leite 1L"], painel!.AbaixoDoMinimo.Select(a => a.Nome));   // zerado primeiro
        Assert.True(painel.AbaixoDoMinimo[0].Zerado);
        Assert.Equal(["Queijo", "Leite 1L"], painel.Vencendo.Select(a => a.Nome));             // vencido primeiro
        Assert.Equal([-2, 2], painel.Vencendo.Select(a => a.DiasParaVencer));
        var e = painel.Estoque;
        Assert.Equal((3, 1, 1, 1, 1), (e.ProdutosAtivos, e.AbaixoDoMinimo, e.Zerados, e.ComLoteVencendo, e.ComLoteVencido));
        Assert.Equal(16m + 60m, e.ValorEmEstoque);   // 4 × 4 + 2 × 30
        Assert.Equal(acucar.Id, painel.AbaixoDoMinimo[0].ProdutoId);
    }

    [Fact]
    public async Task Operador_nao_ve_o_painel()
    {
        using var operador = Operador();

        Assert.Equal(HttpStatusCode.Forbidden, (await operador.GetAsync("/api/painel")).StatusCode);
    }
}
