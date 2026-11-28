namespace Mercadinho.Domain.ValueObjects;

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

    public static bool TentarCriar(string? texto, out ChaveDeAcesso chave)
    {
        chave = default;
        var limpo = texto?.Trim().Replace(" ", "").ToUpperInvariant();
        if (limpo is null || limpo.Length != 44)
            return false;
        if (!limpo[..6].All(char.IsAsciiDigit)
            || !limpo[6..20].All(c => char.IsAsciiDigit(c) || char.IsAsciiLetterUpper(c))
            || !limpo[20..].All(char.IsAsciiDigit))
            return false;

        var soma = 0;
        for (var i = 0; i < 43; i++)
            soma += (limpo[42 - i] - '0') * (2 + i % 8);
        var resto = soma % 11;
        var digito = resto < 2 ? 0 : 11 - resto;
        if (digito != limpo[43] - '0')
            return false;

        chave = new ChaveDeAcesso(limpo);
        return true;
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
