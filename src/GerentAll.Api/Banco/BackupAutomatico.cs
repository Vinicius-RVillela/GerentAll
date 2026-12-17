using GerentAll.Application.Auditoria;
using GerentAll.Domain.Auditoria;

namespace GerentAll.Api.Banco;

/// <summary>
/// Um backup por dia, na hora configurada (Backup:Hora). Se o computador
/// estava desligado nessa hora, faz assim que a API voltar. Fica de olho a
/// cada 15 minutos; depois de uma falha, espera 1 hora para tentar de novo.
/// </summary>
public class BackupAutomatico(
    ServicoDeBackup backup,
    IServiceScopeFactory escopos,
    OpcoesDeBackup opcoes,
    TimeProvider relogio,
    ILogger<BackupAutomatico> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken parar)
    {
        if (!opcoes.Automatico)
            return;
        // Deixa a API terminar de subir antes de pesar no banco.
        await Task.Delay(TimeSpan.FromMinutes(2), relogio, parar);
        var avisouIndisponivel = false;
        while (!parar.IsCancellationRequested)
        {
            var espera = TimeSpan.FromMinutes(15);
            if (backup.Indisponivel() is { } motivo)
            {
                if (!avisouIndisponivel)
                    log.LogWarning("Backup automático desligado nesta máquina: {Motivo}", motivo);
                avisouIndisponivel = true;
            }
            else
            {
                avisouIndisponivel = false;
                var agora = TimeZoneInfo.ConvertTime(relogio.GetUtcNow(), relogio.LocalTimeZone).DateTime;
                var ultimo = backup.UltimoAutomatico() is { } u
                    ? TimeZoneInfo.ConvertTime(u, relogio.LocalTimeZone).DateTime
                    : (DateTime?)null;
                if (Precisa(ultimo, agora, opcoes.Hora))
                {
                    try
                    {
                        var feito = await backup.FazerAsync(TiposDeBackup.Automatico, parar);
                        await Auditar(feito, parar);
                    }
                    catch (Exception e) when (e is not OperationCanceledException)
                    {
                        log.LogError(e, "O backup automático falhou; tenta de novo em 1 hora.");
                        espera = TimeSpan.FromHours(1);
                    }
                }
            }
            await Task.Delay(espera, relogio, parar);
        }
    }

    // A auditoria falhar não desfaz o backup: só fica no log.
    private async Task Auditar(BackupDto feito, CancellationToken ct)
    {
        try
        {
            using var escopo = escopos.CreateScope();
            await escopo.ServiceProvider.GetRequiredService<AuditoriaService>().RegistrarAsync(
                AcaoDaAuditoria.Backup, "backup", feito.Nome, null, new { tipo = TiposDeBackup.Automatico, feito.Tamanho }, ct);
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            log.LogWarning(e, "O backup {Nome} foi feito, mas não entrou na auditoria.", feito.Nome);
        }
    }

    /// <summary>
    /// true se o último automático é de antes do horário mais recente que já
    /// passou (hoje às <paramref name="hora"/>, ou ontem, se ainda não deu a hora).
    /// </summary>
    public static bool Precisa(DateTime? ultimo, DateTime agora, int hora)
    {
        var marco = agora.Date.AddHours(hora);
        if (agora < marco)
            marco = marco.AddDays(-1);
        return ultimo is null || ultimo < marco;
    }
}
