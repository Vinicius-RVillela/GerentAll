using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using Mercadinho.Api.Tests.Categorias;
using Mercadinho.Api.Tests.Fornecedores;
using Mercadinho.Api.Tests.Produtos;
using Mercadinho.Application.Autenticacao;
using Mercadinho.Application.Categorias;
using Mercadinho.Application.Estoque;
using Mercadinho.Application.Fornecedores;
using Mercadinho.Application.Lojas;
using Mercadinho.Application.Produtos;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Estoque;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace Mercadinho.Api.Tests.Estoque;

public class EstoqueApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _client;
    private readonly EstoqueRepositorioEmMemoria _estoque = new();

    public EstoqueApiTests()
    {
        _app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IProdutoRepositorio, ProdutoRepositorioEmMemoria>();
            s.AddSingleton<ICategoriaRepositorio, CategoriaRepositorioEmMemoria>();
            s.AddSingleton<IFornecedorRepositorio, FornecedorRepositorioEmMemoria>();
            s.AddSingleton<ILojaRepositorio, LojaRepositorioEmMemoria>();
            s.AddSingleton<IEstoqueRepositorio>(_estoque);
        }));
        _client = _app.CreateClient();
        _client.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_app.Services);
    }

    public void Dispose()
    {
        _client.Dispose();
        _factory.Dispose();
    }

    private async Task<ProdutoDto> Produto(string nome = "Leite integral 1L", Unidade unidade = Unidade.UN, decimal minimo = 10)
    {
        var r = await _client.PostAsJsonAsync("/api/produtos",
            new SalvarProdutoRequest(nome, unidade, 5.99m, 4.10m, EstoqueMinimo: minimo));
        return (await r.Content.ReadFromJsonAsync<ProdutoDto>())!;
    }

    private async Task<MovimentacaoDto> Post(string rota, object dados)
    {
        var r = await _client.PostAsJsonAsync(rota, dados);
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return (await r.Content.ReadFromJsonAsync<MovimentacaoDto>())!;
    }

    private static async Task<string?> Detalhe(HttpResponseMessage r) =>
        (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    [Fact]
    public async Task Entrada_avaria_e_ajuste_mudam_o_saldo()
    {
        var leite = await Produto();
        var rota = $"/api/estoque/{leite.Id}";

        var entrada = await Post($"{rota}/entrada", new EntradaRequest(30, 4.25m, AtualizarCusto: true));
        Assert.Equal(30, entrada.SaldoDepois);
        var avaria = await Post($"{rota}/avaria", new AvariaRequest(2, "Embalagem estufada"));
        Assert.Equal(-2, avaria.Quantidade);
        Assert.Equal(28, avaria.SaldoDepois);
        var ajuste = await Post($"{rota}/ajuste", new AjusteRequest(25, "Inventário"));
        Assert.Equal(-3, ajuste.Quantidade);
        Assert.Equal(25, ajuste.SaldoDepois);

        var produto = await _client.GetFromJsonAsync<ProdutoDto>($"/api/produtos/{leite.Id}");
        Assert.Equal(4.25m, produto!.PrecoCusto);   // atualizarCusto

        var extrato = await _client.GetFromJsonAsync<List<MovimentacaoDto>>($"{rota}/movimentacoes");
        Assert.Equal([TipoDeMovimentacao.Ajuste, TipoDeMovimentacao.Avaria, TipoDeMovimentacao.Entrada],
            extrato!.Select(m => m.Tipo));
        Assert.Equal([25m, 28m, 30m], extrato.Select(m => m.SaldoDepois));
    }

    [Fact]
    public async Task Venda_manual_baixa_o_saldo_e_do_lote()
    {
        var leite = await Produto();
        var rota = $"/api/estoque/{leite.Id}";
        await Post($"{rota}/entrada", new EntradaRequest(10, LoteCodigo: "L1"));
        await Post($"{rota}/entrada", new EntradaRequest(5));
        var lote = Assert.Single((await _client.GetFromJsonAsync<List<LoteDto>>($"{rota}/lotes"))!);

        var venda = await Post($"{rota}/venda", new VendaRequest(4, "Venda no fiado", lote.Id));

        Assert.Equal(TipoDeMovimentacao.Venda, venda.Tipo);
        Assert.Equal(-4, venda.Quantidade);
        Assert.Equal(11, venda.SaldoDepois);
        var lotes = await _client.GetFromJsonAsync<List<LoteDto>>($"{rota}/lotes");
        Assert.Equal(6, Assert.Single(lotes!).Saldo);
        Assert.Equal("Só há 6 neste lote.",
            await Detalhe(await _client.PostAsJsonAsync($"{rota}/venda", new VendaRequest(7, LoteId: lote.Id))));
        Assert.Equal("Só há 11 em estoque.",
            await Detalhe(await _client.PostAsJsonAsync($"{rota}/venda", new VendaRequest(12))));
    }

    [Fact]
    public async Task Tabela_mostra_saldo_valor_situacao_e_filtra()
    {
        var leite = await Produto(minimo: 10);
        var cafe = await Produto("Café 500g", minimo: 5);
        await Produto("Açúcar 1kg", minimo: 5);
        await Post($"/api/estoque/{leite.Id}/entrada", new EntradaRequest(4));
        await Post($"/api/estoque/{cafe.Id}/entrada", new EntradaRequest(20));

        var todos = await _client.GetFromJsonAsync<List<SaldoDto>>("/api/estoque");
        var l = todos!.Single(s => s.ProdutoId == leite.Id);
        Assert.Equal(4, l.Saldo);
        Assert.Equal(SituacaoDoEstoque.AbaixoDoMinimo, l.Situacao);
        Assert.Equal(16.40m, l.ValorEmEstoque);   // 4 × 4,10

        var zerados = await _client.GetFromJsonAsync<List<SaldoDto>>("/api/estoque?situacao=Zerado");
        Assert.Equal("Açúcar 1kg", Assert.Single(zerados!).Nome);
        var abaixo = await _client.GetFromJsonAsync<List<SaldoDto>>("/api/estoque?situacao=AbaixoDoMinimo");
        Assert.Equal(2, abaixo!.Count);   // o leite e o zerado
    }

    [Fact]
    public async Task Lote_com_validade_entra_no_alerta()
    {
        var leite = await Produto();
        var amanha = DateOnly.FromDateTime(DateTime.Now).AddDays(2);
        await Post($"/api/estoque/{leite.Id}/entrada", new EntradaRequest(12, LoteCodigo: "L1", Validade: amanha));
        await Post($"/api/estoque/{leite.Id}/entrada", new EntradaRequest(6, LoteCodigo: "L1", Validade: amanha));

        var lotes = await _client.GetFromJsonAsync<List<LoteDto>>($"/api/estoque/{leite.Id}/lotes");
        Assert.Equal(18, Assert.Single(lotes!).Saldo);   // a segunda entrada usou o mesmo lote
        var vencendo = await _client.GetFromJsonAsync<List<SaldoDto>>("/api/estoque?situacao=Vencendo");
        Assert.Equal(2, Assert.Single(vencendo!).DiasParaVencer);
    }

    [Fact]
    public async Task Regras_do_dominio_viram_400()
    {
        var leite = await Produto();
        var rota = $"/api/estoque/{leite.Id}";

        Assert.Contains("inteira", await Detalhe(await _client.PostAsJsonAsync($"{rota}/entrada", new EntradaRequest(1.5m))));
        Assert.Equal("Só há 0 em estoque.", await Detalhe(await _client.PostAsJsonAsync($"{rota}/avaria", new AvariaRequest(1, "x"))));
        Assert.Equal("Informe o motivo.", await Detalhe(await _client.PostAsJsonAsync($"{rota}/ajuste", new AjusteRequest(3, ""))));
    }

    [Fact]
    public async Task Recusa_do_trigger_vira_409_com_a_mensagem()
    {
        var leite = await Produto();
        _estoque.RecusarComMensagem = "Estoque insuficiente para esta saída.";

        var r = await _client.PostAsJsonAsync($"/api/estoque/{leite.Id}/entrada", new EntradaRequest(1));

        Assert.Equal(HttpStatusCode.Conflict, r.StatusCode);
        Assert.Equal("Estoque insuficiente para esta saída.", await Detalhe(r));
    }

    [Fact]
    public async Task Operador_nao_faz_ajuste()
    {
        var leite = await Produto();
        var operador = new Usuario("Operador", "op@teste.local", "hash", Perfil.Operador);
        using var cliente = _app.CreateClient();
        cliente.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services, operador);

        var r = await cliente.PostAsJsonAsync($"/api/estoque/{leite.Id}/ajuste", new AjusteRequest(3, "x"));
        Assert.Equal(HttpStatusCode.Forbidden, r.StatusCode);

        // Entrada sem nota e cadastro também são do gerente; consultar o estoque, não.
        var entrada = await cliente.PostAsJsonAsync($"/api/estoque/{leite.Id}/entrada", new EntradaRequest(5));
        Assert.Equal(HttpStatusCode.Forbidden, entrada.StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await cliente.GetAsync("/api/estoque")).StatusCode);
    }
}
