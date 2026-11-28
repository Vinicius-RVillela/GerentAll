using System.Net;
using System.Net.Http.Json;
using Mercadinho.Api.Controllers;

namespace Mercadinho.Api.Tests;

public class SistemaTests(ApiFactory factory) : IClassFixture<ApiFactory>
{
    [Fact]
    public async Task Versao_exige_login()
    {
        var resposta = await factory.CreateClient().GetAsync("/api/sistema/versao");

        Assert.Equal(HttpStatusCode.Unauthorized, resposta.StatusCode);
    }

    [Fact]
    public async Task Versao_devolve_a_versao_do_projeto_e_o_ambiente()
    {
        var client = factory.CreateClient();
        client.DefaultRequestHeaders.Authorization = ApiFactory.CabecalhoDeAdmin(factory.Services);

        var versao = await client.GetFromJsonAsync<SistemaController.VersaoDto>("/api/sistema/versao");

        Assert.Equal("1.0.0", versao?.Versao);
        Assert.Equal("Testing", versao?.Ambiente);
    }
}
