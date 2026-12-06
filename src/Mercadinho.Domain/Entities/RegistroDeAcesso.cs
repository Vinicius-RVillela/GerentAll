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

    /// <summary>
    /// Guardado no lugar do texto digitado quando ele não é de nenhum usuário.
    /// LGPD (minimização, art. 6º, III, e segurança, art. 46): é comum a pessoa
    /// digitar a SENHA no campo de login; o texto puro ficaria 180 dias no banco.
    /// O IP e a hora continuam, então dá para notar alguém chutando logins.
    /// </summary>
    public const string LoginNaoCadastrado = "(login não cadastrado)";

    public RegistroDeAcesso(string loginInformado, Guid? usuarioId, bool sucesso,
                            string? ip, DateTime agoraUtc)
    {
        var login = usuarioId is null ? LoginNaoCadastrado : (loginInformado ?? "").Trim();
        LoginInformado = login.Length > TamanhoMaximoLogin ? login[..TamanhoMaximoLogin] : login;
        UsuarioId = usuarioId;
        Sucesso = sucesso;
        Ip = ip is { Length: > TamanhoMaximoIp } ? ip[..TamanhoMaximoIp] : ip;
        OcorridoEm = agoraUtc;
    }
}
