using GerentAll.Domain.Clientes;
using GerentAll.Domain.Entities;
using GerentAll.Domain.ValueObjects;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace GerentAll.Infrastructure.Persistence.Configurations;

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
        builder.Property(l => l.InscricaoEstadual).HasColumnName("inscricao_estadual").HasMaxLength(14);
        builder.Property(l => l.Cep).HasColumnName("cep").HasMaxLength(8).IsFixedLength();
        builder.Property(l => l.Logradouro).HasColumnName("logradouro").HasMaxLength(Endereco.TamanhoMaximoLogradouro);
        builder.Property(l => l.Numero).HasColumnName("numero").HasMaxLength(Endereco.TamanhoMaximoNumero);
        builder.Property(l => l.Complemento).HasColumnName("complemento").HasMaxLength(Endereco.TamanhoMaximoComplemento);
        builder.Property(l => l.Bairro).HasColumnName("bairro").HasMaxLength(Endereco.TamanhoMaximoBairro);
        builder.Property(l => l.AmbienteNfce).HasColumnName("nfce_ambiente").HasConversion<string>().HasMaxLength(12);
        builder.Property(l => l.SerieNfce).HasColumnName("nfce_serie");
        builder.Property(l => l.CscId).HasColumnName("nfce_csc_id").HasMaxLength(6);
        builder.Property(l => l.Csc).HasColumnName("nfce_csc").HasMaxLength(36);
        builder.Property(l => l.DiasAlertaValidade).HasColumnName("dias_alerta_validade");
        builder.Property(l => l.Ramo).HasColumnName("ramo").HasConversion<string>().HasMaxLength(25);
        builder.Property(l => l.ToleranciaDiferencaCaixa).HasColumnName("tolerancia_diferenca_caixa").HasPrecision(8, 2);
        builder.Property(l => l.MultaDeAtrasoPercentual).HasColumnName("multa_atraso_pct").HasPrecision(4, 2);
        builder.Property(l => l.JurosAoMesPercentual).HasColumnName("juros_mes_pct").HasPrecision(4, 2);
        builder.Property(l => l.DiasToleranciaDoFiado).HasColumnName("dias_tolerancia_fiado");
        builder.ComplexProperty(l => l.Despesas, d =>
        {
            d.Property(x => x.ImpostoPercentual).HasColumnName("imposto_venda_percentual").HasPrecision(5, 2);
            d.Property(x => x.TaxaCartaoPercentual).HasColumnName("taxa_cartao_percentual").HasPrecision(5, 2);
            d.Property(x => x.DespesasFixasPercentual).HasColumnName("despesas_fixas_percentual").HasPrecision(5, 2);
            d.Ignore(x => x.TotalPercentual);
        });
    }
}
