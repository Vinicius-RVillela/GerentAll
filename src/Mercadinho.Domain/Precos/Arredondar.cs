namespace Mercadinho.Domain.Precos;

/// <summary>Uma regra só de arredondamento de dinheiro para o sistema todo.</summary>
public static class Arredondar
{
    /// <summary>
    /// Para o centavo, com o meio para cima (2,345 → 2,35), como na
    /// calculadora. O padrão do .NET arredondaria 2,345 para 2,34.
    /// </summary>
    public static decimal Centavos(decimal valor) => decimal.Round(valor, 2, MidpointRounding.AwayFromZero);
}
