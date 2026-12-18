using GerentAll.Domain.Clientes;
using GerentAll.Domain.ValueObjects;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace GerentAll.Infrastructure.Persistence.Configurations;

public class ClienteConfiguration : IEntityTypeConfiguration<Cliente>
{
    public void Configure(EntityTypeBuilder<Cliente> builder)
    {
        builder.ToTable("cliente");
        builder.HasKey(c => c.Id);
        builder.Property(c => c.Id).HasColumnName("id");

        builder.Property(c => c.Codigo)
            .HasConversion(codigo => codigo.Valor, texto => LerCodigo(texto))
            .HasColumnName("codigo")
            .HasMaxLength(CodigoDeCliente.Tamanho)
            .IsFixedLength()
            .IsRequired();

        builder.Property(c => c.Nome).HasColumnName("nome").HasMaxLength(Cliente.TamanhoMaximoNome).IsRequired();

        builder.Property(c => c.Cpf)
            .HasConversion(cpf => cpf!.Value.Valor, texto => LerCpf(texto))
            .HasColumnName("cpf")
            .HasMaxLength(11);

        // O endereço fica nas colunas da própria tabela cliente.
        builder.ComplexProperty(c => c.Endereco, e =>
        {
            e.Property(x => x.Cep).HasColumnName("cep").HasMaxLength(8).IsFixedLength().IsRequired();
            e.Property(x => x.Logradouro).HasColumnName("logradouro").HasMaxLength(Endereco.TamanhoMaximoLogradouro).IsRequired();
            e.Property(x => x.Numero).HasColumnName("numero").HasMaxLength(Endereco.TamanhoMaximoNumero).IsRequired();
            e.Property(x => x.Complemento).HasColumnName("complemento").HasMaxLength(Endereco.TamanhoMaximoComplemento);
            e.Property(x => x.Bairro).HasColumnName("bairro").HasMaxLength(Endereco.TamanhoMaximoBairro).IsRequired();
            e.Property(x => x.Municipio).HasColumnName("municipio").HasMaxLength(Endereco.TamanhoMaximoMunicipio).IsRequired();
            e.Property(x => x.Uf).HasColumnName("uf").HasMaxLength(2).IsFixedLength().IsRequired();
            e.Ignore(x => x.CepFormatado);
        });

        builder.Property(c => c.Bloqueado).HasColumnName("bloqueado").IsRequired();
        builder.Property(c => c.MotivoBloqueio).HasColumnName("motivo_bloqueio").HasMaxLength(Cliente.TamanhoMaximoMotivoBloqueio);
        builder.Property(c => c.DescontoPercentual).HasColumnName("desconto_percentual").HasPrecision(5, 2);
        builder.Property(c => c.CriadoEm).HasColumnName("criado_em").HasConversion(Datas.Utc);
        builder.Property(c => c.FiadoLiberado).HasColumnName("fiado_liberado").IsRequired();
        builder.Property(c => c.LimiteDeCredito).HasColumnName("limite_credito").HasPrecision(12, 2);
        builder.Property(c => c.PrazoDias).HasColumnName("prazo_dias");
        builder.Property(c => c.FiadoSuspensoEm).HasColumnName("fiado_suspenso_em").HasConversion(Datas.UtcOpcional);
    }

    // Valor inválido gravado na tabela é dado corrompido (erro do servidor, 500), não erro de quem chamou.
    private static CodigoDeCliente LerCodigo(string texto) =>
        CodigoDeCliente.TentarCriar(texto, out var codigo)
            ? codigo
            : throw new InvalidOperationException($"Código inválido gravado na tabela cliente: '{texto}'.");

    private static Cpf LerCpf(string texto) =>
        Cpf.TentarCriar(texto, out var cpf)
            ? cpf
            : throw new InvalidOperationException($"CPF inválido gravado na tabela cliente: '{texto}'.");
}
