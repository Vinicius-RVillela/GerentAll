using System.Collections.Concurrent;
using System.Diagnostics.CodeAnalysis;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;

namespace GerentAll.Domain.Enums;

/// <summary>
/// Como o produto é vendido e contado no estoque (tabela <c>unidade</c>).
/// As do sistema (UN, KG, M...) existem sempre; a empresa pode criar outras
/// (ex.: ROLO), a partir do id <see cref="PrimeiroIdDaEmpresa"/>. Duas unidades
/// são iguais quando têm o mesmo id. No JSON vai só a sigla ("KG").
/// </summary>
[JsonConverter(typeof(UnidadeJson))]
public sealed partial class Unidade : IEquatable<Unidade>
{
    public const int TamanhoMaximoSigla = 6;
    public const int TamanhoMaximoNome = 50;
    public const byte MaximoDeCasas = 3;
    public const byte PrimeiroIdDaEmpresa = 50;

    public byte Id { get; }
    public string Sigla { get; }
    public string Nome { get; }

    /// <summary>Casas decimais da quantidade: 0 = só inteiro (1 lata), 3 = 0,350 kg.</summary>
    public byte CasasDecimais { get; }

    /// <summary>Desativada não entra em produto novo; quem já usa continua.</summary>
    public bool Ativa { get; }

    public bool DoSistema => Id < PrimeiroIdDaEmpresa;

    public Unidade(byte id, string sigla, string nome, byte casasDecimais, bool ativa = true)
    {
        if (id == 0)
            throw new ArgumentException("Unidade sem id.", nameof(id));
        Id = id;
        Sigla = ConferirSigla(sigla);
        Nome = ConferirNome(nome);
        CasasDecimais = ConferirCasas(casasDecimais);
        Ativa = ativa;
    }

    public static readonly Unidade UN = new(1, "UN", "Unidade", 0);
    public static readonly Unidade KG = new(2, "KG", "Quilograma", 3);
    public static readonly Unidade CX = new(3, "CX", "Caixa", 0);
    public static readonly Unidade L = new(4, "L", "Litro", 3);
    public static readonly Unidade FD = new(5, "FD", "Fardo", 0);
    public static readonly Unidade M = new(6, "M", "Metro", 2);
    public static readonly Unidade M2 = new(7, "M2", "Metro quadrado", 2);
    public static readonly Unidade PC = new(8, "PC", "Peça", 0);
    public static readonly Unidade PAR = new(9, "PAR", "Par", 0);
    public static readonly Unidade SC = new(10, "SC", "Saco", 0);
    public static readonly Unidade H = new(11, "H", "Hora", 2);

    public static IReadOnlyList<Unidade> DoSistemaTodas { get; } = [UN, KG, CX, L, FD, M, M2, PC, PAR, SC, H];

    public bool AceitaFracao => CasasDecimais > 0;

    /// <summary>A quantidade cabe nas casas da unidade (1,5 em UN não cabe).</summary>
    public bool Cabe(decimal quantidade) => decimal.Round(quantidade, CasasDecimais) == quantidade;

    /// <summary>A mesma unidade com outro nome, casas ou situação (o id e a sigla não mudam).</summary>
    public Unidade Com(string? nome = null, byte? casas = null, bool? ativa = null) =>
        new(Id, Sigla, nome ?? Nome, casas ?? CasasDecimais, ativa ?? Ativa);

    public static string ConferirSigla(string? sigla)
    {
        var limpa = (sigla ?? "").Trim().ToUpperInvariant();
        if (!FormatoDaSigla().IsMatch(limpa))
            throw new ArgumentException(
                $"A sigla tem de 1 a {TamanhoMaximoSigla} letras ou números e começa com letra (ex.: ROLO, M2).", nameof(sigla));
        return limpa;
    }

    private static string ConferirNome(string? nome)
    {
        var limpo = (nome ?? "").Trim();
        if (limpo.Length is 0 or > TamanhoMaximoNome)
            throw new ArgumentException($"O nome da unidade tem de 1 a {TamanhoMaximoNome} caracteres.", nameof(nome));
        return limpo;
    }

