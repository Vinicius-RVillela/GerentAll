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
                texto => LerDoBanco(texto))    // volta (ler): cria um Cnpj a partir do texto
            .HasColumnName("cnpj")
            .HasMaxLength(14)
            .IsRequired();

        builder.Property(f => f.RazaoSocial)
            .HasColumnName("razao_social")
            .HasMaxLength(Fornecedor.TamanhoMaximoRazaoSocial)
            .IsRequired();

        // Opcionais: são string? no domínio e aceitam NULL na tabela.
        builder.Property(f => f.NomeFantasia)
            .HasColumnName("nome_fantasia")
            .HasMaxLength(Fornecedor.TamanhoMaximoNomeFantasia);

        builder.Property(f => f.Telefone)
            .HasColumnName("telefone")
            .HasMaxLength(Fornecedor.TamanhoMaximoTelefone);

        builder.Property(f => f.Email)
            .HasColumnName("email")
            .HasMaxLength(Fornecedor.TamanhoMaximoEmail);

        builder.Property(f => f.Ativo)
            .HasColumnName("ativo")
            .IsRequired();
    }

    // CNPJ inválido gravado no banco é dado corrompido (erro do servidor),
    // não erro de quem chamou a API: por isso InvalidOperationException
    // (vira 500) em vez da ArgumentException de Cnpj.Criar (que vira 400).
    private static Cnpj LerDoBanco(string texto) =>
        Cnpj.TentarCriar(texto, out var cnpj)
            ? cnpj
            : throw new InvalidOperationException(
                $"CNPJ inválido gravado na tabela fornecedor: '{texto}'.");
}