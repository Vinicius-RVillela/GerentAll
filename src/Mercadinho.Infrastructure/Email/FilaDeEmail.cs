using System.Threading.Channels;
using Mercadinho.Application.Autenticacao;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace Mercadinho.Infrastructure.Email;

/// <summary>
/// Recebe os e-mails e devolve na hora; quem envia é o processador, em
/// segundo plano. Assim o pedido de código não espera o provedor, e a
/// resposta leva o mesmo tempo exista o login ou não.
/// A fila fica na memória: se a API reiniciar, o que estava esperando se
/// perde (o código de troca de senha também, então o efeito é o mesmo).
/// </summary>
public class FilaDeEmail(ILogger<FilaDeEmail> log) : IEnviadorDeEmail
{
    public const int Capacidade = 500;

    private readonly Channel<MensagemDeEmail> _canal =
        Channel.CreateBounded<MensagemDeEmail>(new BoundedChannelOptions(Capacidade)
        {
            SingleReader = true,
            FullMode = BoundedChannelFullMode.DropWrite,
        });

    public ChannelReader<MensagemDeEmail> Leitor => _canal.Reader;

    public Task EnviarAsync(MensagemDeEmail mensagem, CancellationToken ct)
    {
        if (!_canal.Writer.TryWrite(mensagem))
            log.LogError("Fila de e-mail cheia: \"{Assunto}\" para {Para} foi descartado.",
                mensagem.Assunto, Mascarar(mensagem.Para));
        return Task.CompletedTask;
    }

    /// <summary>"ana.souza@gmail.com" vira "a***@gmail.com" nos logs.</summary>
    public static string Mascarar(string email)
    {
        var arroba = email.IndexOf('@');
        return arroba <= 0 ? "***" : $"{email[0]}***{email[arroba..]}";
    }
}

/// <summary>Tira os e-mails da fila e tenta enviar, com novas tentativas se falhar.</summary>
public class ProcessadorDaFilaDeEmail(
    FilaDeEmail fila,
    ITransporteDeEmail transporte,
    ILogger<ProcessadorDaFilaDeEmail> log) : BackgroundService
{
    /// <summary>Espera antes da 2ª e da 3ª tentativa. Os testes trocam por esperas curtas.</summary>
    public IReadOnlyList<TimeSpan> Esperas { get; init; } = [TimeSpan.FromSeconds(5), TimeSpan.FromSeconds(30)];

    protected override async Task ExecuteAsync(CancellationToken parar)
    {
        await foreach (var mensagem in fila.Leitor.ReadAllAsync(parar))
            await EnviarComNovasTentativas(mensagem, parar);
    }

    private async Task EnviarComNovasTentativas(MensagemDeEmail mensagem, CancellationToken parar)
    {
        var total = Esperas.Count + 1;
        for (var tentativa = 1; tentativa <= total; tentativa++)
        {
            try
            {
                await transporte.EnviarAsync(mensagem, parar);
                return;
            }
            catch (Exception e) when (e is not OperationCanceledException)
            {
                // Nunca registra o corpo: ele tem o código de troca de senha.
                log.LogWarning(e, "Falha ao enviar \"{Assunto}\" para {Para} (tentativa {N} de {Total}).",
                    mensagem.Assunto, FilaDeEmail.Mascarar(mensagem.Para), tentativa, total);
                if (tentativa < total)
                    await Task.Delay(Esperas[tentativa - 1], parar);
            }
        }
        log.LogError("Desisti de enviar \"{Assunto}\" para {Para}.",
            mensagem.Assunto, FilaDeEmail.Mascarar(mensagem.Para));
    }
}
