using System.Net;
using System.Net.Http.Json;
using Mercadinho.Application.Categorias;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace Mercadinho.Api.Tests.Categorias;

public class CategoriasApiTests : IDisposable
{
    private const string Rota = "/api/categorias";

    private readonly ApiFactory _factory = new();
    private readonly HttpClient _client;

    public CategoriasApiTests()
    {
        // Cada teste ganha uma API nova com o repositório em memória vazio.
        var app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
            s.AddSingleton<ICategoriaRepositorio, CategoriaRepositorioEmMemoria>()));
        _client = app.CreateClient();
        _client.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(app.Services);
    }

    public void Dispose()
    {
        _client.Dispose();
        _factory.Dispose();
    }

    private async Task<CategoriaDto> Criar(string nome)
    {
        var resposta = await _client.PostAsJsonAsync(Rota, new SalvarCategoriaRequest(nome));
        resposta.EnsureSuccessStatusCode();
        return (await resposta.Content.ReadFromJsonAsync<CategoriaDto>())!;
    }

    private static async Task<string?> Detalhe(HttpResponseMessage resposta) =>
        (await resposta.Content.ReadFromJsonAsync<ProblemDetails>())?.Detail;

    [Fact]
    public async Task Criar_devolve_201_com_nome_sem_espacos_e_ativa()
    {
        var resposta = await _client.PostAsJsonAsync(Rota, new SalvarCategoriaRequest("  Bebidas  "));

        Assert.Equal(HttpStatusCode.Created, resposta.StatusCode);
        var criada = await resposta.Content.ReadFromJsonAsync<CategoriaDto>();
        Assert.Equal("Bebidas", criada?.Nome);
        Assert.True(criada?.Ativo);
        Assert.Equal($"/api/categorias/{criada?.Id}", resposta.Headers.Location?.AbsolutePath);
    }

    [Fact]
    public async Task Buscar_id_inexistente_devolve_404()
    {
        var resposta = await _client.GetAsync($"{Rota}/{Guid.NewGuid()}");

        Assert.Equal(HttpStatusCode.NotFound, resposta.StatusCode);
    }

    [Fact]
    public async Task Nome_vazio_devolve_400_com_a_mensagem_da_entidade()
    {
        var resposta = await _client.PostAsJsonAsync(Rota, new SalvarCategoriaRequest("   "));

        Assert.Equal(HttpStatusCode.BadRequest, resposta.StatusCode);
        Assert.Equal("O nome da categoria não pode ficar vazio.", await Detalhe(resposta));
    }

    [Fact]
    public async Task Nome_com_mais_de_80_caracteres_devolve_400()
    {
        var resposta = await _client.PostAsJsonAsync(Rota, new SalvarCategoriaRequest(new string('A', 81)));

        Assert.Equal(HttpStatusCode.BadRequest, resposta.StatusCode);
    }

    [Theory]
    [InlineData("Bebidas")]
    [InlineData("bebidas")]       // maiúsculas não importam
    [InlineData("  BEBIDAS ")]    // nem espaços nas pontas
    public async Task Nome_repetido_devolve_409(string nome)
    {
        await Criar("Bebidas");

        var resposta = await _client.PostAsJsonAsync(Rota, new SalvarCategoriaRequest(nome));

        Assert.Equal(HttpStatusCode.Conflict, resposta.StatusCode);
        // A mensagem repete o nome como foi digitado (sem os espaços).
        Assert.Contains("bebidas", await Detalhe(resposta), StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public async Task Renomear_pode_mudar_so_as_maiusculas_do_proprio_nome()
    {
        var criada = await Criar("bebidas");

        var resposta = await _client.PutAsJsonAsync($"{Rota}/{criada.Id}", new SalvarCategoriaRequest("Bebidas"));

        Assert.Equal(HttpStatusCode.OK, resposta.StatusCode);
        Assert.Equal("Bebidas", (await resposta.Content.ReadFromJsonAsync<CategoriaDto>())?.Nome);
    }

    [Fact]
    public async Task Renomear_para_nome_de_outra_categoria_devolve_409()
    {
        await Criar("Bebidas");
        var frios = await Criar("Frios");

        var resposta = await _client.PutAsJsonAsync($"{Rota}/{frios.Id}", new SalvarCategoriaRequest("Bebidas"));

        Assert.Equal(HttpStatusCode.Conflict, resposta.StatusCode);
    }

    [Fact]
    public async Task Desativada_some_da_lista_padrao_mas_aparece_com_inativas()
    {
        var criada = await Criar("Limpeza");

        var desativar = await _client.PostAsync($"{Rota}/{criada.Id}/desativar", null);
        Assert.Equal(HttpStatusCode.NoContent, desativar.StatusCode);

        var ativas = await _client.GetFromJsonAsync<List<CategoriaDto>>(Rota);
        var todas = await _client.GetFromJsonAsync<List<CategoriaDto>>($"{Rota}?incluirInativas=true");
        Assert.Empty(ativas!);
        Assert.False(Assert.Single(todas!).Ativo);
    }

    [Fact]
    public async Task Listar_busca_por_parte_do_nome_em_ordem_alfabetica()
    {
        await Criar("Frios");
        await Criar("Mercearia");
        await Criar("Frutas");

        var achadas = await _client.GetFromJsonAsync<List<CategoriaDto>>($"{Rota}?busca=fr");

        Assert.Equal(["Frios", "Frutas"], achadas!.Select(c => c.Nome));
    }
}