    private static byte ConferirCasas(byte casas) =>
        casas <= MaximoDeCasas ? casas
            : throw new ArgumentException($"A unidade aceita de 0 a {MaximoDeCasas} casas decimais.", nameof(casas));

    public bool Equals([NotNullWhen(true)] Unidade? outra) => outra is not null && outra.Id == Id;
    public override bool Equals(object? obj) => Equals(obj as Unidade);
    public override int GetHashCode() => Id;
    public override string ToString() => Sigla;

    public static bool operator ==(Unidade? a, Unidade? b) => a?.Equals(b) ?? b is null;
    public static bool operator !=(Unidade? a, Unidade? b) => !(a == b);

    [GeneratedRegex("^[A-Z][A-Z0-9]{0,5}$")]
    private static partial Regex FormatoDaSigla();
}

/// <summary>
/// As unidades que esta API conhece, por id e por sigla: as do sistema e as da
/// empresa, carregadas do banco ao subir e atualizadas de tempos em tempos.
/// O EF e o JSON convertem por aqui (no banco vai o id; no JSON, a sigla).
/// </summary>
public static class CatalogoDeUnidades
{
    private static readonly ConcurrentDictionary<byte, Unidade> PorIdInterno =
        new(Unidade.DoSistemaTodas.ToDictionary(u => u.Id));
    private static readonly ConcurrentDictionary<string, Unidade> PorSiglaInterno =
        new(Unidade.DoSistemaTodas.ToDictionary(u => u.Sigla));

    public static IReadOnlyList<Unidade> Todas => [.. PorIdInterno.Values.OrderBy(u => u.Id)];

    /// <summary>
    /// A unidade do id. Uma criada há pouco em outra API (a reserva) pode ainda
    /// não ter chegado aqui: volta uma provisória, que aceita fração, até a próxima
    /// atualização do catálogo.
    /// </summary>
    public static Unidade PorId(byte id) =>
        PorIdInterno.TryGetValue(id, out var u) ? u : new Unidade(id, $"U{id}", "Unidade ainda não carregada", Unidade.MaximoDeCasas, false);

    public static bool TentarPorSigla(string? sigla, [NotNullWhen(true)] out Unidade? unidade)
    {
        unidade = null;
        return sigla is not null && PorSiglaInterno.TryGetValue(sigla.Trim().ToUpperInvariant(), out unidade);
    }

    public static Unidade PorSigla(string? sigla) =>
        TentarPorSigla(sigla, out var u) ? u : throw new ArgumentException($"Unidade desconhecida: {sigla}.", "unidade");

    /// <summary>Guarda (ou troca) a unidade. A sigla de um id nunca muda.</summary>
    public static void Registrar(Unidade unidade)
    {
        if (PorIdInterno.TryGetValue(unidade.Id, out var anterior) && anterior.Sigla != unidade.Sigla)
            PorSiglaInterno.TryRemove(anterior.Sigla, out _);
        PorIdInterno[unidade.Id] = unidade;
        PorSiglaInterno[unidade.Sigla] = unidade;
    }

    public static void Esquecer(Unidade unidade)
    {
        if (unidade.DoSistema)
            return;
        PorIdInterno.TryRemove(unidade.Id, out _);
        PorSiglaInterno.TryRemove(unidade.Sigla, out _);
    }
}

/// <summary>Unidade no JSON: só a sigla ("KG"). Sigla desconhecida = erro de validação.</summary>
public sealed class UnidadeJson : JsonConverter<Unidade>
{
    public override Unidade Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        var sigla = reader.TokenType == JsonTokenType.String ? reader.GetString() : null;
        return CatalogoDeUnidades.TentarPorSigla(sigla, out var u) ? u : throw new JsonException($"Unidade desconhecida: {sigla}.");
    }

    public override void Write(Utf8JsonWriter writer, Unidade value, JsonSerializerOptions options) =>
        writer.WriteStringValue(value.Sigla);
}
