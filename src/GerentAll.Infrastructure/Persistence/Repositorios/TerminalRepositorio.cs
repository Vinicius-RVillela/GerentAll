using GerentAll.Application.Terminais;
using GerentAll.Domain.Vendas;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

public class TerminalRepositorio(AppDbContext db) : ITerminalRepositorio
{
    public async Task AdicionarAsync(TerminalDoPdv terminal, CancellationToken ct)
    {
        db.Terminais.Add(terminal);
        await db.SaveChangesAsync(ct);
    }

    public Task<bool> CodigoEmUsoAsync(string codigoHash, CancellationToken ct) =>
        db.Terminais.AsNoTracking().AnyAsync(t => t.CodigoHash == codigoHash, ct);

    public async Task<TerminalDoPdv?> ParearAsync(string codigoHash, string tokenHash, DateTime agoraUtc, CancellationToken ct)
    {
        // Uma instrução só, com todas as condições: o código vale uma vez, e dois PDVs
        // (ou duas APIs) tentando ao mesmo tempo não passam os dois. O token entra
        // no mesmo UPDATE, então não existe terminal "pareado" sem token.
        var linhas = await db.Database.ExecuteSqlInterpolatedAsync($"""
            UPDATE terminal_pdv
               SET token_hash = {tokenHash}, pareado_em = {agoraUtc}, codigo_hash = NULL, codigo_expira_em = NULL
             WHERE codigo_hash = {codigoHash} AND pareado_em IS NULL AND revogado_em IS NULL
               AND codigo_expira_em > {agoraUtc}
            """, ct);
        return linhas == 1 ? await PorTokenAsync(tokenHash, ct) : null;
    }

    public Task<TerminalDoPdv?> PorTokenAsync(string tokenHash, CancellationToken ct) =>
        db.Terminais.AsNoTracking().FirstOrDefaultAsync(
            t => t.TokenHash == tokenHash && t.PareadoEm != null && t.RevogadoEm == null, ct);

    public Task<List<TerminalDoPdv>> ListarAsync(CancellationToken ct) =>
        db.Terminais.AsNoTracking().OrderByDescending(t => t.CriadoEm).ToListAsync(ct);

    public Task<TerminalDoPdv?> BuscarAsync(Guid id, CancellationToken ct) =>
        db.Terminais.AsNoTracking().FirstOrDefaultAsync(t => t.Id == id, ct);

    public async Task<bool> RevogarAsync(Guid id, Guid por, DateTime agoraUtc, CancellationToken ct) =>
        // O código que sobrou (terminal ainda não pareado) morre junto.
        await db.Database.ExecuteSqlInterpolatedAsync($"""
            UPDATE terminal_pdv
               SET revogado_em = {agoraUtc}, revogado_por = {por.ToString()}, codigo_hash = NULL, codigo_expira_em = NULL
             WHERE id = {id.ToString()} AND revogado_em IS NULL
            """, ct) == 1;
}
