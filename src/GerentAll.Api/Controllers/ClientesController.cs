using GerentAll.Api.Autenticacao;
using GerentAll.Application.Clientes;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Controllers;

/// <summary>
/// Cadastro de clientes. Gerente e Admin cadastram, bloqueiam e dão desconto;
/// o Operador só consulta, sem endereço e com o CPF mascarado.
/// </summary>
[ApiController]
[Route("api/clientes")]
public class ClientesController(ClienteService servico, ExtratoDoClienteService extrato) : ControllerBase
{
    /// <summary>Lista os clientes, com busca por nome, código (K7QM) ou CPF.</summary>
    [HttpGet]
    public async Task<List<ClienteDto>> Listar([FromQuery] string? busca, [FromQuery] FiltroDeCliente filtro,
        CancellationToken ct)
    {
        var lista = await servico.ListarAsync(busca, filtro, ct);
        return User.EhGestao() ? lista : lista.Select(c => c.ParaConsulta()).ToList();
    }

    [HttpGet("{id:guid}")]
    public async Task<ClienteDto> Buscar(Guid id, CancellationToken ct) =>
        ParaQuemPediu(await servico.BuscarAsync(id, ct));

    /// <summary>Pelo código que o cliente fala no balcão (e que o PDV vai usar).</summary>
    [HttpGet("codigo/{codigo}")]
    public async Task<ClienteDto> BuscarPorCodigo(string codigo, CancellationToken ct) =>
        ParaQuemPediu(await servico.BuscarPorCodigoAsync(codigo, ct));

    /// <summary>O que o cliente comprou, pagou e ainda deve, com o saldo devedor linha a linha. Só gestão.</summary>
    [HttpGet("{id:guid}/extrato")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<ExtratoDoClienteDto> Extrato(Guid id, [FromQuery] DateOnly? de, [FromQuery] DateOnly? ate, CancellationToken ct) =>
        extrato.ExtratoAsync(id, de, ate, ct);

    [HttpPost]
    [Authorize(Roles = Perfis.Gestao)]
    [ProducesResponseType<ClienteDto>(StatusCodes.Status201Created)]
    public async Task<IActionResult> Criar(SalvarClienteRequest dados, CancellationToken ct)
    {
        var criado = await servico.CriarAsync(dados, ct);
        return CreatedAtAction(nameof(Buscar), new { id = criado.Id }, criado);
    }

    [HttpPut("{id:guid}")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<ClienteDto> Atualizar(Guid id, SalvarClienteRequest dados, CancellationToken ct) =>
        servico.AtualizarAsync(id, dados, ct);

    /// <summary>Apaga de vez (pedido do titular, LGPD art. 18, VI).</summary>
    [HttpDelete("{id:guid}")]
    [Authorize(Roles = Perfis.Gestao)]
    public async Task<IActionResult> Apagar(Guid id, CancellationToken ct)
    {
        await servico.ApagarAsync(id, ct);
        return NoContent();
    }

    private ClienteDto ParaQuemPediu(ClienteDto c) => User.EhGestao() ? c : c.ParaConsulta();
}
