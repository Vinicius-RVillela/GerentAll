using GerentAll.Domain.Clientes;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Financeiro;
using GerentAll.Domain.Vendas;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace GerentAll.Infrastructure.Persistence.Configurations;

public class ContaAReceberConfiguration : IEntityTypeConfiguration<ContaAReceber>
{
    private static readonly Dictionary<OrigemDaContaAReceber, string> Origens = new()
    {
        [OrigemDaContaAReceber.VendaFiado] = "VENDA_FIADO",
        [OrigemDaContaAReceber.Manual] = "MANUAL",
    };

    private static readonly Dictionary<SituacaoDaContaAReceber, string> Situacoes = new()
    {
        [SituacaoDaContaAReceber.Aberta] = "ABERTA",
        [SituacaoDaContaAReceber.Parcial] = "PARCIAL",
        [SituacaoDaContaAReceber.Paga] = "PAGA",
        [SituacaoDaContaAReceber.Cancelada] = "CANCELADA",
    };

    public void Configure(EntityTypeBuilder<ContaAReceber> builder)
    {
        builder.ToTable("conta_receber");
        builder.HasKey(c => c.Id);
        builder.Property(c => c.Id).HasColumnName("id");
        builder.Property(c => c.Numero).HasColumnName("numero").ValueGeneratedOnAdd();
        builder.Property(c => c.ClienteId).HasColumnName("cliente_id");
        builder.HasOne<Cliente>().WithMany().HasForeignKey(c => c.ClienteId);
        builder.Property(c => c.Origem).HasColumnName("origem").HasConversion(
            o => Origens[o], t => Origens.First(p => p.Value == t).Key);
        builder.Property(c => c.VendaId).HasColumnName("venda_id");
        builder.HasOne<Venda>().WithMany().HasForeignKey(c => c.VendaId);
        builder.Property(c => c.Descricao).HasColumnName("descricao").HasMaxLength(ContaAReceber.TamanhoMaximoDescricao).IsRequired();
        builder.Property(c => c.Valor).HasColumnName("valor").HasPrecision(12, 2);
        builder.Property(c => c.ValorDevolvido).HasColumnName("valor_devolvido").HasPrecision(12, 2);
        builder.Property(c => c.Vencimento).HasColumnName("vencimento").HasColumnType("date").HasConversion(Datas.Converter);
        builder.Property(c => c.Situacao).HasColumnName("situacao").HasConversion(
            s => Situacoes[s], t => Situacoes.First(p => p.Value == t).Key);
        builder.Property(c => c.AutorizadoPor).HasColumnName("autorizado_por");
        builder.HasOne<Usuario>().WithMany().HasForeignKey(c => c.AutorizadoPor);
        builder.Property(c => c.CriadaPor).HasColumnName("criada_por");
        builder.HasOne<Usuario>().WithMany().HasForeignKey(c => c.CriadaPor);
        builder.Property(c => c.CriadaEm).HasColumnName("criada_em").HasConversion(Datas.Utc);
        builder.Ignore(c => c.Abatido);
        builder.Ignore(c => c.Saldo);
        builder.HasMany(c => c.Recebimentos).WithOne().HasForeignKey(r => r.ContaId);
        builder.Navigation(c => c.Recebimentos).HasField("_recebimentos").UsePropertyAccessMode(PropertyAccessMode.Field);
    }
}

public class RecebimentoConfiguration : IEntityTypeConfiguration<Recebimento>
{
    private static readonly Dictionary<FormaDeRecebimento, string> Formas = new()
    {
        [FormaDeRecebimento.Dinheiro] = "DINHEIRO",
        [FormaDeRecebimento.Pix] = "PIX",
        [FormaDeRecebimento.Debito] = "DEBITO",
        [FormaDeRecebimento.Credito] = "CREDITO",
    };

    public void Configure(EntityTypeBuilder<Recebimento> builder)
    {
        builder.ToTable("recebimento");
        builder.HasKey(r => r.Id);
        // O Id nasce no C# (Guid). Sem ValueGeneratedNever o EF acha que a chave é gerada pelo banco e, para um
        // recebimento novo numa conta já carregada, faz UPDATE (0 linhas) em vez de INSERT: erro 500 ao receber.
        builder.Property(r => r.Id).HasColumnName("id").ValueGeneratedNever();
        builder.Property(r => r.ContaId).HasColumnName("conta_id");
        builder.Property(r => r.ValorPrincipal).HasColumnName("valor_principal").HasPrecision(12, 2);
        builder.Property(r => r.Multa).HasColumnName("multa").HasPrecision(12, 2);
        builder.Property(r => r.Juros).HasColumnName("juros").HasPrecision(12, 2);
        builder.Property(r => r.Desconto).HasColumnName("desconto").HasPrecision(12, 2);
        builder.Property(r => r.Forma).HasColumnName("forma").HasConversion(
            f => Formas[f], t => Formas.First(p => p.Value == t).Key);
        builder.Property(r => r.SessaoDeCaixaId).HasColumnName("sessao_caixa_id");
        builder.HasOne<SessaoDeCaixa>().WithMany().HasForeignKey(r => r.SessaoDeCaixaId);
        builder.Property(r => r.RecebidoPor).HasColumnName("recebido_por");
        builder.HasOne<Usuario>().WithMany().HasForeignKey(r => r.RecebidoPor);
        builder.Property(r => r.RecebidoEm).HasColumnName("recebido_em").HasConversion(Datas.Utc);
        builder.Property(r => r.EstornadoEm).HasColumnName("estornado_em").HasConversion(Datas.UtcOpcional);
        builder.Property(r => r.EstornadoPor).HasColumnName("estornado_por");
        builder.HasOne<Usuario>().WithMany().HasForeignKey(r => r.EstornadoPor);
        builder.Property(r => r.MotivoDoEstorno).HasColumnName("motivo_estorno").HasMaxLength(Recebimento.TamanhoMaximoMotivoDoEstorno);
        builder.Ignore(r => r.TotalCobrado);
    }
}
