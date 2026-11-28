using System.Data;
using Mercadinho.Application.Comum;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Estoque;
using Mercadinho.Domain.Notas;
using Microsoft.EntityFrameworkCore;

namespace Mercadinho.Infrastructure.Persistence;

/// <summary>
/// Contexto do Entity Framework. Antes de gravar, diz ao banco quem está
/// logado (@usuario_id): os triggers do histórico do produto usam isso.
/// </summary>
public class AppDbContext(DbContextOptions<AppDbContext> options, IUsuarioAtual? usuario = null) : DbContext(options)
{
    public DbSet<Fornecedor> Fornecedores => Set<Fornecedor>();
    public DbSet<Categoria> Categorias => Set<Categoria>();
    public DbSet<Produto> Produtos => Set<Produto>();
    public DbSet<Lote> Lotes => Set<Lote>();
    public DbSet<NotaDeEntrada> Notas => Set<NotaDeEntrada>();
    public DbSet<MovimentacaoDeEstoque> Movimentacoes => Set<MovimentacaoDeEstoque>();
    public DbSet<Loja> Lojas => Set<Loja>();
    public DbSet<Usuario> Usuarios => Set<Usuario>();
    public DbSet<RegistroDeAcesso> RegistrosDeAcesso => Set<RegistroDeAcesso>();

    internal DbSet<LinhaDoHistorico> Historico => Set<LinhaDoHistorico>();

    public override async Task<int> SaveChangesAsync(bool aceitarTudo, CancellationToken ct = default)
    {
        if (!Database.IsRelational())
            return await base.SaveChangesAsync(aceitarTudo, ct);

        // Mesma conexão para o SET e para o INSERT/UPDATE: a variável vale
        // por conexão. Sempre define (mesmo vazio) porque a conexão volta
        // para o pool e pode ter o usuário de outra requisição.
        var abriuAqui = Database.GetDbConnection().State != ConnectionState.Open;
        if (abriuAqui)
            await Database.OpenConnectionAsync(ct);
        try
        {
            var quem = new MySql.Data.MySqlClient.MySqlParameter("quem", MySql.Data.MySqlClient.MySqlDbType.VarChar)
            {
                Value = (object?)usuario?.Id?.ToString() ?? DBNull.Value,
            };
            await Database.ExecuteSqlRawAsync("SET @usuario_id = @quem", [quem], ct);
            return await base.SaveChangesAsync(aceitarTudo, ct);
        }
        finally
        {
            if (abriuAqui)
                await Database.CloseConnectionAsync();
        }
    }

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        // Aplica todas as classes IEntityTypeConfiguration<T> deste projeto.
        modelBuilder.ApplyConfigurationsFromAssembly(typeof(AppDbContext).Assembly);
    }
}