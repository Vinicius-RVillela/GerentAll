using System.Net;
using System.Net.Mail;
using System.Net.Mime;
using System.Text;
using Mercadinho.Application.Autenticacao;
using Microsoft.Extensions.Logging;

namespace Mercadinho.Infrastructure.Email;

/// <summary>Quem entrega de fato o e-mail. A fila chama o transporte.</summary>
public interface ITransporteDeEmail
{
    Task EnviarAsync(MensagemDeEmail mensagem, CancellationToken ct);
}

/// <summary>
/// SMTP com STARTTLS (porta 587). Serve para Brevo, Amazon SES, Gmail ou
/// qualquer outro provedor: trocar de provedor é só trocar a configuração.
/// </summary>
public class TransporteSmtp(OpcoesEmail opcoes) : ITransporteDeEmail
{
    public async Task EnviarAsync(MensagemDeEmail mensagem, CancellationToken ct)
    {
        using var email = Montar(mensagem, opcoes);
        using var smtp = new SmtpClient(opcoes.Host, opcoes.Porta)
        {
            EnableSsl = true,
            Credentials = new NetworkCredential(opcoes.Usuario, opcoes.Senha),
            Timeout = 20_000,
        };
        await smtp.SendMailAsync(email, ct);
    }

    /// <summary>Monta o e-mail com texto puro e HTML (o programa de e-mail escolhe qual mostrar).</summary>
    public static MailMessage Montar(MensagemDeEmail m, OpcoesEmail opcoes)
    {
        var email = new MailMessage
        {
            From = new MailAddress(opcoes.Remetente ?? opcoes.Usuario!, opcoes.NomeRemetente, Encoding.UTF8),
            Subject = m.Assunto,
            SubjectEncoding = Encoding.UTF8,
        };
        email.To.Add(m.Para);
        email.AlternateViews.Add(
            AlternateView.CreateAlternateViewFromString(m.Texto, Encoding.UTF8, MediaTypeNames.Text.Plain));
        email.AlternateViews.Add(
            AlternateView.CreateAlternateViewFromString(m.Html, Encoding.UTF8, MediaTypeNames.Text.Html));
        return email;
    }
}

/// <summary>
/// Para desenvolvimento: grava o e-mail em .txt e .html numa pasta local.
/// O .html abre no navegador e mostra o e-mail como ele chegaria.
/// </summary>
public class TransporteEmArquivo(ILogger<TransporteEmArquivo> log) : ITransporteDeEmail
{
    public static readonly string Pasta = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "GerentAll", "emails");

    /// <summary>Os e-mails têm código de redefinição de senha: não ficam guardados para sempre.</summary>
    public static readonly TimeSpan TempoGuardado = TimeSpan.FromDays(7);

    public async Task EnviarAsync(MensagemDeEmail m, CancellationToken ct)
    {
        PrepararPasta();
        var nome = Path.Combine(Pasta, $"{DateTime.Now:yyyyMMdd-HHmmss}-{Guid.NewGuid():N}"[..24]);
        await File.WriteAllTextAsync(nome + ".txt", $"Para: {m.Para}\nAssunto: {m.Assunto}\n\n{m.Texto}", ct);
        await File.WriteAllTextAsync(nome + ".html", m.Html, ct);
        log.LogInformation("E-mail salvo em {Arquivo}.txt (e .html)", nome);
    }

    // Pasta só do usuário que roda a API, e sem os e-mails mais velhos que TempoGuardado.
    private static void PrepararPasta()
    {
        if (OperatingSystem.IsWindows())
            Directory.CreateDirectory(Pasta);
        else
        {
            const UnixFileMode SoODono = UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute;
            Directory.CreateDirectory(Pasta, SoODono);
            File.SetUnixFileMode(Pasta, SoODono);
        }

        var limite = DateTime.UtcNow - TempoGuardado;
        foreach (var antigo in new DirectoryInfo(Pasta).EnumerateFiles().Where(f => f.LastWriteTimeUtc < limite))
        {
            try { antigo.Delete(); }
            catch (IOException) { /* outro processo usando: fica para a próxima */ }
        }
    }
}
