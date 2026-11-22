using Mercadinho.Domain.Entities;
using Mercadinho.Domain.ValueObjects;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace Mercadinho.Infrastructure.Persistence.Configurations;

public class FornecedorConfiguration : IEntityTypeConfiguration<Fornecedor>
{
    public void Configure(EntityTypeBuilder<Fornecedor> builder)
    {
        builder.ToTable("fornecedor");

        builder.HasKey(f => f.Id);

        builder.Property(f => f.Cnpj)
            .HasConversion(
                cnpj => cnpj.Valor,            // ida (gravar): pega o texto de dentro do Cnpj
                texto => Cnpj.Criar(texto))    // volta (ler): cria um Cnpj a partir do texto
            .HasColumnName("cnpj")
            .HasMaxLength(14)
            .IsRequired();

        builder.Property(f => f.RazaoSocial)
            .HasColumnName("razao_social")
            .HasMaxLength(Fornecedor.TamanhoMaximoRazaoSocial)
            .IsRequired();

        builder.Property(f => f.NomeFantasia)
            .HasColumnName("nome_fantasia")
            .HasMaxLength(Fornecedor.TamanhoMaximoNomeFantasia)
            .IsRequired();

        builder.Property(f => f.Telefone)
            .HasColumnName("telefone")
            .HasMaxLength(Fornecedor.TamanhoMaximoTelefone)
            .IsRequired();

        builder.Property(f => f.Email)
            .HasColumnName("email")
            .HasMaxLength(Fornecedor.TamanhoMaximoEmail)
            .IsRequired();
        
        builder.Property(f => f.Ativo)
            .HasColumnName("ativo")
            .IsRequired();



    }
}