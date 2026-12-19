using GerentAll.Api.Autenticacao;
using GerentAll.Application.Comum;
using GerentAll.Application.Estoque;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Controllers;

/// <summary>
/// Inventário: a contagem do estoque. Abre, conta produto por produto, confere as diferenças e só
/// então aplica (cada diferença vira um ajuste no estoque). Só Gerente e Admin.
/// </summary>
[ApiController]
[Route("api/estoque/inventarios")]
[Authorize(Roles = Perfis.Gestao)]
public class InventariosController(InventarioService servico, IUsuarioAtual usuario) : ControllerBase
{
    /// <summary>Os últimos inventários, do mais novo para o mais antigo.</summary>
    [HttpGet]
    public Task<List<InventarioDto>> Listar(CancellationToken ct) => servico.ListarAsync(ct);

    [HttpGet("{id:guid}")]
    public Task<InventarioDto> Buscar(Guid id, CancellationToken ct) => servico.BuscarAsync(id, ct);

    /// <summary>Abre uma contagem. Só pode haver uma aberta.</summary>
    [HttpPost]
    [ProducesResponseType<InventarioDto>(StatusCodes.Status201Created)]
    public async Task<IActionResult> Abrir(AbrirInventarioRequest? dados, CancellationToken ct)
    {
        var aberto = await servico.AbrirAsync(dados ?? new AbrirInventarioRequest(), usuario.IdObrigatorio(), ct);
        return CreatedAtAction(nameof(Buscar), new { id = aberto.Id }, aberto);
    }

    /// <summary>Anota (ou troca) o que foi contado de um produto.</summary>
    [HttpPut("{id:guid}/itens/{produtoId:guid}")]
    public Task<InventarioDto> Contar(Guid id, Guid produtoId, ContarRequest dados, CancellationToken ct) =>
        servico.ContarAsync(id, produtoId, dados, usuario.IdObrigatorio(), ct);

    /// <summary>Tira o produto da contagem.</summary>
    [HttpDelete("{id:guid}/itens/{produtoId:guid}")]
    public Task<InventarioDto> RemoverItem(Guid id, Guid produtoId, CancellationToken ct) =>
        servico.RemoverItemAsync(id, produtoId, ct);

    /// <summary>Aplica as diferenças como ajustes de estoque. Não tem volta.</summary>
    [HttpPost("{id:guid}/aplicar")]
    public Task<InventarioDto> Aplicar(Guid id, CancellationToken ct) =>
        servico.AplicarAsync(id, usuario.IdObrigatorio(), ct);

    /// <summary>Descarta a contagem sem mexer no estoque.</summary>
    [HttpPost("{id:guid}/cancelar")]
    public Task<InventarioDto> Cancelar(Guid id, CancellationToken ct) =>
        servico.CancelarAsync(id, usuario.IdObrigatorio(), ct);
}
