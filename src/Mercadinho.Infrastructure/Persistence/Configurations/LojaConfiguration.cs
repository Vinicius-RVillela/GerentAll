using Mercadinho.Domain.Entities;
using Mercadinho.Domain.ValueObjects;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace Mercadinho.Infrastructure.Persistence.Configurations;

/// <summary>
/// Mapeia só parte da loja_config: as outras colunas (telefone, prazos
/// dos alertas...) ficam com o valor padrão da tabela.
/// </summary>
public class LojaConfiguration : IEntityTypeConfiguration<Loja>
{
    public void Configure(EntityTypeBuilder<Loja> builder)
    {
        builder.ToTable("loja_config");
        builder.HasKey(l => l.Id);
        builder.Property(l => l.Id).HasColumnName("id").ValueGeneratedNever();
        builder.Property(l => l.Nome).HasColumnName("nome_loja").HasMaxLength(Loja.TamanhoMaximoNome).IsRequired();
        builder.Property(l => l.Cnpj)
            .HasConversion(c => c!.Value.Valor, t => Cnpj.Criar(t))
            .HasColumnName("cnpj")
            .HasMaxLength(14);
        builder.Property(l => l.Uf).HasColumnName("uf").HasMaxLength(2).IsFixedLength();
        builder.Property(l => l.Municipio).HasColumnName("municipio").HasMaxLength(60);
        builder.Property(l => l.CodigoMunicipio).HasColumnName("codigo_municipio").HasMaxLength(7).IsFixedLength();
        builder.Property(l => l.Regime).HasColumnName("regime").HasConversion<string>().HasMaxLength(20);
        builder.Property(l => l.DiasAlertaValidade).HasColumnName("dias_alerta_validade");
        builder.ComplexProperty(l => l.Despesas, d =>
        {
            d.Property(x => x.ImpostoPercentual).HasColumnName("imposto_venda_percentual").HasPrecision(5, 2);
            d.Property(x => x.TaxaCartaoPercentual).HasColumnName("taxa_cartao_percentual").HasPrecision(5, 2);
            d.Property(x => x.DespesasFixasPercentual).HasColumnName("despesas_fixas_percentual").HasPrecision(5, 2);
            d.Ignore(x => x.TotalPercentual);
        });
    }
}
