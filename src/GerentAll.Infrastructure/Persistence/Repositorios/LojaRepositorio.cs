using GerentAll.Application.Lojas;
using GerentAll.Domain.Entities;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

public class LojaRepositorio(AppDbContext db) : ILojaRepositorio
{
    public Task<Loja?> BuscarAsync(CancellationToken ct) =>
        db.Lojas.FirstOrDefaultAsync(l => l.Id == Loja.IdUnico, ct);

    public void Adicionar(Loja loja) => db.Lojas.Add(loja);

    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}
