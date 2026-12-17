using GerentAll.Domain.Empresa;
using GerentAll.Api.Autenticacao;
using GerentAll.Application.Autenticacao;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace GerentAll.Api.Controllers;

[ApiController]
[AllowAnonymous]
[EnableRateLimiting(LimiteDeTentativas.Politica)]
[Route("api/autenticacao")]
public class AutenticacaoController(AutenticacaoService servico) : ControllerBase
{
    [HttpPost("entrar")]
    public Task<SessaoDto> Entrar(EntrarRequest dados, CancellationToken ct) =>
        servico.EntrarAsync(dados, HttpContext.Connection.RemoteIpAddress?.ToString(), ct);

    /// <summary>O Operador entra no PDV só com o código (botão PDV da tela de login).</summary>
    [HttpPost("pdv")]
    [ExigeModulo(Modulo.Pdv)]
    public Task<SessaoDto> EntrarNoPdv(EntrarNoPdvRequest dados, CancellationToken ct) =>
        servico.EntrarNoPdvAsync(dados, HttpContext.Connection.RemoteIpAddress?.ToString(), ct);

    /// <summary>
    /// Responde 202 sempre, exista o login ou não, para não revelar
    /// quais contas existem.
    /// </summary>
    [HttpPost("esqueci-senha")]
    public async Task<IActionResult> EsqueciSenha(EsqueciSenhaRequest dados, CancellationToken ct)
    {
        await servico.SolicitarCodigoAsync(dados, ct);
        return Accepted(new
        {
            mensagem = "Se o login existir, um código foi enviado para o e-mail cadastrado.",
        });
    }

    [HttpPost("redefinir-senha")]
    public async Task<IActionResult> RedefinirSenha(RedefinirSenhaRequest dados, CancellationToken ct)
    {
        await servico.RedefinirSenhaAsync(dados, ct);
        return NoContent();
    }
}
