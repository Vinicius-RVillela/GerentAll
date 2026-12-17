using GerentAll.Domain.Enums;
using GerentAll.Domain.Relatorios;

namespace GerentAll.Domain.Tests;

public class CurvaAbcTests
{
    [Fact]
    public void Classifica_pela_fatia_acumulada_antes_de_cada_produto()
    {
        // Total 100: 50 (antes 0%) A, 30 (antes 50%) A, 12 (antes 80%) B, 5 (antes 92%) B, 3 (antes 97%) C
        var curva = CurvaAbc.Classificar(
            [("Arroz", 50m), ("Feijão", 30m), ("Café", 12m), ("Açúcar", 5m), ("Sal", 3m)], x => x.Item2);

        Assert.Equal(["Arroz", "Feijão", "Café", "Açúcar", "Sal"], curva.Select(c => c.Item.Item1));
        Assert.Equal([ClasseAbc.A, ClasseAbc.A, ClasseAbc.B, ClasseAbc.B, ClasseAbc.C], curva.Select(c => c.Classe));
        Assert.Equal([50m, 80m, 92m, 97m, 100m], curva.Select(c => c.AcumuladoPercentual));
        Assert.Equal(12m, curva[2].ParticipacaoPercentual);
    }

    [Fact]
    public void Produto_que_cruza_os_80_por_cento_ainda_e_A()
    {
        var curva = CurvaAbc.Classificar([("Um", 70m), ("Dois", 25m), ("Três", 5m)], x => x.Item2);

        Assert.Equal(ClasseAbc.A, curva[1].Classe);   // antes dele: 70%
        Assert.Equal(ClasseAbc.C, curva[2].Classe);   // antes dele: 95%
    }

    [Fact]
    public void Sem_venda_nao_ha_curva_e_valor_zero_fica_de_fora()
    {
        Assert.Empty(CurvaAbc.Classificar(Array.Empty<decimal>(), v => v));
        Assert.Single(CurvaAbc.Classificar([10m, 0m], v => v));
    }
}

public class ProjecaoDeVendaTests
{
    [Fact]
    public void Media_ponderada_puxa_para_o_mes_mais_recente()
    {
        // (3×60 + 2×30 + 1×30) ÷ 6 = 45
        Assert.Equal(45m, ProjecaoDeVenda.MediaPonderada(60, 30, 30));
        Assert.Equal(0m, ProjecaoDeVenda.MediaPonderada(0, 0, 0));
    }

    [Theory]
    [InlineData(45, 10, 20, "UN", 35)]        // 45 + 10 − 20
    [InlineData(10.2, 0, 0, "UN", 11)]        // não se compra 0,2 lata
    [InlineData(10.25, 0, 0, "KG", 10.25)]    // a granel aceita fração
    [InlineData(5, 2, 30, "UN", 0)]           // estoque cobre o mês
    [InlineData(5, 0, -3, "UN", 5)]           // saldo negativo conta como zero
    [InlineData(10.251, 0, 0, "M", 10.26)]    // metro: 2 casas, para cima
    [InlineData(10.2501, 0, 0, "KG", 10.251)] // nunca compra menos do que falta
    public void Sugestao_de_compra(decimal projecao, decimal minimo, decimal saldo, string sigla, decimal esperado) =>
        Assert.Equal(esperado, ProjecaoDeVenda.SugestaoDeCompra(projecao, minimo, saldo, CatalogoDeUnidades.PorSigla(sigla)));

    [Fact]
    public void Dias_de_cobertura_no_ritmo_da_projecao()
    {
        Assert.Equal(10, ProjecaoDeVenda.DiasDeCobertura(saldo: 20, projecaoDoMes: 60));   // 2 por dia
        Assert.Equal(0, ProjecaoDeVenda.DiasDeCobertura(saldo: 0, projecaoDoMes: 60));
        Assert.Null(ProjecaoDeVenda.DiasDeCobertura(saldo: 20, projecaoDoMes: 0));
    }
}

public class PromocaoDeValidadeTests
{
    // Imposto 6% + cartão 2%: o mínimo é custo ÷ 0,92 (despesas fixas ficam de fora).
    private static readonly GerentAll.Domain.Precos.ParametrosDeVenda Despesas = new(6m, 2m, 7m);

    [Fact]
    public void Preco_minimo_paga_o_custo_e_o_que_sai_na_venda_arredondando_para_cima()
    {
        Assert.Equal(4.46m, PromocaoDeValidade.PrecoMinimo(4.10m, Despesas));   // 4,4565… sobe para 4,46
        Assert.Equal(4.10m, PromocaoDeValidade.PrecoMinimo(4.10m, GerentAll.Domain.Precos.ParametrosDeVenda.Nenhuma));
    }

    [Theory]
    [InlineData(-1, AcaoDeValidade.DarBaixa, null, null)]
    [InlineData(0, AcaoDeValidade.LiquidarNoMinimo, 4.46, 25.5)]     // 1 − 4,46 ÷ 5,99
    [InlineData(2, AcaoDeValidade.LiquidarNoMinimo, 4.46, 25.5)]
    [InlineData(5, AcaoDeValidade.Promocao, 4.46, 25.5)]             // 30% daria 4,19: para no mínimo
    [InlineData(10, AcaoDeValidade.Promocao, 5.09, 15.0)]            // 15% de 5,99 = 5,09
    [InlineData(20, AcaoDeValidade.Acompanhar, null, null)]
    public void Sugestao_pela_proximidade_do_vencimento(int dias, AcaoDeValidade acao, double? preco, double? desconto)
    {
        var s = PromocaoDeValidade.Sugerir(dias, precoVenda: 5.99m, custo: 4.10m, Despesas);

        Assert.Equal(acao, s.Acao);
        Assert.Equal((decimal?)preco, s.PrecoSugerido);
        Assert.Equal((decimal?)desconto, s.DescontoPercentual);
        Assert.Equal(4.46m, s.PrecoMinimo);
    }

    [Fact]
    public void Preco_que_ja_esta_no_limite_nao_tem_promocao()
    {
        var s = PromocaoDeValidade.Sugerir(1, precoVenda: 4.40m, custo: 4.10m, Despesas);

        Assert.Equal(AcaoDeValidade.Acompanhar, s.Acao);
        Assert.Null(s.PrecoSugerido);
    }
}
