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

/// <summary>Origem da mercadoria (campo orig da nota). Os números são os da tabela da SEFAZ.</summary>
[JsonConverter(typeof(JsonStringEnumConverter<OrigemDaMercadoria>))]
public enum OrigemDaMercadoria : byte
{
    Nacional = 0,
    EstrangeiraImportacaoDireta = 1,
    EstrangeiraMercadoInterno = 2,
    NacionalConteudoImportadoAcima40 = 3,
    NacionalProcessoBasico = 4,
    NacionalConteudoImportadoAte40 = 5,
    EstrangeiraImportacaoDiretaSemSimilar = 6,
    EstrangeiraMercadoInternoSemSimilar = 7,
    NacionalConteudoImportadoAcima70 = 8,
}

/// <summary>Como o ICMS da venda é tratado. O CFOP e o CSOSN (ou CST) saem daqui e do regime da loja.</summary>
[JsonConverter(typeof(JsonStringEnumConverter<TributacaoIcms>))]
public enum TributacaoIcms
{
    /// <summary>Venda normal: CFOP 5102.</summary>
    Tributado = 1,
    /// <summary>O ICMS já foi pago antes, por substituição tributária: CFOP 5405 e precisa do CEST.</summary>
    SubstituicaoTributaria = 2,
    /// <summary>Isento ou não tributado (ex.: hortifrúti).</summary>
    Isento = 3,
}

/// <summary>Como o PIS e a Cofins da venda são tratados.</summary>
[JsonConverter(typeof(JsonStringEnumConverter<TributacaoPisCofins>))]
public enum TributacaoPisCofins
{
    Normal = 1,
    /// <summary>Pago de uma vez pelo fabricante (bebidas, remédios, cosméticos...): a revenda fica com alíquota zero.</summary>
    Monofasico = 2,
    /// <summary>Alíquota zero ou isento (ex.: arroz, feijão, hortifrúti).</summary>
    AliquotaZero = 3,
}

/// <summary>Ambiente da NFC-e na SEFAZ (campo tpAmb).</summary>
[JsonConverter(typeof(JsonStringEnumConverter<AmbienteDaNfce>))]
public enum AmbienteDaNfce
{
    Producao = 1,
    /// <summary>Teste: a nota não vale como documento fiscal.</summary>
    Homologacao = 2,
}
