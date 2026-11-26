using Mercadinho.Application.Comum;
using Microsoft.AspNetCore.Diagnostics;
using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api;

/// <summary>
/// Transforma as exceções esperadas em respostas HTTP com ProblemDetails:
/// regra de negócio violada = 400, não encontrado = 404, conflito = 409.
/// Qualquer outra exceção segue adiante e vira 500 (é bug, não regra).
/// </summary>
public class TratadorDeErros(IProblemDetailsService problemDetails) : IExceptionHandler
{
    public async ValueTask<bool> TryHandleAsync(
        HttpContext http, Exception excecao, CancellationToken ct)
    {
        var (status, titulo) = excecao switch
        {
            RecursoNaoEncontradoException => (StatusCodes.Status404NotFound, "Não encontrado"),
            ConflitoException => (StatusCodes.Status409Conflict, "Conflito"),
            ArgumentException => (StatusCodes.Status400BadRequest, "Dados inválidos"),
            _ => (0, ""),
        };
        if (status == 0)
            return false;

        http.Response.StatusCode = status;
        return await problemDetails.TryWriteAsync(new ProblemDetailsContext
        {
            HttpContext = http,
            Exception = excecao,
            ProblemDetails = new ProblemDetails
            {
                Status = status,
                Title = titulo,
                // As mensagens do domínio são escritas para o usuário ler.
                Detail = excecao is ArgumentException arg
                    ? MensagemSemParametro(arg)
                    : excecao.Message,
            },
        });
    }

    // ArgumentException acrescenta " (Parameter 'x')" na Message; tira isso.
    private static string MensagemSemParametro(ArgumentException e) =>
        e.ParamName is null
            ? e.Message
            : e.Message.Replace($" (Parameter '{e.ParamName}')", "");
}
