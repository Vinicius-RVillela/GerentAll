using GerentAll.Domain.Compras;
using GerentAll.Domain.Financeiro;
using GerentAll.Domain.Notas;
using GerentAll.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata;

namespace GerentAll.Api.Tests.Financeiro;

/// <summary>
/// Confere o mapeamento do EF das contas e devoluções contra o
/// 2026-12-05_contas_a_pagar_e_devolucoes.sql. Só monta o modelo: não abre conexão.
/// Os repositórios em memória não pegam erro de mapeamento.
/// </summary>
public class FinanceiroMapeamentoTests
{
    private static IModel Modelo()
    {
        var opcoes = new DbContextOptionsBuilder<AppDbContext>()
            .UseMySQL("Server=localhost;Database=gerentall_teste;Uid=teste")
            .Options;
        using var contexto = new AppDbContext(opcoes);
        return contexto.Model;
    }

    [Fact]
    public void Pagamento_tirado_da_conta_e_apagado()
    {
        // Desfazer pagamento e cancelar devolução tiram o pagamento da lista: o EF tem que apagar a linha.
        var conta = Modelo().FindEntityType(typeof(ContaAPagar))!;
        var pagamentos = conta.FindNavigation(nameof(ContaAPagar.Pagamentos))!.ForeignKey;

        Assert.Equal(DeleteBehavior.Cascade, pagamentos.DeleteBehavior);
        Assert.True(pagamentos.IsRequired);
    }

    [Fact]
    public void Recebimento_novo_numa_conta_ja_carregada_e_inserido_e_nao_atualizado()
    {
        // O Id do recebimento nasce no C#. Se o EF o tratasse como chave do banco, receber numa conta já
        // carregada viraria UPDATE de 0 linhas (erro 500). Os repositórios em memória não pegam isso.
        var opcoes = new DbContextOptionsBuilder<AppDbContext>()
            .UseMySQL("Server=localhost;Database=gerentall_teste;Uid=teste").Options;
        using var contexto = new AppDbContext(opcoes);
        var hoje = DateOnly.FromDateTime(DateTime.Today);
        var conta = ContaAReceber.DeVendaFiado(Guid.NewGuid(), Guid.NewGuid(), 7, 200m, hoje, 30, Guid.NewGuid(),
            DateTime.UtcNow, null);
        contexto.Attach(conta);

        var recebimento = conta.Receber(50m, ContaAReceber.CalcularEncargos(50m, conta.Vencimento, hoje, 2m, 1m), false,
            FormaDeRecebimento.Pix, null, Guid.NewGuid(), DateTime.UtcNow);
        contexto.ChangeTracker.DetectChanges();

        Assert.Equal(EntityState.Added, contexto.Entry(recebimento).State);
    }

    [Theory]
    [InlineData(typeof(ContaAPagar), "conta_pagar")]
    [InlineData(typeof(PagamentoDaConta), "pagamento_conta")]
    [InlineData(typeof(Devolucao), "devolucao")]
    [InlineData(typeof(ItemDaDevolucao), "devolucao_item")]
    [InlineData(typeof(PedidoDeCompra), "pedido_compra")]
    [InlineData(typeof(ItemDoPedido), "pedido_compra_item")]
    public void Tabelas(Type tipo, string tabela)
    {
        Assert.Equal(tabela, Modelo().FindEntityType(tipo)!.GetTableName());
    }

    [Theory]
    [InlineData(nameof(ItemDaDevolucao.Quantidade), "quantidade", 12, 4)]
    [InlineData(nameof(ItemDaDevolucao.QuantidadeNaLoja), "quantidade_loja", 12, 3)]
    [InlineData(nameof(ItemDaDevolucao.ValorTotal), "valor_total", 12, 2)]
    public void Colunas_do_item_devolvido(string propriedade, string coluna, int precisao, int escala)
    {
        var p = Modelo().FindEntityType(typeof(ItemDaDevolucao))!.FindProperty(propriedade)!;

        Assert.Equal(coluna, p.GetColumnName());
        Assert.Equal(precisao, p.GetPrecision());
        Assert.Equal(escala, p.GetScale());
    }

    [Theory]
    [InlineData(nameof(ContaAPagar.FornecedorId))]
    [InlineData(nameof(ContaAPagar.NotaEntradaId))]
    [InlineData(nameof(ContaAPagar.Forma))]
    [InlineData(nameof(ContaAPagar.CodigoPagamento))]
    public void Campos_opcionais_da_conta(string propriedade)
    {
        Assert.True(Modelo().FindEntityType(typeof(ContaAPagar))!.FindProperty(propriedade)!.IsNullable);
    }

    [Fact]
    public void Pedido_numerado_pelo_banco_e_item_tirado_e_apagado()
    {
        var pedido = Modelo().FindEntityType(typeof(PedidoDeCompra))!;
        var numero = pedido.FindProperty(nameof(PedidoDeCompra.Numero))!;
        Assert.Equal(ValueGenerated.OnAdd, numero.ValueGenerated);
        Assert.Equal(PropertySaveBehavior.Ignore, numero.GetAfterSaveBehavior());
        Assert.Equal(DeleteBehavior.Cascade, pedido.FindNavigation(nameof(PedidoDeCompra.Itens))!.ForeignKey.DeleteBehavior);
        Assert.Equal("status", pedido.FindProperty(nameof(PedidoDeCompra.Status))!.GetColumnName());
    }

    [Theory]
    [InlineData(nameof(ItemDoPedido.Quantidade), "quantidade", 12, 3)]
    [InlineData(nameof(ItemDoPedido.Fator), "fator_conversao", 12, 4)]
    [InlineData(nameof(ItemDoPedido.PrecoEstimado), "preco_estimado", 14, 4)]
    public void Colunas_do_item_do_pedido(string propriedade, string coluna, int precisao, int escala)
    {
        var p = Modelo().FindEntityType(typeof(ItemDoPedido))!.FindProperty(propriedade)!;

        Assert.Equal(coluna, p.GetColumnName());
        Assert.Equal(precisao, p.GetPrecision());
        Assert.Equal(escala, p.GetScale());
    }

    [Theory]
    [InlineData(nameof(ContaAPagar.PedidoCompraId), "pedido_compra_id")]
    [InlineData(nameof(ContaAPagar.CriadaPelaNota), "criada_pela_nota")]
    public void Colunas_novas_da_conta(string propriedade, string coluna)
    {
        Assert.Equal(coluna, Modelo().FindEntityType(typeof(ContaAPagar))!.FindProperty(propriedade)!.GetColumnName());
    }
}
