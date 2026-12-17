using GerentAll.Application.Terminais;
using GerentAll.Domain.Vendas;

namespace GerentAll.Api.Tests.Terminais;

/// <summary>Os terminais em memória, com o pareamento atômico (uma trava) como o UPDATE do banco.</summary>
public class TerminalRepositorioEmMemoria : ITerminalRepositorio
{
    private readonly object _trava = new();
    public List<TerminalDoPdv> Terminais { get; } = [];

    public Task AdicionarAsync(TerminalDoPdv terminal, CancellationToken ct)
    {
        lock (_trava) Terminais.Add(terminal);
        return Task.CompletedTask;
    }

    public Task<bool> CodigoEmUsoAsync(string codigoHash, CancellationToken ct)
    {
        lock (_trava) return Task.FromResult(Terminais.Any(t => t.CodigoHash == codigoHash));
    }

    public Task<TerminalDoPdv?> ParearAsync(string codigoHash, string tokenHash, DateTime agoraUtc, CancellationToken ct)
    {
        lock (_trava)
        {
            var t = Terminais.FirstOrDefault(x => x.CodigoHash == codigoHash && x.PareadoEm is null
                                                  && x.RevogadoEm is null && x.CodigoExpiraEm > agoraUtc);
            if (t is null)
                return Task.FromResult<TerminalDoPdv?>(null);
            Set(t, nameof(TerminalDoPdv.TokenHash), tokenHash);
            Set(t, nameof(TerminalDoPdv.PareadoEm), agoraUtc);
            Set(t, nameof(TerminalDoPdv.CodigoHash), null);
            Set(t, nameof(TerminalDoPdv.CodigoExpiraEm), null);
            return Task.FromResult<TerminalDoPdv?>(t);
        }
    }

    public Task<TerminalDoPdv?> PorTokenAsync(string tokenHash, CancellationToken ct)
    {
        lock (_trava)
            return Task.FromResult(Terminais.FirstOrDefault(t => t.TokenHash == tokenHash && t.PareadoEm != null && t.RevogadoEm == null));
    }

    public Task<List<TerminalDoPdv>> ListarAsync(CancellationToken ct)
    {
        lock (_trava) return Task.FromResult(Terminais.OrderByDescending(t => t.CriadoEm).ToList());
    }

    public Task<TerminalDoPdv?> BuscarAsync(Guid id, CancellationToken ct)
    {
        lock (_trava) return Task.FromResult(Terminais.FirstOrDefault(t => t.Id == id));
    }

    public Task<bool> RevogarAsync(Guid id, Guid por, DateTime agoraUtc, CancellationToken ct)
    {
        lock (_trava)
        {
            var t = Terminais.FirstOrDefault(x => x.Id == id && x.RevogadoEm is null);
            if (t is null)
                return Task.FromResult(false);
            Set(t, nameof(TerminalDoPdv.RevogadoEm), agoraUtc);
            Set(t, nameof(TerminalDoPdv.RevogadoPor), por);
            Set(t, nameof(TerminalDoPdv.CodigoHash), null);
            Set(t, nameof(TerminalDoPdv.CodigoExpiraEm), null);
            return Task.FromResult(true);
        }
    }

    private static void Set(TerminalDoPdv t, string propriedade, object? valor) =>
        typeof(TerminalDoPdv).GetProperty(propriedade)!.SetValue(t, valor);
}
