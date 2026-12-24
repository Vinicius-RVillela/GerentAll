using System.Formats.Tar;
using System.IO.Compression;
using System.Net.Http.Json;
using System.Reflection;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Serialization;
using GerentAll.Application.Comum;

namespace GerentAll.Api.Atualizacao;

public class OpcoesDeAtualizacao
{
    /// <summary>"GitHub" (padrão) ou "Pasta" (pendrive, rede local, testes).</summary>
    public string Origem { get; set; } = "GitHub";
    public string Repositorio { get; set; } = "Vinicius-RVillela/GerentAll";
    /// <summary>Com Origem = Pasta: a pasta com o manifesto.json e os pacotes.</summary>
    public string? Pasta { get; set; }
    /// <summary>Onde o GerentAll está instalado (o instalador põe GERENTALL_BASE). Sem ela, só procura.</summary>
    public string? PastaDeInstalacao { get; set; }
    /// <summary>Chave pública que confere a assinatura. Sem ela, usa a que vem com a API.</summary>
    public string? ChavePublica { get; set; }
    /// <summary>No Windows a atualização é o zip inteiro, instalado pelo atualizador.ps1. Os testes trocam.</summary>
    public bool NoWindows { get; set; } = OperatingSystem.IsWindows();
    public int TamanhoMaximoMb { get; set; } = 400;
}

public record ArquivoDoManifesto(string Arquivo, string Sha256, long Tamanho);

public record ComponenteDoManifesto(string Versao, string Arquivo, string Sha256, long Tamanho)
    : ArquivoDoManifesto(Arquivo, Sha256, Tamanho);

public record Manifesto(
    string Versao,
    DateTimeOffset PublicadaEm,
    string? Notas,
    ComponenteDoManifesto Api,
    ComponenteDoManifesto App,
    ArquivoDoManifesto Sistema,
    ComponenteDoManifesto? Windows = null,
    ComponenteDoManifesto? Pdv = null,
    ComponenteDoManifesto? PdvWindows = null);

public record AtualizacaoDto(
    bool Disponivel,
    string VersaoDaApi,
    string? VersaoDoApp,
    string? VersaoNova,
    bool AtualizaApi,
    bool AtualizaApp,
    string? ApiNova,
    string? AppNovo,
    string? Notas,
    double TamanhoMb,
    bool Instalado,
    string Mensagem);

public record PrepararAtualizacaoRequest(string? VersaoDoApp);

public record PreparoDto(string VersaoNova, bool AtualizaApi, bool AtualizaApp, string Pasta, string Atualizador);

/// <summary>O que o PDV mostra antes de baixar. Disponivel só quando dá para atualizar agora.</summary>
public record AtualizacaoDoPdvDto(bool Disponivel, string? VersaoNova, string? Notas, double TamanhoMb, string Mensagem);

/// <summary>Os três arquivos que o PDV baixa (rota /api/pdv/atualizacao/arquivos/{versao}/{nome}).</summary>
public record PreparoDoPdvDto(string Versao, List<string> Arquivos);

/// <summary>De onde vêm o manifesto e os pacotes.</summary>
public interface IOrigemDasVersoes
{
    /// <summary>O manifesto e a assinatura, ou null se não houver versão publicada.</summary>
    Task<(byte[] Manifesto, byte[] Assinatura)?> ManifestoAsync(CancellationToken ct);

    Task BaixarAsync(string arquivo, string destino, long tamanhoMaximo, CancellationToken ct);
}

/// <summary>Última versão publicada no GitHub (Releases).</summary>
public class OrigemGitHub(HttpClient http, OpcoesDeAtualizacao opcoes) : IOrigemDasVersoes
{
    private Dictionary<string, string>? _anexos;

    public async Task<(byte[] Manifesto, byte[] Assinatura)?> ManifestoAsync(CancellationToken ct)
    {
        using var resposta = await http.GetAsync($"repos/{opcoes.Repositorio}/releases/latest", ct);
        if (resposta.StatusCode == System.Net.HttpStatusCode.NotFound)
            return null;
        resposta.EnsureSuccessStatusCode();
        var versao = await resposta.Content.ReadFromJsonAsync<Lancamento>(ct);
        _anexos = versao?.Assets.ToDictionary(a => a.Name, a => a.BrowserDownloadUrl) ?? [];
        if (!_anexos.ContainsKey("manifesto.json") || !_anexos.ContainsKey("manifesto.json.sig"))
            return null;
        var manifesto = http.GetByteArrayAsync(_anexos["manifesto.json"], ct);
        var assinatura = http.GetByteArrayAsync(_anexos["manifesto.json.sig"], ct);
        return (await manifesto, await assinatura);
    }

