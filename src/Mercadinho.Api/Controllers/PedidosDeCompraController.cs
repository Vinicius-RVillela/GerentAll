using Mercadinho.Api.Autenticacao;
using Mercadinho.Application.Comum;
using Mercadinho.Application.Compras;
using Mercadinho.Domain.Compras;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api.Controllers;

/// <summary>
/// Pedidos de compra ao fornecedor, montados pela tabela dele (o que já foi
/// comprado dele, com o preço da última nota). Só Gerente e Admin: mostra custo.
/// </summary>
[ApiController]
[Route("api/pedidos-de-compra")]
[Authorize(Roles = Perfis.Gestao)]
public class PedidosDeCompraController(PedidoDeCompraService servico, IUsuarioAtual usuario,
    ILogger<PedidosDeCompraController> log) : ControllerBase
{
    [HttpGet]
    public Task<List<PedidoDto>> Listar([FromQuery] StatusDoPedido? status, [FromQuery] Guid? fornecedorId,
        CancellationToken ct) =>
        servico.ListarAsync(status, fornecedorId, ct);

    /// <summary>O que dá para pedir do fornecedor, com o último preço pago e o estoque.</summary>
    [HttpGet("catalogo/{fornecedorId:guid}")]
    public Task<List<ItemDoCatalogoDto>> Catalogo(Guid fornecedorId, CancellationToken ct) =>
        servico.CatalogoAsync(fornecedorId, ct);

    [HttpGet("{id:guid}")]
    public Task<PedidoDto> Buscar(Guid id, CancellationToken ct) => servico.BuscarAsync(id, ct);

    [HttpPost]
    public async Task<IActionResult> Criar(SalvarPedidoRequest dados, CancellationToken ct)
    {
        var pedido = await servico.CriarAsync(dados, usuario.IdObrigatorio(), ct);
        return CreatedAtAction(nameof(Buscar), new { id = pedido.Id }, pedido);
    }

    [HttpPut("{id:guid}")]
    public Task<PedidoDto> Alterar(Guid id, SalvarPedidoRequest dados, CancellationToken ct) =>
        servico.AlterarAsync(id, dados, ct);

    [HttpPost("{id:guid}/enviar")]
    public Task<PedidoDto> MarcarComoEnviado(Guid id, CancellationToken ct) => servico.MarcarComoEnviadoAsync(id, ct);

    [HttpPost("{id:guid}/cancelar")]
    public async Task<PedidoDto> Cancelar(Guid id, CancellationToken ct)
    {
        var pedido = await servico.CancelarAsync(id, ct);
        log.LogInformation("Usuário {Usuario} cancelou o pedido de compra nº {Numero} ({Pedido}).", usuario.Id, pedido.Numero, id);
        return pedido;
    }

    [HttpDelete("{id:guid}")]
    public async Task<IActionResult> Excluir(Guid id, CancellationToken ct)
    {
        await servico.ExcluirAsync(id, ct);
        return NoContent();
    }
}
