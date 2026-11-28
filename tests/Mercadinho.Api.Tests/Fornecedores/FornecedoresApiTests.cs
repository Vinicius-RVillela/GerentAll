using System.Net;
using System.Net.Http.Json;
using Mercadinho.Application.Fornecedores;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace Mercadinho.Api.Tests.Fornecedores;

public class FornecedoresApiTests : IDisposable
{
    private const string Rota = "/api/fornecedores";
    private const string CnpjValido = "11222333000181";

    private readonly ApiFactory _factory = new();
    private readonly HttpClient _client;

    public FornecedoresApiTests()
    {
        // Cada teste ganha uma API nova com o repositório em memória vazio.
        var app = _factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
            s.AddSingleton<IFornecedorRepositorio, FornecedorRepositorioEmMemoria>()));
        _client = app.CreateClient();
        _client.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(app.Services);
    }

    public void Dispose()
    {
        _client.Dispose();
        _factory.Dispose();
    }

    private static SalvarFornecedorRequest Novo(
        string cnpj = CnpjValido, string razao = "Distribuidora Exemplo LTDA") =>
        new(cnpj, razao, NomeFantasia: " Distribuidora ", Telefone: null, Email: "");

    private async Task<FornecedorDto> Criar(SalvarFornecedorRequest dados)
    {
        var resposta = await _client.PostAsJsonAsync(Rota, dados);
        resposta.EnsureSuccessStatusCode();
        return (await resposta.Content.ReadFromJsonAsync<FornecedorDto>())!;
    }

    [Fact]
    public async Task Criar_devolve_201_com_cnpj_formatado_e_campos_limpos()
    {
        var resposta = await _client.PostAsJsonAsync(Rota, Novo("11.222.333/0001-81"));

        Assert.Equal(HttpStatusCode.Created, resposta.StatusCode);
        var criado = await resposta.Content.ReadFromJsonAsync<FornecedorDto>();
        Assert.NotNull(criado);
        Assert.Equal(CnpjValido, criado.Cnpj);
        Assert.Equal("11.222.333/0001-81", criado.CnpjFormatado);
        Assert.Equal("Distribuidora", criado.NomeFantasia);   // sem espaços
        Assert.Null(criado.Email);                             // "" vira null
        Assert.True(criado.Ativo);
        Assert.Equal($"/api/fornecedores/{criado.Id}", resposta.Headers.Location?.AbsolutePath);
    }

    [Fact]
    public async Task Buscar_por_id_devolve_o_fornecedor()
    {
        var criado = await Criar(Novo());

        var lido = await _client.GetFromJsonAsync<FornecedorDto>($"{Rota}/{criado.Id}");

        Assert.Equal(criado, lido);
    }

    [Fact]
    public async Task Buscar_id_inexistente_devolve_404()
    {
        var resposta = await _client.GetAsync($"{Rota}/{Guid.NewGuid()}");

        Assert.Equal(HttpStatusCode.NotFound, resposta.StatusCode);
    }

    [Theory]
    [InlineData("11222333000182")]   // dígito errado
    [InlineData("99999999000199")]   // o CNPJ antigo dos dados de exemplo
    [InlineData("123")]
    public async Task Cnpj_invalido_devolve_400_com_mensagem(string cnpj)
    {
        var resposta = await _client.PostAsJsonAsync(Rota, Novo(cnpj));

        Assert.Equal(HttpStatusCode.BadRequest, resposta.StatusCode);
        var problema = await resposta.Content.ReadFromJsonAsync<ProblemDetails>();
        Assert.Equal("CNPJ inválido.", problema?.Detail);
    }

    [Fact]
    public async Task Razao_social_vazia_devolve_400()
    {
        var resposta = await _client.PostAsJsonAsync(Rota, Novo(razao: "   "));

        Assert.Equal(HttpStatusCode.BadRequest, resposta.StatusCode);
        var problema = await resposta.Content.ReadFromJsonAsync<ProblemDetails>();
        Assert.Equal("A razão social não pode ficar vazia.", problema?.Detail);
    }

    [Fact]
    public async Task Cnpj_repetido_devolve_409()
    {
        await Criar(Novo());

        var resposta = await _client.PostAsJsonAsync(Rota, Novo("11.222.333/0001-81", "Outra"));

        Assert.Equal(HttpStatusCode.Conflict, resposta.StatusCode);
    }

    [Fact]
    public async Task Atualizar_pode_manter_o_proprio_cnpj()
    {
        var criado = await Criar(Novo());
        var dados = Novo(razao: "Distribuidora Exemplo S.A.") with { Telefone = "(31) 0000-0001" };

        var resposta = await _client.PutAsJsonAsync($"{Rota}/{criado.Id}", dados);

        Assert.Equal(HttpStatusCode.OK, resposta.StatusCode);
        var atualizado = await resposta.Content.ReadFromJsonAsync<FornecedorDto>();
        Assert.Equal("Distribuidora Exemplo S.A.", atualizado?.RazaoSocial);
        Assert.Equal("(31) 0000-0001", atualizado?.Telefone);
    }

    [Fact]
    public async Task Atualizar_para_cnpj_de_outro_fornecedor_devolve_409()
    {
        await Criar(Novo());
        var outro = await Criar(Novo("04252011000110", "Atacado Dois"));

        var resposta = await _client.PutAsJsonAsync($"{Rota}/{outro.Id}", Novo(CnpjValido, "Atacado Dois"));

        Assert.Equal(HttpStatusCode.Conflict, resposta.StatusCode);
    }

    [Fact]
    public async Task Desativado_some_da_lista_padrao_mas_aparece_com_inativos()
    {
        var criado = await Criar(Novo());

        var desativar = await _client.PostAsync($"{Rota}/{criado.Id}/desativar", null);
        Assert.Equal(HttpStatusCode.NoContent, desativar.StatusCode);

        var ativos = await _client.GetFromJsonAsync<List<FornecedorDto>>(Rota);
        var todos = await _client.GetFromJsonAsync<List<FornecedorDto>>($"{Rota}?incluirInativos=true");
        Assert.Empty(ativos!);
        Assert.False(Assert.Single(todos!).Ativo);
    }

    [Fact]
    public async Task Listar_busca_por_parte_do_nome()
    {
        await Criar(Novo(CnpjValido, "Distribuidora Exemplo LTDA"));
        await Criar(Novo("04252011000110", "Atacado Dois"));

        var achados = await _client.GetFromJsonAsync<List<FornecedorDto>>($"{Rota}?busca=atacado");

        Assert.Equal("Atacado Dois", Assert.Single(achados!).RazaoSocial);
    }
}
