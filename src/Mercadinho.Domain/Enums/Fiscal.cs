using System.Text.Json.Serialization;

namespace Mercadinho.Domain.Enums;

// Os enums fiscais vão e voltam da API como texto ("SimplesNacional"),
// que é mais fácil de ler do que número.

[JsonConverter(typeof(JsonStringEnumConverter<TipoDeFornecedor>))]
public enum TipoDeFornecedor
{
    /// <summary>Empresa com CNPJ (LTDA, S.A., EIRELI antiga, SLU...).</summary>
    Empresa = 1,
    /// <summary>Microempreendedor individual: tem CNPJ, paga tudo num DAS fixo.</summary>
    Mei = 2,
    /// <summary>Pessoa física com CPF (ex.: produtor rural, autônomo).</summary>
    PessoaFisica = 3,
}

/// <summary>Situação do CNPJ na Receita Federal. Os números são os códigos da própria Receita.</summary>
[JsonConverter(typeof(JsonStringEnumConverter<SituacaoCadastral>))]
public enum SituacaoCadastral
{
    Nula = 1,
    Ativa = 2,
    Suspensa = 3,
    Inapta = 4,
    Baixada = 8,
}

[JsonConverter(typeof(JsonStringEnumConverter<RegimeTributario>))]
public enum RegimeTributario
{
    Mei = 1,
    SimplesNacional = 2,
    LucroPresumido = 3,
    LucroReal = 4,
}

/// <summary>
/// Indicador da IE do destinatário na NF-e (campo indIEDest).
/// Os números são os mesmos da nota.
/// </summary>
[JsonConverter(typeof(JsonStringEnumConverter<ContribuinteIcms>))]
public enum ContribuinteIcms
{
    /// <summary>Tem inscrição estadual e recolhe ICMS.</summary>
    Contribuinte = 1,
    /// <summary>Contribuinte dispensado de inscrição estadual.</summary>
    Isento = 2,
    NaoContribuinte = 9,
}

[JsonConverter(typeof(JsonStringEnumConverter<Fornecimento>))]
public enum Fornecimento
{
    Mercadorias = 1,
    Servicos = 2,
    Ambos = 3,
}
