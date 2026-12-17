using GerentAll.Application.Empresa;
using GerentAll.Domain.Empresa;
using Microsoft.EntityFrameworkCore;

namespace GerentAll.Infrastructure.Persistence.Repositorios;

public class ModuloRepositorio(AppDbContext db) : IModuloRepositorio
{
    public Task<List<ModuloDaEmpresa>> ListarAsync(CancellationToken ct) => db.Modulos.ToListAsync(ct);

    public void Adicionar(ModuloDaEmpresa modulo) => db.Modulos.Add(modulo);

    public Task SalvarAsync(CancellationToken ct) => db.SaveChangesAsync(ct);
}
