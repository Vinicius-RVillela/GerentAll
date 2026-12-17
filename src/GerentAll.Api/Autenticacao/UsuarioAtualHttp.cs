using System.IdentityModel.Tokens.Jwt;
using GerentAll.Application.Comum;
using GerentAll.Domain.Auditoria;

namespace GerentAll.Api.Autenticacao;

/// <summary>O usuário do token da requisição atual, de onde ela veio e o IP.</summary>
public class UsuarioAtualHttp(IHttpContextAccessor http) : IUsuarioAtual
{
    public Guid? Id =>
        Guid.TryParse(http.HttpContext?.User.FindFirst(JwtRegisteredClaimNames.Sub)?.Value, out var id) ? id : null;

    /// <summary>
    /// Pela rota: /api/pdv/leitor é o celular (coletor), o resto de /api/pdv
    /// é o caixa, e as outras rotas são o gerenciamento.
    /// </summary>
    public string Origem => OrigemDaRota(http.HttpContext?.Request.Path);

    public string? Ip => http.HttpContext?.Connection.RemoteIpAddress?.ToString();

    public static string OrigemDaRota(PathString? rota) => rota switch
    {
        null => OrigemDaAuditoria.Sistema,
        { } r when r.StartsWithSegments("/api/pdv/leitor") => OrigemDaAuditoria.Coletor,
        { } r when r.StartsWithSegments("/api/pdv") || r.StartsWithSegments("/api/terminais/parear") => OrigemDaAuditoria.Pdv,
        _ => OrigemDaAuditoria.Gerenciamento,
    };
}
