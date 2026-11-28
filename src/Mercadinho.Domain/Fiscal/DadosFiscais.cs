using System.Text.Json.Serialization;
using Mercadinho.Domain.Enums;

namespace Mercadinho.Domain.Fiscal;

/// <summary>
/// Como o fornecedor é tributado. Quase tudo é opcional: o dono da loja
/// pode não saber tudo na hora. O que for informado precisa fazer sentido
/// junto, e o resumo fiscal avisa o que está faltando.
/// </summary>
public sealed record DadosFiscais
{
    public const int TamanhoMaximoInscricaoMunicipal = 20;
    public const decimal AliquotaMaximaCreditoIcms = 18m;

    public RegimeTributario? Regime { get; init; }
    public ContribuinteIcms? ContribuinteIcms { get; init; }
    public string? InscricaoEstadual { get; init; }
    public string? InscricaoMunicipal { get; init; }
    public string? Uf { get; init; }
    public string? Municipio { get; init; }
    /// <summary>Código IBGE do município, 7 números.</summary>
    public string? CodigoMunicipio { get; init; }

    public Fornecimento Fornecimento { get; init; } = Fornecimento.Mercadorias;

    // Mercadorias
    /// <summary>Percentual de crédito de ICMS que o fornecedor do Simples informa na nota (art. 23 da LC 123).</summary>
    public decimal? AliquotaCreditoIcms { get; init; }
    /// <summary>Fornecedor do Simples que optou por recolher IBS e CBS por fora (a partir de 2027).</summary>
    public bool IbsCbsRegimeRegular { get; init; }

    // Serviços
    /// <summary>Item da lista da LC 116, como "7.10".</summary>
    public string? CodigoServico { get; init; }
    public decimal? AliquotaIss { get; init; }
    public bool RetemIr { get; init; }
    public bool RetemCsrf { get; init; }
    public bool RetemInss { get; init; }

    [JsonIgnore]
    public bool VendeMercadorias => Fornecimento is Fornecimento.Mercadorias or Fornecimento.Ambos;
    [JsonIgnore]
    public bool PrestaServicos => Fornecimento is Fornecimento.Servicos or Fornecimento.Ambos;

    /// <summary>
    /// Confere as regras e devolve uma cópia limpa. Campos que não se
    /// aplicam (ex.: ISS de quem só vende mercadoria) são apagados.
    /// </summary>
    public DadosFiscais Normalizar(TipoDeFornecedor tipo)
    {
        if (!Enum.IsDefined(Fornecimento))
            throw new ArgumentException("Informe se o fornecedor vende mercadorias, serviços ou os dois.", nameof(Fornecimento));

        var regime = ConferirRegime(tipo);
        var (uf, municipio, codigo) = Ufs.ValidarLocal(Uf, Municipio, CodigoMunicipio);
        var ie = ConferirInscricaoEstadual();
        var im = Limpar(InscricaoMunicipal);
        if (im?.Length > TamanhoMaximoInscricaoMunicipal)
            throw new ArgumentException(
                $"A inscrição municipal pode ter no máximo {TamanhoMaximoInscricaoMunicipal} caracteres.",
                nameof(InscricaoMunicipal));

        var limpo = this with
        {
            Regime = regime,
            Uf = uf,
            Municipio = municipio,
            CodigoMunicipio = codigo,
            InscricaoEstadual = ie,
            InscricaoMunicipal = im,
        };

        limpo = VendeMercadorias
            ? limpo.ConferirMercadorias()
            : limpo with { AliquotaCreditoIcms = null, IbsCbsRegimeRegular = false };

        return PrestaServicos
            ? limpo.ConferirServicos(tipo)
            : limpo with { CodigoServico = null, AliquotaIss = null, RetemIr = false, RetemCsrf = false, RetemInss = false };
    }

    private RegimeTributario? ConferirRegime(TipoDeFornecedor tipo)
    {
        if (Regime is { } r && !Enum.IsDefined(r))
            throw new ArgumentException("Regime tributário inválido.", nameof(Regime));

        return tipo switch
        {
            TipoDeFornecedor.Mei when Regime is null or RegimeTributario.Mei => RegimeTributario.Mei,
            TipoDeFornecedor.Mei => throw new ArgumentException(
                "Fornecedor MEI tem o regime MEI.", nameof(Regime)),
            TipoDeFornecedor.Empresa when Regime == RegimeTributario.Mei => throw new ArgumentException(
                "Para o regime MEI, escolha o tipo MEI.", nameof(Regime)),
            TipoDeFornecedor.PessoaFisica when Regime is not null => throw new ArgumentException(
                "Pessoa física não tem regime tributário de empresa.", nameof(Regime)),
            _ => Regime,
        };
    }

