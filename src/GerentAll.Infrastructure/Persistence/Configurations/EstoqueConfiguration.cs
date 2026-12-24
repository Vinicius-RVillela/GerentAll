using GerentAll.Domain.Entities;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.Notas;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Microsoft.EntityFrameworkCore.Storage.ValueConversion;

namespace GerentAll.Infrastructure.Persistence.Configurations;

internal static class Datas
{
    /// <summary>O provedor da Oracle lê DATE como DateTime; não conhece DateOnly.</summary>
    public static readonly ValueConverter<DateOnly, DateTime> Converter =
        new(d => d.ToDateTime(TimeOnly.MinValue), dt => DateOnly.FromDateTime(dt));

    /// <summary>
    /// O banco guarda UTC; ao ler, marca o DateTime como UTC. Sem isso ele
    /// volta "sem fuso" e o JSON sai sem o Z: o programa mostraria a hora errada.
    /// </summary>
    public static readonly ValueConverter<DateTime, DateTime> Utc =
        new(v => v, v => DateTime.SpecifyKind(v, DateTimeKind.Utc));

    public static readonly ValueConverter<DateTime?, DateTime?> UtcOpcional =
        new(v => v, v => v.HasValue ? DateTime.SpecifyKind(v.Value, DateTimeKind.Utc) : v);
}

public class LoteConfiguration : IEntityTypeConfiguration<Lote>
{
    public void Configure(EntityTypeBuilder<Lote> builder)
    {
        builder.ToTable("lote");
        builder.HasKey(l => l.Id);
        builder.Property(l => l.ProdutoId).HasColumnName("produto_id");
        builder.HasOne<Produto>().WithMany().HasForeignKey(l => l.ProdutoId);
        builder.Property(l => l.Codigo).HasColumnName("codigo").HasMaxLength(Lote.TamanhoMaximoCodigo);
        builder.Property(l => l.Validade).HasColumnName("validade").HasColumnType("date").HasConversion(Datas.Converter);
    }
}

public class MovimentacaoDeEstoqueConfiguration : IEntityTypeConfiguration<MovimentacaoDeEstoque>
{
    // Os nomes do ENUM da tabela.
    private static readonly Dictionary<TipoDeMovimentacao, string> NoBanco = new()
    {
        [TipoDeMovimentacao.Entrada] = "ENTRADA",
        [TipoDeMovimentacao.Venda] = "VENDA",
        [TipoDeMovimentacao.Avaria] = "AVARIA",
        [TipoDeMovimentacao.DevolucaoFornecedor] = "DEVOLUCAO_FORNECEDOR",
        [TipoDeMovimentacao.DevolucaoCliente] = "DEVOLUCAO_CLIENTE",
        [TipoDeMovimentacao.Ajuste] = "AJUSTE",
    };

    public void Configure(EntityTypeBuilder<MovimentacaoDeEstoque> builder)
    {
        builder.ToTable("movimentacao_estoque");
        builder.HasKey(m => m.Id);
        builder.Property(m => m.Id).HasColumnName("id").ValueGeneratedOnAdd();
        builder.Property(m => m.ProdutoId).HasColumnName("produto_id");
        builder.HasOne<Produto>().WithMany().HasForeignKey(m => m.ProdutoId);
        builder.Property(m => m.LoteId).HasColumnName("lote_id");
        builder.HasOne(m => m.Lote).WithMany().HasForeignKey(m => m.LoteId);
        builder.Property(m => m.Tipo).HasColumnName("tipo").HasConversion(
            t => NoBanco[t],
            texto => NoBanco.First(par => par.Value == texto).Key);
        builder.Property(m => m.Quantidade).HasColumnName("quantidade").HasPrecision(12, 3);
        builder.Property(m => m.CustoUnitario).HasColumnName("custo_unitario").HasPrecision(14, 4);
        builder.Property(m => m.Motivo).HasColumnName("motivo").HasMaxLength(MovimentacaoDeEstoque.TamanhoMaximoMotivo);
        builder.Property(m => m.NotaEntradaId).HasColumnName("nota_entrada_id");
        builder.HasOne<NotaDeEntrada>().WithMany().HasForeignKey(m => m.NotaEntradaId);

        // A venda do caixa (as saídas dela ficam em Venda.Saidas; veja VendaConfiguration).
        builder.Property(m => m.VendaId).HasColumnName("venda_id");
        builder.Property(m => m.DevolucaoDeClienteId).HasColumnName("devolucao_cliente_id");

        builder.Property(m => m.UsuarioId).HasColumnName("usuario_id");
        builder.Property(m => m.OcorridoEm).HasColumnName("ocorrido_em").HasConversion(Datas.Utc);
    }
}

public class DevolucaoDeClienteConfiguration : IEntityTypeConfiguration<DevolucaoDeCliente>
{
    public void Configure(EntityTypeBuilder<DevolucaoDeCliente> builder)
    {
        builder.ToTable("devolucao_cliente");
        builder.HasKey(d => d.Id);
        builder.Property(d => d.Id).HasColumnName("id");

        // AUTO_INCREMENT no banco: o EF não manda e lê de volta depois do INSERT.
        var numero = builder.Property(d => d.Numero).HasColumnName("numero").ValueGeneratedOnAdd();
        numero.Metadata.SetAfterSaveBehavior(PropertySaveBehavior.Ignore);

        // Sem HasOne: o domínio ainda não tem a entidade Venda (fk_devolucao_cliente_venda é do banco).
        builder.Property(d => d.VendaId).HasColumnName("venda_id");
        builder.Property(d => d.Ressarcimento).HasColumnName("ressarcimento").HasConversion<string>().HasMaxLength(10);
        builder.Property(d => d.Valor).HasColumnName("valor").HasPrecision(12, 2);
        builder.Property(d => d.AbatidoNoFiado).HasColumnName("abatido_no_fiado").HasPrecision(12, 2);
        builder.Property(d => d.Motivo).HasColumnName("motivo").HasMaxLength(MovimentacaoDeEstoque.TamanhoMaximoMotivo);
        builder.Property(d => d.UsuarioId).HasColumnName("usuario_id");
        builder.Property(d => d.OcorridaEm).HasColumnName("ocorrida_em").HasConversion(Datas.Utc);

        // Os itens são as linhas do livro-razão: gravam junto com a devolução.
        builder.HasMany(d => d.Itens).WithOne().HasForeignKey(m => m.DevolucaoDeClienteId);
        builder.Navigation(d => d.Itens).UsePropertyAccessMode(PropertyAccessMode.Field);
    }
}
