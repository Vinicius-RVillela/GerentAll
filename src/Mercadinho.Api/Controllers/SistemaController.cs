using System.Reflection;
using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api.Controllers;

/// <summary>Informações da API para a tela de Configurações. Exige login.</summary>
[ApiController]
[Route("api/sistema")]
public class SistemaController(IWebHostEnvironment ambiente) : ControllerBase
{
    public record VersaoDto(string Versao, string Ambiente);

    [HttpGet("versao")]
    public VersaoDto Versao()
    {
        // A versão vem do <Version> do .csproj. O "+hash" que o build
        // acrescenta (commit do Git) não interessa para quem usa.
        var informacional = typeof(SistemaController).Assembly
            .GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion ?? "?";
        return new VersaoDto(informacional.Split('+')[0], ambiente.EnvironmentName);
    }
}
