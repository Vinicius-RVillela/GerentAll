using System.Net;
using System.Net.Http.Json;
using Mercadinho.Api.Tests.Categorias;
using Mercadinho.Api.Tests.Estoque;
using Mercadinho.Api.Tests.Fornecedores;
using Mercadinho.Api.Tests.Produtos;
using Mercadinho.Application.Categorias;
using Mercadinho.Application.Estoque;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Application.Lojas;
using Mercadinho.Application.Produtos;
using Mercadinho.Application.Relatorios;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Precos;
using Mercadinho.Domain.Relatorios;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace Mercadinho.Api.Tests.Relatorios;

/// <summary>Anti-desperdício (validade e perdas), alerta de margem e comparação de fornecedores.</summary>
public class DesperdicioEComprasApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _client;
    private readonly RelatorioRepositorioEmMemoria _repo = new();

    public DesperdicioEComprasApiTests()
    {
        // Imposto 6% + cartão 2% + despesas fixas 7%.
        var loja = new Loja("Mercadinho Teste");
        loja.AlterarDespesas(new ParametrosDeVenda(6, 2, 7));
        var lojas = new LojaRepositorioEmMemoria { Loja = loja };

        _app = _factory.WithWebHostBuilder(b => b.UseSetting("Jwt:HorasDeValidade", "100000").ConfigureTestServices(s =>
        {
            s.AddSingleton<IProdutoRepositorio, ProdutoRepositorioEmMemoria>();
            s.AddSingleton<ICategoriaRepositorio, CategoriaRepositorioEmMemoria>();
            s.AddSingleton<IFornecedorRepositorio, FornecedorRepositorioEmMemoria>();
            s.AddSingleton<ILojaRepositorio>(lojas);
            s.AddSingleton<IEstoqueRepositorio, EstoqueRepositorioEmMemoria>();
            s.AddSingleton<IRelatorioRepositorio>(_repo);
            s.AddSingleton<TimeProvider, RelogioDeBrasilia>();   // hoje: 03/12/2026
        }));
        _client = _app.CreateClient();
        _client.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_app.Services);
    }

    public void Dispose()
    {
        _client.Dispose();
        _factory.Dispose();
    }

    private async Task<ProdutoDto> Produto(string nome, decimal venda, decimal custo)
    {
        var r = await _client.PostAsJsonAsync("/api/produtos", new SalvarProdutoRequest(nome, Unidade.UN, venda, custo));
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<ProdutoDto>())!;
    }

    private async Task Lote(Guid produtoId, decimal quantidade, DateOnly validade, string codigo)
    {
        var r = await _client.PostAsJsonAsync($"/api/estoque/{produtoId}/entrada",
            new EntradaRequest(quantidade, LoteCodigo: codigo, Validade: validade));
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
    }

    // ---------------------------------------------------------------- validade

    [Fact]
    public async Task Validade_sugere_promocao_ate_o_preco_minimo_e_baixa_do_vencido()
    {
        var leite = await Produto("Leite 1L", venda: 5.99m, custo: 4.10m);
        await Lote(leite.Id, 10, new DateOnly(2026, 12, 5), "A");    // 2 dias
        await Lote(leite.Id, 4, new DateOnly(2026, 12, 13), "B");    // 10 dias
        await Lote(leite.Id, 2, new DateOnly(2026, 12, 1), "C");     // vencido
        await Lote(leite.Id, 5, new DateOnly(2027, 1, 30), "D");     // longe: fica de fora

        var r = await _client.GetFromJsonAsync<RelatorioDeValidadeDto>("/api/relatorios/validade?dias=15");

        Assert.Equal(["C", "A", "B"], r!.Lotes.Select(l => l.Lote));
        Assert.Equal([AcaoDeValidade.DarBaixa, AcaoDeValidade.LiquidarNoMinimo, AcaoDeValidade.Promocao],
            r.Lotes.Select(l => l.Acao));
        Assert.Equal([null, 4.46m, 5.09m], r.Lotes.Select(l => l.PrecoSugerido));   // 4,10 ÷ 0,92; 15% de 5,99
        Assert.Equal(57.40m, r.ValorEmRisco);    // (10 + 4) × 4,10
        Assert.Equal(8.20m, r.ValorVencido);     // 2 × 4,10
    }

    [Theory]
    [InlineData(0)]
    [InlineData(91)]
    public async Task Prazo_da_validade_fora_do_limite_responde_400(int dias) =>
        Assert.Equal(HttpStatusCode.BadRequest, (await _client.GetAsync($"/api/relatorios/validade?dias={dias}")).StatusCode);

    // ------------------------------------------------------------------ perdas

    [Fact]
    public async Task Perdas_separa_vencimento_avaria_e_inventario_e_compara_com_o_faturamento()
    {
        var leite = await Produto("Leite 1L", venda: 5.99m, custo: 4.10m);
        _repo.Perdas.Add(new PerdaLida(leite.Id, "AVARIA", 2, null, "Vencido em 01/11", new DateTime(2026, 11, 3, 13, 0, 0)));
        _repo.Perdas.Add(new PerdaLida(leite.Id, "AVARIA", 1, 4.00m, "Caiu da prateleira", new DateTime(2026, 11, 5, 13, 0, 0)));
        _repo.Perdas.Add(new PerdaLida(leite.Id, "AJUSTE", 3, null, "Inventário", new DateTime(2026, 10, 9, 13, 0, 0)));
        _repo.Cupons.Add(new CupomLido(Guid.NewGuid(), new DateTime(2026, 11, 10, 13, 0, 0), 1000));

        var r = await _client.GetFromJsonAsync<RelatorioDePerdasDto>("/api/relatorios/perdas?de=2026-10-01&ate=2026-11-30");

        Assert.Equal((8.20m, 4.00m, 12.30m), (r!.Vencimento, r.Avaria, r.Inventario));   // custo vazio: o atual (4,10)
        Assert.Equal(24.50m, r.Total);
        Assert.Equal(2.45m, r.PercentualDoFaturamento);
        Assert.Equal([12.30m, 12.20m], r.PorMes.Select(m => m.Total));
        var p = Assert.Single(r.Produtos);
        Assert.Equal((6m, 24.50m, 3), (p.Quantidade, p.Valor, p.Ocorrencias));
        Assert.True(r.TemValorEstimado);
    }

    // ---------------------------------------------------------- alerta de margem

    [Fact]
    public async Task Custo_que_subiu_sem_reajuste_vira_alerta_com_o_preco_que_devolve_a_margem()
    {
        var arroz = await Produto("Arroz 5kg", venda: 30m, custo: 24m);
        var cafe = await Produto("Café 500g", venda: 22m, custo: 18m);
        var sal = await Produto("Sal 1kg", venda: 3m, custo: 0.9m);
        var quando = new DateTime(2026, 11, 20, 13, 0, 0);
        _repo.Mudancas.Add(new MudancaDePrecoLida(arroz.Id, "preco_custo", 20m, 24m, quando));
        _repo.Mudancas.Add(new MudancaDePrecoLida(cafe.Id, "preco_custo", 15m, 18m, quando));   // reajustado junto
        _repo.Mudancas.Add(new MudancaDePrecoLida(cafe.Id, "preco_venda", 20m, 22m, quando));
        _repo.Mudancas.Add(new MudancaDePrecoLida(sal.Id, "preco_custo", 1m, 0.9m, quando));     // baixou

        var lista = await _client.GetFromJsonAsync<List<AlertaDeMargemDto>>("/api/relatorios/alertas-de-margem");

        var a = Assert.Single(lista!);
        Assert.Equal("Arroz 5kg", a.Nome);
        Assert.Equal((20m, 24m, 20m), (a.CustoAnterior, a.CustoAtual, a.VariacaoPercentual));
        Assert.Equal(18.33m, a.MargemAntesPercentual);   // (30 − 20 − 4,50) ÷ 30
        Assert.Equal(5m, a.MargemAgoraPercentual);       // (30 − 24 − 4,50) ÷ 30
        // O preço sugerido devolve a margem de 18,33% com o custo novo.
        var conta = new CalculoDePreco(24m, a.PrecoSugerido!.Value, 0, new ParametrosDeVenda(6, 2, 7));
        Assert.InRange(conta.MargemLiquidaPercentual, 18.2m, 18.5m);

        var soOCafe = await _client.GetFromJsonAsync<List<AlertaDeMargemDto>>(
            $"/api/relatorios/alertas-de-margem?produtoId={cafe.Id}");
        Assert.Empty(soOCafe!);
    }

    [Fact]
    public async Task Aplicar_o_preco_sugerido_muda_so_a_venda()
    {
        var arroz = await Produto("Arroz 5kg", venda: 30m, custo: 24m);

        var r = await _client.PutAsJsonAsync($"/api/produtos/{arroz.Id}/preco-venda", new AlterarPrecoDeVendaRequest(35.999m));

        var p = (await r.Content.ReadFromJsonAsync<ProdutoDto>())!;
        Assert.Equal((24m, 36.00m), (p.PrecoCusto!.Value, p.PrecoVenda));
        Assert.Equal(HttpStatusCode.BadRequest,
            (await _client.PutAsJsonAsync($"/api/produtos/{arroz.Id}/preco-venda", new AlterarPrecoDeVendaRequest(0))).StatusCode);
    }

    // ------------------------------------------------------ comparar fornecedores

    [Fact]
    public async Task Compara_o_ultimo_preco_de_cada_fornecedor_e_mostra_a_economia()
    {
        var arroz = await Produto("Arroz 5kg", venda: 30m, custo: 23m);
        var cafe = await Produto("Café 500g", venda: 22m, custo: 15m);
        var (atacadao, distribuidora) = (Guid.NewGuid(), Guid.NewGuid());
        _repo.Compras.Add(new CompraLida(arroz.Id, distribuidora, "Distribuidora", new DateTime(2026, 9, 1), 21.50m, 10));
        _repo.Compras.Add(new CompraLida(arroz.Id, atacadao, "Atacadão", new DateTime(2026, 10, 1), 22m, 10));
        _repo.Compras.Add(new CompraLida(arroz.Id, atacadao, "Atacadão", new DateTime(2026, 11, 1), 23m, 30));
        _repo.Compras.Add(new CompraLida(cafe.Id, atacadao, "Atacadão", new DateTime(2026, 11, 1), 15m, 12));

        var lista = await _client.GetFromJsonAsync<List<ComparacaoDeFornecedoresDto>>("/api/relatorios/fornecedores");

        var c = Assert.Single(lista!);   // o café só tem um fornecedor
        Assert.Equal(("Atacadão", 23m), (c.FornecedorDaUltimaCompra, c.UltimoCusto));
        Assert.Equal(("Distribuidora", 21.50m), (c.MelhorFornecedor, c.MelhorCusto));
        Assert.Equal(6.5m, c.EconomiaPercentual);   // (23 − 21,50) ÷ 23
        var atac = c.Fornecedores.Single(f => f.Nome == "Atacadão");
        Assert.Equal((22m, 23m, 22.75m, 2), (atac.MenorCusto, atac.MaiorCusto, atac.CustoMedio, atac.Compras));   // médio pela quantidade
        Assert.Equal([new DateOnly(2026, 10, 1), new DateOnly(2026, 11, 1)], atac.Historico.Select(h => h.Data));

        var todos = await _client.GetFromJsonAsync<List<ComparacaoDeFornecedoresDto>>("/api/relatorios/fornecedores?todos=true");
        Assert.Equal(2, todos!.Count);
    }
}