    public async Task BaixarAsync(string arquivo, string destino, long tamanhoMaximo, CancellationToken ct)
    {
        if (_anexos is null)
            await ManifestoAsync(ct);
        if (_anexos?.TryGetValue(arquivo, out var url) != true)
            throw new ServicoIndisponivelException($"O pacote {arquivo} não está na versão publicada.");
        using var resposta = await http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, ct);
        resposta.EnsureSuccessStatusCode();
        await using var origem = await resposta.Content.ReadAsStreamAsync(ct);
        await Gravar(origem, destino, tamanhoMaximo, ct);
    }

    internal static async Task Gravar(Stream origem, string destino, long tamanhoMaximo, CancellationToken ct)
    {
        await using var arquivo = File.Create(destino);
        var buffer = new byte[81920];
        long total = 0;
        int lidos;
        while ((lidos = await origem.ReadAsync(buffer, ct)) > 0)
        {
            total += lidos;
            if (total > tamanhoMaximo)
                throw new ServicoIndisponivelException("O pacote passou do tamanho máximo permitido.");
            await arquivo.WriteAsync(buffer.AsMemory(0, lidos), ct);
        }
    }

    private sealed record Anexo(
        [property: JsonPropertyName("name")] string Name,
        [property: JsonPropertyName("browser_download_url")] string BrowserDownloadUrl);

    private sealed record Lancamento([property: JsonPropertyName("assets")] List<Anexo> Assets);
}

/// <summary>Versão numa pasta: pendrive, pasta de rede ou testes.</summary>
public class OrigemPasta(OpcoesDeAtualizacao opcoes) : IOrigemDasVersoes
{
    private string Pasta => opcoes.Pasta ?? throw new InvalidOperationException("Atualizacao:Pasta não configurada.");

    public async Task<(byte[] Manifesto, byte[] Assinatura)?> ManifestoAsync(CancellationToken ct)
    {
        var manifesto = Path.Combine(Pasta, "manifesto.json");
        var assinatura = manifesto + ".sig";
        if (!File.Exists(manifesto) || !File.Exists(assinatura))
            return null;
        return (await File.ReadAllBytesAsync(manifesto, ct), await File.ReadAllBytesAsync(assinatura, ct));
    }

    public async Task BaixarAsync(string arquivo, string destino, long tamanhoMaximo, CancellationToken ct)
    {
        // Só o nome: nada de "../" vindo do manifesto.
        var origem = Path.Combine(Pasta, Path.GetFileName(arquivo));
        await using var leitura = File.OpenRead(origem);
        await OrigemGitHub.Gravar(leitura, destino, tamanhoMaximo, ct);
    }
}

