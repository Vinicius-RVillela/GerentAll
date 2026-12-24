using GerentAll.Domain.Clientes;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.Vendas;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace GerentAll.Infrastructure.Persistence.Configurations;

public class SessaoDeCaixaConfiguration : IEntityTypeConfiguration<SessaoDeCaixa>
{
    public void Configure(EntityTypeBuilder<SessaoDeCaixa> builder)
    {
        builder.ToTable("sessao_caixa");
        builder.HasKey(s => s.Id);
        builder.Property(s => s.Id).HasColumnName("id");
        builder.Property(s => s.CaixaId).HasColumnName("caixa_id");
        builder.Property(s => s.AbertaPor).HasColumnName("aberta_por");
        builder.Property(s => s.AbertaEm).HasColumnName("aberta_em").HasConversion(Datas.Utc);
        builder.Property(s => s.ValorAbertura).HasColumnName("valor_abertura").HasPrecision(12, 2);
        builder.Property(s => s.FechadaPor).HasColumnName("fechada_por");
        builder.Property(s => s.FechadaEm).HasColumnName("fechada_em").HasConversion(Datas.UtcOpcional);
        builder.Property(s => s.ValorFechamentoInformado).HasColumnName("valor_fechamento_informado").HasPrecision(12, 2);
        builder.Property(s => s.JustificativaDaDiferenca).HasColumnName("justificativa_diferenca")
            .HasMaxLength(SessaoDeCaixa.TamanhoMaximoDaJustificativa);
    }
}

/// <summary>A fotografia do fechamento: só inclusão (os gatilhos do banco recusam UPDATE e DELETE).</summary>
public class RelatorioDeFechamentoConfiguration : IEntityTypeConfiguration<RelatorioDeFechamento>
{
    public void Configure(EntityTypeBuilder<RelatorioDeFechamento> builder)
    {
        builder.ToTable("relatorio_fechamento");
        builder.HasKey(r => r.SessaoDeCaixaId);
        builder.Property(r => r.SessaoDeCaixaId).HasColumnName("sessao_caixa_id").ValueGeneratedNever();
        builder.Property(r => r.Conteudo).HasColumnName("conteudo").IsRequired();
        builder.Property(r => r.Hash).HasColumnName("hash").HasMaxLength(64).IsFixedLength().IsRequired();
        builder.Property(r => r.GeradoEm).HasColumnName("gerado_em").HasConversion(Datas.Utc);
        builder.HasOne<SessaoDeCaixa>().WithOne().HasForeignKey<RelatorioDeFechamento>(r => r.SessaoDeCaixaId);
    }
}

public class CondicaoDaFormaConfiguration : IEntityTypeConfiguration<CondicaoDaForma>
{
    public void Configure(EntityTypeBuilder<CondicaoDaForma> builder)
    {
        builder.ToTable("condicao_forma_pagamento");
        builder.HasKey(c => c.Forma);
        builder.Property(c => c.Forma).HasColumnName("forma").ValueGeneratedNever().HasConversion(
            f => PagamentoDaVendaConfiguration.Formas[f],
            texto => PagamentoDaVendaConfiguration.Formas.First(par => par.Value == texto).Key);
        builder.Property(c => c.TaxaPercentual).HasColumnName("taxa_percentual").HasPrecision(5, 2);
        builder.Property(c => c.PrazoDias).HasColumnName("prazo_dias");
        builder.Property(c => c.AlteradoPor).HasColumnName("alterado_por");
        builder.Property(c => c.AlteradoEm).HasColumnName("alterado_em").HasConversion(Datas.UtcOpcional);
        builder.HasOne<Usuario>().WithMany().HasForeignKey(c => c.AlteradoPor);
    }
}

