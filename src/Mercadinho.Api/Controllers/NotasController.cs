using Mercadinho.Api.Autenticacao;
using Mercadinho.Application.Comum;
using Mercadinho.Application.Notas;
using Mercadinho.Domain.Notas;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Mercadinho.Api.Controllers;

/// <summary>
/// Notas fiscais de compra (NF-e): prévia do XML, importação e recebimento.
/// Só Gerente e Admin, até para consultar: a nota mostra o custo de cada item.
/// </summary>
[ApiController]
[Route("api/notas")]
[Authorize(Roles = Perfis.Gestao)]
public class NotasController(NotaFiscalService servico, IUsuarioAtual usuario) : ControllerBase
{
    // Uma NF-e grande tem poucos MB; 10 MB sobra.
    private const long LimiteDoXml = 10 * 1024 * 1024;

    [HttpGet]
    public Task<List<NotaDto>> Listar([FromQuery] StatusDaNota? status, CancellationToken ct) =>
        servico.ListarAsync(status, ct);

    [HttpGet("{id:guid}")]
    public Task<NotaDto> Buscar(Guid id, CancellationToken ct) => servico.BuscarAsync(id, ct);

    /// <summary>Lê o XML e mostra como ficaria a importação. Não grava nada.</summary>
    [HttpPost("previa")]
    [Authorize(Roles = Perfis.Gestao)]
    [RequestSizeLimit(LimiteDoXml)]
    public Task<PreviaDaNotaDto> Previa(XmlDaNotaRequest dados, CancellationToken ct) =>
        servico.PreviaAsync(dados.Xml, ct);

    [HttpPost("importar")]
    [Authorize(Roles = Perfis.Gestao)]
    [RequestSizeLimit(LimiteDoXml)]
    public async Task<IActionResult> Importar(ImportarNotaRequest dados, CancellationToken ct)
    {
        var nota = await servico.ImportarAsync(dados, usuario.IdObrigatorio(), ct);
        return CreatedAtAction(nameof(Buscar), new { id = nota.Id }, nota);
    }

    /// <summary>A mercadoria chegou: dá entrada no estoque.</summary>
    [HttpPost("{id:guid}/receber")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<NotaDto> Receber(Guid id, CancellationToken ct) => servico.ReceberAsync(id, usuario.IdObrigatorio(), ct);
}
