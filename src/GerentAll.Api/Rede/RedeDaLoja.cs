using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;

namespace GerentAll.Api.Rede;

/// <summary>
/// Configuração "RedeDaLoja": a API também atende em https na rede da loja,
/// para o celular coletor. Desligada por padrão; o instalador liga.
/// </summary>
public class OpcoesDaRedeDaLoja
{
    public bool Ativa { get; set; }
    public int Porta { get; set; } = 5281;

    /// <summary>Onde fica o certificado. Padrão: GERENTALL_BASE/rede-da-loja ou ~/.local/share/GerentAll/rede-da-loja.</summary>
    public string? Pasta { get; set; }

    public string PastaEfetiva() =>
        Pasta
        ?? (Environment.GetEnvironmentVariable("GERENTALL_BASE") is { Length: > 0 } baseInstalada
            ? Path.Combine(baseInstalada, "rede-da-loja")
            : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "GerentAll", "rede-da-loja"));
}

/// <summary>Uma placa de rede ligada e um endereço IPv4 dela.</summary>
public record InterfaceDeRede(string Nome, IPAddress Endereco);

/// <summary>
/// O que o celular precisa para se conectar: em que endereços a API atende
/// e a impressão digital (SHA-256) do certificado. O celular só aceita esse
/// certificado; assim ninguém no Wi-Fi consegue se passar pela API.
/// </summary>
public class RedeDaLoja(bool ativa, int porta, string? impressaoDigital, Func<IEnumerable<InterfaceDeRede>> interfaces)
{
    public bool Ativa => ativa;
    public int Porta => porta;
    public string? ImpressaoDigital => impressaoDigital;

    public static RedeDaLoja Desligada { get; } = new(false, 0, null, () => []);

    /// <summary>Endereços https em que o celular pode achar a API, o mais provável primeiro.</summary>
    public IReadOnlyList<string> Enderecos() =>
        ativa ? EnderecosDaLoja.Escolher(interfaces()).Select(ip => $"https://{ip}:{porta}").ToList() : [];

    /// <summary>As placas de rede de verdade desta máquina.</summary>
    public static IEnumerable<InterfaceDeRede> InterfacesDaMaquina() =>
        NetworkInterface.GetAllNetworkInterfaces()
            .Where(n => n.OperationalStatus == OperationalStatus.Up
                        && n.NetworkInterfaceType != NetworkInterfaceType.Loopback)
            .SelectMany(n => n.GetIPProperties().UnicastAddresses
                .Where(a => a.Address.AddressFamily == AddressFamily.InterNetwork)
                .Select(a => new InterfaceDeRede(n.Name, a.Address)));
}

public static class EnderecosDaLoja
{
    /// <summary>
    /// Só endereços de rede local (10/8, 172.16/12, 192.168/16) e do Tailscale
    /// (100.64/10), sem as redes internas do Docker e de máquinas virtuais.
    /// Rede local primeiro: é por ela que o celular chega no Wi-Fi da loja.
    /// </summary>
    public static IEnumerable<IPAddress> Escolher(IEnumerable<InterfaceDeRede> interfaces) =>
        interfaces
            .Where(i => !EhVirtual(i.Nome))
            .Select(i => (i.Endereco, Ordem: Ordem(i.Endereco)))
            .Where(x => x.Ordem < int.MaxValue)
            .OrderBy(x => x.Ordem)
            .Select(x => x.Endereco)
            .Distinct();

    private static bool EhVirtual(string nome) =>
        nome.StartsWith("docker", StringComparison.OrdinalIgnoreCase)
        || nome.StartsWith("br-", StringComparison.OrdinalIgnoreCase)
        || nome.StartsWith("veth", StringComparison.OrdinalIgnoreCase)
        || nome.StartsWith("virbr", StringComparison.OrdinalIgnoreCase)
        || nome.StartsWith("vmnet", StringComparison.OrdinalIgnoreCase);

    private static int Ordem(IPAddress ip)
    {
        var b = ip.GetAddressBytes();
        if (b.Length != 4) return int.MaxValue;
        return (b[0], b[1]) switch
        {
            (192, 168) => 0,
            (10, _) => 1,
            (172, >= 16 and <= 31) => 2,
            (100, >= 64 and <= 127) => 3,   // Tailscale
            _ => int.MaxValue,
        };
    }
}

