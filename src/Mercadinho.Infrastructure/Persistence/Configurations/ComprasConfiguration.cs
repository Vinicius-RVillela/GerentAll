using Mercadinho.Domain.Compras;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Notas;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace Mercadinho.Infrastructure.Persistence.Configurations;

public class PedidoDeCompraConfiguration : IEntityTypeConfiguration<PedidoDeCompra>
{
    private static readonly Dictionary<StatusDoPedido, string> NoBanco = new()
    {
        [StatusDoPedido.Rascunho] = "RASCUNHO",
        [StatusDoPedido.Enviado] = "ENVIADO",
        [StatusDoPedido.Recebido] = "RECEBIDO",
        [StatusDoPedido.Cancelado] = "CANCELADO",
    };

    public void Configure(EntityTypeBuilder<PedidoDeCompra> builder)
    {
        builder.ToTable("pedido_compra");
        builder.HasKey(p => p.Id);
        // AUTO_INCREMENT no banco: o EF não manda e lê de volta depois do INSERT.
        var numero = builder.Property(p => p.Numero).HasColumnName("numero").ValueGeneratedOnAdd();
        numero.Metadata.SetAfterSaveBehavior(PropertySaveBehavior.Ignore);
        builder.Property(p => p.FornecedorId).HasColumnName("fornecedor_id");
        builder.HasOne<Fornecedor>().WithMany().HasForeignKey(p => p.FornecedorId);
        builder.Property(p => p.Status).HasColumnName("status").HasConversion(
            s => NoBanco[s], t => NoBanco.First(p => p.Value == t).Key);
        builder.Property(p => p.PrevisaoEntrega).HasColumnName("previsao_entrega").HasColumnType("date")
            .HasConversion(Datas.Converter);
        builder.Property(p => p.Observacao).HasColumnName("observacao").HasMaxLength(PedidoDeCompra.TamanhoMaximoObservacao);
        builder.Property(p => p.NotaEntradaId).HasColumnName("nota_entrada_id");
        builder.HasOne<NotaDeEntrada>().WithMany().HasForeignKey(p => p.NotaEntradaId);
        builder.Property(p => p.CriadoEm).HasColumnName("criado_em").HasConversion(Datas.Utc);
        builder.Property(p => p.CriadoPor).HasColumnName("criado_por");
        builder.Property(p => p.EnviadoEm).HasColumnName("enviado_em").HasConversion(Datas.UtcOpcional);
        builder.Ignore(p => p.ValorEstimado);
        builder.Ignore(p => p.Aberto);
        // Item tirado da lista é apagado (no banco a FK também é ON DELETE CASCADE).
        builder.HasMany(p => p.Itens).WithOne().HasForeignKey("PedidoCompraId").OnDelete(DeleteBehavior.Cascade);
        builder.Navigation(p => p.Itens).HasField("_itens").UsePropertyAccessMode(PropertyAccessMode.Field);
    }
}

public class ItemDoPedidoConfiguration : IEntityTypeConfiguration<ItemDoPedido>
{
    public void Configure(EntityTypeBuilder<ItemDoPedido> builder)
    {
        builder.ToTable("pedido_compra_item");
        builder.HasKey(i => i.Id);
        builder.Property(i => i.Id).HasColumnName("id").ValueGeneratedOnAdd();
        builder.Property<Guid>("PedidoCompraId").HasColumnName("pedido_compra_id");
        builder.Property(i => i.ProdutoId).HasColumnName("produto_id");
        builder.HasOne<Produto>().WithMany().HasForeignKey(i => i.ProdutoId);
        builder.Property(i => i.Descricao).HasColumnName("descricao").HasMaxLength(ItemDoPedido.TamanhoMaximoDescricao);
        builder.Property(i => i.CodigoFornecedor).HasColumnName("codigo_fornecedor").HasMaxLength(ItemDaNota.TamanhoMaximoCodigo);
        builder.Property(i => i.Unidade).HasColumnName("unidade").HasMaxLength(ItemDaNota.TamanhoMaximoUnidade);
        builder.Property(i => i.Fator).HasColumnName("fator_conversao").HasPrecision(12, 4);
        builder.Property(i => i.Quantidade).HasColumnName("quantidade").HasPrecision(12, 3);
        builder.Property(i => i.PrecoEstimado).HasColumnName("preco_estimado").HasPrecision(14, 4);
        builder.Ignore(i => i.ValorEstimado);
        builder.Ignore(i => i.QuantidadeNaLoja);
    }
}
