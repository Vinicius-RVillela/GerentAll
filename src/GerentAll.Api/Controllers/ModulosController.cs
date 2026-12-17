using GerentAll.Api.Autenticacao;
using GerentAll.Application.Comum;
using GerentAll.Application.Empresa;
using GerentAll.Domain.Empresa;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Controllers;

/// <summary>Ramo do negócio e módulos que a empresa liga ou desliga.</summary>
[ApiController]
[Route("api/modulos")]
[Authorize]
public class ModulosController(ModulosService servico, IUsuarioAtual usuario) : ControllerBase
{
    /// <summary>O ramo e cada módulo: ligado, se vem ligado no ramo e o que impede de desligar.</summary>
    [HttpGet]
    public Task<ModulosDto> Listar(CancellationToken ct) => servico.ListarAsync(ct);

    [HttpPut]
    [Authorize(Roles = Perfis.Admin)]
    public Task<ModulosDto> Alterar(AlterarModulosRequest dados, CancellationToken ct) =>
        servico.AlterarAsync(dados, usuario.IdObrigatorio(), ct);

    /// <summary>O que mudaria nos módulos com os padrões do ramo. Não muda nada.</summary>
    [HttpGet("ramo/{ramo}/previa")]
    [Authorize(Roles = Perfis.Admin)]
    public Task<PreviaDoRamoDto> Previa(RamoDoNegocio ramo, CancellationToken ct) =>
        servico.PreviaDoRamoAsync(ramo, ct);

    [HttpPut("ramo")]
    [Authorize(Roles = Perfis.Admin)]
    public Task<ModulosDto> AlterarRamo(AlterarRamoRequest dados, CancellationToken ct) =>
        servico.AlterarRamoAsync(dados, usuario.IdObrigatorio(), ct);
}
