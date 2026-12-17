using GerentAll.Domain.Enums;
using GerentAll.Domain.Estoque;

namespace GerentAll.Domain.Relatorios;

/// <summary>
/// Projeção do mês por média móvel ponderada dos 3 meses anteriores (a mesma
/// conta da view vw_projecao_mes_atual): o mês passado pesa 3, o retrasado 2 e
/// o anterior a ele 1. Quem vendeu mais recentemente puxa mais a previsão.
/// </summary>
public static class ProjecaoDeVenda
{
    /// <param name="mes1">Quantidade vendida no mês passado.</param>
    /// <param name="mes2">No mês retrasado.</param>
    /// <param name="mes3">Três meses atrás.</param>
    public static decimal MediaPonderada(decimal mes1, decimal mes2, decimal mes3) =>
        decimal.Round((3 * mes1 + 2 * mes2 + mes3) / 6, 3);

    /// <summary>
    /// Quanto comprar para atravessar o mês sem furar o estoque mínimo:
    /// projeção + mínimo − saldo. Nunca negativo; arredonda para cima nas casas
    /// da unidade (UN, CX: inteiro), porque não se compra meia lata.
    /// </summary>
    public static decimal SugestaoDeCompra(decimal projecao, decimal estoqueMinimo, decimal saldo, Unidade unidade)
    {
        var falta = projecao + estoqueMinimo - Math.Max(saldo, 0);
        if (falta <= 0)
            return 0;
        // Arredonda para cima nas casas da unidade: nunca compra menos do que falta.
        return decimal.Round(falta, unidade.CasasDecimais, MidpointRounding.ToPositiveInfinity);
    }

    /// <summary>
    /// Para quantos dias o saldo dá, no ritmo projetado (projeção ÷ 30 por dia).
    /// Sem previsão de venda, não há o que calcular.
    /// </summary>
    public static int? DiasDeCobertura(decimal saldo, decimal projecaoDoMes)
    {
        if (projecaoDoMes <= 0)
            return null;
        if (saldo <= 0)
            return 0;
        return (int)decimal.Floor(saldo / (projecaoDoMes / 30));
    }
}
