using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using GerentAll.Api.Tests.Categorias;
using GerentAll.Api.Tests.Estoque;
using GerentAll.Api.Tests.Financeiro;
using GerentAll.Api.Tests.Fornecedores;
using GerentAll.Api.Tests.Notas;
using GerentAll.Api.Tests.Produtos;
using GerentAll.Api.Tests.Relatorios;
using GerentAll.Application.Categorias;
using GerentAll.Application.Estoque;
using GerentAll.Application.Financeiro;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Lojas;
using GerentAll.Application.Notas;
using GerentAll.Application.Produtos;
using GerentAll.Application.Relatorios;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Estoque;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Autenticacao;

/// <summary>
/// O Operador só consulta: vê saldo, validade e se o fornecedor está ativo,
/// sem custo, margem, valor em estoque nem dados fiscais. O resto é de Gestão.
/// </summary>
public class PermissoesApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _admin;
    private readonly HttpClient _gerente;
    private readonly HttpClient _operador;

    public PermissoesApiTests()
    {
        _app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IProdutoRepositorio, ProdutoRepositorioEmMemoria>();
            s.AddSingleton<ICategoriaRepositorio, CategoriaRepositorioEmMemoria>();
            s.AddSingleton<IFornecedorRepositorio, FornecedorRepositorioEmMemoria>();
            s.AddSingleton<ILojaRepositorio, LojaRepositorioEmMemoria>();
            s.AddSingleton<IEstoqueRepositorio, EstoqueRepositorioEmMemoria>();
            var notas = new NotaRepositorioEmMemoria();
            s.AddSingleton<INotaRepositorio>(notas);
            s.AddSingleton<IContaAPagarRepositorio>(new ContaAPagarRepositorioEmMemoria(notas));
            s.AddSingleton<IDevolucaoRepositorio>(new DevolucaoRepositorioEmMemoria(notas));
            s.AddSingleton<IRelatorioRepositorio, RelatorioRepositorioEmMemoria>();
        }));
        _admin = Cliente(null);
        _gerente = Cliente(new Usuario("Gerente de teste", "gerente@teste.local", "hash-qualquer", Perfil.Gerente));
        _operador = Cliente(new Usuario("Operador de teste", "operador@teste.local", "hash-qualquer", Perfil.Operador));
    }

    private HttpClient Cliente(Usuario? usuario)
    {
        var c = _app.CreateClient();
        c.DefaultRequestHeaders.Authorization = usuario is null
            ? ApiFactory.CabecalhoDeAdmin(_app.Services)
            : ApiFactory.Cabecalho(_app.Services, usuario);
        return c;
    }

    public void Dispose()
    {
        _admin.Dispose();
        _gerente.Dispose();
        _operador.Dispose();
        _factory.Dispose();
    }

    private async Task<ProdutoDto> ProdutoComSaldo()
    {
        var r = await _admin.PostAsJsonAsync("/api/produtos",
            new SalvarProdutoRequest("Leite integral 1L", Unidade.UN, 5.99m, 4.10m, EstoqueMinimo: 10));
        var p = (await r.Content.ReadFromJsonAsync<ProdutoDto>())!;
        Assert.True((await _admin.PostAsJsonAsync($"/api/estoque/{p.Id}/entrada", new EntradaRequest(12, 4.10m)))
            .IsSuccessStatusCode);
        return p;
    }

    private static async Task<JsonElement> Json(HttpResponseMessage r)
    {
        Assert.True(r.IsSuccessStatusCode, await r.Content.ReadAsStringAsync());
        return await r.Content.ReadFromJsonAsync<JsonElement>();
    }

    [Fact]
    public async Task Operador_so_usa_o_pdv()
    {
        var p = await ProdutoComSaldo();

        // O Operador entra só com o código do PDV: o token dele não abre o gerenciamento.
        foreach (var rota in new[] { "/api/produtos", $"/api/produtos/{p.Id}", "/api/estoque",
                     $"/api/estoque/{p.Id}/movimentacoes", "/api/fornecedores", "/api/painel", "/api/categorias",
                     "/api/sistema/versao" })
            Assert.Equal(HttpStatusCode.Forbidden, (await _operador.GetAsync(rota)).StatusCode);

        Assert.NotEqual(HttpStatusCode.Forbidden, (await _operador.GetAsync("/api/pdv/caixa")).StatusCode);
        Assert.NotEqual(HttpStatusCode.Forbidden, (await _gerente.GetAsync("/api/produtos")).StatusCode);
    }

    [Fact]
    public async Task Gerente_ve_o_custo_e_a_conta_do_preco()
    {
        await ProdutoComSaldo();

        var produto = (await Json(await _gerente.GetAsync("/api/produtos")))[0];

        Assert.Equal(4.10m, produto.GetProperty("precoCusto").GetDecimal());
        Assert.Equal(JsonValueKind.Object, produto.GetProperty("preco").ValueKind);
    }

    [Fact]
    public async Task Operador_nao_lanca_nada_no_estoque()
    {
        var p = await ProdutoComSaldo();

        foreach (var (rota, dados) in new (string, object)[]
        {
            ("avaria", new AvariaRequest(1, "Caiu da prateleira")),
            ("venda", new VendaRequest(1)),
            ("entrada", new EntradaRequest(1)),
            ("ajuste", new AjusteRequest(5, "Contagem")),
        })
            Assert.Equal(HttpStatusCode.Forbidden,
                (await _operador.PostAsJsonAsync($"/api/estoque/{p.Id}/{rota}", dados)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _operador.GetAsync("/api/estoque/devolucoes/caixas")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _operador.PostAsJsonAsync("/api/estoque/devolucoes",
            new NovaDevolucaoRequest(Guid.NewGuid(), FormaDeRessarcimento.Dinheiro, "Cliente devolveu",
                [new ItemDevolvidoRequest(p.Id, 1)]))).StatusCode);

        // O Gerente continua lançando.
        Assert.True((await _gerente.PostAsJsonAsync($"/api/estoque/{p.Id}/avaria", new AvariaRequest(1, "Caiu")))
            .IsSuccessStatusCode);
    }

    [Theory]
    [InlineData("GET", "/api/notas")]
    [InlineData("GET", "/api/relatorios/vendas")]
    [InlineData("GET", "/api/usuarios")]
    [InlineData("POST", "/api/produtos")]
    [InlineData("POST", "/api/categorias")]
    [InlineData("POST", "/api/fornecedores")]
    [InlineData("POST", "/api/fornecedores/resumo-fiscal")]
    [InlineData("GET", "/api/fornecedores/consulta-cnpj/11222333000181")]
    [InlineData("POST", "/api/notas/previa")]
    [InlineData("GET", "/api/relatorios/validade")]
    [InlineData("GET", "/api/relatorios/perdas")]
    [InlineData("GET", "/api/relatorios/alertas-de-margem")]
    [InlineData("GET", "/api/relatorios/fornecedores")]
    [InlineData("GET", "/api/estoque/vendas/1532")]
    [InlineData("GET", "/api/estoque/devolucoes?de=2026-12-01&ate=2026-12-09")]
    [InlineData("POST", "/api/clientes")]
    [InlineData("PUT", "/api/clientes/00000000-0000-0000-0000-000000000001")]
    [InlineData("DELETE", "/api/clientes/00000000-0000-0000-0000-000000000001")]
    [InlineData("PUT", "/api/produtos/00000000-0000-0000-0000-000000000001/preco-venda")]
    [InlineData("GET", "/api/contas-a-pagar")]
    [InlineData("GET", "/api/contas-a-pagar/resumo")]
    [InlineData("POST", "/api/contas-a-pagar")]
    [InlineData("POST", "/api/contas-a-pagar/00000000-0000-0000-0000-000000000001/pagamentos")]
    [InlineData("GET", "/api/devolucoes")]
    [InlineData("POST", "/api/devolucoes/00000000-0000-0000-0000-000000000001/cancelar")]
    [InlineData("POST", "/api/notas/00000000-0000-0000-0000-000000000001/receber")]
    [InlineData("GET", "/api/pedidos-de-compra")]
    [InlineData("GET", "/api/pedidos-de-compra/catalogo/00000000-0000-0000-0000-000000000001")]
    [InlineData("POST", "/api/pedidos-de-compra")]
    [InlineData("POST", "/api/pedidos-de-compra/00000000-0000-0000-0000-000000000001/enviar")]
    [InlineData("DELETE", "/api/pedidos-de-compra/00000000-0000-0000-0000-000000000001")]
    public async Task Operador_nao_entra_nas_telas_de_gestao(string metodo, string rota)
    {
        var r = await _operador.SendAsync(new HttpRequestMessage(new HttpMethod(metodo), rota)
        {
            Content = metodo is "POST" or "PUT" ? JsonContent.Create(new { }) : null,
        });

        Assert.Equal(HttpStatusCode.Forbidden, r.StatusCode);
    }

    [Fact]
    public async Task Historico_do_produto_mostra_custo_e_e_so_da_gestao()
    {
        var p = await ProdutoComSaldo();

        Assert.Equal(HttpStatusCode.Forbidden, (await _operador.GetAsync($"/api/produtos/{p.Id}/historico")).StatusCode);
        Assert.NotEqual(HttpStatusCode.Forbidden, (await _gerente.GetAsync($"/api/produtos/{p.Id}/historico")).StatusCode);
    }
}
