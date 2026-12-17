using GerentAll.Domain.Enums;

namespace GerentAll.Domain.Fiscal;

/// <summary>
/// O que a NFC-e precisa saber de cada produto vendido. Tudo pode ficar
/// incompleto no cadastro: <see cref="Pendencias"/> diz o que falta para
/// o produto sair numa nota.
/// </summary>
public sealed record FiscalDoProduto
{
    public const decimal AliquotaIcmsMaxima = 40m;

    public static readonly FiscalDoProduto Vazio = new();

    /// <summary>Nomenclatura Comum do Mercosul: 8 números.</summary>
    public string? Ncm { get; private init; }

    /// <summary>Código Especificador da Substituição Tributária: 7 números.</summary>
    public string? Cest { get; private init; }

    public OrigemDaMercadoria Origem { get; private init; } = OrigemDaMercadoria.Nacional;
    public TributacaoIcms Icms { get; private init; } = TributacaoIcms.Tributado;

    /// <summary>Alíquota de ICMS da venda. Só a loja fora do Simples precisa.</summary>
    public decimal? AliquotaIcms { get; private init; }

    public TributacaoPisCofins PisCofins { get; private init; } = TributacaoPisCofins.Normal;

    private FiscalDoProduto() { }

    /// <summary>Confere e limpa cada campo. NCM e CEST aceitam pontos: "1006.30.21".</summary>
    public static FiscalDoProduto Criar(
        string? ncm,
        string? cest,
        OrigemDaMercadoria origem = OrigemDaMercadoria.Nacional,
        TributacaoIcms icms = TributacaoIcms.Tributado,
        decimal? aliquotaIcms = null,
        TributacaoPisCofins pisCofins = TributacaoPisCofins.Normal)
    {
        if (!Enum.IsDefined(origem))
            throw new ArgumentException("Origem da mercadoria inválida.", nameof(origem));
        if (!Enum.IsDefined(icms))
            throw new ArgumentException("Tributação de ICMS inválida.", nameof(icms));
        if (!Enum.IsDefined(pisCofins))
            throw new ArgumentException("Tributação de PIS/Cofins inválida.", nameof(pisCofins));

        var ncmLimpo = SoNumeros(ncm, 8, nameof(ncm), "O NCM tem 8 números (ex.: 1006.30.21).");
        if (ncmLimpo == "00000000")
            throw new ArgumentException("NCM 00000000 é só para serviço. Mercadoria precisa do NCM dela.", nameof(ncm));

        var cestLimpo = SoNumeros(cest, 7, nameof(cest), "O CEST tem 7 números (ex.: 03.007.00).");

        if (aliquotaIcms is { } a && (a <= 0 || a > AliquotaIcmsMaxima))
            throw new ArgumentException(
                $"A alíquota de ICMS fica entre 0 e {AliquotaIcmsMaxima:0}%.", nameof(aliquotaIcms));

        return new FiscalDoProduto
        {
            Ncm = ncmLimpo,
            Cest = cestLimpo,
            Origem = origem,
            Icms = icms,
            // Alíquota só faz sentido no ICMS normal: com ST ou isento, ela não vai na nota.
            AliquotaIcms = icms == TributacaoIcms.Tributado && aliquotaIcms is { } v ? decimal.Round(v, 2) : null,
            PisCofins = pisCofins,
        };
    }

    /// <summary>
    /// Sugestão a partir de um item da nota de compra. O que vier estranho
    /// no XML fica de fora, sem erro: é só um ponto de partida.
    /// </summary>
    public static FiscalDoProduto DaNotaDeCompra(
        string? ncm, string? cest, string? origem, string? situacaoIcms, string? cfop, string? situacaoPis)
    {
        var ncmLido = Numeros(ncm, 8) is { } n && n != "00000000" ? n : null;
        var cestLido = Numeros(cest, 7);

        // Quem compra importado de quem importou revende como "estrangeira, mercado interno".
        var origemLida = byte.TryParse(origem, out var o) && Enum.IsDefined((OrigemDaMercadoria)o)
            ? (OrigemDaMercadoria)o switch
            {
                OrigemDaMercadoria.EstrangeiraImportacaoDireta => OrigemDaMercadoria.EstrangeiraMercadoInterno,
                OrigemDaMercadoria.EstrangeiraImportacaoDiretaSemSimilar => OrigemDaMercadoria.EstrangeiraMercadoInternoSemSimilar,
                var outra => outra,
            }
            : OrigemDaMercadoria.Nacional;

        var icms = SituacoesComSt.Contains(situacaoIcms ?? "") || CfopsComSt.Contains(cfop ?? "")
            ? TributacaoIcms.SubstituicaoTributaria
            : SituacoesIsentas.Contains(situacaoIcms ?? "")
                ? TributacaoIcms.Isento
                : TributacaoIcms.Tributado;

        var pisCofins = situacaoPis switch
        {
            "02" or "03" or "04" => TributacaoPisCofins.Monofasico,
            "06" or "07" => TributacaoPisCofins.AliquotaZero,
            _ => TributacaoPisCofins.Normal,
        };

        return new FiscalDoProduto
        {
            Ncm = ncmLido,
            Cest = cestLido,
            Origem = origemLida,
            Icms = icms,
            PisCofins = pisCofins,
        };
    }