/// <summary>
/// O certificado da API na rede da loja. É criado pela própria API (não é de
/// uma autoridade): quem garante que é ele é a impressão digital, que o
/// celular recebe pelo QR code na tela do computador.
/// </summary>
public static class CertificadoDaLoja
{
    public const string Arquivo = "rede-da-loja.pfx";
    public static readonly TimeSpan Validade = TimeSpan.FromDays(5 * 365);

    /// <summary>Faltando menos que isto para vencer, cria outro (os celulares leem o QR de novo).</summary>
    public static readonly TimeSpan Folga = TimeSpan.FromDays(30);

    public static X509Certificate2 CarregarOuCriar(string pasta, TimeProvider relogio, ILogger logger)
    {
        var caminho = Path.Combine(pasta, Arquivo);
        var agora = relogio.GetUtcNow();
        if (File.Exists(caminho))
        {
            X509Certificate2? existente = null;
            try
            {
                existente = X509CertificateLoader.LoadPkcs12FromFile(caminho, null);
            }
            catch (Exception e) when (e is CryptographicException or IOException or UnauthorizedAccessException)
            {
                // Arquivo estragado não pode derrubar a API inteira (o caixa usa pelo localhost).
                logger.LogError(e, "Não deu para ler o certificado da rede da loja em {Caminho}: foi criado outro.", caminho);
            }
            if (existente is { HasPrivateKey: true } && existente.NotAfter.ToUniversalTime() - agora.UtcDateTime > Folga)
                return existente;
            if (existente is not null)
                logger.LogWarning("O certificado da rede da loja venceu ou está para vencer: foi criado outro.");
            existente?.Dispose();
            logger.LogWarning("Os celulares precisam ler o QR code de novo (Configurações → Conectar celular).");
        }

        CriarPasta(pasta);
        var novo = Criar(agora);
        var temporario = caminho + ".novo";
        var opcoes = new FileStreamOptions { Mode = FileMode.Create, Access = FileAccess.Write };
        if (!OperatingSystem.IsWindows())
            opcoes.UnixCreateMode = UnixFileMode.UserRead | UnixFileMode.UserWrite;   // a chave privada: só o dono
        using (var arquivo = new FileStream(temporario, opcoes))
            arquivo.Write(novo.Export(X509ContentType.Pkcs12));
        File.Move(temporario, caminho, overwrite: true);
        logger.LogInformation("Certificado da rede da loja criado em {Pasta}.", pasta);
        return novo;
    }

    /// <summary>Certificado novo, com chave ECDSA P-256, só para servidor TLS.</summary>
    public static X509Certificate2 Criar(DateTimeOffset agora)
    {
        using var chave = ECDsa.Create(ECCurve.NamedCurves.nistP256);
        var pedido = new CertificateRequest("CN=GerentAll - rede da loja", chave, HashAlgorithmName.SHA256);
        pedido.CertificateExtensions.Add(new X509BasicConstraintsExtension(false, false, 0, true));
        pedido.CertificateExtensions.Add(new X509KeyUsageExtension(X509KeyUsageFlags.DigitalSignature, true));
        pedido.CertificateExtensions.Add(new X509EnhancedKeyUsageExtension(
            [new Oid("1.3.6.1.5.5.7.3.1")], false));   // autenticação de servidor
        using var criado = pedido.CreateSelfSigned(agora.AddDays(-1), agora + Validade);
        // Reabre pelo PKCS#12: no Linux e no Windows a chave fica utilizável pelo Kestrel. O Exportable é
        // para o Windows: sem ele a chave reaberta não deixa gravar o .pfx ("Key not valid for use in
        // specified state"), porque o CNG só exporta o que nasceu exportável.
        return X509CertificateLoader.LoadPkcs12(criado.Export(X509ContentType.Pkcs12), null, X509KeyStorageFlags.Exportable);
    }

    /// <summary>SHA-256 do certificado (DER), em hexadecimal minúsculo. É o que vai no QR code.</summary>
    public static string ImpressaoDigital(X509Certificate2 certificado) =>
        Convert.ToHexStringLower(SHA256.HashData(certificado.RawData));

    private static void CriarPasta(string pasta)
    {
        if (OperatingSystem.IsWindows())
            Directory.CreateDirectory(pasta);
        else
            Directory.CreateDirectory(pasta, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
    }
}
