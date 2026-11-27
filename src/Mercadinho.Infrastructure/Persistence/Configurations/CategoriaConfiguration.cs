using Mercadinho.Domain.Entities;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace Mercadinho.Infrastructure.Persistence.Configurations;

public class CategoriaConfiguration : IEntityTypeConfiguration<Categoria>
{
    public void Configure(EntityTypeBuilder<Categoria> builder)
    {
        builder.ToTable("categoria");

        builder.HasKey(c => c.Id);

        builder.Property(c => c.Nome)
            .HasColumnName("nome")
            .HasMaxLength(Categoria.TamanhoMaximoNome)
            .IsRequired();

        builder.Property(c => c.Ativo)
            .HasColumnName("ativo")
            .IsRequired();
    }
}
