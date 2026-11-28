namespace Mercadinho.Domain.ValueObjects;

/// <summary>CPF: 11 números, sendo os 2 últimos dígitos verificadores.</summary>
public readonly record struct Cpf
{
    public string Valor { get; }

    private Cpf(string valor) => Valor = valor;

    public bool EstaPreenchido => Valor is not null;

    public static bool TentarCriar(string? texto, out Cpf cpf)
    {
        cpf = default;
        if (texto is null)
            return false;

        var limpo = texto.Trim().Replace(".", "").Replace("-", "");

        if (limpo.Length != 11 || !limpo.All(char.IsAsciiDigit))
            return false;
        if (limpo.All(c => c == limpo[0]))
            return false;

        if (CalcularDigito(limpo[..9]) != limpo[9] - '0')
            return false;
        if (CalcularDigito(limpo[..10]) != limpo[10] - '0')
            return false;

        cpf = new Cpf(limpo);
        return true;
    }

    public static Cpf Criar(string texto) =>
        TentarCriar(texto, out var cpf)
            ? cpf
            : throw new ArgumentException($"CPF inválido: '{texto}'.", nameof(texto));

    // Pesos de 10 a 2 para o 1º dígito e de 11 a 2 para o 2º.
    private static int CalcularDigito(string digitos)
    {
        var peso = digitos.Length + 1;
        var soma = 0;
        foreach (var c in digitos)
            soma += (c - '0') * peso--;

        var resto = soma % 11;
        return resto < 2 ? 0 : 11 - resto;
    }

    public string Formatado => EstaPreenchido
        ? $"{Valor[..3]}.{Valor[3..6]}.{Valor[6..9]}-{Valor[9..]}"
        : string.Empty;

    public override string ToString() => Valor ?? string.Empty;
}
