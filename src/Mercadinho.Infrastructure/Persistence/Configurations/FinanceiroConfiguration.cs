using Mercadinho.Domain.Compras;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Financeiro;
using Mercadinho.Domain.Notas;
using Mercadinho.Domain.ValueObjects;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Microsoft.EntityFrameworkCore.Storage.ValueConversion;

namespace Mercadinho.Infrastructure.Persistence.Configurations;

/// <summary>Forma de pagamento como está no ENUM do banco (CARTAO_CREDITO...).</summary>
internal static class FormaNoBanco
{
    private static readonly Dictionary<FormaDePagamento, string> Nomes = new()
    {
        [FormaDePagamento.Dinheiro] = "DINHEIRO",
        [FormaDePagamento.Cheque] = "CHEQUE",
        [FormaDePagamento.CartaoCredito] = "CARTAO_CREDITO",
        [FormaDePagamento.CartaoDebito] = "CARTAO_DEBITO",
        [FormaDePagamento.Boleto] = "BOLETO",
        [FormaDePagamento.Pix] = "PIX",
        [FormaDePagamento.Transferencia] = "TRANSFERENCIA",
        [FormaDePagamento.Deposito] = "DEPOSITO",
        [FormaDePagamento.CreditoLoja] = "CREDITO_LOJA",
        [FormaDePagamento.Devolucao] = "DEVOLUCAO",
        [FormaDePagamento.Outro] = "OUTRO",
    };

    public static readonly ValueConverter<FormaDePagamento, string> Converter =
        new(f => Nomes[f], t => Nomes.First(p => p.Value == t).Key);
}

public class ContaAPagarConfiguration : IEntityTypeConfiguration<ContaAPagar>
{
    public void Configure(EntityTypeBuilder<ContaAPagar> builder)
    {
        builder.ToTable("conta_pagar");
        builder.HasKey(c => c.Id);
        builder.Property(c => c.Descricao).HasColumnName("descricao").HasMaxLength(ContaAPagar.TamanhoMaximoDescricao);
        builder.Property(c => c.FornecedorId).HasColumnName("fornecedor_id");
        builder.HasOne<Fornecedor>().WithMany().HasForeignKey(c => c.FornecedorId);
        builder.Property(c => c.NotaEntradaId).HasColumnName("nota_entrada_id");
        builder.HasOne<NotaDeEntrada>().WithMany().HasForeignKey(c => c.NotaEntradaId);
        builder.Property(c => c.PedidoCompraId).HasColumnName("pedido_compra_id");
        builder.HasOne<PedidoDeCompra>().WithMany().HasForeignKey(c => c.PedidoCompraId);
        builder.Property(c => c.CriadaPelaNota).HasColumnName("criada_pela_nota");
        builder.Property(c => c.Parcela).HasColumnName("parcela").HasMaxLength(ContaAPagar.TamanhoMaximoParcela);
        builder.Property(c => c.Vencimento).HasColumnName("vencimento").HasColumnType("date").HasConversion(Datas.Converter);
        builder.Property(c => c.Valor).HasColumnName("valor").HasPrecision(12, 2);
        builder.Property(c => c.Forma).HasColumnName("forma_pagamento").HasConversion(FormaNoBanco.Converter);
        builder.Property(c => c.CodigoPagamento).HasColumnName("codigo_pagamento").HasMaxLength(ContaAPagar.TamanhoMaximoCodigo);
        builder.Property(c => c.Observacao).HasColumnName("observacao").HasMaxLength(ContaAPagar.TamanhoMaximoObservacao);
        builder.Property(c => c.CriadaEm).HasColumnName("criada_em").HasConversion(Datas.Utc);
        builder.Property(c => c.CriadaPor).HasColumnName("criada_por");
        builder.Ignore(c => c.TotalPago);
        builder.Ignore(c => c.Saldo);
        builder.Ignore(c => c.Quitada);
        // Cascade só no EF: pagamento tirado da lista (desfeito, abatimento de devolução cancelada) é apagado.
        // No banco a FK continua sem cascata, e o serviço não exclui conta com pagamento.
        builder.HasMany(c => c.Pagamentos).WithOne().HasForeignKey(p => p.ContaAPagarId).OnDelete(DeleteBehavior.Cascade);
        builder.Navigation(c => c.Pagamentos).HasField("_pagamentos").UsePropertyAccessMode(PropertyAccessMode.Field);
    }
}

