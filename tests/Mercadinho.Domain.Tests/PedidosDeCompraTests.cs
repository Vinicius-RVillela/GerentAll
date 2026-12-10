using Mercadinho.Domain.Compras;
using Mercadinho.Domain.Financeiro;

namespace Mercadinho.Domain.Tests;

public class PedidosDeCompraTests
{
    private static readonly Guid Usuario = Guid.NewGuid();
    private static readonly Guid Fornecedor = Guid.NewGuid();
    private static readonly DateTime Agora = new(2026, 12, 5, 15, 0, 0, DateTimeKind.Utc);
    private static readonly DateOnly Hoje = new(2026, 12, 5);

    private static ItemDoPedido Item(Guid? produto = null, decimal quantidade = 2, decimal preco = 41.70m) =>
        new(produto ?? Guid.NewGuid(), "ARROZ T1 5KG CX6", "A-100", "cx", 6, quantidade, preco);

    [Fact]
    public void Valor_estimado_soma_os_itens_e_a_quantidade_na_loja_usa_o_fator()
    {
        var pedido = new PedidoDeCompra(Fornecedor, Usuario, Agora);
        pedido.DefinirItens([Item(quantidade: 2, preco: 41.70m), Item(quantidade: 1.5m, preco: 10.005m)]);

        Assert.Equal(83.40m + 15.01m, pedido.ValorEstimado);
        Assert.Equal(12m, pedido.Itens[0].QuantidadeNaLoja);
        Assert.Equal("CX", pedido.Itens[0].Unidade);
    }

    [Fact]
    public void Produto_repetido_e_quantidade_invalida_sao_recusados()
    {
        var pedido = new PedidoDeCompra(Fornecedor, Usuario, Agora);
        var arroz = Guid.NewGuid();
        Assert.Contains("duas vezes", Assert.Throws<ArgumentException>(() =>
            pedido.DefinirItens([Item(arroz), Item(arroz)])).Message);
        Assert.Throws<ArgumentException>(() => Item(quantidade: 0));
        Assert.Throws<ArgumentException>(() => Item(quantidade: 1.0005m));
        Assert.Throws<ArgumentException>(() => Item(preco: -1));
    }

    [Fact]
    public void Enviar_pede_item_e_recebido_ou_cancelado_nao_muda_mais()
    {
        var pedido = new PedidoDeCompra(Fornecedor, Usuario, Agora);
        Assert.Contains("pelo menos um item", Assert.Throws<ArgumentException>(() => pedido.MarcarComoEnviado(Agora)).Message);

        pedido.DefinirItens([Item()]);
        pedido.MarcarComoEnviado(Agora);
        Assert.Equal(StatusDoPedido.Enviado, pedido.Status);
        pedido.DefinirItens([Item(quantidade: 5)]);    // preço ou quantidade acertados depois de falar com o fornecedor

        var nota = Guid.NewGuid();
        pedido.Receber(nota);
        Assert.Equal(nota, pedido.NotaEntradaId);
        Assert.False(pedido.Aberto);
        Assert.Throws<ArgumentException>(() => pedido.DefinirItens([Item()]));
        Assert.Throws<ArgumentException>(() => pedido.Cancelar());
        Assert.Throws<ArgumentException>(() => pedido.Receber(Guid.NewGuid()));

        var cancelado = new PedidoDeCompra(Fornecedor, Usuario, Agora);
        cancelado.Cancelar();
        Assert.Throws<ArgumentException>(() => cancelado.Receber(nota));
    }

    [Fact]
    public void Conta_a_mao_liga_a_nota_do_mesmo_fornecedor_e_desliga()
    {
        var conta = new ContaAPagar("Frete", Hoje, 35m, Usuario, Agora);
        var nota = Guid.NewGuid();

        conta.LigarANota(nota, Fornecedor);
        Assert.Equal(nota, conta.NotaEntradaId);
        Assert.Equal(Fornecedor, conta.FornecedorId);

        Assert.Contains("outro fornecedor", Assert.Throws<ArgumentException>(() =>
            conta.LigarANota(Guid.NewGuid(), Guid.NewGuid())).Message);

        conta.DesligarDaNota();
        Assert.Null(conta.NotaEntradaId);
        Assert.Equal(Fornecedor, conta.FornecedorId);
    }

    [Fact]
    public void Parcela_criada_pela_nota_nao_troca_de_nota_e_abatimento_segura_a_ligacao()
    {
        var nota = Guid.NewGuid();
        var daNota = new ContaAPagar("NF-e 1", Hoje, 100m, Usuario, Agora, Fornecedor, nota, criadaPelaNota: true);
        Assert.Throws<ArgumentException>(() => daNota.DesligarDaNota());
        Assert.Throws<ArgumentException>(() => daNota.LigarANota(Guid.NewGuid(), Fornecedor));

        var aMao = new ContaAPagar("Frete", Hoje, 35m, Usuario, Agora, Fornecedor);
        aMao.LigarANota(nota, Fornecedor);
        aMao.Abater(Guid.NewGuid(), 10m, Hoje, Usuario, Agora);
        Assert.Contains("cancele a devolução", Assert.Throws<ArgumentException>(() => aMao.DesligarDaNota()).Message);

        Assert.Throws<ArgumentException>(() =>
            new ContaAPagar("x", Hoje, 1m, Usuario, Agora, Fornecedor, nota, pedidoCompraId: Guid.NewGuid()));
    }
}
