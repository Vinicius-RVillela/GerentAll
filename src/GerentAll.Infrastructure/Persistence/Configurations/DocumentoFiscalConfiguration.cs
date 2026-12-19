using GerentAll.Domain.Enums;
using GerentAll.Domain.Fiscal;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace GerentAll.Infrastructure.Persistence.Configurations;

public class DocumentoFiscalConfiguration : IEntityTypeConfiguration<DocumentoFiscal>
{
    public void Configure(EntityTypeBuilder<DocumentoFiscal> builder)
    {
        builder.ToTable("documento_fiscal");
        builder.HasKey(d => d.Id);
        builder.Property(d => d.Id).HasColumnName("id");
        builder.Property(d => d.VendaId).HasColumnName("venda_id");
        builder.Property(d => d.NumeroDaVenda).HasColumnName("venda_numero");
        builder.Property(d => d.Situacao).HasColumnName("situacao").HasConversion<string>().HasMaxLength(12);
        builder.Property(d => d.Ambiente).HasColumnName("ambiente").HasConversion<string>().HasMaxLength(12);
        builder.Property(d => d.Serie).HasColumnName("serie");
        builder.Property(d => d.Numero).HasColumnName("numero");
        builder.Property(d => d.Chave).HasColumnName("chave").HasMaxLength(44).IsFixedLength();
        builder.Property(d => d.Protocolo).HasColumnName("protocolo").HasMaxLength(DocumentoFiscal.TamanhoDoProtocolo);
        builder.Property(d => d.Mensagem).HasColumnName("mensagem").HasMaxLength(DocumentoFiscal.TamanhoMaximoDaMensagem);
        builder.Property(d => d.CpfDoConsumidor).HasColumnName("cpf_consumidor").HasMaxLength(11).IsFixedLength();
        builder.Property(d => d.Tentativas).HasColumnName("tentativas");
        builder.Property(d => d.CriadoEm).HasColumnName("criado_em").HasConversion(Datas.Utc);
        builder.Property(d => d.AtualizadoEm).HasColumnName("atualizado_em").HasConversion(Datas.UtcOpcional);
        builder.Property(d => d.AutorizadoEm).HasColumnName("autorizado_em").HasConversion(Datas.UtcOpcional);
        builder.Property(d => d.CanceladoEm).HasColumnName("cancelado_em").HasConversion(Datas.UtcOpcional);
    }
}
