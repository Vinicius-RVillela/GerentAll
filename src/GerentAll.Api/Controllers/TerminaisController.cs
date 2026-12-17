using GerentAll.Api.Autenticacao;
using GerentAll.Application.Comum;
using GerentAll.Application.Terminais;
using GerentAll.Domain.Empresa;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace GerentAll.Api.Controllers;

/// <summary>
/// Computadores registrados para abrir caixa (RN-6.1 e RN-6.2). O Admin gera o código,
/// vê e revoga; o PDV troca o código pelo token sem login (a rota de parear é pública).
/// </summary>
[ApiController]
[Route("api/terminais")]
[ExigeModulo(Modulo.Pdv)]
public class TerminaisController(TerminaisService servico, IUsuarioAtual usuario) : ControllerBase
{
    [HttpGet]
    [Authorize(Roles = Perfis.Admin)]
    public Task<List<TerminalDto>> Listar(CancellationToken ct) => servico.ListarAsync(ct);

    /// <summary>Gera o código de 6 dígitos (vale 10 minutos, uma vez só). O código aparece só nesta resposta.</summary>
    [HttpPost("codigos")]
    [Authorize(Roles = Perfis.Admin)]
    public Task<CodigoDePareamentoDto> GerarCodigo(GerarCodigoRequest dados, CancellationToken ct) =>
        servico.GerarCodigoAsync(dados, usuario.IdObrigatorio(), ct);

    [HttpDelete("{id:guid}")]
    [Authorize(Roles = Perfis.Admin)]
    public async Task<IActionResult> Revogar(Guid id, CancellationToken ct)
    {
        await servico.RevogarAsync(id, usuario.IdObrigatorio(), ct);
        return NoContent();
    }

    /// <summary>
    /// O PDV troca o código pelo token do terminal. Sem login (o PDV ainda não tem como entrar),
    /// com o mesmo limite de tentativas por IP do login: 1 milhão de códigos possíveis em 10 minutos.
    /// </summary>
    [HttpPost("parear")]
    [AllowAnonymous]
    [EnableRateLimiting(LimiteDeTentativas.Politica)]
    public Task<TerminalPareadoDto> Parear(ParearRequest dados, CancellationToken ct) => servico.ParearAsync(dados, ct);
}