public class PagamentoDaContaConfiguration : IEntityTypeConfiguration<PagamentoDaConta>
{
    public void Configure(EntityTypeBuilder<PagamentoDaConta> builder)
    {
        builder.ToTable("pagamento_conta");
        builder.HasKey(p => p.Id);
        builder.Property(p => p.Id).HasColumnName("id").ValueGeneratedOnAdd();
        builder.Property(p => p.ContaAPagarId).HasColumnName("conta_pagar_id");
        builder.Property(p => p.PagoEm).HasColumnName("pago_em").HasColumnType("date").HasConversion(Datas.Converter);
        builder.Property(p => p.Valor).HasColumnName("valor").HasPrecision(12, 2);
        builder.Property(p => p.Juros).HasColumnName("juros").HasPrecision(12, 2);
        builder.Property(p => p.Forma).HasColumnName("forma_pagamento").HasConversion(FormaNoBanco.Converter);
        builder.Property(p => p.DevolucaoId).HasColumnName("devolucao_id");
        builder.HasOne<Devolucao>().WithMany().HasForeignKey(p => p.DevolucaoId);
        builder.Property(p => p.Observacao).HasColumnName("observacao").HasMaxLength(ContaAPagar.TamanhoMaximoObservacao);
        builder.Property(p => p.RegistradoEm).HasColumnName("registrado_em").HasConversion(Datas.Utc);
        builder.Property(p => p.RegistradoPor).HasColumnName("registrado_por");
    }
}

public class DevolucaoConfiguration : IEntityTypeConfiguration<Devolucao>
{
    private static readonly Dictionary<StatusDaDevolucao, string> NoBanco = new()
    {
        [StatusDaDevolucao.AEmitir] = "A_EMITIR",
        [StatusDaDevolucao.Emitida] = "EMITIDA",
        [StatusDaDevolucao.Cancelada] = "CANCELADA",
    };

    public void Configure(EntityTypeBuilder<Devolucao> builder)
    {
        builder.ToTable("devolucao");
        builder.HasKey(d => d.Id);
        builder.Property(d => d.NotaEntradaId).HasColumnName("nota_entrada_id");
        builder.HasOne<NotaDeEntrada>().WithMany().HasForeignKey(d => d.NotaEntradaId);
        builder.Property(d => d.FornecedorId).HasColumnName("fornecedor_id");
        builder.HasOne<Fornecedor>().WithMany().HasForeignKey(d => d.FornecedorId);
        builder.Property(d => d.Status).HasColumnName("status").HasConversion(
            s => NoBanco[s], t => NoBanco.First(p => p.Value == t).Key);
        builder.Property(d => d.Motivo).HasColumnName("motivo").HasMaxLength(Devolucao.TamanhoMaximoMotivo);
        builder.Property(d => d.ValorTotal).HasColumnName("valor_total").HasPrecision(12, 2);
        builder.Property(d => d.NumeroNota).HasColumnName("numero_nota");
        builder.Property(d => d.ChaveAcesso)
            .HasConversion(new ValueConverter<ChaveDeAcesso?, string?>(
                c => c.HasValue ? c.Value.Valor : null,
                t => t == null ? null : ChaveDeAcesso.Criar(t)))
            .HasColumnName("chave_acesso").HasMaxLength(44).IsFixedLength();
        builder.Property(d => d.CriadaEm).HasColumnName("criada_em").HasConversion(Datas.Utc);
        builder.Property(d => d.CriadaPor).HasColumnName("criada_por");
        builder.Property(d => d.EmitidaEm).HasColumnName("emitida_em").HasConversion(Datas.UtcOpcional);
        builder.Property(d => d.EmitidaPor).HasColumnName("emitida_por");
        builder.HasMany(d => d.Itens).WithOne().HasForeignKey("DevolucaoId");
        builder.Navigation(d => d.Itens).HasField("_itens").UsePropertyAccessMode(PropertyAccessMode.Field);
    }
}

public class ItemDaDevolucaoConfiguration : IEntityTypeConfiguration<ItemDaDevolucao>
{
    public void Configure(EntityTypeBuilder<ItemDaDevolucao> builder)
    {
        builder.ToTable("devolucao_item");
        builder.HasKey(i => i.Id);
        builder.Property(i => i.Id).HasColumnName("id").ValueGeneratedOnAdd();
        builder.Property<Guid>("DevolucaoId").HasColumnName("devolucao_id");
        builder.Property(i => i.ItemDaNotaId).HasColumnName("nota_entrada_item_id");
        builder.HasOne<ItemDaNota>().WithMany().HasForeignKey(i => i.ItemDaNotaId);
        builder.Property(i => i.NumeroItem).HasColumnName("numero_item");
        builder.Property(i => i.CodigoFornecedor).HasColumnName("codigo_fornecedor").HasMaxLength(ItemDaNota.TamanhoMaximoCodigo);
        builder.Property(i => i.Descricao).HasColumnName("descricao").HasMaxLength(ItemDaNota.TamanhoMaximoDescricao);
        builder.Property(i => i.Gtin).HasColumnName("gtin").HasMaxLength(14);
        builder.Property(i => i.UnidadeComercial).HasColumnName("unidade_comercial").HasMaxLength(ItemDaNota.TamanhoMaximoUnidade);
        builder.Property(i => i.Quantidade).HasColumnName("quantidade").HasPrecision(12, 4);
        builder.Property(i => i.QuantidadeNaLoja).HasColumnName("quantidade_loja").HasPrecision(12, 3);
        builder.Property(i => i.ValorUnitario).HasColumnName("valor_unitario").HasPrecision(14, 4);
        builder.Property(i => i.ValorTotal).HasColumnName("valor_total").HasPrecision(12, 2);
    }
}
