using System.Text.Json.Serialization;

namespace Mercadinho.Domain.Enums;

/// <summary>Como o produto é vendido e contado no estoque.</summary>
[JsonConverter(typeof(JsonStringEnumConverter<Unidade>))]
public enum Unidade
{
    /// <summary>Unidade (ex.: 1 lata de refrigerante).</summary>
    UN = 1,
    /// <summary>Quilograma (ex.: 0,350 kg de queijo).</summary>
    KG = 2,
    /// <summary>Caixa (ex.: 1 caixa com 12 leites).</summary>
    CX = 3,
    /// <summary>Litro (ex.: 2,5 L de óleo a granel).</summary>
    L = 4,
    /// <summary>Fardo (ex.: 1 fardo com 6 refrigerantes).</summary>
    FD = 5,
}
