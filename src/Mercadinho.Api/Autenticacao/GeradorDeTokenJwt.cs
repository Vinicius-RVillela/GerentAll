using System.Security.Claims;
using System.Text;
using Mercadinho.Application.Autenticacao;
using Mercadinho.Domain.Entities;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

namespace Mercadinho.Api.Autenticacao;

/// <summary>Configuração "Jwt". A chave fica no user-secrets ou em variável de ambiente.</summary>
public class OpcoesJwt
{
    public const string Emissor = "GerentAll";
    public const string Publico = "GerentAll.App";

    public string Chave { get; set; } = "";
    public int HorasDeValidade { get; set; } = 8;

    public SymmetricSecurityKey ChaveDeAssinatura()
    {
        var bytes = Encoding.UTF8.GetBytes(Chave);
        if (bytes.Length < 32)
            throw new InvalidOperationException(
                "Jwt:Chave precisa ter pelo menos 32 caracteres. Em desenvolvimento, use dotnet user-secrets.");
        return new SymmetricSecurityKey(bytes);
    }
}

public class GeradorDeTokenJwt(OpcoesJwt opcoes, TimeProvider relogio) : IGeradorDeToken
{
    public TokenGerado Gerar(Usuario usuario)
    {
        var agora = relogio.GetUtcNow().UtcDateTime;
        var expira = agora.AddHours(opcoes.HorasDeValidade);

        var token = new JsonWebTokenHandler().CreateToken(new SecurityTokenDescriptor
        {
            Issuer = OpcoesJwt.Emissor,
            Audience = OpcoesJwt.Publico,
            IssuedAt = agora,
            NotBefore = agora,
            Expires = expira,
            Subject = new ClaimsIdentity(
            [
                new Claim(JwtRegisteredClaimNames.Sub, usuario.Id.ToString()),
                new Claim(JwtRegisteredClaimNames.Name, usuario.Nome),
                new Claim("perfil", usuario.Perfil.ToString()),
                new Claim("carimbo", usuario.CarimboSeguranca.ToString()),
            ]),
            SigningCredentials = new SigningCredentials(
                opcoes.ChaveDeAssinatura(), SecurityAlgorithms.HmacSha256),
        });

        return new TokenGerado(token, expira);
    }
}
