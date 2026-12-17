using GerentAll.Application.Contingencia;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Reserva;

/// <summary>Configuração <c>Reserva</c>: esta API é a reserva com banco próprio (modo B)?</summary>
public class OpcoesDaReserva : IModoDaApi
{
    /// <summary>Liga a contingência: só operações de caixa, numeração a partir de 900.000 e chave de idempotência obrigatória.</summary>
    public bool BancoProprio { get; set; }
}

/// <summary>
/// RN-6.8: a reserva com banco próprio aceita só as operações de caixa (abrir, vender, sangria, suprimento,
/// fechar). Cadastros e preços ficam congelados: o que fosse alterado ali se perderia quando a réplica for
/// trocada por um backup novo da principal. Ler continua livre.
/// </summary>
public static class PortaoDaReservaMiddleware
{
    // Rotas de escrita que continuam valendo na reserva. O resto de POST, PUT, PATCH e DELETE é recusado.
    private static readonly string[] Liberadas =
    [
        "/api/autenticacao/entrar", "/api/autenticacao/pdv",
        "/api/pdv/caixa/abrir", "/api/pdv/caixa/fechar", "/api/pdv/caixa/sangrias", "/api/pdv/caixa/suprimentos",
        "/api/pdv/vendas", "/api/pdv/autorizacao-de-desconto", "/api/pdv/troca-de-api", "/api/pdv/leitor",
        // Consulta do cliente no caixa: é POST só para o CPF não ir na URL, não grava nada.
        "/api/pdv/cliente",
    ];

    // As escrita do caixa que marcam o início da contingência.
    private static readonly string[] DoCaixa =
    [
        "/api/pdv/caixa/abrir", "/api/pdv/caixa/fechar", "/api/pdv/caixa/sangrias", "/api/pdv/caixa/suprimentos",
        "/api/pdv/vendas", "/api/pdv/troca-de-api",
    ];

    public static IApplicationBuilder UsePortaoDaReserva(this IApplicationBuilder app) =>
        app.Use(async (contexto, proximo) =>
        {
            var modo = contexto.RequestServices.GetRequiredService<IModoDaApi>();
            if (!modo.BancoProprio || HttpMethods.IsGet(contexto.Request.Method) || HttpMethods.IsHead(contexto.Request.Method)
                || HttpMethods.IsOptions(contexto.Request.Method))
            {
                await proximo(contexto);
                return;
            }

            var caminho = contexto.Request.Path;
            if (!Liberadas.Any(l => caminho.Equals(l, StringComparison.OrdinalIgnoreCase)))
            {
                contexto.Response.StatusCode = StatusCodes.Status409Conflict;
                await contexto.Response.WriteAsJsonAsync(new ProblemDetails
                {
                    Status = StatusCodes.Status409Conflict,
                    Title = "API reserva em contingência",
                    Detail = "Esta é a API reserva (banco próprio): ela aceita só as operações de caixa. " +
                             "Cadastros, preços e ajustes ficam congelados até a volta da principal.",
                }, options: null, contentType: "application/problem+json");
                return;
            }
            await proximo(contexto);
        });

    public static bool EhOperacaoDeCaixa(PathString caminho) =>
        DoCaixa.Any(l => caminho.Equals(l, StringComparison.OrdinalIgnoreCase));
}

/// <summary>
/// A primeira operação de caixa na reserva marca o ponto de partida da contingência. É um filtro de ação
/// (e não parte do portão) para só valer depois do login: uma requisição sem login não inicia nada.
/// </summary>
public sealed class FiltroDaContingencia(ContingenciaService contingencia, IModoDaApi modo, Application.Terminais.ITerminalAtual? terminal = null)
    : Microsoft.AspNetCore.Mvc.Filters.IAsyncActionFilter
{
    public async Task OnActionExecutionAsync(Microsoft.AspNetCore.Mvc.Filters.ActionExecutingContext contexto,
        Microsoft.AspNetCore.Mvc.Filters.ActionExecutionDelegate proximo)
    {
        var requisicao = contexto.HttpContext.Request;
        if (modo.BancoProprio && HttpMethods.IsPost(requisicao.Method) && PortaoDaReservaMiddleware.EhOperacaoDeCaixa(requisicao.Path))
            await contingencia.GarantirIniciadaAsync(terminal?.Id, contexto.HttpContext.RequestAborted);
        await proximo();
    }
}
