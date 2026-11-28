using Mercadinho.Domain.Entities;
using Mercadinho.Domain.ValueObjects;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace Mercadinho.Infrastructure.Persistence.Configurations;

/// <summary>
/// Mapeia a tabela produto. criado_em e atualizado_em ficam por conta do
/// banco (valor padrão e trigger), e o histórico é gravado pelo trigger
/// tg_produto_historico.
/// </summary>
public class ProdutoConfiguration : IEntityTypeConfiguration<Produto>
{
    public void Configure(EntityTypeBuilder<Produto> builder)
    {
        builder.ToTable("produto");
        builder.HasKey(p => p.Id);

        // AUTO_INCREMENT no banco: o EF não manda e lê de volta depois do INSERT.
        var codigo = builder.Property(p => p.Codigo).HasColumnName("codigo").ValueGeneratedOnAdd();
        codigo.Metadata.SetAfterSaveBehavior(PropertySaveBehavior.Ignore);

        builder.Property(p => p.Nome).HasColumnName("nome").HasMaxLength(Produto.TamanhoMaximoNome).IsRequired();
        builder.Property(p => p.Descricao).HasColumnName("descricao").HasMaxLength(Produto.TamanhoMaximoDescricao);
        builder.Property(p => p.CodigoBarras)
            .HasConversion(c => c!.Value.Valor, t => LerCodigoBarras(t))
            .HasColumnName("codigo_barras")
            .HasMaxLength(13)
            .IsFixedLength();
        // Os números do enum são os ids da tabela unidade (UN=1, KG=2, CX=3).
        builder.Property(p => p.Unidade).HasColumnName("unidade_id").HasConversion<byte>().IsRequired();
        builder.Property(p => p.PrecoCusto).HasColumnName("preco_custo").HasPrecision(12, 2);
        builder.Property(p => p.PrecoVenda).HasColumnName("preco_venda").HasPrecision(12, 2);
        builder.Property(p => p.EstoqueMinimo).HasColumnName("estoque_minimo").HasPrecision(12, 3);
        builder.Property(p => p.Ativo).HasColumnName("ativo").IsRequired();
        builder.Property(p => p.PerdaPercentual).HasColumnName("perda_percentual").HasPrecision(5, 2);

        builder.Property(p => p.CategoriaId).HasColumnName("categoria_id");
        builder.HasOne(p => p.Categoria).WithMany().HasForeignKey(p => p.CategoriaId);

        builder.Property(p => p.FornecedorId).HasColumnName("fornecedor_id");
        builder.HasOne(p => p.Fornecedor).WithMany().HasForeignKey(p => p.FornecedorId);

        builder.Ignore(p => p.MargemPercentual);
        builder.Ignore(p => p.MarkupPercentual);
    }

    private static CodigoBarras LerCodigoBarras(string texto) =>
        CodigoBarras.TentarCriar(texto, out var codigo)
            ? codigo
            : throw new InvalidOperationException($"Código de barras inválido gravado na tabela produto: '{texto}'.");
}
