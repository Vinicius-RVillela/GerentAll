using GerentAll.Domain.Estoque;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace GerentAll.Infrastructure.Persistence.Configurations;

public class InventarioConfiguration : IEntityTypeConfiguration<Inventario>
{
    public void Configure(EntityTypeBuilder<Inventario> builder)
    {
        builder.ToTable("inventario");
        builder.HasKey(i => i.Id);
        builder.Property(i => i.Id).HasColumnName("id");

        // AUTO_INCREMENT no banco: o EF não manda e lê de volta depois do INSERT.
        var numero = builder.Property(i => i.Numero).HasColumnName("numero").ValueGeneratedOnAdd();
        numero.Metadata.SetAfterSaveBehavior(PropertySaveBehavior.Ignore);

        builder.Property(i => i.Situacao).HasColumnName("situacao").HasConversion<string>().HasMaxLength(10);
        builder.Property(i => i.Observacao).HasColumnName("observacao").HasMaxLength(Inventario.TamanhoMaximoObservacao);
        builder.Property(i => i.AbertoPor).HasColumnName("aberto_por");
        builder.Property(i => i.AbertoEm).HasColumnName("aberto_em").HasConversion(Datas.Utc);
        builder.Property(i => i.EncerradoPor).HasColumnName("encerrado_por");
        builder.Property(i => i.EncerradoEm).HasColumnName("encerrado_em").HasConversion(Datas.UtcOpcional);

        builder.HasMany(i => i.Itens).WithOne().HasForeignKey(x => x.InventarioId).OnDelete(DeleteBehavior.Cascade);
        builder.Navigation(i => i.Itens).UsePropertyAccessMode(PropertyAccessMode.Field);
    }
}

public class ItemDoInventarioConfiguration : IEntityTypeConfiguration<ItemDoInventario>
{
    public void Configure(EntityTypeBuilder<ItemDoInventario> builder)
    {
        builder.ToTable("item_inventario");
        builder.HasKey(i => new { i.InventarioId, i.ProdutoId });
        builder.Property(i => i.InventarioId).HasColumnName("inventario_id");
        builder.Property(i => i.ProdutoId).HasColumnName("produto_id");
        builder.Property(i => i.Contado).HasColumnName("contado").HasPrecision(12, 3);
        builder.Property(i => i.SaldoNaContagem).HasColumnName("saldo_na_contagem").HasPrecision(12, 3);
        builder.Property(i => i.UsuarioId).HasColumnName("usuario_id");
        builder.Property(i => i.ContadoEm).HasColumnName("contado_em").HasConversion(Datas.Utc);
    }
}
