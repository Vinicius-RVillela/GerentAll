using GerentAll.Application.Auditoria;
using GerentAll.Domain.Auditoria;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

public class AuditoriaRepositorio(AppDbContext db) : IAuditoriaRepositorio
{
    // A hora e o hash vão zerados: o gatilho tg_auditoria_cadeia põe os de verdade.
    public async Task RegistrarAsync(NovoRegistroDeAuditoria r, CancellationToken ct) =>
        await db.Database.ExecuteSqlInterpolatedAsync($"""
            INSERT INTO auditoria (quando, usuario_id, origem, grupo, acao, entidade, entidade_id, antes, depois, ip,
                                   hash_anterior, hash)
            VALUES (UTC_TIMESTAMP(6), {r.UsuarioId?.ToString()}, {r.Origem}, {r.Grupo}, {r.Acao}, {r.Entidade},
                    {r.EntidadeId}, {r.Antes}, {r.Depois}, {r.Ip}, REPEAT('0', 64), REPEAT('0', 64))
            """, ct);

    public Task<bool> ExisteAsync(string acao, string entidadeId, CancellationToken ct) =>
        db.Auditoria.AnyAsync(a => a.Acao == acao && a.EntidadeId == entidadeId, ct);

    public async Task<(IReadOnlyList<RegistroDeAuditoria> Itens, int Total)> BuscarAsync(FiltroDaAuditoria f, CancellationToken ct)
    {
        var consulta = db.Auditoria.AsNoTracking();
        if (f.DeUtc is { } de)
            consulta = consulta.Where(a => a.Quando >= de);
        if (f.AteUtc is { } ate)
            consulta = consulta.Where(a => a.Quando < ate);
        if (f.UsuarioId is { } usuario)
            consulta = consulta.Where(a => a.UsuarioId == usuario);
        if (f.Grupo is { } grupo)
            consulta = consulta.Where(a => a.Grupo == grupo);
        if (f.Texto is { } texto)
        {
            // ! escapa o % e o _ digitados: "10%" procura "10%" mesmo. Não é a
            // barra: o provedor escreve ESCAPE '\' e no MariaDB ela escapa a aspa.
            var padrao = "%" + texto.Replace("!", "!!").Replace("%", "!%").Replace("_", "!_") + "%";
            var acoes = f.AcoesPelaDescricao;
            consulta = consulta.Where(a => acoes.Contains(a.Acao)
                || EF.Functions.Like(a.Acao, padrao, "!")
                || EF.Functions.Like(a.EntidadeId!, padrao, "!")
                || EF.Functions.Like(a.Antes!, padrao, "!")
                || EF.Functions.Like(a.Depois!, padrao, "!"));
        }
        var total = await consulta.CountAsync(ct);
        var itens = await consulta.OrderByDescending(a => a.Id).Skip(f.Pular).Take(f.Tamanho).ToListAsync(ct);
        return (itens, total);
    }

    public IAsyncEnumerable<RegistroDeAuditoria> EmOrdemAsync(CancellationToken ct) =>
        db.Auditoria.AsNoTracking().OrderBy(a => a.Id).AsAsyncEnumerable();

    public Task<string?> UltimoHashDaCadeiaAsync(CancellationToken ct) =>
        db.Database.SqlQuery<string>($"SELECT ultimo_hash AS Value FROM auditoria_cadeia WHERE id = 1")
            .FirstOrDefaultAsync(ct);

    public async Task<(int Quantas, string? UltimoHash)> AntesDeAsync(DateTime limiteUtc, CancellationToken ct)
    {
        var antigas = db.Auditoria.AsNoTracking().Where(a => a.Quando < limiteUtc);
        var quantas = await antigas.CountAsync(ct);
        var ultimo = quantas == 0 ? null
            : await antigas.OrderByDescending(a => a.Id).Select(a => a.Hash).FirstOrDefaultAsync(ct);
        return (quantas, ultimo);
    }

    public Task<int> ApagarAntesDeAsync(DateTime limiteUtc, CancellationToken ct) =>
        db.Database.ExecuteSqlInterpolatedAsync($"DELETE FROM auditoria WHERE quando < {limiteUtc} ORDER BY id", ct);

    public async Task<Dictionary<Guid, string>> NomesAsync(IReadOnlyCollection<Guid> ids, CancellationToken ct)
    {
        var nomes = await db.Usuarios.AsNoTracking().Where(u => ids.Contains(u.Id)).ToDictionaryAsync(u => u.Id, u => u.Nome, ct);
        foreach (var c in await db.Clientes.AsNoTracking().Where(c => ids.Contains(c.Id)).Select(c => new { c.Id, c.Nome }).ToListAsync(ct))
            nomes.TryAdd(c.Id, c.Nome);
        foreach (var p in await db.Produtos.AsNoTracking().Where(p => ids.Contains(p.Id)).Select(p => new { p.Id, p.Nome }).ToListAsync(ct))
            nomes.TryAdd(p.Id, p.Nome);
        foreach (var t in await db.Terminais.AsNoTracking().Where(t => ids.Contains(t.Id)).Select(t => new { t.Id, t.Nome }).ToListAsync(ct))
            nomes.TryAdd(t.Id, t.Nome);
        return nomes;
    }
}
