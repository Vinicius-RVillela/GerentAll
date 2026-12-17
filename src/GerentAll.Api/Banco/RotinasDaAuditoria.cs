using GerentAll.Api.Controllers;
using GerentAll.Application.Auditoria;
using GerentAll.Domain.Auditoria;

namespace GerentAll.Api.Banco;

/// <summary>
/// Ao subir, anota na auditoria a versão em uso (uma vez por versão: assim
/// fica a atualização concluída) e a restauração que o restaurador.sh acabou
/// de fazer (o banco voltou a como estava no backup, então ela entra agora).
/// Depois, uma vez por dia, apaga o que passou de 5 anos (RN-5.4).
/// </summary>
public class RotinasDaAuditoria(
    IServiceScopeFactory escopos,
    ServicoDeBackup backup,
    TimeProvider relogio,
    ILogger<RotinasDaAuditoria> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken parar)
    {
        // Deixa a API terminar de subir (e o banco responder).
        await Task.Delay(TimeSpan.FromSeconds(30), relogio, parar);
        await Tentar("anotar a versão e a restauração", AnotarAoSubirAsync, parar);
        while (!parar.IsCancellationRequested)
        {
            await Tentar("limpar a auditoria de mais de 5 anos", async (s, ct) =>
            {
                var apagadas = await s.LimparAsync(ct);
                if (apagadas > 0)
                    log.LogInformation("Auditoria: {Apagadas} registros com mais de 5 anos apagados.", apagadas);
            }, parar);
            await Task.Delay(TimeSpan.FromDays(1), relogio, parar);
        }
    }

    private async Task AnotarAoSubirAsync(AuditoriaService auditoria, CancellationToken ct)
    {
        var versao = SistemaController.VersaoDaApi();
        await auditoria.RegistrarUmaVezAsync(AcaoDaAuditoria.VersaoEmUso, "sistema", versao, new { versao }, ct);
        if (backup.UltimaRestauracao() is { Sucesso: true, Em: { } em } restauracao)
            await auditoria.RegistrarUmaVezAsync(AcaoDaAuditoria.Restauracao, "backup", em.ToString("O"),
                new { restauracao.Backup, restauracao.Mensagem }, ct);
    }

    private async Task Tentar(string oque, Func<AuditoriaService, CancellationToken, Task> acao, CancellationToken ct)
    {
        try
        {
            using var escopo = escopos.CreateScope();
            await acao(escopo.ServiceProvider.GetRequiredService<AuditoriaService>(), ct);
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            log.LogWarning(e, "Não deu para {OQue}; tenta de novo amanhã.", oque);
        }
    }
}
