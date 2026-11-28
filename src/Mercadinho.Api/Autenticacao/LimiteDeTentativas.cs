using System.Threading.RateLimiting;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace Mercadinho.Api.Autenticacao;

/// <summary>Limite de pedidos por IP nas rotas de login e troca de senha.</summary>
public static class LimiteDeTentativas
{
    public const string Politica = "autenticacao";
    public const int PedidosPorMinuto = 10;

    public static IServiceCollection AddLimiteDeTentativas(this IServiceCollection services) =>
        services.AddRateLimiter(o =>
        {
            o.AddPolicy(Politica, http => RateLimitPartition.GetFixedWindowLimiter(
                http.Connection.RemoteIpAddress?.ToString() ?? "local",
                _ => new FixedWindowRateLimiterOptions
                {
                    PermitLimit = PedidosPorMinuto,
                    Window = TimeSpan.FromMinutes(1),
                }));

            o.OnRejected = async (contexto, ct) =>
            {
                contexto.HttpContext.Response.StatusCode = StatusCodes.Status429TooManyRequests;
                await contexto.HttpContext.Response.WriteAsJsonAsync(new ProblemDetails
                {
                    Status = StatusCodes.Status429TooManyRequests,
                    Title = "Muitas tentativas",
                    Detail = "Muitas tentativas seguidas. Espere um minuto e tente de novo.",
                }, ct);
            };
        });
}
