using GerentAll.Application.Empresa;
using GerentAll.Domain.Empresa;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;

namespace GerentAll.Api;

/// <summary>
/// A rota só responde com o módulo ligado. Desligado: 403 com a mensagem dizendo
/// qual módulo ligar. Os dados continuam no banco (desligar nunca apaga nada).
/// </summary>
[AttributeUsage(AttributeTargets.Class | AttributeTargets.Method, AllowMultiple = true)]
public sealed class ExigeModuloAttribute(Modulo modulo) : TypeFilterAttribute(typeof(FiltroDeModulo))
{
    public Modulo Modulo { get; } = modulo;
}

public sealed class FiltroDeModulo(ModulosAtivos modulos) : IAsyncActionFilter
{
    public async Task OnActionExecutionAsync(ActionExecutingContext contexto, ActionExecutionDelegate proximo)
    {
        var exigidos = contexto.ActionDescriptor.EndpointMetadata.OfType<ExigeModuloAttribute>()
            .Select(a => a.Modulo).Distinct();
        foreach (var modulo in exigidos)
        {
            if (await modulos.EstaAtivoAsync(modulo, contexto.HttpContext.RequestAborted))
                continue;
            contexto.Result = new ObjectResult(new ProblemDetails
            {
                Status = StatusCodes.Status403Forbidden,
                Title = "Módulo desligado",
                Detail = $"O módulo {PadroesDoRamo.Nome(modulo)} está desligado nas configurações da empresa.",
            }) { StatusCode = StatusCodes.Status403Forbidden };
            return;
        }
        await proximo();
    }
}
