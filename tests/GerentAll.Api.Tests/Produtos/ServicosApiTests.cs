using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Tests.Categorias;
using GerentAll.Api.Tests.Empresa;
using GerentAll.Api.Tests.Fornecedores;
using GerentAll.Application.Categorias;
using GerentAll.Application.Empresa;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Domain.Empresa;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Produtos;

public class ServicosApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly HttpClient _client;
    private readonly ProdutoRepositorioEmMemoria _produtos = new();
    private readonly ModuloRepositorioEmMemoria _modulos = new();

    public ServicosApiTests()
    {
        var app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IProdutoRepositorio>(_produtos);
            s.AddSingleton<IModuloRepositorio>(_modulos);
            s.AddSingleton<ICategoriaRepositorio, CategoriaRepositorioEmMemoria>();
            s.AddSingleton<IFornecedorRepositorio, FornecedorRepositorioEmMemoria>();
            s.AddSingleton<ILojaRepositorio, LojaRepositorioEmMemoria>();
        }));
        _client = app.CreateClient();
        _client.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(app.Services);
    }

    public void Dispose()
    {
        _client.Dispose();
        _factory.Dispose();
    }

    private static SalvarProdutoRequest MaoDeObra(TipoDeItem? tipo = TipoDeItem.Servico) =>
        new("Troca de óleo (mão de obra)", Unidade.H, PrecoVenda: 80m, Tipo: tipo);

    private static async Task<string?> Detalhe(HttpResponseMessage r) =>
        (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    private void LigarServicos() => _modulos.Linhas.Add(new ModuloDaEmpresa(Modulo.Servicos, true));

    [Fact]
    public async Task Servico_precisa_do_modulo_ligado()
    {
        var r = await _client.PostAsJsonAsync("/api/produtos", MaoDeObra());

        Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
        Assert.Equal("O módulo Serviços está desligado nas configurações da empresa.", await Detalhe(r));
    }

    [Fact]
    public async Task Servico_criado_volta_com_o_tipo_e_continua_servico_se_o_pedido_nao_disser()
    {
        LigarServicos();

        var criado = (await (await _client.PostAsJsonAsync("/api/produtos", MaoDeObra())).Content
            .ReadFromJsonAsync<ProdutoDto>())!;
        Assert.Equal((TipoDeItem.Servico, "H"), (criado.Tipo, criado.Unidade.Sigla));

        var alterado = await _client.PutAsJsonAsync($"/api/produtos/{criado.Id}", MaoDeObra(tipo: null) with { PrecoVenda = 90m });
        Assert.Equal(TipoDeItem.Servico, (await alterado.Content.ReadFromJsonAsync<ProdutoDto>())!.Tipo);

        var semTipo = (await (await _client.PostAsJsonAsync("/api/produtos",
            new SalvarProdutoRequest("Óleo 5W30 1L", Unidade.UN, 39.90m))).Content.ReadFromJsonAsync<ProdutoDto>())!;
        Assert.Equal(TipoDeItem.Produto, semTipo.Tipo);
    }

    [Fact]
    public async Task Tipo_nao_muda_depois_de_movimentar()
    {
        LigarServicos();
        var criado = (await (await _client.PostAsJsonAsync("/api/produtos", MaoDeObra())).Content
            .ReadFromJsonAsync<ProdutoDto>())!;
        _produtos.ComMovimentacao.Add(criado.Id);

        var r = await _client.PutAsJsonAsync($"/api/produtos/{criado.Id}", MaoDeObra(TipoDeItem.Produto));

        Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
        Assert.Contains("não dá mais para trocar entre produto e serviço", await Detalhe(r));
    }

    [Fact]
    public async Task Servico_nao_aceita_estoque_minimo()
    {
        LigarServicos();

        var r = await _client.PostAsJsonAsync("/api/produtos", MaoDeObra() with { EstoqueMinimo = 3 });

        Assert.Equal("Serviço não tem estoque mínimo: deixe 0.", await Detalhe(r));
    }
}
