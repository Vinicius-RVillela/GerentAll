using System.Net;
using System.Net.Mail;
using Mercadinho.Application.Autenticacao;
using Microsoft.Extensions.Logging;

namespace Mercadinho.Infrastructure.Email;

/// <summary>Configuração "Email" (user-secrets ou variáveis de ambiente).</summary>
public class OpcoesEmail
{
    public string? Host { get; set; }
    public int Porta { get; set; } = 587;
    public string? Usuario { get; set; }
    public string? Senha { get; set; }
    public string? Remetente { get; set; }

    public bool SmtpConfigurado =>
        !string.IsNullOrWhiteSpace(Host) && !string.IsNullOrWhiteSpace(Usuario)
        && !string.IsNullOrWhiteSpace(Senha);
}

/// <summary>Envia de verdade, por SMTP com TLS (Gmail: smtp.gmail.com, porta 587).</summary>
public class EnviadorSmtp(OpcoesEmail opcoes) : IEnviadorDeEmail
{
    public async Task EnviarAsync(string para, string assunto, string corpo, CancellationToken ct)
    {
        using var mensagem = new MailMessage(opcoes.Remetente ?? opcoes.Usuario!, para, assunto, corpo);
        using var smtp = new SmtpClient(opcoes.Host, opcoes.Porta)
        {
            EnableSsl = true,
            Credentials = new NetworkCredential(opcoes.Usuario, opcoes.Senha),
        };
        await smtp.SendMailAsync(mensagem, ct);
    }
}

/// <summary>
/// Sem SMTP configurado, o e-mail vira um arquivo .txt numa pasta local.
/// Dá para testar a troca de senha sem conta de e-mail.
/// </summary>
public class EnviadorEmArquivo(ILogger<EnviadorEmArquivo> log) : IEnviadorDeEmail
{
    public static readonly string Pasta = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "GerentAll", "emails");

    public async Task EnviarAsync(string para, string assunto, string corpo, CancellationToken ct)
    {
        Directory.CreateDirectory(Pasta);
        var arquivo = Path.Combine(Pasta, $"{DateTime.Now:yyyyMMdd-HHmmss}-{Guid.NewGuid():N}.txt");
        await File.WriteAllTextAsync(arquivo, $"Para: {para}\nAssunto: {assunto}\n\n{corpo}", ct);
        log.LogWarning("SMTP não configurado: e-mail salvo em {Arquivo}", arquivo);
    }
}
