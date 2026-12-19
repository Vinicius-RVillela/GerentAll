using GerentAll.Api.Autenticacao;
using GerentAll.Application.Terminais;
using GerentAll.Domain.Empresa;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Controllers;

/// <summary>
/// Os caixas da loja (Caixa 1, Caixa 2...). A gestão vê; só o Admin cria, renomeia e desativa.
/// Cada computador registrado em Terminais representa um deles.
/// </summary>
[ApiController]
[Route("api/caixas")]
[ExigeModulo(Modulo.Pdv)]
public class CaixasController(CaixasService servico) : ControllerBase
{
    [HttpGet]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<List<CaixaDto>> Listar(CancellationToken ct) => servico.ListarAsync(ct);

    [HttpPost]
    [Authorize(Roles = Perfis.Admin)]
    [ProducesResponseType<CaixaDto>(StatusCodes.Status201Created)]
    public async Task<IActionResult> Criar(SalvarCaixaRequest dados, CancellationToken ct)
    {
        var criado = await servico.CriarAsync(dados, ct);
        return Created($"/api/caixas/{criado.Id}", criado);
    }

    [HttpPut("{id:int}")]
    [Authorize(Roles = Perfis.Admin)]
    public Task<CaixaDto> Renomear(byte id, SalvarCaixaRequest dados, CancellationToken ct) =>
        servico.RenomearAsync(id, dados, ct);

    [HttpPost("{id:int}/desativar")]
    [Authorize(Roles = Perfis.Admin)]
    public Task<CaixaDto> Desativar(byte id, CancellationToken ct) => servico.DesativarAsync(id, ct);

    [HttpPost("{id:int}/ativar")]
    [Authorize(Roles = Perfis.Admin)]
    public Task<CaixaDto> Ativar(byte id, CancellationToken ct) => servico.AtivarAsync(id, ct);
}
