using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace Mercadinho.Infrastructure.Persistence;

/// <summary>Uma linha de historico_produto. Quem grava são os triggers; a API só lê.</summary>
internal class LinhaDoHistorico
{
    public long Id { get; set; }
    public Guid ProdutoId { get; set; }
    public string Campo { get; set; } = "";
    public string? ValorAntigo { get; set; }
    public string? ValorNovo { get; set; }
    public Guid? UsuarioId { get; set; }
    public DateTime AlteradoEm { get; set; }
}

internal class HistoricoConfiguration : IEntityTypeConfiguration<LinhaDoHistorico>
{
    public void Configure(EntityTypeBuilder<LinhaDoHistorico> builder)
    {
        builder.ToTable("historico_produto");
        builder.HasKey(h => h.Id);
        builder.Property(h => h.Id).HasColumnName("id");
        builder.Property(h => h.ProdutoId).HasColumnName("produto_id");
        builder.Property(h => h.Campo).HasColumnName("campo");
        builder.Property(h => h.ValorAntigo).HasColumnName("valor_antigo");
        builder.Property(h => h.ValorNovo).HasColumnName("valor_novo");
        builder.Property(h => h.UsuarioId).HasColumnName("usuario_id");
        builder.Property(h => h.AlteradoEm).HasColumnName("alterado_em").HasConversion(Configurations.Datas.Utc);
    }
}
