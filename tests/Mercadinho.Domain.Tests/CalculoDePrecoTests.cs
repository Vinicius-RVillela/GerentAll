using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Precos;

namespace Mercadinho.Domain.Tests;

public class CalculoDePrecoTests
{
    // Imposto 6% + cartão 2% + despesas fixas 7% = 15% de cada venda.
    private static readonly ParametrosDeVenda Despesas = new(6m, 2m, 7m);

    [Fact]
    public void Conta_completa_de_um_preco_com_lucro()
    {
        var c = new CalculoDePreco(custo: 10m, venda: 15m, perdaPercentual: 5m, Despesas);

        Assert.Equal(10.53m, c.CustoComPerda);   // 10 ÷ 0,95
        Assert.Equal(0.53m, c.ValorPerda);
        Assert.Equal(5m, c.LucroBruto);
        Assert.Equal(33.33m, c.MargemBrutaPercentual);
        Assert.Equal(50m, c.MarkupPercentual);
        Assert.Equal(0.90m, c.ValorImposto);
        Assert.Equal(0.30m, c.ValorTaxaCartao);
        Assert.Equal(1.05m, c.ValorDespesasFixas);
        Assert.Equal(2.22m, c.LucroLiquido);     // 15 − 10,526 − 2,25
        Assert.Equal(14.82m, c.MargemLiquidaPercentual);
        Assert.Equal(12.38m, c.PrecoMinimo);     // 10,526 ÷ 0,85
        Assert.Equal(SituacaoDoPreco.Lucro, c.Situacao);
    }

    [Fact]
    public void Preco_sugerido_pelo_markup_divisor()
    {
        var c = new CalculoDePreco(10m, 15m, 5m, Despesas);

        Assert.Equal(16.19m, c.PrecoSugerido(20m));   // 10,526 ÷ (1 − 0,35)
        Assert.Null(c.PrecoSugerido(85m));             // 15% + 85% = 100%: não tem preço
    }

    [Fact]
    public void O_preco_sugerido_entrega_a_margem_pedida()
    {
        var c = new CalculoDePreco(10m, 15m, 5m, Despesas);
        var sugerido = c.PrecoSugerido(20m)!.Value;

        var conferido = new CalculoDePreco(10m, sugerido, 5m, Despesas);

        Assert.InRange(conferido.MargemLiquidaPercentual, 19.95m, 20.05m);
    }

    [Theory]
    [InlineData(12, SituacaoDoPreco.PrejuizoNasDespesas)]   // acima do custo, mas as despesas comem
    [InlineData(9, SituacaoDoPreco.PrejuizoNaCompra)]       // abaixo do custo
    public void Prejuizo(double venda, SituacaoDoPreco esperada)
    {
        var c = new CalculoDePreco(10m, (decimal)venda, 5m, Despesas);

        Assert.Equal(esperada, c.Situacao);
        Assert.True(c.LucroLiquido < 0);
    }

    [Fact]
    public void Sem_despesas_nem_perda_o_liquido_e_o_bruto()
    {
        var c = new CalculoDePreco(20m, 27.90m, 0m, ParametrosDeVenda.Nenhuma);

        Assert.Equal(c.LucroBruto, c.LucroLiquido);
        Assert.Equal(20m, c.PrecoMinimo);
        Assert.Equal(28.32m, c.MargemBrutaPercentual);
        Assert.Equal(39.5m, c.MarkupPercentual);
    }

    [Fact]
    public void Despesas_que_somam_100_por_cento_sao_recusadas()
    {
        Assert.Throws<ArgumentException>(() => new ParametrosDeVenda(50m, 20m, 30m).Conferir());
        Assert.Throws<ArgumentException>(() => new ParametrosDeVenda(-1m, 0m, 0m).Conferir());
        var loja = new Loja("Mercadinho");
        loja.AlterarDespesas(new ParametrosDeVenda(6.456m, 2m, 7m));
        Assert.Equal(6.46m, loja.Despesas.ImpostoPercentual);
    }
}
