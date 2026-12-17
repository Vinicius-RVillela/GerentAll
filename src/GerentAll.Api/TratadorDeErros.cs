using GerentAll.Application.Comum;
using Microsoft.AspNetCore.Diagnostics;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api;

/// <summary>
/// Transforma as exceções esperadas em respostas HTTP com ProblemDetails:
/// regra de negócio violada = 400, login recusado = 401, sem permissão = 403, não encontrado = 404,
/// conflito = 409, serviço de fora sem resposta = 503.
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
            NaoAutorizadoException => (StatusCodes.Status401Unauthorized, "Não autorizado"),
            AcessoNegadoException => (StatusCodes.Status403Forbidden, "Acesso negado"),
            ServicoIndisponivelException => (StatusCodes.Status503ServiceUnavailable, "Serviço indisponível"),
            RegraDoBancoException => (StatusCodes.Status409Conflict, "Não permitido"),
            ArgumentException when LancadaPeloNossoCodigo(excecao) =>
                (StatusCodes.Status400BadRequest, "Dados inválidos"),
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

    // Só as ArgumentException do Domain e da Application têm mensagem para o
    // usuário. Uma vinda do .NET ou de um pacote pode trazer detalhe interno:
    // essa vira 500, sem a mensagem.
    //
    // No build Release, o JIT pode embutir (inline) um método nosso curto, como
    // `Task X() { if (...) throw ...; return ...; }`, dentro do método dinâmico
    // que o MVC gera para chamar a action. Aí o TargetSite é esse método
    // dinâmico, sem DeclaringType. O .NET lança as dele por ThrowHelper, que
    // nunca é embutido (o TargetSite aponta para System.*), então um TargetSite
    // dinâmico só pode ser código nosso.
    private static bool LancadaPeloNossoCodigo(Exception e) =>
        e.TargetSite switch
        {
            null => false,
            { DeclaringType: null } => true,
            { DeclaringType: var tipo } => tipo.Assembly.GetName().Name?
                .StartsWith("GerentAll.", StringComparison.Ordinal) == true,
        };

    // ArgumentException acrescenta " (Parameter 'x')" na Message; tira isso.
    private static string MensagemSemParametro(ArgumentException e) =>
        e.ParamName is null
            ? e.Message
            : e.Message.Replace($" (Parameter '{e.ParamName}')", "");
}
