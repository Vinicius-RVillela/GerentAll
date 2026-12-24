using System.Text.RegularExpressions;
using GerentAll.Application.Comum;

namespace GerentAll.Api.Atualizacao;

/// <summary>
/// O computador só de caixa pega a versão nova pelo servidor da loja. O servidor confere e guarda o pacote; o
/// atualizador do próprio PDV confere tudo de novo com a chave dele antes de trocar qualquer arquivo.
/// </summary>
public partial class ServicoDeAtualizacao
{
    [GeneratedRegex(@"^\d+\.\d+\.\d+\z")]
    private static partial Regex VersaoEmNumeros();

    private static string PastaDoPdv(string baseDaInstalacao, string versao, bool windows) =>
        Path.Combine(baseDaInstalacao, "atualizacao", $"pdv-{(windows ? "windows" : "linux")}-{versao}");

    public async Task<AtualizacaoDoPdvDto> VerificarPdvAsync(string? versaoDoPdv, bool windows, CancellationToken ct)
    {
        var manifesto = (await ManifestoConferido(ct))?.Manifesto;
        if (manifesto is null)
            return new(false, null, null, 0, "Nenhuma versão publicada ainda.");
        var (pacote, motivo) = PacoteDoPdv(manifesto, versaoDoPdv, windows);
        return pacote is null
            ? new(false, null, null, 0, motivo!)
            : new(true, pacote.Versao, manifesto.Notas, Math.Round(pacote.Tamanho / 1048576d, 1),
                $"Versão {pacote.Versao} disponível.");
    }

    public async Task<PreparoDoPdvDto> PrepararPdvAsync(string? versaoDoPdv, bool windows, CancellationToken ct)
    {
        var baseDaInstalacao = opcoes.PastaDeInstalacao;
        if (string.IsNullOrWhiteSpace(baseDaInstalacao))
            throw new ConflitoException("O servidor não está instalado: atualize o PDV com o instalador.");
        // Vários caixas podem pedir juntos: o segundo espera o primeiro terminar de baixar.
        if (!await UmPorVez.WaitAsync(TimeSpan.FromMinutes(5), ct))
            throw new ConflitoException("O servidor está baixando outra atualização. Tente de novo em instantes.");
        try
        {
            var conferido = await ManifestoConferido(ct) ?? throw new ConflitoException("Nenhuma versão publicada.");
            var (pacote, motivo) = PacoteDoPdv(conferido.Manifesto, versaoDoPdv, windows);
            if (pacote is null)
                throw new ConflitoException(motivo!);

            var pasta = PastaDoPdv(baseDaInstalacao, pacote.Versao, windows);
            var arquivo = Path.Combine(pasta, Path.GetFileName(pacote.Arquivo));
            if (!File.Exists(arquivo) || !await Confere(arquivo, pacote, ct))
            {
                ApagarPreparosAntigos($"pdv-{(windows ? "windows" : "linux")}-");
                if (Directory.Exists(pasta))
                    Directory.Delete(pasta, recursive: true);
                Directory.CreateDirectory(pasta);
                await BaixarConferido(pacote, pasta, ct);
            }
            await GravarManifesto(pasta, conferido, ct);
            return new(pacote.Versao, ["manifesto.json", "manifesto.json.sig", Path.GetFileName(pacote.Arquivo)]);
        }
        finally
        {
            UmPorVez.Release();
        }
    }

    /// <summary>O caminho de um dos arquivos preparados, ou null. Só o que está direto na pasta da versão.</summary>
    public string? ArquivoDoPdv(string versao, bool windows, string nome)
    {
        if (string.IsNullOrWhiteSpace(opcoes.PastaDeInstalacao) || !VersaoEmNumeros().IsMatch(versao)
            || nome != Path.GetFileName(nome) || nome.Contains('\\'))
            return null;
        var caminho = Path.Combine(PastaDoPdv(opcoes.PastaDeInstalacao, versao, windows), nome);
        return File.Exists(caminho) ? caminho : null;
    }

    private static (ComponenteDoManifesto? Pacote, string? Motivo) PacoteDoPdv(Manifesto m, string? versaoDoPdv, bool windows)
    {
        var pacote = windows ? m.PdvWindows : m.Pdv;
        if (pacote?.Versao is null || !VersaoEmNumeros().IsMatch(pacote.Versao))
            return (null, "A versão publicada não tem pacote do PDV para este computador.");
        if (versaoDoPdv is null || !MaisNova(pacote.Versao, versaoDoPdv))
            return (null, "O PDV já está na versão mais nova.");
        // PDV mais novo que o servidor pode pedir o que o servidor ainda não tem.
        if (MaisNova(m.Api.Versao, VersaoDaApi))
            return (null, $"Atualize o servidor primeiro: ele está na {VersaoDaApi} e a versão nova é a {m.Versao}.");
        return (pacote, null);
    }
}