    // CST 10, 60 e 70 e CSOSN 201, 202, 203 e 500: o ICMS-ST já foi retido antes.
    private static readonly HashSet<string> SituacoesComSt = ["10", "60", "70", "201", "202", "203", "500"];
    // CST 40 e 41 e CSOSN 300 e 400: isento, não tributado ou imune.
    private static readonly HashSet<string> SituacoesIsentas = ["40", "41", "300", "400"];
    // Venda (ou transferência) de mercadoria com substituição tributária.
    private static readonly HashSet<string> CfopsComSt = ["5401", "5402", "5403", "5405", "6401", "6402", "6403", "6404"];

    /// <summary>O que falta para o produto sair numa NFC-e, em frases curtas.</summary>
    public IReadOnlyList<string> Pendencias(RegimeTributario? regimeDaLoja)
    {
        var lista = new List<string>();
        if (Ncm is null)
            lista.Add("Falta o NCM.");
        if (Icms == TributacaoIcms.SubstituicaoTributaria && Cest is null)
            lista.Add("Com substituição tributária, precisa do CEST.");
        if (Icms == TributacaoIcms.Tributado && AliquotaIcms is null && !DoSimples(regimeDaLoja) && regimeDaLoja is not null)
            lista.Add("Falta a alíquota de ICMS (a empresa não é do Simples).");
        return lista;
    }

    /// <summary>
    /// Os códigos que vão na NFC-e, pelo regime da loja. É a regra geral de
    /// uma venda dentro do estado: o contador confere os casos especiais.
    /// Sem o regime da loja, não dá para saber (null).
    /// </summary>
    public CodigosDaNfce? Codigos(RegimeTributario? regimeDaLoja)
    {
        if (regimeDaLoja is null)
            return null;

        var simples = DoSimples(regimeDaLoja);
        var cfop = Icms == TributacaoIcms.SubstituicaoTributaria ? "5405" : "5102";
        var situacaoIcms = (Icms, simples) switch
        {
            (TributacaoIcms.SubstituicaoTributaria, true) => "500",
            (TributacaoIcms.SubstituicaoTributaria, false) => "60",
            (TributacaoIcms.Isento, true) => "400",
            (TributacaoIcms.Isento, false) => "40",
            (_, true) => "102",
            (_, false) => "00",
        };
        var situacaoPisCofins = PisCofins switch
        {
            TributacaoPisCofins.Monofasico => "04",
            TributacaoPisCofins.AliquotaZero => "06",
            _ => simples ? "49" : "01",
        };
        return new CodigosDaNfce(cfop, simples, situacaoIcms, situacaoPisCofins);
    }

    private static bool DoSimples(RegimeTributario? regime) =>
        regime is RegimeTributario.SimplesNacional or RegimeTributario.Mei;

    private static string? SoNumeros(string? texto, int tamanho, string campo, string mensagem)
    {
        if (string.IsNullOrWhiteSpace(texto))
            return null;
        return Numeros(texto, tamanho) ?? throw new ArgumentException(mensagem, campo);
    }

    // Tira pontos, traços e espaços; devolve null se não sobrarem exatamente os números pedidos.
    private static string? Numeros(string? texto, int tamanho)
    {
        if (string.IsNullOrWhiteSpace(texto))
            return null;
        var limpo = texto.Trim();
        if (limpo.Any(c => !char.IsAsciiDigit(c) && c is not ('.' or '-' or ' ')))
            return null;
        var numeros = new string(limpo.Where(char.IsAsciiDigit).ToArray());
        return numeros.Length == tamanho ? numeros : null;
    }
}

/// <summary>
/// Códigos da NFC-e de um produto: CFOP, situação do ICMS (CSOSN no Simples
/// e no MEI, CST nos outros regimes) e CST do PIS/Cofins.
/// </summary>
public sealed record CodigosDaNfce(string Cfop, bool Csosn, string SituacaoIcms, string SituacaoPisCofins);
