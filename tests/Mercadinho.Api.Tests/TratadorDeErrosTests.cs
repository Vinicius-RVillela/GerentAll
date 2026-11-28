using System.Text.Json;
using Mercadinho.Domain.Entities;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;

namespace Mercadinho.Api.Tests;

public class TratadorDeErrosTests
{
    private static (TratadorDeErros Tratador, DefaultHttpContext Http) Montar()
    {
        var servicos = new ServiceCollection()
            .AddLogging()
            .AddProblemDetails()
            .BuildServiceProvider();

        var http = new DefaultHttpContext { RequestServices = servicos };
        http.Response.Body = new MemoryStream();
        return (new TratadorDeErros(servicos.GetRequiredService<IProblemDetailsService>()), http);
    }

    private static T Capturar<T>(Action acao) where T : Exception
    {
        try { acao(); }
        catch (T e) { return e; }
        throw new InvalidOperationException("A ação não lançou exceção.");
    }

    [Fact]
    public async Task ArgumentException_do_dominio_vira_400_com_a_mensagem()
    {
        var (tratador, http) = Montar();
        var erro = Capturar<ArgumentException>(() => new Categoria("   "));

        var tratou = await tratador.TryHandleAsync(http, erro, CancellationToken.None);

        Assert.True(tratou);
        Assert.Equal(StatusCodes.Status400BadRequest, http.Response.StatusCode);
        http.Response.Body.Position = 0;
        var corpo = await JsonDocument.ParseAsync(http.Response.Body);
        Assert.Equal("O nome da categoria não pode ficar vazio.",
                     corpo.RootElement.GetProperty("detail").GetString());
    }

    [Fact]
    public async Task ArgumentException_do_dotnet_nao_e_repassada_ao_cliente()
    {
        var (tratador, http) = Montar();
        var erro = Capturar<ArgumentException>(() => Enum.Parse<DayOfWeek>("quarta"));

        var tratou = await tratador.TryHandleAsync(http, erro, CancellationToken.None);

        // false: o ASP.NET responde 500 sem a mensagem interna.
        Assert.False(tratou);
        Assert.Equal(0, http.Response.Body.Length);
    }
}
