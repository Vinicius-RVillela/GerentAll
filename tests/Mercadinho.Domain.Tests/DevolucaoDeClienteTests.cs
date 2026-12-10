using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Estoque;

namespace Mercadinho.Domain.Tests;

public class DevolucaoDeClienteTests
{
    private static readonly Guid Usuario = Guid.NewGuid();
    private static readonly Guid VendaDeOrigem = Guid.NewGuid();
    private static readonly DateTime Agora = new(2026, 12, 7, 15, 0, 0, DateTimeKind.Utc);
    private static Produto Leite() => new("Leite integral 1L", Unidade.UN, 4.10m, 5.99m);
    private static Produto Queijo() => new("Queijo muçarela", Unidade.KG, 32m, 49.90m);

    [Fact]
    public void Entra_no_estoque_com_quantidade_positiva_motivo_e_venda_de_origem()
    {
        var m = MovimentacaoDeEstoque.DevolucaoDeCliente(
            Leite(), VendaDeOrigem, 5, "Cliente desistiu da compra", Usuario, Agora);

        Assert.Equal(TipoDeMovimentacao.DevolucaoCliente, m.Tipo);
        Assert.Equal(5m, m.Quantidade);
        Assert.Equal("Cliente desistiu da compra", m.Motivo);
        Assert.Equal(VendaDeOrigem, m.VendaId);
    }

    [Fact]
    public void Sem_venda_de_origem_lanca_excecao()
    {
        Assert.Throws<ArgumentException>(() =>
            MovimentacaoDeEstoque.DevolucaoDeCliente(Leite(), Guid.Empty, 1, "Defeito", Usuario, Agora));
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    public void Com_quantidade_zero_ou_negativa_lanca_excecao(int quantidade)
    {
        Assert.Throws<ArgumentException>(() =>
            MovimentacaoDeEstoque.DevolucaoDeCliente(Leite(), VendaDeOrigem, quantidade, "Defeito", Usuario, Agora));
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    public void Sem_motivo_lanca_excecao(string motivo)
    {
        Assert.Throws<ArgumentException>(() =>
            MovimentacaoDeEstoque.DevolucaoDeCliente(Leite(), VendaDeOrigem, 1, motivo, Usuario, Agora));
    }

    [Fact]
    public void Fracionada_em_produto_UN_lanca_excecao()
    {
        Assert.Throws<ArgumentException>(() =>
            MovimentacaoDeEstoque.DevolucaoDeCliente(Leite(), VendaDeOrigem, 1.5m, "Defeito", Usuario, Agora));
    }

    [Fact]
    public void Aceita_fracao_em_produto_vendido_por_quilo()
    {
        var m = MovimentacaoDeEstoque.DevolucaoDeCliente(
            Queijo(), VendaDeOrigem, 0.350m, "Veio errado", Usuario, Agora);

        Assert.Equal(0.350m, m.Quantidade);
    }

    [Fact]
    public void Devolucao_soma_o_valor_e_liga_cada_item_a_ela()
    {
        var leite = Leite();
        var devolucao = new DevolucaoDeCliente(VendaDeOrigem, FormaDeRessarcimento.Credito, " Veio errado ", Usuario, Agora);

        var item = devolucao.Devolver(leite, 2, 11.98m);
        devolucao.Devolver(Queijo(), 0.25m, 15.745m);

        Assert.Equal(27.73m, devolucao.Valor);   // 15,745 arredonda para 15,75, como no dinheiro
        Assert.Equal("Veio errado", devolucao.Motivo);
        Assert.Equal(devolucao.Id, item.DevolucaoDeClienteId);
        Assert.Equal("Veio errado", item.Motivo);
        Assert.Equal(VendaDeOrigem, item.VendaId);
        Assert.Throws<ArgumentException>(() => devolucao.Devolver(leite, 1, 5.99m));
    }

    [Fact]
    public void Devolucao_exige_motivo_e_forma_de_ressarcimento_valida()
    {
        Assert.Throws<ArgumentException>(() =>
            new DevolucaoDeCliente(VendaDeOrigem, FormaDeRessarcimento.Pix, "  ", Usuario, Agora));
        Assert.Throws<ArgumentException>(() =>
            new DevolucaoDeCliente(VendaDeOrigem, (FormaDeRessarcimento)9, "Defeito", Usuario, Agora));
        Assert.Throws<ArgumentException>(() =>
            new DevolucaoDeCliente(Guid.Empty, FormaDeRessarcimento.Pix, "Defeito", Usuario, Agora));
    }
}
