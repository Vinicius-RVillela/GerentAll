using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Estoque;

namespace Mercadinho.Domain.Tests;

public class EstoqueTests
{
    private static readonly Guid Usuario = Guid.NewGuid();
    private static readonly DateTime Agora = new(2026, 11, 28, 15, 0, 0, DateTimeKind.Utc);
    private static Produto Leite() => new("Leite integral 1L", Unidade.UN, 4.10m, 5.99m);
    private static Produto Queijo() => new("Queijo muçarela", Unidade.KG, 32m, 49.90m);

    [Fact]
    public void Entrada_e_positiva_e_guarda_custo_e_lote()
    {
        var leite = Leite();
        var lote = new Lote(leite.Id, "L1", new DateOnly(2026, 12, 20));

        var m = MovimentacaoDeEstoque.Entrada(leite, 12, 4.256789m, Usuario, Agora, lote);

        Assert.Equal(TipoDeMovimentacao.Entrada, m.Tipo);
        Assert.Equal(12, m.Quantidade);
        Assert.Equal(4.2568m, m.CustoUnitario);
        Assert.Equal(lote.Id, m.LoteId);
    }

    [Fact]
    public void Unidade_inteira_nao_aceita_fracao_mas_quilo_e_litro_aceitam()
    {
        Assert.Throws<ArgumentException>(() => MovimentacaoDeEstoque.Entrada(Leite(), 1.5m, null, Usuario, Agora));
        Assert.Equal(0.350m, MovimentacaoDeEstoque.Entrada(Queijo(), 0.350m, null, Usuario, Agora).Quantidade);
        var oleo = new Produto("Óleo a granel", Unidade.L, 5m, 8m);
        Assert.Equal(2.5m, MovimentacaoDeEstoque.Entrada(oleo, 2.5m, null, Usuario, Agora).Quantidade);
    }

    [Fact]
    public void Avaria_sai_do_estoque_com_motivo_e_sem_passar_do_saldo()
    {
        var leite = Leite();

        var m = MovimentacaoDeEstoque.Avaria(leite, 2, "Embalagem estufada", saldoAtual: 10, Usuario, Agora);

        Assert.Equal(-2, m.Quantidade);
        Assert.Throws<ArgumentException>(() => MovimentacaoDeEstoque.Avaria(leite, 11, "x", 10, Usuario, Agora));
        Assert.Throws<ArgumentException>(() => MovimentacaoDeEstoque.Avaria(leite, 1, "  ", 10, Usuario, Agora));
    }

    [Fact]
    public void Avaria_de_um_lote_respeita_o_saldo_do_lote()
    {
        var leite = Leite();
        var lote = new Lote(leite.Id, "L1", null);

        Assert.Throws<ArgumentException>(() =>
            MovimentacaoDeEstoque.Avaria(leite, 5, "Venceu", 10, Usuario, Agora, lote, saldoDoLote: 3));
    }

    [Fact]
    public void Venda_sai_do_estoque_sem_passar_do_saldo()
    {
        var leite = Leite();

        var m = MovimentacaoDeEstoque.Venda(leite, 3, saldoAtual: 10, Usuario, Agora, motivo: "Venda no fiado");

        Assert.Equal(TipoDeMovimentacao.Venda, m.Tipo);
        Assert.Equal(-3, m.Quantidade);
        Assert.Equal("Venda no fiado", m.Motivo);
        Assert.Throws<ArgumentException>(() => MovimentacaoDeEstoque.Venda(leite, 0, 10, Usuario, Agora));
        Assert.Throws<ArgumentException>(() => MovimentacaoDeEstoque.Venda(leite, 11, 10, Usuario, Agora));
        Assert.Throws<ArgumentException>(() => MovimentacaoDeEstoque.Venda(leite, 1.5m, 10, Usuario, Agora));
    }

    [Fact]
    public void Venda_respeita_o_lote_e_nao_vende_produto_desativado()
    {
        var leite = Leite();
        var lote = new Lote(leite.Id, "L1", null);

        Assert.Throws<ArgumentException>(() =>
            MovimentacaoDeEstoque.Venda(leite, 5, 10, Usuario, Agora, lote, saldoDoLote: 3));
        Assert.Equal(lote.Id, MovimentacaoDeEstoque.Venda(leite, 3, 10, Usuario, Agora, lote, saldoDoLote: 3).LoteId);

        leite.Desativar();
        Assert.Throws<ArgumentException>(() => MovimentacaoDeEstoque.Venda(leite, 1, 10, Usuario, Agora));
    }

    [Theory]
    [InlineData(37, 30, 7)]     // contou mais do que o sistema tinha
    [InlineData(25, 30, -5)]    // contou menos
    public void Ajuste_e_a_diferenca_entre_o_contado_e_o_sistema(double contado, double sistema, double esperado)
    {
        var m = MovimentacaoDeEstoque.Ajuste(Leite(), (decimal)contado, (decimal)sistema, "Inventário", Usuario, Agora);

        Assert.Equal(TipoDeMovimentacao.Ajuste, m.Tipo);
        Assert.Equal((decimal)esperado, m.Quantidade);
    }

    [Fact]
    public void Ajuste_sem_diferenca_ou_negativo_e_recusado()
    {
        Assert.Throws<ArgumentException>(() => MovimentacaoDeEstoque.Ajuste(Leite(), 30, 30, "x", Usuario, Agora));
        Assert.Throws<ArgumentException>(() => MovimentacaoDeEstoque.Ajuste(Leite(), -1, 30, "x", Usuario, Agora));
    }

    [Fact]
    public void Lote_precisa_de_codigo_ou_validade_e_ser_do_mesmo_produto()
    {
        var leite = Leite();
        Assert.Throws<ArgumentException>(() => new Lote(leite.Id, " ", null));
        var deOutro = new Lote(Guid.NewGuid(), "X", null);
        Assert.Throws<ArgumentException>(() => MovimentacaoDeEstoque.Entrada(leite, 1, null, Usuario, Agora, deOutro));
    }
}
