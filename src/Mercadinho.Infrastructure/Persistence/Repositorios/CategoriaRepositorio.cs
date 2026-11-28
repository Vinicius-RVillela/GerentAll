using Mercadinho.Application.Categorias;
using Mercadinho.Domain.Entities;
using Microsoft.EntityFrameworkCore;

namespace Mercadinho.Infrastructure.Persistence.Repositorios;

public class CategoriaRepositorio(AppDbContext db) : ICategoriaRepositorio
{
    public async Task<List<Categoria>> ListarAsync(
        string? busca, bool incluirInativas, CancellationToken ct)
    {
        IQueryable<Categoria> consulta = db.Categorias;

        if (!incluirInativas)
            consulta = consulta.Where(c => c.Ativo);

        if (!string.IsNullOrWhiteSpace(busca))
        {
            var termo = busca.Trim();
            consulta = consulta.Where(c => EF.Functions.Like(c.Nome, Busca.Contendo(termo)));
        }

        return await consulta.OrderBy(c => c.Nome).ToListAsync(ct);
    }

    public Task<Categoria?> BuscarAsync(Guid id, CancellationToken ct) =>
        db.Categorias.FirstOrDefaultAsync(c => c.Id == id, ct);

    // A coluna nome usa a collation utf8mb4_unicode_ci: o próprio MariaDB
    // compara sem diferenciar maiúsculas, então "bebidas" acha "Bebidas".
    public Task<bool> NomeEmUsoAsync(string nome, Guid? ignorarId, CancellationToken ct) =>
        db.Categorias.AnyAsync(
            c => c.Nome == nome && (ignorarId == null || c.Id != ignorarId), ct);

    public void Adicionar(Categoria categoria) => db.Categorias.Add(categoria);

    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}
