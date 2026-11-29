using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Estoque;
using Mercadinho.Domain.Notas;
using Mercadinho.Domain.ValueObjects;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace Mercadinho.Infrastructure.Persistence.Configurations;

public class NotaDeEntradaConfiguration : IEntityTypeConfiguration<NotaDeEntrada>
{
    private static readonly Dictionary<StatusDaNota, string> NoBanco = new()
    {
        [StatusDaNota.Importada] = "IMPORTADA",
        [StatusDaNota.EmTransito] = "EM_TRANSITO",
        [StatusDaNota.Recebida] = "RECEBIDA",
        [StatusDaNota.Cancelada] = "CANCELADA",
    };

    public void Configure(EntityTypeBuilder<NotaDeEntrada> builder)
    {
        builder.ToTable("nota_entrada");
        builder.HasKey(n => n.Id);
        builder.Property(n => n.ChaveAcesso)
            .HasConversion(c => c.Valor, t => ChaveDeAcesso.Criar(t))
            .HasColumnName("chave_acesso").HasMaxLength(44).IsFixedLength();
        builder.Property(n => n.FornecedorId).HasColumnName("fornecedor_id");
        builder.HasOne(n => n.Fornecedor).WithMany().HasForeignKey(n => n.FornecedorId);
        builder.Property(n => n.Numero).HasColumnName("numero");
        builder.Property(n => n.Serie).HasColumnName("serie");
        builder.Property(n => n.DataEmissao).HasColumnName("data_emissao");
        builder.Property(n => n.ValorTotal).HasColumnName("valor_total").HasPrecision(12, 2);
        builder.Property(n => n.Status).HasColumnName("status").HasConversion(
            s => NoBanco[s], t => NoBanco.First(p => p.Value == t).Key);
        builder.Property(n => n.ImportadaEm).HasColumnName("importada_em").HasConversion(Datas.Utc);
        builder.Property(n => n.ImportadaPor).HasColumnName("importada_por");
        builder.Property(n => n.RecebidaEm).HasColumnName("recebida_em").HasConversion(Datas.UtcOpcional);
        builder.Property(n => n.RecebidaPor).HasColumnName("recebida_por");
        builder.HasMany(n => n.Itens).WithOne().HasForeignKey(i => i.NotaEntradaId);
        builder.Navigation(n => n.Itens).HasField("_itens").UsePropertyAccessMode(PropertyAccessMode.Field);
    }
}

public class ItemDaNotaConfiguration : IEntityTypeConfiguration<ItemDaNota>
{
    public void Configure(EntityTypeBuilder<ItemDaNota> builder)
    {
        builder.ToTable("nota_entrada_item");
        builder.HasKey(i => i.Id);
        builder.Property(i => i.Id).HasColumnName("id").ValueGeneratedOnAdd();
        builder.Property(i => i.NotaEntradaId).HasColumnName("nota_entrada_id");
        builder.Property(i => i.NumeroItem).HasColumnName("numero_item");
        builder.Property(i => i.CodigoFornecedor).HasColumnName("codigo_fornecedor").HasMaxLength(ItemDaNota.TamanhoMaximoCodigo);
        builder.Property(i => i.Descricao).HasColumnName("descricao").HasMaxLength(ItemDaNota.TamanhoMaximoDescricao);
        builder.Property(i => i.Gtin).HasColumnName("gtin").HasMaxLength(14);
        builder.Property(i => i.UnidadeComercial).HasColumnName("unidade_comercial").HasMaxLength(ItemDaNota.TamanhoMaximoUnidade);
        builder.Property(i => i.Quantidade).HasColumnName("quantidade").HasPrecision(12, 3);
        builder.Property(i => i.ValorUnitario).HasColumnName("valor_unitario").HasPrecision(14, 4);
        builder.Property(i => i.FatorConversao).HasColumnName("fator_conversao").HasPrecision(12, 4);
        builder.Property(i => i.CustoUnitarioLoja).HasColumnName("custo_unitario_loja").HasPrecision(14, 4);
        builder.Property(i => i.ProdutoId).HasColumnName("produto_id");
        builder.HasOne<Produto>().WithMany().HasForeignKey(i => i.ProdutoId);
        builder.Property(i => i.LoteCodigo).HasColumnName("lote_codigo").HasMaxLength(40);
        builder.Property(i => i.Validade).HasColumnName("validade").HasColumnType("date").HasConversion(Datas.Converter);
        builder.Ignore(i => i.QuantidadeNaLoja);

        builder.OwnsMany(i => i.Rastros, r =>
        {
            r.ToTable("nota_entrada_item_lote");
            r.WithOwner().HasForeignKey("ItemId");
            r.Property<long>("ItemId").HasColumnName("nota_entrada_item_id");
            r.Property<long>("Id").HasColumnName("id").ValueGeneratedOnAdd();
            r.HasKey("Id");
            r.Property(x => x.Lote).HasColumnName("lote_codigo").HasMaxLength(Lote.TamanhoMaximoCodigo);
            r.Property(x => x.Quantidade).HasColumnName("quantidade").HasPrecision(12, 3);
            r.Property(x => x.Validade).HasColumnName("validade").HasColumnType("date").HasConversion(Datas.Converter);
        });
        builder.Navigation(i => i.Rastros).HasField("_rastros").UsePropertyAccessMode(PropertyAccessMode.Field);
    }
}
