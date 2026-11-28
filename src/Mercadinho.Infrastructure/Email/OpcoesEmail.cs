namespace Mercadinho.Infrastructure.Email;

public enum ProvedorDeEmail { Smtp, Arquivo }

/// <summary>
/// Configuração "Email". No servidor, vem de variáveis de ambiente
/// (Email__Host, Email__Senha...); em desenvolvimento, do user-secrets.
/// </summary>
public class OpcoesEmail
{
    /// <summary>"Smtp" ou "Arquivo". Vazio: Smtp se estiver configurado.</summary>
    public string? Provedor { get; set; }

    public string? Host { get; set; }
    public int Porta { get; set; } = 587;
    public string? Usuario { get; set; }
    public string? Senha { get; set; }

    /// <summary>Endereço que aparece como remetente. Na Brevo, precisa estar verificado.</summary>
    public string? Remetente { get; set; }
    public string NomeRemetente { get; set; } = "GerentAll";

    public bool SmtpCompleto =>
        !string.IsNullOrWhiteSpace(Host) && !string.IsNullOrWhiteSpace(Usuario)
        && !string.IsNullOrWhiteSpace(Senha) && !string.IsNullOrWhiteSpace(Remetente ?? Usuario);

    /// <summary>
    /// Fora do ambiente de desenvolvimento, falta de SMTP é erro: sem ele,
    /// ninguém recebe o código de troca de senha. Para usar arquivo mesmo
    /// assim (ex.: Docker local), configure Provedor = Arquivo.
    /// </summary>
    public ProvedorDeEmail Escolher(bool desenvolvimento)
    {
        if (string.Equals(Provedor, "Arquivo", StringComparison.OrdinalIgnoreCase))
            return ProvedorDeEmail.Arquivo;

        var pediuSmtp = string.Equals(Provedor, "Smtp", StringComparison.OrdinalIgnoreCase);
        if (!string.IsNullOrWhiteSpace(Provedor) && !pediuSmtp)
            throw new InvalidOperationException($"Email:Provedor '{Provedor}' não existe. Use Smtp ou Arquivo.");

        if (SmtpCompleto)
            return ProvedorDeEmail.Smtp;

        if (pediuSmtp || !desenvolvimento)
            throw new InvalidOperationException(
                "E-mail não configurado: faltam Email:Host, Email:Usuario, Email:Senha ou Email:Remetente. " +
                "Configure o SMTP (veja o README) ou use Email:Provedor = Arquivo.");

        return ProvedorDeEmail.Arquivo;
    }
}
