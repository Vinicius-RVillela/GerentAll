using System.IdentityModel.Tokens.Jwt;
using Mercadinho.Application.Autenticacao;
using Microsoft.AspNetCore.Authentication.JwtBearer;

namespace Mercadinho.Api.Autenticacao;

/// <summary>
/// A assinatura do token só prova que a API o emitiu. Aqui confere se ele
/// ainda vale: trocar a senha ou o perfil, ou desativar o usuário, muda o
/// carimbo e derruba na hora os logins abertos em qualquer computador.
/// </summary>
public static class ConferenciaDoCarimbo
{
    public static async Task AoValidarToken(TokenValidatedContext contexto)
    {
        var principal = contexto.Principal;
        if (!Guid.TryParse(principal?.FindFirst(JwtRegisteredClaimNames.Sub)?.Value, out var id)
            || !Guid.TryParse(principal?.FindFirst("carimbo")?.Value, out var carimbo))
        {
            contexto.Fail("Token sem usuário ou sem carimbo.");
            return;
        }

        var usuarios = contexto.HttpContext.RequestServices.GetRequiredService<IUsuarioRepositorio>();
        var situacao = await usuarios.SituacaoDoLoginAsync(id, contexto.HttpContext.RequestAborted);
        if (situacao is not { Ativo: true } s || s.Carimbo != carimbo)
            contexto.Fail("Login expirado: entre de novo.");
    }
}
