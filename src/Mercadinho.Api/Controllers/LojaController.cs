using Mercadinho.Api.Autenticacao;
using Mercadinho.Application.Lojas;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api.Controllers;

/// <summary>Dados da própria loja (nome, endereço fiscal e regime).</summary>
[ApiController]
[Route("api/loja")]
public class LojaController(LojaService servico) : ControllerBase
{
    /// <summary>Devolve os dados da loja, ou 204 se ainda não foram cadastrados.</summary>
    [HttpGet]
    [ProducesResponseType<LojaDto>(StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    public async Task<IActionResult> Buscar(CancellationToken ct) =>
        await servico.BuscarAsync(ct) is { } loja ? Ok(loja) : NoContent();

    [HttpPut]
    [Authorize(Roles = Perfis.Admin)]
    public Task<LojaDto> Salvar(LojaDto dados, CancellationToken ct) =>
        servico.SalvarAsync(dados, ct);
}
