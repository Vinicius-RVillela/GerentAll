namespace Mercadinho.Domain.ValueObjects;

/// <summary>
/// CNPJ de empresa: 12 caracteres (números ou, desde julho de 2026, letras
/// maiúsculas) e 2 dígitos verificadores. Os CNPJs só de números continuam
/// valendo; a conta dos dígitos é a mesma para os dois.
/// </summary>
public readonly record struct Cnpj
{
    private static readonly int[] PesosPrimeiroDigito = [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
    private static readonly int[] PesosSegundoDigito  = [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];

    public string Valor { get; }

    private Cnpj(string valor) => Valor = valor;

    public bool EstaPreenchido => Valor is not null;

    /// <summary>Tem letra? (CNPJ alfanumérico, emitido a partir de julho de 2026)</summary>
    public bool EhAlfanumerico => EstaPreenchido && Valor.Any(char.IsAsciiLetter);

    public static bool TentarCriar(string? texto, out Cnpj cnpj)
    {
        cnpj = default;
        if (texto is null)
            return false;

        var limpo = texto.Trim()
            .Replace(".", "")
            .Replace("/", "")
            .Replace("-", "")
            .ToUpperInvariant();

        if (limpo.Length != 14)
            return false;

        // Base: números ou letras A-Z. Dígitos verificadores: só números.
        if (!limpo[..12].All(c => char.IsAsciiDigit(c) || char.IsAsciiLetterUpper(c)))
            return false;
        if (!limpo[12..].All(char.IsAsciiDigit))
            return false;

        // 00000000000000, 11111111111111... passam na conta, mas não existem.
        if (limpo.All(c => c == limpo[0]))
            return false;

        if (CalcularDigito(limpo[..12], PesosPrimeiroDigito) != limpo[12] - '0')
            return false;
        if (CalcularDigito(limpo[..13], PesosSegundoDigito) != limpo[13] - '0')
            return false;

        cnpj = new Cnpj(limpo);
        return true;
    }

    public static Cnpj Criar(string texto) =>
        TentarCriar(texto, out var cnpj)
            ? cnpj
            : throw new ArgumentException($"CNPJ inválido: '{texto}'.", nameof(texto));

    // Cada caractere vale o código ASCII menos 48: '0'..'9' = 0..9, 'A' = 17, 'Z' = 42.
    private static int CalcularDigito(string caracteres, int[] pesos)
    {
        var soma = 0;
        for (var i = 0; i < pesos.Length; i++)
            soma += (caracteres[i] - '0') * pesos[i];

        var resto = soma % 11;
        return resto < 2 ? 0 : 11 - resto;
    }

    public string Formatado => EstaPreenchido
        ? $"{Valor[..2]}.{Valor[2..5]}.{Valor[5..8]}/{Valor[8..12]}-{Valor[12..]}"
        : string.Empty;

    public override string ToString() => Valor ?? string.Empty;
}
