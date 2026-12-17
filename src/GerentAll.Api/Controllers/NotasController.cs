using GerentAll.Domain.Empresa;
using GerentAll.Api.Autenticacao;
using GerentAll.Application.Comum;
using GerentAll.Application.Notas;
using GerentAll.Domain.Notas;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.ModelBinding;

namespace GerentAll.Api.Controllers;

/// <summary>
/// Notas fiscais de compra (NF-e): prévia do XML, importação e recebimento.
/// Só Gerente e Admin, até para consultar: a nota mostra o custo de cada item.
/// </summary>
[ApiController]
[Route("api/notas")]
[ExigeModulo(Modulo.NfeEntrada)]
[Authorize(Roles = Perfis.Gestao)]
public class NotasController(NotaFiscalService servico, IUsuarioAtual usuario) : ControllerBase
{
    // Uma NF-e grande tem poucos MB; 10 MB sobra.
    private const long LimiteDoXml = 10 * 1024 * 1024;

    [HttpGet]
    public Task<List<NotaDto>> Listar([FromQuery] StatusDaNota? status, [FromQuery] Guid? fornecedorId, CancellationToken ct) =>
        servico.ListarAsync(status, ct, fornecedorId);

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

    /// <summary>
    /// A mercadoria chegou: dá entrada no estoque. Sem corpo, chegou tudo.
    /// Com as quantidades contadas, entra só o que chegou e o que faltou vira
    /// uma devolução ao fornecedor, que abate as contas a pagar da nota.
    /// </summary>
    [HttpPost("{id:guid}/receber")]
    [Authorize(Roles = Perfis.Gestao)]
    public Task<NotaDto> Receber(Guid id,
        [FromBody(EmptyBodyBehavior = EmptyBodyBehavior.Allow)] ReceberNotaRequest? dados, CancellationToken ct) =>
        servico.ReceberAsync(id, dados, usuario.IdObrigatorio(), ct);
}