public class SangriaDeCaixaConfiguration : IEntityTypeConfiguration<SangriaDeCaixa>
{
    public void Configure(EntityTypeBuilder<SangriaDeCaixa> builder)
    {
        builder.ToTable("sangria_caixa");
        builder.HasKey(s => s.Id);
        builder.Property(s => s.Id).HasColumnName("id");
        builder.Property(s => s.SessaoDeCaixaId).HasColumnName("sessao_caixa_id");
        builder.HasOne<SessaoDeCaixa>().WithMany().HasForeignKey(s => s.SessaoDeCaixaId);
        builder.Property(s => s.UsuarioId).HasColumnName("usuario_id");
        builder.HasOne<Usuario>().WithMany().HasForeignKey(s => s.UsuarioId);
        builder.Property(s => s.Valor).HasColumnName("valor").HasPrecision(12, 2);
        builder.Property(s => s.Motivo).HasColumnName("motivo").HasMaxLength(SangriaDeCaixa.TamanhoMaximoDoMotivo);
        builder.Property(s => s.OcorridaEm).HasColumnName("ocorrida_em").HasConversion(Datas.Utc);
        builder.Property(s => s.ChaveDeIdempotencia).HasColumnName("chave_idempotencia");
        builder.Property(s => s.DevolucaoDeClienteId).HasColumnName("devolucao_cliente_id");
        // A relação faz o EF gravar a devolução antes da sangria que aponta para ela.
        builder.HasOne<GerentAll.Domain.Estoque.DevolucaoDeCliente>().WithMany().HasForeignKey(s => s.DevolucaoDeClienteId);
    }
}

public class SuprimentoDeCaixaConfiguration : IEntityTypeConfiguration<SuprimentoDeCaixa>
{
    public void Configure(EntityTypeBuilder<SuprimentoDeCaixa> builder)
    {
        builder.ToTable("suprimento_caixa");
        builder.HasKey(s => s.Id);
        builder.Property(s => s.Id).HasColumnName("id");
        builder.Property(s => s.SessaoDeCaixaId).HasColumnName("sessao_caixa_id");
        builder.HasOne<SessaoDeCaixa>().WithMany().HasForeignKey(s => s.SessaoDeCaixaId);
        builder.Property(s => s.UsuarioId).HasColumnName("usuario_id");
        builder.HasOne<Usuario>().WithMany().HasForeignKey(s => s.UsuarioId);
        builder.Property(s => s.Valor).HasColumnName("valor").HasPrecision(12, 2);
        builder.Property(s => s.Motivo).HasColumnName("motivo").HasMaxLength(SuprimentoDeCaixa.TamanhoMaximoDoMotivo);
        builder.Property(s => s.OcorridaEm).HasColumnName("ocorrida_em").HasConversion(Datas.Utc);
        builder.Property(s => s.ChaveDeIdempotencia).HasColumnName("chave_idempotencia");
    }
}

public class VendaConfiguration : IEntityTypeConfiguration<Venda>
{
    // Os nomes do ENUM da tabela.
    private static readonly Dictionary<StatusDaVenda, string> Status = new()
    {
        [StatusDaVenda.Aberta] = "ABERTA",
        [StatusDaVenda.Finalizada] = "FINALIZADA",
        [StatusDaVenda.Cancelada] = "CANCELADA",
    };

    public void Configure(EntityTypeBuilder<Venda> builder)
    {
        builder.ToTable("venda");
        builder.HasKey(v => v.Id);
        builder.Property(v => v.Id).HasColumnName("id");

        // O número vem de uma sequência do banco (seq_venda_numero ou seq_venda_contingencia):
        // o serviço pede o próximo com o turno travado e o EF grava o valor.
        builder.Property(v => v.Numero).HasColumnName("numero").ValueGeneratedNever()
            .Metadata.SetAfterSaveBehavior(PropertySaveBehavior.Ignore);

        builder.Property(v => v.SessaoDeCaixaId).HasColumnName("sessao_caixa_id");
        builder.HasOne<SessaoDeCaixa>().WithMany().HasForeignKey(v => v.SessaoDeCaixaId);
        builder.Property(v => v.UsuarioId).HasColumnName("usuario_id");
        builder.HasOne<Usuario>().WithMany().HasForeignKey(v => v.UsuarioId);

        // ON DELETE SET NULL no banco: apagar o cliente (LGPD) deixa a venda sem ele.
        builder.Property(v => v.ClienteId).HasColumnName("cliente_id");
        builder.HasOne<Cliente>().WithMany().HasForeignKey(v => v.ClienteId).OnDelete(DeleteBehavior.SetNull);

        builder.Property(v => v.Status).HasColumnName("status").HasConversion(
            s => Status[s],
            texto => Status.First(par => par.Value == texto).Key);
        builder.Property(v => v.Subtotal).HasColumnName("subtotal").HasPrecision(12, 2);
        builder.Property(v => v.Desconto).HasColumnName("desconto").HasPrecision(12, 2);
        builder.Property(v => v.DescontoNaVenda).HasColumnName("desconto_na_venda").HasPrecision(12, 2);
        builder.Property(v => v.DescontoAutorizadoPor).HasColumnName("desconto_autorizado_por");
        builder.HasOne<Usuario>().WithMany().HasForeignKey(v => v.DescontoAutorizadoPor);
        builder.Property(v => v.IniciadaEm).HasColumnName("iniciada_em").HasConversion(Datas.Utc);
        builder.Property(v => v.FinalizadaEm).HasColumnName("finalizada_em").HasConversion(Datas.UtcOpcional);
        builder.Property(v => v.ChaveDeIdempotencia).HasColumnName("chave_idempotencia");
        builder.Property(v => v.ChaveConteudo).HasColumnName("chave_conteudo").HasMaxLength(64).IsFixedLength();

        builder.HasMany(v => v.Itens).WithOne().HasForeignKey(i => i.VendaId);
        builder.Navigation(v => v.Itens).UsePropertyAccessMode(PropertyAccessMode.Field);
        builder.HasMany(v => v.Pagamentos).WithOne().HasForeignKey(p => p.VendaId);
        builder.Navigation(v => v.Pagamentos).UsePropertyAccessMode(PropertyAccessMode.Field);

        // As saídas do estoque gravam junto, depois da venda (fk_mov_venda). A
        // devolução de cliente também aponta para a venda pelo venda_id: não
        // carregue esta lista esperando só as saídas.
        builder.HasMany(v => v.Saidas).WithOne().HasForeignKey(m => m.VendaId);
        builder.Navigation(v => v.Saidas).UsePropertyAccessMode(PropertyAccessMode.Field);
    }
}

