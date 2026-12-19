using GerentAll.Api.Autenticacao;
using GerentAll.Application.Nfce;
using GerentAll.Domain.Empresa;
using GerentAll.Domain.Fiscal;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Controllers;

/// <summary>
/// NFC-e: a fila de notas das vendas, a situação do que falta para emitir e a prévia de cada nota. Só Gerente
/// e Admin, e só com o módulo ligado. A transmissão para a SEFAZ ainda não existe: "emitir" responde isso.
/// </summary>
[ApiController]
[Route("api/nfce")]
[Authorize(Roles = Perfis.Gestao)]
[ExigeModulo(Modulo.Nfce)]
public class NfceController(NfceService servico) : ControllerBase
{
    /// <summary>O que falta na empresa, no certificado e nos produtos, e quantas notas há em cada situação.</summary>
    [HttpGet("situacao")]
    public Task<SituacaoDaNfceDto> Situacao(CancellationToken ct) => servico.SituacaoAsync(ct);

    /// <summary>A fila e o histórico das notas, da venda mais nova para a mais antiga. CPF sempre mascarado.</summary>
    [HttpGet("documentos")]
    public Task<PaginaDeNfceDto> Listar([FromQuery] SituacaoDoDocumentoFiscal? situacao, [FromQuery] int? pagina,
        [FromQuery] int? tamanho, CancellationToken ct) => servico.ListarAsync(situacao, pagina, tamanho, ct);

    /// <summary>O que iria na nota da venda, item por item (NCM, CFOP, CSOSN/CST), e o que impede de emitir.</summary>
    [HttpGet("vendas/{numero:long}/previa")]
    public Task<PreviaDaNfceDto> Previa(long numero, CancellationToken ct) => servico.PreviaAsync(numero, ct);

    /// <summary>Tenta transmitir. Sem transmissor configurado: 409 com o motivo, sem gastar número da série.</summary>
    [HttpPost("documentos/{id:guid}/emitir")]
    public Task<DocumentoFiscalDto> Emitir(Guid id, CancellationToken ct) => servico.TentarEmitirAsync(id, ct);
}
