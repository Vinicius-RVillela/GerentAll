using Mercadinho.Api.Autenticacao;
using Mercadinho.Application.Categorias;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api.Controllers;

/// <summary>
/// Cadastro de categorias. Categoria não é apagada: é desativada, para
/// os produtos antigos continuarem apontando para ela.
/// </summary>
[ApiController]
[Route("api/categorias")]
public class CategoriasController(CategoriaService servico) : ControllerBase
{
    /// <summary>Lista as categorias, com busca por parte do nome.</summary>
    [HttpGet]
    public Task<List<CategoriaDto>> Listar(
        [FromQuery] string? busca, [FromQuery] bool incluirInativas,
        CancellationToken ct) =>
        servico.ListarAsync(busca, incluirInativas, ct);

    [HttpGet("{id:guid}")]
    public Task<CategoriaDto> Buscar(Guid id, CancellationToken ct) =>
        servico.BuscarAsync(id, ct);

    [HttpPost]
    [Authorize(Roles = Perfis.Gestao)]
    [ProducesResponseType<CategoriaDto>(StatusCodes.Status201Created)]
    public async Task<IActionResult> Criar(
        SalvarCategoriaRequest dados, CancellationToken ct)
    {
        var criada = await servico.CriarAsync(dados, ct);
        return CreatedAtAction(nameof(Buscar), new { id = criada.Id }, criada);
    }

    /// <summary>Renomeia a categoria (o nome é o único dado editável).</summary>
    [HttpPut("{id:guid}")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<CategoriaDto> Renomear(
        Guid id, SalvarCategoriaRequest dados, CancellationToken ct) =>
        servico.RenomearAsync(id, dados, ct);

    [HttpPost("{id:guid}/desativar")]
    [Authorize(Roles = Perfis.Gestao)]
    public async Task<IActionResult> Desativar(Guid id, CancellationToken ct)
    {
        await servico.DesativarAsync(id, ct);
        return NoContent();
    }

    [HttpPost("{id:guid}/ativar")]
    [Authorize(Roles = Perfis.Gestao)]
    public async Task<IActionResult> Ativar(Guid id, CancellationToken ct)
    {
        await servico.AtivarAsync(id, ct);
        return NoContent();
    }
}
