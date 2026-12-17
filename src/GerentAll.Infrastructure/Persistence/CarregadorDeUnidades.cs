using GerentAll.Application.Unidades;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace GerentAll.Infrastructure.Persistence;

/// <summary>
/// Põe as unidades da empresa no catálogo ao subir e de 30 em 30 segundos.
/// Assim uma unidade criada em outra API (a reserva) chega aqui sozinha.
/// Banco fora do ar não derruba a API: tenta de novo na próxima volta.
/// </summary>
public sealed class CarregadorDeUnidades(IServiceScopeFactory escopos, ILogger<CarregadorDeUnidades> log)
    : BackgroundService
{
    public static readonly TimeSpan Intervalo = TimeSpan.FromSeconds(30);

    public override async Task StartAsync(CancellationToken ct)
    {
        await Carregar(ct);
        await base.StartAsync(ct);
    }

    protected override async Task ExecuteAsync(CancellationToken ct)
    {
        using var relogio = new PeriodicTimer(Intervalo);
        while (await relogio.WaitForNextTickAsync(ct))
            await Carregar(ct);
    }

    private async Task Carregar(CancellationToken ct)
    {
        try
        {
            using var escopo = escopos.CreateScope();
            await escopo.ServiceProvider.GetRequiredService<UnidadeService>().RecarregarCatalogoAsync(ct);
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            log.LogWarning(e, "Não deu para carregar as unidades do banco; tento de novo em {Intervalo}.", Intervalo);
        }
    }
}
