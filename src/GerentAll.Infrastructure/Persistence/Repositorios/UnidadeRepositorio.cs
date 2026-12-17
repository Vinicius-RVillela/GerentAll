using GerentAll.Application.Unidades;
using GerentAll.Domain.Enums;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

/// <summary>
/// A unidade não é entidade do EF (o produto guarda só o id e o catálogo
/// converte): aqui é SQL direto na tabela unidade.
/// </summary>
public class UnidadeRepositorio(AppDbContext db) : IUnidadeRepositorio
{
    public async Task<List<Unidade>> ListarAsync(CancellationToken ct)
    {
        var linhas = await db.Database.SqlQuery<Linha>($"""
            SELECT CAST(id AS SIGNED) AS Id, sigla AS Sigla, descricao AS Nome,
                   CAST(casas_decimais AS SIGNED) AS Casas, ativa AS Ativa
            FROM unidade ORDER BY id
            """).ToListAsync(ct);
        return [.. linhas.Select(l => new Unidade((byte)l.Id, l.Sigla, l.Nome, (byte)l.Casas, l.Ativa))];
    }

    public async Task<Dictionary<byte, int>> ProdutosPorUnidadeAsync(CancellationToken ct) =>
        (await db.Database.SqlQuery<Uso>($"""
            SELECT CAST(unidade_id AS SIGNED) AS Id, CAST(COUNT(*) AS SIGNED) AS Produtos
            FROM produto GROUP BY unidade_id
            """).ToListAsync(ct))
        .ToDictionary(u => (byte)u.Id, u => (int)u.Produtos);

    public Task AdicionarAsync(Unidade u, CancellationToken ct) =>
        db.Database.ExecuteSqlInterpolatedAsync($"""
            INSERT INTO unidade (id, sigla, descricao, aceita_fracao, casas_decimais, ativa)
            VALUES ({u.Id}, {u.Sigla}, {u.Nome}, {u.AceitaFracao}, {u.CasasDecimais}, {u.Ativa})
            """, ct);

    public Task AtualizarAsync(Unidade u, CancellationToken ct) =>
        db.Database.ExecuteSqlInterpolatedAsync($"""
            UPDATE unidade SET descricao = {u.Nome}, aceita_fracao = {u.AceitaFracao},
                   casas_decimais = {u.CasasDecimais}, ativa = {u.Ativa}
            WHERE id = {u.Id}
            """, ct);

    public Task RemoverAsync(byte id, CancellationToken ct) =>
        db.Database.ExecuteSqlInterpolatedAsync($"DELETE FROM unidade WHERE id = {id}", ct);

    private sealed record Linha(long Id, string Sigla, string Nome, long Casas, bool Ativa);
    private sealed record Uso(long Id, long Produtos);
}
