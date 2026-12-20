using GerentAll.Application.Terminais;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

/// <summary>Os caixas da loja. A tabela <c>caixa</c> não tem entidade no domínio: é lida e escrita em SQL.</summary>
public class CaixaRepositorio(AppDbContext db) : ICaixaRepositorio
{
    // Aberto: tem turno sem fechamento. Terminais: computadores pareados e não revogados deste caixa.
    private const string Colunas = """
        SELECT CAST(c.id AS SIGNED) AS Id, c.nome AS Nome, CAST(c.ativo AS SIGNED) AS Ativo,
               CAST(EXISTS (SELECT 1 FROM sessao_caixa s WHERE s.caixa_id = c.id AND s.fechada_em IS NULL) AS SIGNED) AS Aberto,
               CAST((SELECT COUNT(*) FROM terminal_pdv t
                      WHERE t.caixa_id = c.id AND t.pareado_em IS NOT NULL AND t.revogado_em IS NULL) AS SIGNED) AS Terminais
          FROM caixa c
        """;

    public async Task<List<CaixaDto>> ListarAsync(CancellationToken ct)
    {
        var linhas = await db.Database.SqlQueryRaw<Linha>(Colunas + " ORDER BY c.id").ToListAsync(ct);
        return linhas.Select(Dto).ToList();
    }

    public async Task<CaixaDto?> BuscarAsync(byte id, CancellationToken ct)
    {
        var chave = (long)id;
        var linha = await db.Database.SqlQueryRaw<Linha>(Colunas + " WHERE c.id = {0}", chave).SingleOrDefaultAsync(ct);
        return linha is null ? null : Dto(linha);
    }

    public async Task<bool> NomeEmUsoAsync(string nome, byte? ignorarId, CancellationToken ct)
    {
        var ignorar = (long)(ignorarId ?? 0);
        var achou = await db.Database
            .SqlQuery<long>($"SELECT COUNT(*) AS Value FROM caixa WHERE nome = {nome} AND id <> {ignorar}")
            .SingleAsync(ct);
        return achou > 0;
    }

    public async Task<byte> CriarAsync(string nome, CancellationToken ct)
    {
        await db.Database.ExecuteSqlInterpolatedAsync($"INSERT INTO caixa (nome) VALUES ({nome})", ct);
        var id = await db.Database.SqlQuery<long>($"SELECT CAST(id AS SIGNED) AS Value FROM caixa WHERE nome = {nome}")
            .SingleAsync(ct);
        return (byte)id;
    }

    public async Task RenomearAsync(byte id, string nome, CancellationToken ct)
    {
        var chave = (long)id;
        await db.Database.ExecuteSqlInterpolatedAsync($"UPDATE caixa SET nome = {nome} WHERE id = {chave}", ct);
    }

    public async Task DefinirAtivoAsync(byte id, bool ativo, CancellationToken ct)
    {
        var chave = (long)id;
        var valor = ativo ? 1 : 0;
        await db.Database.ExecuteSqlInterpolatedAsync($"UPDATE caixa SET ativo = {valor} WHERE id = {chave}", ct);
    }

    private static CaixaDto Dto(Linha l) => new((byte)l.Id, l.Nome, l.Ativo != 0, l.Aberto != 0, (int)l.Terminais);

    private sealed class Linha
    {
        public long Id { get; set; }
        public string Nome { get; set; } = "";
        public long Ativo { get; set; }
        public long Aberto { get; set; }
        public long Terminais { get; set; }
    }
}
