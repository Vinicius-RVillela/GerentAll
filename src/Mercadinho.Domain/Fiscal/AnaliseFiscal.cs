using System.Globalization;
using System.Text.Json.Serialization;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;

namespace Mercadinho.Domain.Fiscal;

[JsonConverter(typeof(JsonStringEnumConverter<NivelDoAviso>))]
public enum NivelDoAviso { Info, Atencao, Alerta }

public sealed record AvisoFiscal(string Tema, string Titulo, string Texto, NivelDoAviso Nivel);

/// <summary>O que entra no resumo fiscal. Aceita cadastro pela metade.</summary>
public sealed record PerfilDoFornecedor(
    TipoDeFornecedor Tipo,
    SituacaoCadastral? Situacao,
    DateOnly? SituacaoConsultadaEm,
    DadosFiscais Fiscal)
{
    public static PerfilDoFornecedor De(Fornecedor f) =>
        new(f.Tipo, f.Situacao, f.SituacaoConsultadaEm, f.Fiscal);
}

/// <summary>
/// Monta o resumo fiscal de um fornecedor do ponto de vista da loja que
/// compra dele: onde cada imposto é devido, quem paga, o que dá crédito
/// e o que vale conferir. É orientação: a palavra final é do contador.
/// </summary>
public static class AnaliseFiscal
{
    public const int DiasParaConsultarDeNovo = 30;

    private static readonly CultureInfo Br = CultureInfo.GetCultureInfo("pt-BR");

    public static IReadOnlyList<AvisoFiscal> Avaliar(PerfilDoFornecedor p, Loja? loja, DateOnly hoje)
    {
        var avisos = new List<AvisoFiscal>();
        Cadastro(p, hoje, avisos);
        Regime(p, avisos);
        if (p.Fiscal.VendeMercadorias)
            Icms(p, loja, avisos);
        if (p.Fiscal.PrestaServicos)
        {
            Iss(p, loja, avisos);
            RetencoesFederais(p, avisos);
        }
        Reforma(p, hoje, avisos);
        return avisos;
    }

    private static void Cadastro(PerfilDoFornecedor p, DateOnly hoje, List<AvisoFiscal> avisos)
    {
        const string tema = "Cadastro";
        if (p.Tipo == TipoDeFornecedor.PessoaFisica)
        {
            avisos.Add(new(tema, "Pessoa física",
                "Produtor rural emite nota de produtor. Em outras compras de pessoa física, " +
                "a loja pode ter que emitir nota de entrada. Confirme com o contador.",
                NivelDoAviso.Info));
            return;
        }

        switch (p.Situacao)
        {
            case null:
                avisos.Add(new(tema, "Situação na Receita não conferida",
                    "Use \"Consultar na Receita\" para ver se o CNPJ está ativo.", NivelDoAviso.Atencao));
                break;
            case SituacaoCadastral.Ativa when p.SituacaoConsultadaEm is { } data
                                              && hoje.DayNumber - data.DayNumber > DiasParaConsultarDeNovo:
                avisos.Add(new(tema, "Consulta antiga",
                    $"O CNPJ estava ativo em {Data(data)}. Consulte de novo antes de compras grandes.",
                    NivelDoAviso.Atencao));
                break;
            case SituacaoCadastral.Ativa:
                avisos.Add(new(tema, "CNPJ ativo na Receita",
                    p.SituacaoConsultadaEm is { } d ? $"Conferido em {Data(d)}." : "Situação informada à mão.",
                    NivelDoAviso.Info));
                break;
            default:
                avisos.Add(new(tema, $"CNPJ {Nome(p.Situacao.Value).ToUpperInvariant()} na Receita",
                    "Nota de fornecedor com CNPJ irregular pode ser considerada inidônea, e o crédito " +
                    "dos impostos dela pode ser recusado. Não compre antes de resolver.",
                    NivelDoAviso.Alerta));
                break;
        }
    }

