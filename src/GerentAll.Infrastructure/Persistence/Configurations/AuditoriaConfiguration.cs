using GerentAll.Domain.Auditoria;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace GerentAll.Infrastructure.Persistence.Configurations;

/// <summary>Tabela auditoria: só leitura pelo EF; quem grava é o AuditoriaRepositorio (SQL) e os gatilhos.</summary>
public class AuditoriaConfiguration : IEntityTypeConfiguration<RegistroDeAuditoria>
{
    public void Configure(EntityTypeBuilder<RegistroDeAuditoria> builder)
    {
        builder.ToTable("auditoria");
        builder.HasKey(a => a.Id);
        builder.Property(a => a.Id).HasColumnName("id");
        builder.Property(a => a.Quando).HasColumnName("quando").HasConversion(Datas.Utc);
        builder.Property(a => a.UsuarioId).HasColumnName("usuario_id");
        builder.Property(a => a.Origem).HasColumnName("origem").HasMaxLength(13).IsRequired();
        builder.Property(a => a.Grupo).HasColumnName("grupo").HasMaxLength(10).IsRequired();
        builder.Property(a => a.Acao).HasColumnName("acao").HasMaxLength(30).IsRequired();
        builder.Property(a => a.Entidade).HasColumnName("entidade").HasMaxLength(20).IsRequired();
        builder.Property(a => a.EntidadeId)
        .HasColumnName("entidade_id")
        .HasMaxLength(RegistroDeAuditoria.TamanhoMaximoEntidadeId);
        builder.Property(a => a.Antes).HasColumnName("antes");
        builder.Property(a => a.Depois).HasColumnName("depois");
        builder.Property(a => a.Ip).HasColumnName("ip").HasMaxLength(45);
        builder.Property(a => a.HashAnterior).HasColumnName("hash_anterior").HasMaxLength(64).IsFixedLength().IsRequired();
        builder.Property(a => a.Hash).HasColumnName("hash").HasMaxLength(64).IsFixedLength().IsRequired();
    }
}
