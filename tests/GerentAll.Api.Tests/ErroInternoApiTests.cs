using System.Net;
using System.Net.Http.Json;
using System.Reflection;
using System.Text.Json;
using GerentAll.Application.Autenticacao;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GerentAll.Api.Tests;

public class ErroInternoApiTests
{
    /// <summary>Um repositório que quebra em qualquer chamada, como um banco fora do ar.</summary>
    public class Quebrado : DispatchProxy
    {
        protected override object? Invoke(MethodInfo? metodo, object?[]? argumentos) =>
            throw new InvalidOperationException("senha do banco: segredo");
    }

    [Fact]
    public async Task Erro_inesperado_sai_em_portugues_e_sem_o_detalhe_interno()
    {
        using var factory = new ApiFactory();
        using var app = factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
            s.AddSingleton(DispatchProxy.Create<IUsuarioRepositorio, Quebrado>())));

        var resposta = await app.CreateClient()
            .PostAsJsonAsync("/api/autenticacao/entrar", new { login = "ana", senha = "qualquer-senha-123" });

        Assert.Equal(HttpStatusCode.InternalServerError, resposta.StatusCode);
        var corpo = await resposta.Content.ReadAsStringAsync();
        Assert.DoesNotContain("segredo", corpo);
        using var json = JsonDocument.Parse(corpo);
        Assert.Equal("Erro interno", json.RootElement.GetProperty("title").GetString());
        Assert.StartsWith("Algo deu errado no servidor", json.RootElement.GetProperty("detail").GetString());
    }
}
