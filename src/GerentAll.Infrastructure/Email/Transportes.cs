using System.Net;
using System.Net.Mail;
using System.Net.Mime;
using System.Text;
using GerentAll.Application.Autenticacao;
using Microsoft.Extensions.Logging;

namespace GerentAll.Infrastructure.Email;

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
    /// <summary>
    /// Calculada a cada envio, não uma vez só. Com <see cref="Environment.SpecialFolderOption.Create"/>,
    /// se ~/.local/share ainda não existe (container novo), o .NET cria a pasta em vez de
    /// devolver "" e o e-mail ir parar numa pasta relativa sem permissão (ex.: /app/GerentAll).
    /// </summary>
    public static string Pasta
    {
        get
        {
            // Windows: a API roda como serviço, sem pasta de usuário; os e-mails ficam numa pasta da instalação
            // que o instalador cria só para ela e para os administradores.
            if (OperatingSystem.IsWindows() && Environment.GetEnvironmentVariable("GERENTALL_BASE") is { Length: > 0 } instalacao)
                return Path.Combine(instalacao, "emails");
            var dados = Environment.GetFolderPath(
                Environment.SpecialFolder.LocalApplicationData, Environment.SpecialFolderOption.Create);
            if (!Path.IsPathRooted(dados))
                throw new InvalidOperationException(
                    "Não achei a pasta de dados do usuário que roda a API (HOME ou XDG_DATA_HOME) para gravar os e-mails.");
            return Path.Combine(dados, "GerentAll", "emails");
        }
    }

    /// <summary>Os e-mails têm código de redefinição de senha: não ficam guardados para sempre.</summary>
    public static readonly TimeSpan TempoGuardado = TimeSpan.FromDays(7);

    public async Task EnviarAsync(MensagemDeEmail m, CancellationToken ct)
    {
        var pasta = Pasta;
        PrepararPasta(pasta);
        var nome = Path.Combine(pasta, $"{DateTime.Now:yyyyMMdd-HHmmss}-{Guid.NewGuid():N}"[..24]);
        await File.WriteAllTextAsync(nome + ".txt", $"Para: {m.Para}\nAssunto: {m.Assunto}\n\n{m.Texto}", ct);
        await File.WriteAllTextAsync(nome + ".html", m.Html, ct);
        log.LogInformation("E-mail salvo em {Arquivo}.txt (e .html)", nome);
    }

    // Pasta só do usuário que roda a API, e sem os e-mails mais velhos que TempoGuardado.
    private static void PrepararPasta(string pasta)
    {
        if (OperatingSystem.IsWindows())
            Directory.CreateDirectory(pasta);
        else
        {
            const UnixFileMode SoODono = UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute;
            Directory.CreateDirectory(pasta, SoODono);
            File.SetUnixFileMode(pasta, SoODono);
        }

        var limite = DateTime.UtcNow - TempoGuardado;
        foreach (var antigo in new DirectoryInfo(pasta).EnumerateFiles().Where(f => f.LastWriteTimeUtc < limite))
        {
            try { antigo.Delete(); }
            catch (IOException) { /* outro processo usando: fica para a próxima */ }
        }
    }
}
