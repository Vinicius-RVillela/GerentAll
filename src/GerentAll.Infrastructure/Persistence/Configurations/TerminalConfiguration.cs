using GerentAll.Domain.Entities;
using GerentAll.Domain.Vendas;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace GerentAll.Infrastructure.Persistence.Configurations;

/// <summary>Terminais do PDV. O pareamento e a revogação são UPDATEs atômicos do repositório (SQL).</summary>
public class TerminalDoPdvConfiguration : IEntityTypeConfiguration<TerminalDoPdv>
{
    public void Configure(EntityTypeBuilder<TerminalDoPdv> builder)
    {
        builder.ToTable("terminal_pdv");
        builder.HasKey(t => t.Id);
        builder.Property(t => t.Id).HasColumnName("id");
        builder.Property(t => t.Nome).HasColumnName("nome").HasMaxLength(TerminalDoPdv.TamanhoMaximoDoNome).IsRequired();
        builder.Property(t => t.CaixaId).HasColumnName("caixa_id");
        builder.Property(t => t.CodigoHash).HasColumnName("codigo_hash").HasMaxLength(64).IsFixedLength();
        builder.Property(t => t.CodigoExpiraEm).HasColumnName("codigo_expira_em").HasConversion(Datas.UtcOpcional);
        builder.Property(t => t.TokenHash).HasColumnName("token_hash").HasMaxLength(64).IsFixedLength();
        builder.Property(t => t.CriadoPor).HasColumnName("criado_por");
        builder.HasOne<Usuario>().WithMany().HasForeignKey(t => t.CriadoPor);
        builder.Property(t => t.CriadoEm).HasColumnName("criado_em").HasConversion(Datas.Utc);
        builder.Property(t => t.PareadoEm).HasColumnName("pareado_em").HasConversion(Datas.UtcOpcional);
        builder.Property(t => t.RevogadoEm).HasColumnName("revogado_em").HasConversion(Datas.UtcOpcional);
        builder.Property(t => t.RevogadoPor).HasColumnName("revogado_por");
        builder.HasOne<Usuario>().WithMany().HasForeignKey(t => t.RevogadoPor);
    }
}