public class ItemDaVendaConfiguration : IEntityTypeConfiguration<ItemDaVenda>
{
    public void Configure(EntityTypeBuilder<ItemDaVenda> builder)
    {
        builder.ToTable("venda_item");
        builder.HasKey(i => i.Id);
        builder.Property(i => i.Id).HasColumnName("id").ValueGeneratedOnAdd();
        builder.Property(i => i.VendaId).HasColumnName("venda_id");
        builder.Property(i => i.ProdutoId).HasColumnName("produto_id");
        builder.HasOne<Produto>().WithMany().HasForeignKey(i => i.ProdutoId);
        builder.Property(i => i.LoteId).HasColumnName("lote_id");
        builder.HasOne<Lote>().WithMany().HasForeignKey(i => i.LoteId);
        builder.Property(i => i.Quantidade).HasColumnName("quantidade").HasPrecision(12, 3);
        builder.Property(i => i.PrecoUnitario).HasColumnName("preco_unitario").HasPrecision(12, 2);
        builder.Property(i => i.Desconto).HasColumnName("desconto").HasPrecision(12, 2);
        builder.Property(i => i.DescontoAutorizadoPor).HasColumnName("desconto_autorizado_por");
        builder.HasOne<Usuario>().WithMany().HasForeignKey(i => i.DescontoAutorizadoPor);
    }
}

public class PagamentoDaVendaConfiguration : IEntityTypeConfiguration<PagamentoDaVenda>
{
    internal static readonly Dictionary<FormaDePagamento, string> Formas = new()
    {
        [FormaDePagamento.Dinheiro] = "DINHEIRO",
        [FormaDePagamento.Pix] = "PIX",
        [FormaDePagamento.Debito] = "DEBITO",
        [FormaDePagamento.Credito] = "CREDITO",
        [FormaDePagamento.Vale] = "VALE",
        [FormaDePagamento.Fiado] = "FIADO",
    };

    public void Configure(EntityTypeBuilder<PagamentoDaVenda> builder)
    {
        builder.ToTable("pagamento");
        builder.HasKey(p => p.Id);
        builder.Property(p => p.Id).HasColumnName("id").ValueGeneratedOnAdd();
        builder.Property(p => p.VendaId).HasColumnName("venda_id");
        builder.Property(p => p.Forma).HasColumnName("forma").HasConversion(
            f => Formas[f],
            texto => Formas.First(par => par.Value == texto).Key);
        builder.Property(p => p.Valor).HasColumnName("valor").HasPrecision(12, 2);
        builder.Property(p => p.Troco).HasColumnName("troco").HasPrecision(12, 2);
        builder.Property(p => p.RecebidoEm).HasColumnName("recebido_em").HasConversion(Datas.Utc);
    }
}