    private string? ConferirInscricaoEstadual()
    {
        if (ContribuinteIcms is { } c && !Enum.IsDefined(c))
            throw new ArgumentException("Indicador de contribuinte de ICMS inválido.", nameof(ContribuinteIcms));

        var ie = Limpar(InscricaoEstadual)?.Replace(".", "").Replace("-", "").Replace("/", "").Replace(" ", "");
        if (ie is not null && ie.Equals("ISENTO", StringComparison.OrdinalIgnoreCase))
            ie = null;

        switch (ContribuinteIcms)
        {
            case Enums.ContribuinteIcms.Contribuinte when ie is null:
                throw new ArgumentException("Contribuinte de ICMS precisa da inscrição estadual.", nameof(InscricaoEstadual));
            case Enums.ContribuinteIcms.Isento:
                return null;   // isento de inscrição: a nota vai sem IE
        }

        if (ie is not null && (ie.Length is < 2 or > 14 || !ie.All(char.IsAsciiDigit)))
            throw new ArgumentException("A inscrição estadual tem de 2 a 14 números.", nameof(InscricaoEstadual));

        return ie;
    }

    private DadosFiscais ConferirMercadorias()
    {
        var credito = AliquotaCreditoIcms;
        if (credito is not null)
        {
            if (Regime != RegimeTributario.SimplesNacional)
                throw new ArgumentException(
                    "Percentual de crédito de ICMS só existe para fornecedor do Simples Nacional (art. 23 da LC 123).",
                    nameof(AliquotaCreditoIcms));
            if (credito <= 0 || credito > AliquotaMaximaCreditoIcms)
                throw new ArgumentException(
                    $"O crédito de ICMS precisa ficar entre 0 e {AliquotaMaximaCreditoIcms}%.",
                    nameof(AliquotaCreditoIcms));
        }

        return this with
        {
            AliquotaCreditoIcms = credito is null ? null : decimal.Round(credito.Value, 2),
            IbsCbsRegimeRegular = IbsCbsRegimeRegular && Regime == RegimeTributario.SimplesNacional,
        };
    }

    private DadosFiscais ConferirServicos(TipoDeFornecedor tipo)
    {
        string? codigo = null;
        if (!string.IsNullOrWhiteSpace(CodigoServico))
        {
            if (!ServicosLc116.TentarNormalizar(CodigoServico, out var normalizado))
                throw new ArgumentException(
                    "Código de serviço inválido. Use o item da lista da LC 116, como 7.10.", nameof(CodigoServico));
            codigo = normalizado;
        }

        var iss = AliquotaIss;
        if (iss is not null)
        {
            if (tipo == TipoDeFornecedor.Mei)
                throw new ArgumentException("O MEI paga o ISS em valor fixo no DAS, sem alíquota.", nameof(AliquotaIss));

            var minimo = codigo is not null && ServicosLc116.PodeFicarAbaixoDoMinimo(codigo)
                ? 0m : ServicosLc116.AliquotaMinima;
            if (iss <= 0 || iss < minimo || iss > ServicosLc116.AliquotaMaxima)
                throw new ArgumentException(
                    $"A alíquota de ISS fica entre {minimo:0.##}% e {ServicosLc116.AliquotaMaxima:0.##}% (LC 116, arts. 8º e 8º-A).",
                    nameof(AliquotaIss));
            iss = decimal.Round(iss.Value, 2);
        }

        var simplesOuMei = Regime is RegimeTributario.SimplesNacional or RegimeTributario.Mei;
        if (Regime == RegimeTributario.Mei && (RetemIr || RetemCsrf || RetemInss))
            throw new ArgumentException("MEI não sofre retenção de IR, CSRF nem INSS.", nameof(RetemIr));
        if (simplesOuMei && (RetemIr || RetemCsrf))
            throw new ArgumentException(
                "Fornecedor do Simples Nacional não sofre retenção de IR nem de PIS/Cofins/CSLL.", nameof(RetemIr));
        if (tipo == TipoDeFornecedor.PessoaFisica && RetemCsrf)
            throw new ArgumentException("A retenção de PIS/Cofins/CSLL só vale entre empresas.", nameof(RetemCsrf));

        return this with { CodigoServico = codigo, AliquotaIss = iss };
    }

    private static string? Limpar(string? texto) => string.IsNullOrWhiteSpace(texto) ? null : texto.Trim();
}
