using System.Text.Json.Serialization;

namespace Mercadinho.Domain.Precos;

/// <summary>
/// O que sai de cada venda, em % do preço de venda. Vem dos dados da loja.
/// </summary>
/// <param name="ImpostoPercentual">Imposto sobre a venda (no Simples, a alíquota efetiva do DAS).</param>
/// <param name="TaxaCartaoPercentual">Taxa média das maquininhas, já pesando dinheiro e Pix.</param>
/// <param name="DespesasFixasPercentual">Aluguel, salários, luz... divididos pelo faturamento do mês.</param>
public sealed record ParametrosDeVenda(
    decimal ImpostoPercentual,
    decimal TaxaCartaoPercentual,
    decimal DespesasFixasPercentual)
{
    public static readonly ParametrosDeVenda Nenhuma = new(0, 0, 0);

    [JsonIgnore]
    public decimal TotalPercentual => ImpostoPercentual + TaxaCartaoPercentual + DespesasFixasPercentual;

    public ParametrosDeVenda Conferir()
    {
        if (ImpostoPercentual < 0 || TaxaCartaoPercentual < 0 || DespesasFixasPercentual < 0)
            throw new ArgumentException("Imposto, taxa e despesas não podem ser negativos.", "despesas");
        if (TotalPercentual >= 100)
            throw new ArgumentException("Imposto, taxa de cartão e despesas fixas somam 100% ou mais: nenhum preço cobre.", "despesas");
        return new(decimal.Round(ImpostoPercentual, 2), decimal.Round(TaxaCartaoPercentual, 2),
            decimal.Round(DespesasFixasPercentual, 2));
    }
}

[JsonConverter(typeof(JsonStringEnumConverter<SituacaoDoPreco>))]
public enum SituacaoDoPreco
{
    /// <summary>Sobra dinheiro depois de pagar tudo.</summary>
    Lucro,
    /// <summary>Paga tudo e não sobra nada.</summary>
    Empate,
    /// <summary>Vende acima do custo, mas imposto, taxa, perda e despesas comem o lucro.</summary>
    PrejuizoNasDespesas,
    /// <summary>Vende por menos do que pagou.</summary>
    PrejuizoNaCompra,
}

/// <summary>
/// A conta de um preço de venda, por unidade vendida.
///
/// Perda: se 5% do produto estraga, as 95% vendidas pagam o custo das 100%.
/// Por isso o custo efetivo é custo ÷ (1 − perda).
///
/// Preço mínimo e sugerido usam o markup divisor do varejo:
/// preço = custo efetivo ÷ (1 − (imposto + cartão + despesas fixas + margem)).
/// </summary>
public sealed record CalculoDePreco
{
    public CalculoDePreco(decimal custo, decimal venda, decimal perdaPercentual, ParametrosDeVenda despesas)
    {
        if (custo < 0 || venda < 0)
            throw new ArgumentException("Custo e venda não podem ser negativos.");
        if (perdaPercentual is < 0 or >= 100)
            throw new ArgumentException("A perda fica entre 0% e 99,99%.");

        Custo = custo;
        Venda = venda;
        PerdaPercentual = perdaPercentual;
        Despesas = despesas;

        var custoEfetivo = custo / (1 - perdaPercentual / 100);
        CustoComPerda = Dinheiro(custoEfetivo);
        ValorPerda = Dinheiro(custoEfetivo - custo);
        LucroBruto = Dinheiro(venda - custo);
        MargemBrutaPercentual = venda == 0 ? 0 : Percentual((venda - custo) / venda);
        MarkupPercentual = custo == 0 ? null : Percentual((venda - custo) / custo);
        ValorImposto = Dinheiro(venda * despesas.ImpostoPercentual / 100);
        ValorTaxaCartao = Dinheiro(venda * despesas.TaxaCartaoPercentual / 100);
        ValorDespesasFixas = Dinheiro(venda * despesas.DespesasFixasPercentual / 100);

        var liquido = venda - custoEfetivo - venda * despesas.TotalPercentual / 100;
        LucroLiquido = Dinheiro(liquido);
        MargemLiquidaPercentual = venda == 0 ? 0 : Percentual(liquido / venda);

        var divisor = 1 - despesas.TotalPercentual / 100;
        PrecoMinimo = divisor <= 0 ? null : Dinheiro(custoEfetivo / divisor);

        Situacao = venda < custo ? SituacaoDoPreco.PrejuizoNaCompra
            : LucroLiquido > 0 ? SituacaoDoPreco.Lucro
            : LucroLiquido == 0 ? SituacaoDoPreco.Empate
            : SituacaoDoPreco.PrejuizoNasDespesas;
    }

    public decimal Custo { get; }
    public decimal Venda { get; }
    public decimal PerdaPercentual { get; }
    public ParametrosDeVenda Despesas { get; }

    /// <summary>Custo de cada unidade vendida, já pagando as que se perdem.</summary>
    public decimal CustoComPerda { get; }
    public decimal ValorPerda { get; }

    /// <summary>Venda − custo, sem descontar nada.</summary>
    public decimal LucroBruto { get; }
    /// <summary>Lucro bruto ÷ venda.</summary>
    public decimal MargemBrutaPercentual { get; }
    /// <summary>Lucro bruto ÷ custo. Sem custo, não tem.</summary>
    public decimal? MarkupPercentual { get; }

    public decimal ValorImposto { get; }
    public decimal ValorTaxaCartao { get; }
    public decimal ValorDespesasFixas { get; }

    /// <summary>O que sobra de verdade: venda − custo com perda − imposto − cartão − despesas fixas.</summary>
    public decimal LucroLiquido { get; }
    public decimal MargemLiquidaPercentual { get; }

    /// <summary>Menor preço que não dá prejuízo. Null se as despesas somam 100% ou mais.</summary>
    public decimal? PrecoMinimo { get; }

    public SituacaoDoPreco Situacao { get; }

    /// <summary>Preço para sobrar a margem líquida pedida. Null se não houver preço que chegue lá.</summary>
    public decimal? PrecoSugerido(decimal margemLiquidaPercentual)
    {
        var divisor = 1 - (Despesas.TotalPercentual + margemLiquidaPercentual) / 100;
        return divisor <= 0 ? null : Dinheiro(Custo / (1 - PerdaPercentual / 100) / divisor);
    }

    private static decimal Dinheiro(decimal v) => decimal.Round(v, 2, MidpointRounding.AwayFromZero);
    private static decimal Percentual(decimal fracao) => decimal.Round(fracao * 100, 2, MidpointRounding.AwayFromZero);
}
