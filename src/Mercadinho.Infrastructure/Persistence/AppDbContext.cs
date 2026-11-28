using Mercadinho.Domain.Entities;
using Microsoft.EntityFrameworkCore;

namespace Mercadinho.Infrastructure.Persistence;

/// <summary>
/// Contexto do Entity Framework. As entidades (Produto, Movimentacao...)
/// entram aqui a partir da Fase 1.
/// </summary>
public class AppDbContext(DbContextOptions<AppDbContext> options) : DbContext(options)
{
    public DbSet<Fornecedor> Fornecedores => Set<Fornecedor>();
    public DbSet<Categoria> Categorias => Set<Categoria>();
    public DbSet<Produto> Produtos => Set<Produto>();
    public DbSet<Loja> Lojas => Set<Loja>();
    public DbSet<Usuario> Usuarios => Set<Usuario>();
    public DbSet<RegistroDeAcesso> RegistrosDeAcesso => Set<RegistroDeAcesso>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        // Aplica todas as classes IEntityTypeConfiguration<T> deste projeto.
        modelBuilder.ApplyConfigurationsFromAssembly(typeof(AppDbContext).Assembly);
    }
}