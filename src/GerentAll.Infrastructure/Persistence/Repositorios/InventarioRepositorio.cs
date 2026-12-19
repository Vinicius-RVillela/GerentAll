using GerentAll.Application.Estoque;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Estoque;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

public class InventarioRepositorio(AppDbContext db) : IInventarioRepositorio
{
    public Task<Inventario?> AbertoAsync(CancellationToken ct) =>
        db.Inventarios.FirstOrDefaultAsync(i => i.Situacao == SituacaoDoInventario.Aberto, ct);

    public Task<int?> NumeroDoAbertoComProdutoAsync(Guid produtoId, CancellationToken ct) =>
        db.Inventarios.AsNoTracking()
            .Where(i => i.Situacao == SituacaoDoInventario.Aberto && i.Itens.Any(x => x.ProdutoId == produtoId))
            .Select(i => (int?)i.Numero).FirstOrDefaultAsync(ct);

    public Task<List<Inventario>> UltimosAsync(int limite, CancellationToken ct) =>
        db.Inventarios.AsNoTracking().Include(i => i.Itens).OrderByDescending(i => i.Numero).Take(limite).ToListAsync(ct);

    public Task<Inventario?> BuscarAsync(Guid id, CancellationToken ct) =>
        db.Inventarios.Include(i => i.Itens).FirstOrDefaultAsync(i => i.Id == id, ct);

    public Task<List<Produto>> ProdutosAsync(IReadOnlyCollection<Guid> ids, CancellationToken ct) =>
        db.Produtos.AsNoTracking().Where(p => ids.Contains(p.Id)).ToListAsync(ct);

    public async Task<Dictionary<Guid, string>> NomesDosUsuariosAsync(IReadOnlyCollection<Guid> ids, CancellationToken ct) =>
        await db.Usuarios.AsNoTracking().Where(u => ids.Contains(u.Id)).ToDictionaryAsync(u => u.Id, u => u.Nome, ct);

    public async Task<T> ComInventarioTravadoAsync<T>(Guid id, Func<Inventario?, Task<T>> acao, CancellationToken ct)
    {
        if (!db.Database.IsRelational())
            return await acao(await BuscarAsync(id, ct));
        await using var transacao = await db.Database.BeginTransactionAsync(ct);
        // UUID como texto, como no resto do repositório. Sempre nesta ordem (inventário, depois os
        // produtos pelo id) para que dois travamentos juntos não se prendam um ao outro.
        var chave = id.ToString();
        await db.Database.ExecuteSqlInterpolatedAsync($"SELECT id FROM inventario WHERE id = {chave} FOR UPDATE", ct);
        await db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT id FROM produto WHERE id IN (SELECT produto_id FROM item_inventario WHERE inventario_id = {chave}) ORDER BY id FOR UPDATE", ct);
        // Lê DEPOIS de travar: quem chegou primeiro já pode ter encerrado.
        var inventario = await db.Inventarios.Include(i => i.Itens).FirstOrDefaultAsync(i => i.Id == id, ct);
        var resultado = await acao(inventario);
        await transacao.CommitAsync(ct);
        return resultado;
    }

    public void Adicionar(Inventario inventario) => db.Inventarios.Add(inventario);

    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}
