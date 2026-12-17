using GerentAll.Api.Autenticacao;
using GerentAll.Application.Unidades;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Controllers;

/// <summary>Unidades de venda e estoque: as do sistema e as criadas pela empresa.</summary>
[ApiController]
[Route("api/unidades")]
[Authorize]
public class UnidadesController(UnidadeService servico) : ControllerBase
{
    [HttpGet]
    public Task<List<UnidadeDto>> Listar(CancellationToken ct) => servico.ListarAsync(ct);

    [HttpPost]
    [Authorize(Roles = Perfis.Admin)]
    public async Task<ActionResult<UnidadeDto>> Criar(CriarUnidadeRequest dados, CancellationToken ct)
    {
        var criada = await servico.CriarAsync(dados, ct);
        return Created($"/api/unidades/{criada.Id}", criada);
    }

    [HttpPut("{id:int}")]
    [Authorize(Roles = Perfis.Admin)]
    public Task<UnidadeDto> Alterar(byte id, AlterarUnidadeRequest dados, CancellationToken ct) =>
        servico.AlterarAsync(id, dados, ct);

    [HttpPost("{id:int}/desativar")]
    [Authorize(Roles = Perfis.Admin)]
    public Task<UnidadeDto> Desativar(byte id, CancellationToken ct) => servico.DefinirAtivaAsync(id, false, ct);

    [HttpPost("{id:int}/ativar")]
    [Authorize(Roles = Perfis.Admin)]
    public Task<UnidadeDto> Ativar(byte id, CancellationToken ct) => servico.DefinirAtivaAsync(id, true, ct);

    [HttpDelete("{id:int}")]
    [Authorize(Roles = Perfis.Admin)]
    public async Task<IActionResult> Remover(byte id, CancellationToken ct)
    {
        await servico.RemoverAsync(id, ct);
        return NoContent();
    }
}
