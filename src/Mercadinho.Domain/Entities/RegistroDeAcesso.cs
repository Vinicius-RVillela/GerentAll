namespace Mercadinho.Domain.Entities;

/// <summary>
/// Uma tentativa de login, certa ou errada. Tabela <c>log_acesso</c>.
/// Serve para auditoria e para notar alguém chutando senhas.
/// </summary>
public class RegistroDeAcesso
{
    public const int TamanhoMaximoLogin = 254;
    public const int TamanhoMaximoIp = 45;

    public long Id { get; private set; }
    public string LoginInformado { get; private set; } = null!;
    public Guid? UsuarioId { get; private set; }
    public bool Sucesso { get; private set; }
    public string? Ip { get; private set; }
    public DateTime OcorridoEm { get; private set; }

    private RegistroDeAcesso() { }

    public RegistroDeAcesso(string loginInformado, Guid? usuarioId, bool sucesso,
                            string? ip, DateTime agoraUtc)
    {
        var login = (loginInformado ?? "").Trim();
        LoginInformado = login.Length > TamanhoMaximoLogin ? login[..TamanhoMaximoLogin] : login;
        UsuarioId = usuarioId;
        Sucesso = sucesso;
        Ip = ip is { Length: > TamanhoMaximoIp } ? ip[..TamanhoMaximoIp] : ip;
        OcorridoEm = agoraUtc;
    }
}
