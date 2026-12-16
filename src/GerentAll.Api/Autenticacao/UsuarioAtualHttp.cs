using System.IdentityModel.Tokens.Jwt;
using GerentAll.Application.Comum;

namespace GerentAll.Api.Autenticacao;

/// <summary>O usuário do token da requisição atual.</summary>
public class UsuarioAtualHttp(IHttpContextAccessor http) : IUsuarioAtual
{
    public Guid? Id =>
        Guid.TryParse(http.HttpContext?.User.FindFirst(JwtRegisteredClaimNames.Sub)?.Value, out var id) ? id : null;
}
