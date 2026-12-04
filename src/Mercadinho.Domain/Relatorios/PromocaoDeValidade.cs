using System.Text.Json.Serialization;
using Mercadinho.Domain.Precos;

namespace Mercadinho.Domain.Relatorios;

[JsonConverter(typeof(JsonStringEnumConverter<AcaoDeValidade>))]
public enum AcaoDeValidade
{
    /// <summary>Já venceu: não pode vender, é dar baixa como perda.</summary>
    DarBaixa,
    /// <summary>Vence em até 2 dias: vender pelo preço mínimo, para pelo menos recuperar o custo.</summary>
    LiquidarNoMinimo,
    /// <summary>Promoção com desconto, sem passar do preço mínimo.</summary>
    Promocao,
    /// <summary>Ainda dá tempo (ou o preço já está no limite): só acompanhar.</summary>
    Acompanhar,
}

public sealed record SugestaoDePromocao(
    AcaoDeValidade Acao,
    decimal PrecoMinimo,
    decimal? PrecoSugerido,
    decimal? DescontoPercentual);

/// <summary>
/// Anti-desperdício: o que fazer com um lote perto de vencer.
///
/// Preço mínimo = o que ainda paga o custo da mercadoria e o que sai em cada
/// venda (imposto e taxa de cartão): custo ÷ (1 − (imposto + cartão)).
/// Despesas fixas e lucro ficam de fora de propósito: elas existem vendendo ou
/// não, e o produto vencido vira perda inteira. Melhor recuperar o custo.
///
/// Desconto pela proximidade do vencimento, sempre limitado ao preço mínimo:
/// até 2 dias, o próprio mínimo; até 7 dias, 30%; até 15 dias, 15%.
/// </summary>
public static class PromocaoDeValidade
{
    public const int DiasParaLiquidar = 2;
    public const int DiasParaDescontoForte = 7;
    public const int DiasParaDescontoLeve = 15;
    public const decimal DescontoForte = 30m;
    public const decimal DescontoLeve = 15m;

    public static decimal PrecoMinimo(decimal custo, ParametrosDeVenda despesas)
    {
        var divisor = 1 - (despesas.ImpostoPercentual + despesas.TaxaCartaoPercentual) / 100;
        // Para cima no centavo: o mínimo precisa pagar o custo, nem um centavo a menos.
        return divisor <= 0 ? custo : decimal.Ceiling(custo / divisor * 100) / 100;
    }

    public static SugestaoDePromocao Sugerir(int diasParaVencer, decimal precoVenda, decimal custo, ParametrosDeVenda despesas)
    {
        var minimo = PrecoMinimo(custo, despesas);
        if (diasParaVencer < 0)
            return new(AcaoDeValidade.DarBaixa, minimo, null, null);

        decimal? desconto = diasParaVencer switch
        {
            <= DiasParaLiquidar => null,              // vai direto para o mínimo
            <= DiasParaDescontoForte => DescontoForte,
            <= DiasParaDescontoLeve => DescontoLeve,
            _ => 0,
        };
        if (desconto == 0 || minimo >= precoVenda)
            return new(AcaoDeValidade.Acompanhar, minimo, null, null);

        var preco = desconto is { } d
            ? Math.Max(Arredondar.Centavos(precoVenda * (1 - d / 100)), minimo)
            : minimo;
        var acao = desconto is null ? AcaoDeValidade.LiquidarNoMinimo : AcaoDeValidade.Promocao;
        return new(acao, minimo, preco, decimal.Round((1 - preco / precoVenda) * 100, 1));
    }
}
