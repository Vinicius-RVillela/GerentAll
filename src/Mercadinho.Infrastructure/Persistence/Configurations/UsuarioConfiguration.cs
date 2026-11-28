using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Microsoft.EntityFrameworkCore.Storage.ValueConversion;

namespace Mercadinho.Infrastructure.Persistence.Configurations;

public class UsuarioConfiguration : IEntityTypeConfiguration<Usuario>
{
    // O banco guarda UTC; ao ler, marca o DateTime como UTC.
    internal static readonly ValueConverter<DateTime, DateTime> Utc =
        new(v => v, v => DateTime.SpecifyKind(v, DateTimeKind.Utc));

    internal static readonly ValueConverter<DateTime?, DateTime?> UtcOpcional =
        new(v => v, v => v.HasValue ? DateTime.SpecifyKind(v.Value, DateTimeKind.Utc) : v);

    public void Configure(EntityTypeBuilder<Usuario> builder)
    {
        builder.ToTable("usuario");
        builder.HasKey(u => u.Id);

        builder.Property(u => u.Id).HasColumnName("id");
        builder.Property(u => u.Nome).HasColumnName("nome")
            .HasMaxLength(Usuario.TamanhoMaximoNome).IsRequired();
        builder.Property(u => u.Email).HasColumnName("email")
            .HasMaxLength(Usuario.TamanhoMaximoEmail).IsRequired();
        builder.Property(u => u.SenhaHash).HasColumnName("senha_hash")
            .HasMaxLength(Usuario.TamanhoMaximoHash).IsRequired();
        builder.Property(u => u.Perfil).HasColumnName("perfil_id")
            .HasConversion(p => (byte)p, v => (Perfil)v);
        builder.Property(u => u.Ativo).HasColumnName("ativo");
        builder.Property(u => u.CriadoEm).HasColumnName("criado_em").HasConversion(Utc);
        builder.Property(u => u.UltimoAcessoEm).HasColumnName("ultimo_acesso_em")
            .HasConversion(UtcOpcional);
        builder.Property(u => u.TentativasFalhas).HasColumnName("tentativas_falhas")
            .HasConversion(t => (byte)t, v => v);
        builder.Property(u => u.BloqueadoAte).HasColumnName("bloqueado_ate")
            .HasConversion(UtcOpcional);
        builder.Property(u => u.CarimboSeguranca).HasColumnName("carimbo_seguranca");
    }
}

public class RegistroDeAcessoConfiguration : IEntityTypeConfiguration<RegistroDeAcesso>
{
    public void Configure(EntityTypeBuilder<RegistroDeAcesso> builder)
    {
        builder.ToTable("log_acesso");
        builder.HasKey(r => r.Id);

        builder.Property(r => r.Id).HasColumnName("id").ValueGeneratedOnAdd();
        builder.Property(r => r.LoginInformado).HasColumnName("email_informado")
            .HasMaxLength(RegistroDeAcesso.TamanhoMaximoLogin).IsRequired();
        builder.Property(r => r.UsuarioId).HasColumnName("usuario_id");
        builder.Property(r => r.Sucesso).HasColumnName("sucesso");
        builder.Property(r => r.Ip).HasColumnName("ip").HasMaxLength(RegistroDeAcesso.TamanhoMaximoIp);
        builder.Property(r => r.OcorridoEm).HasColumnName("ocorrido_em")
            .HasConversion(UsuarioConfiguration.Utc);
    }
}
