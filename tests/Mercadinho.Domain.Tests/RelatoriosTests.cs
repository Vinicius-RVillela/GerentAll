using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Relatorios;

namespace Mercadinho.Domain.Tests;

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
    [InlineData(45, 10, 20, Unidade.UN, 35)]        // 45 + 10 − 20
    [InlineData(10.2, 0, 0, Unidade.UN, 11)]        // não se compra 0,2 lata
    [InlineData(10.25, 0, 0, Unidade.KG, 10.25)]    // a granel aceita fração
    [InlineData(5, 2, 30, Unidade.UN, 0)]           // estoque cobre o mês
    [InlineData(5, 0, -3, Unidade.UN, 5)]           // saldo negativo conta como zero
    public void Sugestao_de_compra(decimal projecao, decimal minimo, decimal saldo, Unidade unidade, decimal esperado) =>
        Assert.Equal(esperado, ProjecaoDeVenda.SugestaoDeCompra(projecao, minimo, saldo, unidade));

    [Fact]
    public void Dias_de_cobertura_no_ritmo_da_projecao()
    {
        Assert.Equal(10, ProjecaoDeVenda.DiasDeCobertura(saldo: 20, projecaoDoMes: 60));   // 2 por dia
        Assert.Equal(0, ProjecaoDeVenda.DiasDeCobertura(saldo: 0, projecaoDoMes: 60));
        Assert.Null(ProjecaoDeVenda.DiasDeCobertura(saldo: 20, projecaoDoMes: 0));
    }
}
