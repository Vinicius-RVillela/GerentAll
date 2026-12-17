using System.Security.Cryptography;
using System.Text;

namespace GerentAll.Domain.Vendas;

/// <summary>
/// Um computador registrado para abrir caixa (RN-6.1). Nasce quando o Admin
/// gera o código de pareamento; vira terminal de verdade quando o PDV troca o
/// código pelo token. O banco guarda só o SHA-256 dos dois: quem lê o banco
/// não consegue se passar por um terminal.
/// </summary>
public class TerminalDoPdv
{
    public const int TamanhoMaximoDoNome = 60;
    public const int DigitosDoCodigo = 6;
    public static readonly TimeSpan ValidadeDoCodigo = TimeSpan.FromMinutes(10);

    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public string Nome { get; private set; } = null!;
    public byte CaixaId { get; private set; }
    public string? CodigoHash { get; private set; }
    public DateTime? CodigoExpiraEm { get; private set; }
    public string? TokenHash { get; private set; }
    public Guid CriadoPor { get; private set; }
    public DateTime CriadoEm { get; private set; }
    public DateTime? PareadoEm { get; private set; }
    public DateTime? RevogadoEm { get; private set; }
    public Guid? RevogadoPor { get; private set; }

    private TerminalDoPdv() { }

    public TerminalDoPdv(string nome, byte caixaId, string codigoHash, Guid criadoPor, DateTime agoraUtc)
    {
        var limpo = (nome ?? "").Trim();
        if (limpo.Length == 0)
            throw new ArgumentException("Dê um nome para o computador (por exemplo, Caixa da frente).", nameof(nome));
        if (limpo.Length > TamanhoMaximoDoNome)
            throw new ArgumentException($"O nome pode ter até {TamanhoMaximoDoNome} letras.", nameof(nome));
        Nome = limpo;
        CaixaId = caixaId;
        CodigoHash = codigoHash;
        CodigoExpiraEm = agoraUtc + ValidadeDoCodigo;
        CriadoPor = criadoPor;
        CriadoEm = agoraUtc;
    }

    public bool Pareado => PareadoEm is not null && RevogadoEm is null;
    public bool Revogado => RevogadoEm is not null;

    /// <summary>Um código de 6 dígitos, sorteado de forma segura (com zeros à esquerda).</summary>
    public static string NovoCodigo() =>
        RandomNumberGenerator.GetInt32(0, 1_000_000).ToString("D6", System.Globalization.CultureInfo.InvariantCulture);

    /// <summary>O token do terminal: 32 bytes sorteados, em texto seguro para cabeçalho.</summary>
    public static string NovoToken() => Base64Url(RandomNumberGenerator.GetBytes(32));

    /// <summary>true se o texto é um código de pareamento (só os 6 dígitos).</summary>
    public static bool CodigoValido(string? codigo) =>
        codigo is { Length: DigitosDoCodigo } && codigo.All(char.IsAsciiDigit);

    /// <summary>SHA-256 em hexadecimal minúsculo, como o banco guarda.</summary>
    public static string Hash(string texto) =>
        Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(texto)));

    private static string Base64Url(byte[] bytes) =>
        Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');
}
