using Mercadinho.Application.Fornecedores;
using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api.Controllers;

/// <summary>
/// Cadastro de fornecedores. Fornecedor não é apagado: é desativado,
/// para as notas antigas continuarem apontando para ele.
/// </summary>
[ApiController]
[Route("api/fornecedores")]
public class FornecedoresController(FornecedorService servico) : ControllerBase
{
    /// <summary>Lista os fornecedores, com busca por nome ou CNPJ.</summary>
    [HttpGet]
    public Task<List<FornecedorDto>> Listar(
        [FromQuery] string? busca, [FromQuery] bool incluirInativos,
        CancellationToken ct) =>
        servico.ListarAsync(busca, incluirInativos, ct);

    [HttpGet("{id:guid}")]
    public Task<FornecedorDto> Buscar(Guid id, CancellationToken ct) =>
        servico.BuscarAsync(id, ct);

    [HttpPost]
    [ProducesResponseType<FornecedorDto>(StatusCodes.Status201Created)]
    public async Task<IActionResult> Criar(
        SalvarFornecedorRequest dados, CancellationToken ct)
    {
        var criado = await servico.CriarAsync(dados, ct);
        return CreatedAtAction(nameof(Buscar), new { id = criado.Id }, criado);
    }

    [HttpPut("{id:guid}")]
    public Task<FornecedorDto> Atualizar(
        Guid id, SalvarFornecedorRequest dados, CancellationToken ct) =>
        servico.AtualizarAsync(id, dados, ct);

    [HttpPost("{id:guid}/desativar")]
    public async Task<IActionResult> Desativar(Guid id, CancellationToken ct)
    {
        await servico.DesativarAsync(id, ct);
        return NoContent();
    }

    [HttpPost("{id:guid}/ativar")]
    public async Task<IActionResult> Ativar(Guid id, CancellationToken ct)
    {
        await servico.AtivarAsync(id, ct);
        return NoContent();
    }
}