    private static void Regime(PerfilDoFornecedor p, List<AvisoFiscal> avisos)
    {
        const string tema = "Regime";
        switch (p.Fiscal.Regime)
        {
            case RegimeTributario.Mei:
                avisos.Add(new(tema, "MEI",
                    "Paga tudo num valor fixo por mês no DAS (INSS + R$ 1 de ICMS e/ou R$ 5 de ISS). " +
                    "Não destaca ICMS na nota e não sofre retenções. Pode faturar até R$ 81 mil por ano.",
                    NivelDoAviso.Info));
                break;
            case RegimeTributario.SimplesNacional:
                avisos.Add(new(tema, "Simples Nacional",
                    "Os impostos vão juntos no DAS, por uma alíquota que muda com o faturamento dele. " +
                    "Por isso o crédito de ICMS e o ISS retido usam o percentual que ele informa na nota.",
                    NivelDoAviso.Info));
                break;
            case RegimeTributario.LucroPresumido:
                avisos.Add(new(tema, "Lucro Presumido",
                    "Regime normal: o ICMS vem destacado nas notas de mercadoria. PIS e Cofins cumulativos (0,65% + 3%).",
                    NivelDoAviso.Info));
                break;
            case RegimeTributario.LucroReal:
                avisos.Add(new(tema, "Lucro Real",
                    "Regime normal: o ICMS vem destacado nas notas de mercadoria. PIS e Cofins não cumulativos (1,65% + 7,6%).",
                    NivelDoAviso.Info));
                break;
            case null when p.Tipo != TipoDeFornecedor.PessoaFisica:
                avisos.Add(new(tema, "Regime não informado",
                    "Sem o regime não dá para saber se a compra gera crédito nem quais retenções valem.",
                    NivelDoAviso.Atencao));
                break;
        }
    }

    private static void Icms(PerfilDoFornecedor p, Loja? loja, List<AvisoFiscal> avisos)
    {
        const string tema = "ICMS";
        var f = p.Fiscal;

        if (f.Uf is null)
            avisos.Add(new(tema, "UF do fornecedor não informada",
                "Sem ela não dá para saber se a compra é dentro do estado ou interestadual.", NivelDoAviso.Atencao));
        else if (loja?.Uf is null)
            avisos.Add(new(tema, "Informe a UF da loja",
                "Em Configurações > Dados da loja. Ela define se a compra é interna ou interestadual.",
                NivelDoAviso.Atencao));
        else if (f.Uf == loja.Uf)
            avisos.Add(new(tema, $"Operação interna ({f.Uf})",
                "Compra para revenda entra com CFOP 1.102 e segue a alíquota interna de ICMS do estado.",
                NivelDoAviso.Info));
        else
            avisos.Add(new(tema, $"Operação interestadual (de {f.Uf} para {loja.Uf})",
                $"Compra para revenda entra com CFOP 2.102. Alíquota interestadual: " +
                $"{Ufs.AliquotaInterestadual(f.Uf, loja.Uf)}% (4% se o produto for importado). " +
                "Produto com substituição tributária ou antecipação pode ter ICMS a pagar na entrada; " +
                "isso depende do NCM de cada produto. Para uso e consumo da loja, há DIFAL.",
                NivelDoAviso.Info));

        if (p.Tipo != TipoDeFornecedor.PessoaFisica && f.ContribuinteIcms is not Enums.ContribuinteIcms.Contribuinte)
            avisos.Add(new(tema, "Quem vende mercadoria costuma ter inscrição estadual",
                "Confira a IE no cadastro de contribuintes do estado (Sintegra). Na NF-e isso é o campo indIEDest.",
                NivelDoAviso.Atencao));

        if (loja?.Regime is RegimeTributario.SimplesNacional or RegimeTributario.Mei)
        {
            avisos.Add(new(tema, "Sua loja é do Simples",
                "Empresa do Simples não aproveita crédito de ICMS das compras.", NivelDoAviso.Info));
            return;
        }

        switch (f.Regime)
        {
            case RegimeTributario.Mei:
                avisos.Add(new(tema, "Sem crédito de ICMS", "MEI não transfere crédito de ICMS.", NivelDoAviso.Atencao));
                break;
            case RegimeTributario.SimplesNacional when f.AliquotaCreditoIcms is { } credito:
                avisos.Add(new(tema, $"Crédito de ICMS de {Percentual(credito)}",
                    "Permitido pelo art. 23 da LC 123, se a nota trouxer a frase \"permite o aproveitamento " +
                    "do crédito de ICMS\" e o valor nos campos próprios (pCredSN e vCredICMSSN).",
                    NivelDoAviso.Info));
                break;
            case RegimeTributario.SimplesNacional:
                avisos.Add(new(tema, "Percentual de crédito não informado",
                    "Fornecedor do Simples informa na nota quanto de crédito de ICMS passa (muda com o faturamento dele). " +
                    "Sem essa informação, não há crédito.",
                    NivelDoAviso.Atencao));
                break;
            case RegimeTributario.LucroPresumido or RegimeTributario.LucroReal:
                avisos.Add(new(tema, "Crédito do ICMS destacado",
                    "Na compra para revenda, a loja credita o ICMS destacado na nota (menos nos produtos com ST).",
                    NivelDoAviso.Info));
                break;
        }
    }

