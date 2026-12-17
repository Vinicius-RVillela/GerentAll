using GerentAll.Domain.Empresa;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace GerentAll.Infrastructure.Persistence.Configurations;

public class ModuloConfiguration : IEntityTypeConfiguration<ModuloDaEmpresa>
{
    public void Configure(EntityTypeBuilder<ModuloDaEmpresa> builder)
    {
        builder.ToTable("modulo");
        builder.HasKey(m => m.Codigo);
        builder.Property(m => m.Codigo).HasColumnName("codigo").HasConversion<string>().HasMaxLength(20).ValueGeneratedNever();
        builder.Property(m => m.Ativo).HasColumnName("ativo");
        builder.Property(m => m.AlteradoPor).HasColumnName("alterado_por");
        builder.Property(m => m.AlteradoEm).HasColumnName("alterado_em");
    }
}