/// <summary>
/// Procura e prepara a atualização. Quem troca os arquivos e reinicia é o
/// atualizador.sh (ou atualizador.ps1, no Windows), que o programa chama depois:
/// a API não consegue trocar a si mesma enquanto roda.
/// </summary>
public partial class ServicoDeAtualizacao(
    IOrigemDasVersoes origem,
    OpcoesDeAtualizacao opcoes,
    ILogger<ServicoDeAtualizacao> log)
{
    private static readonly SemaphoreSlim UmPorVez = new(1, 1);
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    public static string VersaoDaApi =>
        (typeof(ServicoDeAtualizacao).Assembly
            .GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion ?? "0.0.0").Split('+')[0];

    private string NomeDoAtualizador => opcoes.NoWindows ? "atualizador.ps1" : "atualizador.sh";

    private bool Instalado => !string.IsNullOrWhiteSpace(opcoes.PastaDeInstalacao)
                              && File.Exists(Path.Combine(opcoes.PastaDeInstalacao, NomeDoAtualizador));

    public async Task<AtualizacaoDto> VerificarAsync(string? versaoDoApp, CancellationToken ct)
    {
        var manifesto = (await ManifestoConferido(ct))?.Manifesto;
        if (manifesto is null)
            return new(false, VersaoDaApi, versaoDoApp, null, false, false, null, null, null, 0, Instalado,
                "Nenhuma versão publicada ainda.");

        var (api, app) = OQueMudou(manifesto, versaoDoApp);
        var semPacote = opcoes.NoWindows && manifesto.Windows?.Versao is null;
        var tamanho = opcoes.NoWindows
            ? manifesto.Windows?.Tamanho ?? 0
            : manifesto.Sistema.Tamanho + (api ? manifesto.Api.Tamanho : 0) + (app ? manifesto.App.Tamanho : 0);
        var mensagem = !(api || app)
            ? "Você já está na versão mais nova."
            : semPacote
                ? $"A versão {manifesto.Versao} saiu, mas ainda não tem pacote para Windows."
                : Instalado
                    ? $"Versão {manifesto.Versao} disponível."
                    : $"Versão {manifesto.Versao} disponível, mas a atualização automática só funciona no GerentAll instalado.";
        return new((api || app) && !semPacote, VersaoDaApi, versaoDoApp, manifesto.Versao, api, app,
            manifesto.Api.Versao, manifesto.App.Versao, manifesto.Notas, Math.Round(tamanho / 1048576d, 1), Instalado, mensagem);
    }

    public async Task<PreparoDto> PrepararAsync(string? versaoDoApp, CancellationToken ct)
    {
        if (!Instalado)
            throw new ConflitoException(
                "A atualização automática só funciona no GerentAll instalado. " +
                "Rodando pelo código-fonte, atualize pelo Git.");
        if (!await UmPorVez.WaitAsync(0, ct))
            throw new ConflitoException("Já tem uma atualização sendo preparada.");
        try
        {
            var conferido = await ManifestoConferido(ct)
                ?? throw new ConflitoException("Nenhuma versão publicada.");
            var manifesto = conferido.Manifesto;
            var (api, app) = OQueMudou(manifesto, versaoDoApp);
            if (!api && !app)
                throw new ConflitoException("Você já está na versão mais nova.");
            if (opcoes.NoWindows && manifesto.Windows?.Versao is null)
                throw new ConflitoException($"A versão {manifesto.Versao} ainda não tem pacote para Windows.");

            var pasta = Path.Combine(opcoes.PastaDeInstalacao!, "atualizacao", manifesto.Versao);
            ApagarPreparosAntigos(string.Empty);
            if (Directory.Exists(pasta))
                Directory.Delete(pasta, recursive: true);

            if (opcoes.NoWindows)
            {
                // O atualizador.ps1 confere tudo de novo, como administrador: recebe o manifesto, a assinatura e o zip.
                Directory.CreateDirectory(pasta);
                await GravarManifesto(pasta, conferido, ct);
                await BaixarConferido(manifesto.Windows!, pasta, ct);
            }
            else
            {
                var downloads = Directory.CreateDirectory(Path.Combine(pasta, "download")).FullName;
                await BaixarEExtrair(manifesto.Sistema, downloads, pasta, ct);
                if (api)
                    await BaixarEExtrair(manifesto.Api, downloads, pasta, ct);
                if (app)
                    await BaixarEExtrair(manifesto.App, downloads, pasta, ct);
                Directory.Delete(downloads, recursive: true);

                await File.WriteAllTextAsync(Path.Combine(pasta, "plano.json"), JsonSerializer.Serialize(new
                {
                    versao = manifesto.Versao,
                    atualizaApi = api,
                    atualizaApp = app,
                    versaoDaApi = manifesto.Api.Versao,
                    versaoDoApp = manifesto.App.Versao,
                }, Json), ct);
            }

            log.LogInformation("Atualização {Versao} pronta em {Pasta} (API: {Api}, programa: {App}).",
                manifesto.Versao, pasta, api, app);
            return new(manifesto.Versao, api, app, pasta, Path.Combine(opcoes.PastaDeInstalacao!, NomeDoAtualizador));
        }
        finally
        {
            UmPorVez.Release();
        }
    }

    /// <summary>
    /// Os downloads de versões anteriores não servem mais (só as pastas "prefixo + número de versão"; os backups
    /// e o registro do atualizador, que ficam ao lado, não são tocados).
    /// </summary>
    private void ApagarPreparosAntigos(string prefixo)
    {
        var pasta = Path.Combine(opcoes.PastaDeInstalacao!, "atualizacao");
        if (!Directory.Exists(pasta))
            return;
        foreach (var antiga in Directory.EnumerateDirectories(pasta))
        {
            var nome = Path.GetFileName(antiga);
            if (!nome.StartsWith(prefixo, StringComparison.Ordinal) || !VersaoEmNumeros().IsMatch(nome[prefixo.Length..]))
                continue;
            try
            {
                Directory.Delete(antiga, recursive: true);
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException)
            {
                log.LogWarning(e, "Não deu para apagar o download antigo {Pasta}.", antiga);
            }
        }
    }

    private async Task<string> BaixarConferido(ArquivoDoManifesto item, string pasta, CancellationToken ct)
    {
        var nome = Path.GetFileName(item.Arquivo);
        var destino = Path.Combine(pasta, nome);
        await origem.BaixarAsync(nome, destino, (long)opcoes.TamanhoMaximoMb * 1048576, ct);
        if (!await Confere(destino, item, ct))
        {
            log.LogWarning("Pacote {Arquivo} com SHA-256 diferente do manifesto assinado.", nome);
            File.Delete(destino);
            throw new ServicoIndisponivelException(
                $"O pacote {nome} veio diferente do que a versão assinada diz. Atualização cancelada.");
        }
        return destino;
    }

    private static async Task<bool> Confere(string caminho, ArquivoDoManifesto item, CancellationToken ct)
    {
        await using var arquivo = File.OpenRead(caminho);
        return arquivo.Length == item.Tamanho
               && Convert.ToHexStringLower(await SHA256.HashDataAsync(arquivo, ct)) == item.Sha256.ToLowerInvariant();
    }

    private static async Task GravarManifesto(string pasta, Conferido c, CancellationToken ct)
    {
        await File.WriteAllBytesAsync(Path.Combine(pasta, "manifesto.json"), c.Bytes, ct);
        await File.WriteAllBytesAsync(Path.Combine(pasta, "manifesto.json.sig"), c.Assinatura, ct);
    }

    private async Task BaixarEExtrair(ArquivoDoManifesto item, string downloads, string pasta, CancellationToken ct)
    {
        var nome = Path.GetFileName(item.Arquivo);
        var destino = await BaixarConferido(item, downloads, ct);

        // TarFile recusa entradas que tentam sair da pasta de destino.
        try
        {
            await using var gz = new GZipStream(File.OpenRead(destino), CompressionMode.Decompress);
            await TarFile.ExtractToDirectoryAsync(gz, pasta, overwriteFiles: true, ct);
        }
        catch (Exception e) when (e is IOException or InvalidDataException or FormatException)
        {
            log.LogWarning(e, "Pacote {Arquivo} inválido.", nome);
            throw new ServicoIndisponivelException($"O pacote {nome} está corrompido ou inválido. Atualização cancelada.");
        }
    }

    private sealed record Conferido(Manifesto Manifesto, byte[] Bytes, byte[] Assinatura);

    /// <summary>Baixa o manifesto e só aceita se a assinatura bater com a chave pública.</summary>
    private async Task<Conferido?> ManifestoConferido(CancellationToken ct)
    {
        (byte[] Manifesto, byte[] Assinatura)? baixado;
        try
        {
            baixado = await origem.ManifestoAsync(ct);
        }
        catch (HttpRequestException e)
        {
            log.LogWarning(e, "Procura de atualização sem resposta.");
            throw new ServicoIndisponivelException("Não deu para falar com o servidor de atualizações. A máquina está na internet?");
        }
        catch (TaskCanceledException) when (!ct.IsCancellationRequested)
        {
            throw new ServicoIndisponivelException("O servidor de atualizações não respondeu a tempo.");
        }
        if (baixado is not { } m)
            return null;

        using var chave = ECDsa.Create();
        chave.ImportFromPem(opcoes.ChavePublica ?? ChaveEmbutida());
        if (!chave.VerifyData(m.Manifesto, m.Assinatura, HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence))
        {
            log.LogWarning("Manifesto de atualização com assinatura inválida: recusado.");
            throw new ServicoIndisponivelException(
                "A versão publicada não tem uma assinatura válida do GerentAll. Atualização recusada por segurança.");
        }
        var manifesto = JsonSerializer.Deserialize<Manifesto>(m.Manifesto, Json)
            ?? throw new ServicoIndisponivelException("Manifesto de atualização vazio.");
        return new(manifesto, m.Manifesto, m.Assinatura);
    }

    public static (bool Api, bool App) OQueMudou(Manifesto m, string? versaoDoApp) =>
        (MaisNova(m.Api.Versao, VersaoDaApi), versaoDoApp is not null && MaisNova(m.App.Versao, versaoDoApp));

    public static bool MaisNova(string publicada, string atual) =>
        Version.TryParse(publicada, out var p) && Version.TryParse(atual, out var a) && p > a;

    private static string ChaveEmbutida()
    {
        using var recurso = typeof(ServicoDeAtualizacao).Assembly
            .GetManifestResourceStream("GerentAll.Api.Atualizacao.chave-publica.pem")!;
        using var leitor = new StreamReader(recurso);
        return leitor.ReadToEnd();
    }
}