    private static void Iss(PerfilDoFornecedor p, Loja? loja, List<AvisoFiscal> avisos)
    {
        const string tema = "ISS";
        var f = p.Fiscal;

        if (f.CodigoServico is null)
        {
            avisos.Add(new(tema, "Código do serviço não informado",
                "Use o item da lista da LC 116 que vem na nota de serviço (ex.: 7.10 limpeza, 14.01 manutenção). " +
                "É ele que diz onde o ISS é devido.",
                NivelDoAviso.Atencao));
            return;
        }

        // Onde o ISS é devido: regra geral no prestador, exceções no local do serviço ou no tomador.
        var excecao = ServicosLc116.LocalDiferenteDoPrestador(f.CodigoServico);
        bool? devidoNaLoja;
        string onde;
        if (excecao is null)
        {
            onde = $"no município do prestador{(f.Municipio is null ? "" : $" ({f.Municipio})")}, " +
                   "pela regra geral do art. 3º da LC 116";
            devidoNaLoja = MesmoMunicipio(f, loja);
        }
        else
        {
            onde = $"{excecao.Onde} (art. 3º, inciso {excecao.Inciso}, da LC 116)";
            devidoNaLoja = true;
            if (!excecao.SempreNoTomador)
                onde += ". Se o serviço for feito na loja, é o município da loja";
        }
        avisos.Add(new(tema, $"Onde o ISS do item {f.CodigoServico} é devido", $"ISS devido {onde}.", NivelDoAviso.Info));

        // Quem paga: no município do tomador, quem recebe o serviço retém;
        // fora dele, quem presta recolhe.
        if (f.Regime == RegimeTributario.Mei)
        {
            avisos.Add(new(tema, "Quem paga o ISS: o próprio MEI",
                "Já está no DAS, em valor fixo. A loja não retém.", NivelDoAviso.Info));
            return;
        }

        switch (devidoNaLoja)
        {
            case true:
                var porque = ServicosLc116.TomadorResponsavelPelaLei(f.CodigoServico)
                    ? "A própria LC 116 obriga a reter neste serviço (art. 6º, § 2º, II)."
                    : "Para os outros serviços, a retenção vale quando a lei do município manda, o que é comum para empresas.";
                var simples = f.Regime == RegimeTributario.SimplesNacional
                    ? " Fornecedor do Simples: retenha pelo percentual de ISS que ele informar na nota (LC 123, art. 21, § 4º)."
                    : "";
                avisos.Add(new(tema, "Quem paga o ISS: a sua loja (tomador)",
                    "O serviço é tributado no município da loja, então quem recebe o serviço retém o ISS " +
                    $"da nota e recolhe à prefeitura. {porque}{simples}",
                    NivelDoAviso.Atencao));
                break;
            case false:
                avisos.Add(new(tema, "Quem paga o ISS: o prestador",
                    "O ISS é devido no município dele, e ele mesmo recolhe. A loja não retém. " +
                    "Algumas cidades exigem cadastro do prestador de fora (CPOM); sem ele, a loja tem que reter.",
                    NivelDoAviso.Info));
                break;
            default:
                avisos.Add(new(tema, "Não deu para saber quem paga o ISS",
                    "Informe o município do fornecedor e o da loja (em Configurações > Dados da loja).",
                    NivelDoAviso.Atencao));
                break;
        }

        if (f.AliquotaIss is { } aliquota)
            avisos.Add(new(tema, $"Alíquota de ISS: {Percentual(aliquota)}",
                "A LC 116 limita o ISS entre 2% e 5%. De 2029 a 2032 ele diminui aos poucos e dá lugar ao IBS.",
                NivelDoAviso.Info));
        else
            avisos.Add(new(tema, "Alíquota de ISS não informada",
                "Está na nota de serviço ou na lei do município.", NivelDoAviso.Atencao));
    }

