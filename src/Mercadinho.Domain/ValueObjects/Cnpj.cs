namespace Mercadinho.Domain.ValueObjects;

/// <summary>
/// CNPJ de empresa: 14 números. Só pode ser criado se os
/// dois dígitos verificadores estiverem corretos.
/// </summary>
public readonly record struct Cnpj
{
    private static readonly int[] PesosPrimeiroDigito = [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
    private static readonly int[] PesosSegundoDigito  = [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];

    public string Valor { get; }

    private Cnpj(string valor) => Valor = valor;


    public bool EstaPreenchido => Valor is not null;

    public static bool TentarCriar(string? texto, out Cnpj cnpj)
    {
        cnpj = default;

        // Passo 1: texto nulo não é CNPJ
        if (texto is null)
            return false;

        // Passo 2: tirar espaços das pontas e a pontuação
        var limpo = texto.Trim()
            .Replace(".", "")
            .Replace("/", "")
            .Replace("-", "");

        // Passo 3: precisa ter 14 caracteres, todos dígitos
        if (limpo.Length != 14)
            return false;
        if (!limpo.All(char.IsAsciiDigit))
            return false;

        // Passo 4: rejeitar 00000000000000, 11111111111111...
        if (limpo.All(c => c == limpo[0]))
            return false;

        // Passo 5: primeiro dígito verificador
        var dv1 = CalcularDigito(limpo[..12], PesosPrimeiroDigito);
        if (dv1 != limpo[12] - '0')
            return false;

        // Passo 6: segundo dígito verificador
        var dv2 = CalcularDigito(limpo[..13], PesosSegundoDigito);
        if (dv2 != limpo[13] - '0')
            return false;

        // Passo 7: passou em tudo
        cnpj = new Cnpj(limpo);
        return true;
    }

    public static Cnpj Criar(string texto) =>
        TentarCriar(texto, out var cnpj)
            ? cnpj
            : throw new ArgumentException($"CNPJ inválido: '{texto}'.", nameof(texto));

    private static int CalcularDigito(string digitos, int[] pesos)
    {
        var soma = 0;

        for (var i = 0; i < pesos.Length; i++)
        {
            var numero = digitos[i] - '0';
            soma += numero * pesos[i];
        }

        var resto = soma % 11;

        if (resto < 2)
            return 0;

        return 11 - resto;
    }

    /// <summary>
    public string Formatado => EstaPreenchido
        ? $"{Valor[..2]}.{Valor[2..5]}.{Valor[5..8]}/{Valor[8..12]}-{Valor[12..]}"
        : string.Empty;

    public override string ToString() => Valor ?? string.Empty;
}