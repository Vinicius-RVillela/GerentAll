using GerentAll.Api.Autenticacao;
using GerentAll.Application.Auditoria;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace GerentAll.Api.Controllers;

/// <summary>Quem mudou o quê (RN-5.5: só o Admin).</summary>
[ApiController]
[Route("api/auditoria")]
[Authorize(Roles = Perfis.Admin)]
public class AuditoriaController(AuditoriaService servico) : ControllerBase
{
    /// <summary>
    /// Os registros do mais novo para o mais velho. Datas na hora da loja;
    /// grupo: PRODUTOS, ESTOQUE, CAIXA, DESCONTOS, PESSOAS ou SISTEMA.
    /// </summary>
    [HttpGet]
    public Task<PaginaDaAuditoriaDto> Listar([FromQuery] DateOnly? de, [FromQuery] DateOnly? ate,
        [FromQuery] Guid? usuario, [FromQuery] string? grupo, [FromQuery] string? texto,
        [FromQuery] int? pagina, [FromQuery] int? tamanho, CancellationToken ct) =>
        servico.ListarAsync(de, ate, usuario, grupo, texto, pagina, tamanho, ct);

    /// <summary>Refaz a cadeia de hash e aponta o primeiro registro adulterado, se houver (RN-5.2).</summary>
    [HttpGet("conferencia")]
    public Task<ConferenciaDaAuditoriaDto> Conferir(CancellationToken ct) => servico.ConferirAsync(ct);
}
