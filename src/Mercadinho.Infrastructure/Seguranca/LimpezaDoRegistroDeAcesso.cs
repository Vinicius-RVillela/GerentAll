using Mercadinho.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace Mercadinho.Infrastructure.Seguranca;

/// <summary>
/// O registro de acesso guarda o login digitado e o IP de cada tentativa.
/// Serve para notar alguém chutando senhas, não para guardar para sempre:
/// uma vez por dia apaga o que passou do prazo (LGPD, art. 6º, III, e art. 16).
/// </summary>
public class LimpezaDoRegistroDeAcesso(
    IServiceScopeFactory escopos,
    TimeProvider relogio,
    ILogger<LimpezaDoRegistroDeAcesso> log,
    int diasGuardados) : BackgroundService
{
    public const int DiasPadrao = 180;

    protected override async Task ExecuteAsync(CancellationToken parar)
    {
        while (!parar.IsCancellationRequested)
        {
            try
            {
                await LimparAsync(parar);
            }
            catch (Exception e) when (e is not OperationCanceledException)
            {
                log.LogWarning(e, "Não deu para limpar o registro de acesso; tenta de novo amanhã.");
            }
            await Task.Delay(TimeSpan.FromDays(1), relogio, parar);
        }
    }

    public async Task<int> LimparAsync(CancellationToken ct)
    {
        using var escopo = escopos.CreateScope();
        var db = escopo.ServiceProvider.GetRequiredService<AppDbContext>();
        var limite = relogio.GetUtcNow().UtcDateTime.AddDays(-diasGuardados);
        var apagados = await db.Database.ExecuteSqlInterpolatedAsync(
            $"DELETE FROM log_acesso WHERE ocorrido_em < {limite}", ct);
        if (apagados > 0)
            log.LogInformation("Registro de acesso: {Apagados} tentativas com mais de {Dias} dias apagadas.", apagados, diasGuardados);
        return apagados;
    }
}
