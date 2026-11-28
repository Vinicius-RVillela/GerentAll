using Mercadinho.Domain.Entities;
using Mercadinho.Domain.ValueObjects;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace Mercadinho.Infrastructure.Persistence.Configurations;

public class FornecedorConfiguration : IEntityTypeConfiguration<Fornecedor>
{
    public void Configure(EntityTypeBuilder<Fornecedor> builder)
    {
        builder.ToTable("fornecedor");

        builder.HasKey(f => f.Id);

        // AUTO_INCREMENT no banco: o EF não manda e lê de volta depois do INSERT.
        var codigo = builder.Property(f => f.Codigo).HasColumnName("codigo").ValueGeneratedOnAdd();
        codigo.Metadata.SetAfterSaveBehavior(PropertySaveBehavior.Ignore);

        builder.Property(f => f.Tipo)
            .HasColumnName("tipo")
            .HasConversion<string>()
            .HasMaxLength(20)
            .IsRequired();

        // Empresa e MEI têm CNPJ; pessoa física tem CPF. A tabela confere isso num CHECK.
        builder.Property(f => f.Cnpj)
            .HasConversion(
                cnpj => cnpj!.Value.Valor,
                texto => LerCnpj(texto))
            .HasColumnName("cnpj")
            .HasMaxLength(14);

        builder.Property(f => f.Cpf)
            .HasConversion(
                cpf => cpf!.Value.Valor,
                texto => LerCpf(texto))
            .HasColumnName("cpf")
            .HasMaxLength(11);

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

        builder.Property(f => f.Situacao)
            .HasColumnName("situacao_cadastral")
            .HasConversion<string>()
            .HasMaxLength(10);

        // O provedor da Oracle lê DATE como DateTime; não conhece DateOnly.
        builder.Property(f => f.SituacaoConsultadaEm)
            .HasColumnName("situacao_consultada_em")
            .HasColumnType("date")
            .HasConversion(
                data => data!.Value.ToDateTime(TimeOnly.MinValue),
                dataHora => DateOnly.FromDateTime(dataHora));

        // Os dados fiscais ficam nas colunas da própria tabela fornecedor.
        builder.ComplexProperty(f => f.Fiscal, fiscal =>
        {
            fiscal.Property(d => d.Regime).HasColumnName("regime").HasConversion<string>().HasMaxLength(20);
            fiscal.Property(d => d.ContribuinteIcms).HasColumnName("contribuinte_icms").HasConversion<byte?>();
            fiscal.Property(d => d.InscricaoEstadual).HasColumnName("inscricao_estadual").HasMaxLength(14);
            fiscal.Property(d => d.InscricaoMunicipal).HasColumnName("inscricao_municipal").HasMaxLength(20);
            fiscal.Property(d => d.Uf).HasColumnName("uf").HasMaxLength(2).IsFixedLength();
            fiscal.Property(d => d.Municipio).HasColumnName("municipio").HasMaxLength(60);
            fiscal.Property(d => d.CodigoMunicipio).HasColumnName("codigo_municipio").HasMaxLength(7).IsFixedLength();
            fiscal.Property(d => d.Fornecimento).HasColumnName("fornecimento").HasConversion<string>().HasMaxLength(12).IsRequired();
            fiscal.Property(d => d.AliquotaCreditoIcms).HasColumnName("aliquota_credito_icms").HasPrecision(5, 2);
            fiscal.Property(d => d.IbsCbsRegimeRegular).HasColumnName("ibs_cbs_regime_regular").IsRequired();
            fiscal.Property(d => d.CodigoServico).HasColumnName("codigo_servico").HasMaxLength(5);
            fiscal.Property(d => d.AliquotaIss).HasColumnName("aliquota_iss").HasPrecision(5, 2);
            fiscal.Property(d => d.RetemIr).HasColumnName("retem_ir").IsRequired();
            fiscal.Property(d => d.RetemCsrf).HasColumnName("retem_csrf").IsRequired();
            fiscal.Property(d => d.RetemInss).HasColumnName("retem_inss").IsRequired();
        });

        builder.Ignore(f => f.Documento);
        builder.Ignore(f => f.DocumentoFormatado);
    }

    // Documento inválido gravado no banco é dado corrompido (erro do servidor),
    // não erro de quem chamou a API: por isso InvalidOperationException
    // (vira 500) em vez da ArgumentException do domínio (que vira 400).
    private static Cnpj LerCnpj(string texto) =>
        Cnpj.TentarCriar(texto, out var cnpj)
            ? cnpj
            : throw new InvalidOperationException($"CNPJ inválido gravado na tabela fornecedor: '{texto}'.");

    private static Cpf LerCpf(string texto) =>
        Cpf.TentarCriar(texto, out var cpf)
            ? cpf
            : throw new InvalidOperationException($"CPF inválido gravado na tabela fornecedor: '{texto}'.");
}
