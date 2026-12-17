using System.Net;
using System.Net.Http.Json;
using GerentAll.Api.Tests.Categorias;
using GerentAll.Api.Tests.Fornecedores;
using GerentAll.Api.Tests.Produtos;
using GerentAll.Application.Categorias;
using GerentAll.Application.Fornecedores;
using GerentAll.Application.Lojas;
using GerentAll.Application.Produtos;
using GerentAll.Application.Unidades;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Enums;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests.Unidades;

// As unidades da empresa vão para um catálogo da API inteira: os testes que
// criam unidades ficam nesta classe, que roda um teste de cada vez.
public class UnidadesApiTests : IDisposable
{
    private readonly ApiFactory _factory = new();
    private readonly WebApplicationFactory<Program> _app;
    private readonly HttpClient _admin;
    private readonly HttpClient _gerente;
    private readonly UnidadeRepositorioEmMemoria _unidades = new();

    public UnidadesApiTests()
    {
        _app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddSingleton<IUnidadeRepositorio>(_unidades);
            s.AddSingleton<IProdutoRepositorio, ProdutoRepositorioEmMemoria>();
            s.AddSingleton<ICategoriaRepositorio, CategoriaRepositorioEmMemoria>();
            s.AddSingleton<IFornecedorRepositorio, FornecedorRepositorioEmMemoria>();
            s.AddSingleton<ILojaRepositorio, LojaRepositorioEmMemoria>();
        }));
        _admin = _app.CreateClient();
        _admin.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(_app.Services);
        _gerente = _app.CreateClient();
        _gerente.DefaultRequestHeaders.Authorization = ApiFactory.Cabecalho(_app.Services,
            new Usuario("Gerente de teste", "gerente@teste.local", "hash-qualquer", Perfil.Gerente));
    }

    public void Dispose()
    {
        _admin.Dispose();
        _gerente.Dispose();
        _factory.Dispose();
    }

    private static async Task<string?> Detalhe(HttpResponseMessage r) =>
        (await r.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    private async Task<UnidadeDto> Criar(string sigla, string nome, byte casas)
    {
        var r = await _admin.PostAsJsonAsync("/api/unidades", new CriarUnidadeRequest(sigla, nome, casas));
        Assert.Equal(HttpStatusCode.Created, r.StatusCode);
        return (await r.Content.ReadFromJsonAsync<UnidadeDto>())!;
    }

    private Task<HttpResponseMessage> CriarProduto(string unidade) =>
        _admin.PostAsJsonAsync("/api/produtos", new { nome = "Fio 2,5 mm", unidade, precoVenda = 189.90m, precoCusto = 120m });

    [Fact]
    public async Task Lista_as_do_sistema_com_o_uso()
    {
        _unidades.Uso[Unidade.KG.Id] = 12;

        var lista = (await _gerente.GetFromJsonAsync<List<UnidadeDto>>("/api/unidades"))!;

        Assert.Equal(["UN", "KG", "CX", "L", "FD", "M", "M2", "PC", "PAR", "SC", "H"], lista.Select(u => u.Sigla));
        var kg = lista.Single(u => u.Sigla == "KG");
        Assert.Equal((3, true, 12), (kg.CasasDecimais, kg.DoSistema, kg.ProdutosUsando));
        Assert.Equal(2, lista.Single(u => u.Sigla == "M").CasasDecimais);
    }

    [Fact]
    public async Task Empresa_cria_a_sua_e_o_produto_ja_usa()
    {
        var rolo = await Criar(" rolo ", "Rolo", 0);

        Assert.Equal(("ROLO", false, true), (rolo.Sigla, rolo.DoSistema, rolo.Ativa));
        Assert.True(rolo.Id >= Unidade.PrimeiroIdDaEmpresa);
        var produto = await CriarProduto("ROLO");
        Assert.Equal(HttpStatusCode.Created, produto.StatusCode);
        Assert.Equal("ROLO", (await produto.Content.ReadFromJsonAsync<ProdutoDto>())!.Unidade.Sigla);

        var repetida = await _admin.PostAsJsonAsync("/api/unidades", new CriarUnidadeRequest("Rolo", "Outro rolo", 0));
        Assert.Equal(HttpStatusCode.Conflict, repetida.StatusCode);
    }

    [Theory]
    [InlineData("2X", 0)]
    [InlineData("BOBINAS", 0)]
    [InlineData("", 0)]
    [InlineData("BOB", 4)]
    public async Task Sigla_e_casas_fora_da_regra_sao_recusadas(string sigla, byte casas)
    {
        var r = await _admin.PostAsJsonAsync("/api/unidades", new CriarUnidadeRequest(sigla, "Bobina", casas));

        Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
    }

    [Fact]
    public async Task Casas_de_unidade_em_uso_so_aumentam()
    {
        var metro = await Criar("MLIN", "Metro linear", 2);
        _unidades.Uso[metro.Id] = 3;

        var menos = await _admin.PutAsJsonAsync($"/api/unidades/{metro.Id}", new AlterarUnidadeRequest("Metro linear", 0));
        Assert.Equal("MLIN está em 3 produto(s): as casas decimais só podem aumentar.", await Detalhe(menos));

        var mais = await _admin.PutAsJsonAsync($"/api/unidades/{metro.Id}", new AlterarUnidadeRequest("Metro corrido", 3));
        var alterada = (await mais.Content.ReadFromJsonAsync<UnidadeDto>())!;
        Assert.Equal(("Metro corrido", (byte)3, "MLIN"), (alterada.Nome, alterada.CasasDecimais, alterada.Sigla));
    }

    [Fact]
    public async Task Desativada_nao_entra_em_produto_novo()
    {
        var caixa = await Criar("CXP", "Caixa pequena", 0);

        await _admin.PostAsync($"/api/unidades/{caixa.Id}/desativar", null);

        var r = await CriarProduto("CXP");
        Assert.Equal("A unidade CXP está desativada.", await Detalhe(r));
        await _admin.PostAsync($"/api/unidades/{caixa.Id}/ativar", null);
        Assert.Equal(HttpStatusCode.Created, (await CriarProduto("CXP")).StatusCode);
    }

    [Fact]
    public async Task So_apaga_a_da_empresa_sem_uso()
    {
        var sistema = await _admin.DeleteAsync($"/api/unidades/{Unidade.UN.Id}");
        Assert.Equal("UN é do sistema e não se apaga: desative se não usar.", await Detalhe(sistema));

        var galao = await Criar("GL", "Galão", 0);
        _unidades.Uso[galao.Id] = 1;
        Assert.Equal("GL está em 1 produto(s): desative em vez de apagar.",
            await Detalhe(await _admin.DeleteAsync($"/api/unidades/{galao.Id}")));

        _unidades.Uso.Remove(galao.Id);
        Assert.Equal(HttpStatusCode.NoContent, (await _admin.DeleteAsync($"/api/unidades/{galao.Id}")).StatusCode);
        Assert.False(CatalogoDeUnidades.TentarPorSigla("GL", out _));
        Assert.Equal(HttpStatusCode.NotFound, (await _admin.DeleteAsync($"/api/unidades/{galao.Id}")).StatusCode);
    }

    [Fact]
    public async Task So_o_admin_mexe_nas_unidades()
    {
        Assert.Equal(HttpStatusCode.Forbidden,
            (await _gerente.PostAsJsonAsync("/api/unidades", new CriarUnidadeRequest("BALDE", "Balde", 0))).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _gerente.PostAsync("/api/unidades/1/desativar", null)).StatusCode);
    }
}
