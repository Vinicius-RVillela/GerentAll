using GerentAll.Application.Comum;
using GerentAll.Application.Terminais;
using GerentAll.Domain.Vendas;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;

namespace GerentAll.Api.Autenticacao;

/// <summary>Ajustes do PDV na configuração da API (seção "Pdv").</summary>
public class OpcoesDoPdv
{
    /// <summary>
    /// RN-6.1: só um computador registrado abre caixa e vende. Ligado por padrão.
    /// Desligar (Pdv:ExigirTerminal=false) só para desenvolvimento, enquanto o PDV novo não existe.
    /// </summary>
    public bool ExigirTerminal { get; set; } = true;

    /// <summary>RN-6.4: a versão mínima do PDV para abrir caixa. Vazio = sem mínimo.</summary>
    public string VersaoMinima { get; set; } = "";
}

/// <summary>O terminal que veio no cabeçalho da requisição (X-Terminal), já conferido no banco.</summary>
public class TerminalAtualHttp(IHttpContextAccessor http) : ITerminalAtual
{
    public const string Cabecalho = "X-Terminal";
    public const string CabecalhoDaVersao = "X-Versao-Pdv";
    public const string ChaveNoContexto = "gerentall.terminal";

    private TerminalDoPdv? Terminal => http.HttpContext?.Items[ChaveNoContexto] as TerminalDoPdv;
    public Guid? Id => Terminal?.Id;
    public byte? CaixaId => Terminal?.CaixaId;
}

public static class TerminalDoPdvMiddleware
{
    /// <summary>
    /// Antes da autorização: confere o token do cabeçalho nas rotas do PDV. Token que não
    /// existe ou foi revogado é 403 (a conta do operador continua válida, o computador não),
    /// com a mensagem que o PDV mostra para pedir um novo pareamento.
    /// </summary>
    public static IApplicationBuilder UseTerminalDoPdv(this IApplicationBuilder app) =>
        app.Use(async (contexto, proximo) =>
        {
            if (contexto.Request.Path.StartsWithSegments("/api/pdv")
                && contexto.Request.Headers.TryGetValue(TerminalAtualHttp.Cabecalho, out var token) && token.Count > 0)
            {
                var terminal = await contexto.RequestServices.GetRequiredService<TerminaisService>()
                    .ConferirTokenAsync(token[0], contexto.RequestAborted);
                if (terminal is null)
                {
                    contexto.Response.StatusCode = StatusCodes.Status403Forbidden;
                    await contexto.Response.WriteAsJsonAsync(new ProblemDetails
                    {
                        Status = StatusCodes.Status403Forbidden,
                        Title = "Terminal não registrado",
                        Detail = "Este computador não está (ou não está mais) registrado no sistema. Peça ao Admin um código de pareamento.",
                    }, options: null, contentType: "application/problem+json");
                    return;
                }
                contexto.Items[TerminalAtualHttp.ChaveNoContexto] = terminal;
            }
            await proximo(contexto);
        });
}

/// <summary>
/// A ação só roda de um terminal registrado (RN-6.1). Com <see cref="ConferirVersao"/>,
/// também confere a versão mínima do PDV (RN-6.4): um PDV mais antigo não abre caixa.
/// </summary>
[AttributeUsage(AttributeTargets.Method)]
public sealed class ExigeTerminalAttribute : TypeFilterAttribute
{
    public ExigeTerminalAttribute() : base(typeof(FiltroDeTerminal)) { }
    public bool ConferirVersao { get; set; }
}

public sealed class FiltroDeTerminal(OpcoesDoPdv opcoes, ITerminalAtual terminal) : IAsyncActionFilter
{
    public async Task OnActionExecutionAsync(ActionExecutingContext contexto, ActionExecutionDelegate proximo)
    {
        if (opcoes.ExigirTerminal && terminal.Id is null)
            throw new AcessoNegadoException(
                "Este computador não está registrado para usar o caixa. Peça ao Admin um código de pareamento.");

        var confere = contexto.ActionDescriptor.EndpointMetadata.OfType<ExigeTerminalAttribute>().Any(a => a.ConferirVersao);
        if (confere && Version.TryParse(opcoes.VersaoMinima, out var minima)
            && contexto.HttpContext.Request.Headers.TryGetValue(TerminalAtualHttp.CabecalhoDaVersao, out var informada)
            && !(Version.TryParse(informada.ToString(), out var versao) && versao >= minima))
            throw new ConflitoException(
                $"Esta versão do PDV ({informada}) é mais antiga que a mínima exigida ({opcoes.VersaoMinima}). Atualize o programa antes de abrir o caixa: no PDV, menu de configuração, Procurar atualização.");

        await proximo();
    }
}
