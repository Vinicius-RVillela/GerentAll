using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api.Autenticacao;

/// <summary>
/// O Operador entra no PDV só com o código (sem senha), então o token dele abre
/// só as rotas do caixa (/api/pdv). Qualquer outra rota responde 403: com um
/// código de 4 números ninguém lê cadastros, custos ou relatórios da loja.
/// </summary>
public static class OperadorSoNoPdv
{
    public static IApplicationBuilder UseOperadorSoNoPdv(this IApplicationBuilder app) =>
        app.Use(async (http, proximo) =>
        {
            if (http.User.IsInRole("Operador") && !http.Request.Path.StartsWithSegments("/api/pdv"))
            {
                http.Response.StatusCode = StatusCodes.Status403Forbidden;
                await http.Response.WriteAsJsonAsync(new ProblemDetails
                {
                    Status = StatusCodes.Status403Forbidden,
                    Title = "Acesso negado",
                    Detail = "O Operador usa só o PDV. O gerenciamento é para contas de Gerente ou Admin.",
                }, options: null, contentType: "application/problem+json");
                return;
            }
            await proximo(http);
        });
}
