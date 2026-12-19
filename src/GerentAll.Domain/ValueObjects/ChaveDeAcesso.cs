namespace GerentAll.Domain.ValueObjects;

/// <summary>
/// Chave de acesso da NF-e: 44 caracteres.
/// UF(2) AAMM(4) CNPJ do emitente(14) modelo(2) série(3) número(9)
/// tipo de emissão(1) código numérico(8) dígito verificador(1).
/// Com o CNPJ alfanumérico, as 14 posições do CNPJ podem ter letras; o
/// dígito usa a mesma conta (código ASCII − 48), com pesos de 2 a 9.
/// </summary>
public readonly record struct ChaveDeAcesso
{
    public string Valor { get; }

    private ChaveDeAcesso(string valor) => Valor = valor;

    public string CnpjDoEmitente => Valor[6..20];
    public int Modelo => int.Parse(Valor[20..22]);
    public int Serie => int.Parse(Valor[22..25]);
    public int Numero => int.Parse(Valor[25..34]);

    public static bool TentarCriar(string? texto, out ChaveDeAcesso chave) => TentarCriar(texto, out chave, true);

    private static bool TentarCriar(string? texto, out ChaveDeAcesso chave, bool conferirDigito)
    {
        chave = default;
        var limpo = texto?.Trim().Replace(" ", "").ToUpperInvariant();
        if (limpo is null || limpo.Length != 44)
            return false;
        if (!limpo[..6].All(char.IsAsciiDigit)
            || !limpo[6..20].All(c => char.IsAsciiDigit(c) || char.IsAsciiLetterUpper(c))
            || !limpo[20..].All(char.IsAsciiDigit))
            return false;

        if (conferirDigito && DigitoVerificador(limpo[..43]) != limpo[43] - '0')
            return false;

        chave = new ChaveDeAcesso(limpo);
        return true;
    }

    /// <summary>Módulo 11, pesos de 2 a 9 da direita para a esquerda (resto 0 ou 1 vira dígito 0).</summary>
    private static int DigitoVerificador(string quarentaETres)
    {
        var soma = 0;
        for (var i = 0; i < 43; i++)
            soma += (quarentaETres[42 - i] - '0') * (2 + i % 8);
        var resto = soma % 11;
        return resto < 2 ? 0 : 11 - resto;
    }

    /// <summary>Os modelos de documento fiscal eletrônico que o programa conhece.</summary>
    public const int ModeloNfe = 55;
    public const int ModeloNfce = 65;

    /// <summary>Tipo de emissão normal (tpEmis 1). A contingência offline da NFC-e é o 9.</summary>
    public const int EmissaoNormal = 1;

    /// <summary>
    /// Monta a chave de uma nota nossa a partir das partes, com o dígito verificador.
    /// <paramref name="codigoNumerico"/> (cNF, 8 números) tem de ser sorteado e diferente do número da nota.
    /// </summary>
    public static ChaveDeAcesso Montar(int codigoDaUf, DateOnly emissao, string cnpjDoEmitente, int modelo, int serie,
        int numero, int tipoDeEmissao, int codigoNumerico)
    {
        if (codigoDaUf is < 11 or > 53)
            throw new ArgumentException("Código da UF inválido.", nameof(codigoDaUf));
        if (modelo is not (ModeloNfe or ModeloNfce))
            throw new ArgumentException("Modelo inválido: 55 (NF-e) ou 65 (NFC-e).", nameof(modelo));
        if (serie is < 0 or > 999)
            throw new ArgumentException("A série fica entre 0 e 999.", nameof(serie));
        if (numero is < 1 or > 999_999_999)
            throw new ArgumentException("O número da nota fica entre 1 e 999.999.999.", nameof(numero));
        if (tipoDeEmissao is < 1 or > 9)
            throw new ArgumentException("Tipo de emissão inválido.", nameof(tipoDeEmissao));
        if (codigoNumerico is < 0 or > 99_999_999)
            throw new ArgumentException("O código numérico (cNF) tem 8 números.", nameof(codigoNumerico));
        if (codigoNumerico == numero)
            throw new ArgumentException("O código numérico (cNF) não pode ser igual ao número da nota.", nameof(codigoNumerico));

        var cnpj = cnpjDoEmitente?.Trim().ToUpperInvariant() ?? "";
        var semDigito = $"{codigoDaUf:00}{emissao:yyMM}{cnpj}{modelo:00}{serie:000}{numero:000000000}{tipoDeEmissao}{codigoNumerico:00000000}";
        if (!TentarCriar(semDigito + "0", out _, conferirDigito: false))
            throw new ArgumentException("O CNPJ do emitente tem 14 posições (números e letras).", nameof(cnpjDoEmitente));
        return new ChaveDeAcesso(semDigito + DigitoVerificador(semDigito));
    }

    public static ChaveDeAcesso Criar(string texto) =>
        TentarCriar(texto, out var chave)
            ? chave
            : throw new ArgumentException("Chave de acesso inválida.", nameof(texto));

    /// <summary>Em grupos de 4, como vem no DANFE.</summary>
    public string Formatada
    {
        get
        {
            var v = Valor;
            return v is null ? "" : string.Join(' ', Enumerable.Range(0, 11).Select(i => v.Substring(i * 4, 4)));
        }
    }

    public override string ToString() => Valor ?? string.Empty;
}