    private static void RetencoesFederais(PerfilDoFornecedor p, List<AvisoFiscal> avisos)
    {
        const string tema = "Retenções federais";
        var f = p.Fiscal;

        switch (f.Regime)
        {
            case RegimeTributario.Mei:
                avisos.Add(new(tema, "Sem retenções", "MEI não sofre retenção de IR, PIS/Cofins/CSLL nem INSS.", NivelDoAviso.Info));
                return;
            case RegimeTributario.SimplesNacional:
                avisos.Add(new(tema, "Simples: sem IR e sem CSRF",
                    "Fornecedor do Simples não sofre retenção de IR nem de PIS/Cofins/CSLL " +
                    "(IN SRF 459/2004, art. 3º; IN RFB 765/2007).",
                    NivelDoAviso.Info));
                break;
        }

        if (f.RetemIr)
            avisos.Add(new(tema, p.Tipo == TipoDeFornecedor.PessoaFisica ? "IR na fonte (tabela progressiva)" : "IR na fonte: 1,5%",
                p.Tipo == TipoDeFornecedor.PessoaFisica
                    ? "Pagamento a pessoa física segue a tabela mensal do IR."
                    : "1,5% em serviços profissionais; 1% em limpeza, conservação, segurança e locação de mão de obra.",
                NivelDoAviso.Atencao));
        if (f.RetemCsrf)
            avisos.Add(new(tema, "PIS/Cofins/CSLL na fonte: 4,65%",
                "0,65% de PIS + 3% de Cofins + 1% de CSLL (Lei 10.833/2003, art. 30). " +
                "Se o total retido der até R$ 10, não se recolhe.",
                NivelDoAviso.Atencao));
        if (f.RetemInss)
            avisos.Add(new(tema, "INSS na fonte: 11%",
                p.Tipo == TipoDeFornecedor.PessoaFisica
                    ? "Contribuinte individual: a loja desconta 11% e ainda paga a parte patronal."
                    : f.Regime == RegimeTributario.SimplesNacional
                        ? "No Simples, só vale para atividades do Anexo IV (limpeza, vigilância, obras) com cessão de mão de obra."
                        : "Serviço com cessão de mão de obra ou empreitada (Lei 8.212/1991, art. 31).",
                NivelDoAviso.Atencao));

        if (f is { RetemIr: false, RetemCsrf: false, RetemInss: false }
            && f.Regime is RegimeTributario.LucroPresumido or RegimeTributario.LucroReal)
            avisos.Add(new(tema, "Nenhuma retenção marcada",
                "Marque se o serviço estiver na lista: serviços profissionais, limpeza, conservação, " +
                "vigilância, manutenção, locação de mão de obra.",
                NivelDoAviso.Info));
    }

    private static void Reforma(PerfilDoFornecedor p, DateOnly hoje, List<AvisoFiscal> avisos)
    {
        const string tema = "Reforma tributária";
        var regimeNormal = p.Fiscal.Regime is RegimeTributario.LucroPresumido or RegimeTributario.LucroReal;
        var simples = p.Fiscal.Regime == RegimeTributario.SimplesNacional;

        if (hoje.Year <= 2026 && regimeNormal)
            avisos.Add(new(tema, "IBS e CBS em teste",
                "Em 2026 a nota destaca CBS de 0,9% e IBS de 0,1% só como teste: o valor é compensado " +
                "com PIS/Cofins e não aumenta o custo.",
                NivelDoAviso.Info));
        else if (hoje.Year <= 2026 && p.Fiscal.Regime is RegimeTributario.SimplesNacional or RegimeTributario.Mei)
            avisos.Add(new(tema, "IBS e CBS em teste",
                "Em 2026 o Simples e o MEI estão dispensados de destacar IBS e CBS.", NivelDoAviso.Info));
        else if (hoje.Year is >= 2027 and <= 2028 && regimeNormal)
            avisos.Add(new(tema, "CBS no lugar de PIS e Cofins",
                "Desde 2027 a CBS é cobrada por inteiro e PIS/Cofins acabaram. O IBS segue em 0,1% até 2028.",
                NivelDoAviso.Info));

        if (simples)
            avisos.Add(p.Fiscal.IbsCbsRegimeRegular
                ? new(tema, "IBS e CBS por fora",
                    "Este fornecedor do Simples recolhe IBS e CBS no regime regular: a compra dá crédito integral.",
                    NivelDoAviso.Info)
                : new(tema, "Crédito de IBS e CBS limitado",
                    "A partir de 2027, comprando de quem fica com IBS e CBS dentro do DAS, o crédito é só o " +
                    "valor pago no Simples. Se ele optar pelo regime regular, o crédito é integral.",
                    NivelDoAviso.Info));
    }

    private static bool? MesmoMunicipio(DadosFiscais f, Loja? loja)
    {
        if (loja is null)
            return null;
        if (f.CodigoMunicipio is not null && loja.CodigoMunicipio is not null)
            return f.CodigoMunicipio == loja.CodigoMunicipio;
        if (f.Municipio is null || loja.Municipio is null || f.Uf is null || loja.Uf is null)
            return null;
        return f.Uf == loja.Uf
               && string.Compare(f.Municipio, loja.Municipio, Br, CompareOptions.IgnoreCase | CompareOptions.IgnoreNonSpace) == 0;
    }

    private static string Data(DateOnly d) => d.ToString("dd/MM/yyyy", Br);
    private static string Percentual(decimal v) => v.ToString("0.##", Br) + "%";

    private static string Nome(SituacaoCadastral s) => s switch
    {
        SituacaoCadastral.Nula => "Nula",
        SituacaoCadastral.Suspensa => "Suspensa",
        SituacaoCadastral.Inapta => "Inapta",
        SituacaoCadastral.Baixada => "Baixada",
        _ => "Ativa",
    };
}
