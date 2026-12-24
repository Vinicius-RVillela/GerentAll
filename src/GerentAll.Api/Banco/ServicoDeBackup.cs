using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using GerentAll.Api.Atualizacao;
using GerentAll.Application.Comum;

namespace GerentAll.Api.Banco;

public class OpcoesDeBackup
{
    /// <summary>Onde os backups ficam. Sem ela: &lt;instalação&gt;/backups ou ~/.local/share/GerentAll/backups.</summary>
    public string Pasta { get; set; } = "";
    /// <summary>Usuário do banco para o dump (o mesmo das atualizações).</summary>
    public string Credenciais { get; set; } = "";
    public string Banco { get; set; } = "gerentall";
    public bool Automatico { get; set; } = true;
    /// <summary>Hora do backup automático (0 a 23, hora da loja).</summary>
    public int Hora { get; set; } = 23;
    public int GuardarAutomaticos { get; set; } = 14;
    public int GuardarManuais { get; set; } = 10;
    public int GuardarAntesDeRestaurar { get; set; } = 3;

    /// <summary>Completa o que não veio da configuração.</summary>
    public OpcoesDeBackup Completar(string? pastaDeInstalacao)
    {
        if (string.IsNullOrWhiteSpace(Pasta))
            Pasta = string.IsNullOrWhiteSpace(pastaDeInstalacao)
                ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "GerentAll", "backups")
                : Path.Combine(pastaDeInstalacao, "backups");
        if (string.IsNullOrWhiteSpace(Credenciais))
        {
            var config = Environment.GetEnvironmentVariable("GERENTALL_CONFIG");
            if (string.IsNullOrWhiteSpace(config))
                config = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".config", "gerentall");
            Credenciais = Path.Combine(config, "migracao.cnf");
        }
        if (Hora is < 0 or > 23)
            throw new InvalidOperationException("Backup:Hora fica entre 0 e 23.");
        if (GuardarAutomaticos < 1 || GuardarManuais < 1 || GuardarAntesDeRestaurar < 1)
            throw new InvalidOperationException("Backup:Guardar* precisa ser pelo menos 1.");
        return this;
    }
}

public static class TiposDeBackup
{
    public const string Manual = "manual";
    public const string Automatico = "automatico";
    public const string AntesDeRestaurar = "antes-de-restaurar";
    /// <summary>A principal faz backup de si mesma antes de conferir a contingência: o ponto de retorno (9.6).</summary>
    public const string AntesDeConferir = "antes-de-conferir";
}

public record BackupDto(string Nome, DateTimeOffset CriadoEm, string Tipo, long Tamanho, bool Compativel);

public record ResultadoDaRestauracaoDto(bool Sucesso, string Mensagem, string? Backup, DateTimeOffset? Em);

public record SituacaoDoBancoDto(
    bool BackupDisponivel,
    string? Motivo,
    string Pasta,
    bool Automatico,
    int Hora,
    int GuardarAutomaticos,
    bool RestauracaoDisponivel,
    string? MotivoDaRestauracao,
    ResultadoDaRestauracaoDto? UltimaRestauracao,
    IReadOnlyList<BackupDto> Backups);

public record ItemDaVerificacaoDto(string Titulo, string Situacao, string Detalhe);

public record VerificacaoDto(DateTimeOffset Em, bool TudoCerto, IReadOnlyList<ItemDaVerificacaoDto> Itens);

public record PrepararRestauracaoRequest(string Nome);

public record RestauracaoPreparadaDto(string Arquivo, string Restaurador, DateTimeOffset CriadoEm);

/// <summary>
/// Backup, verificação e preparo da restauração do banco. Quem restaura é o
/// restaurador.sh (vai junto com a API): para restaurar, a API precisa estar
/// parada, e ela não consegue parar a si mesma e continuar o trabalho.
/// </summary>
public partial class ServicoDeBackup(
    IComandosDoBanco comandos,
    OpcoesDeBackup opcoes,
    OpcoesDeAtualizacao instalacao,
    TimeProvider relogio,
    ILogger<ServicoDeBackup> log)
{
    // O serviço é único (singleton): um backup por vez nesta API.
    private readonly SemaphoreSlim _umPorVez = new(1, 1);
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web) { WriteIndented = true };
    private const string FimDoDump = "-- Dump completed";

    public static readonly UnixFileMode SoODono = UnixFileMode.UserRead | UnixFileMode.UserWrite;

    private string? Restaurador => string.IsNullOrWhiteSpace(instalacao.PastaDeInstalacao)
        ? null
        : Path.Combine(instalacao.PastaDeInstalacao, "api", "restaurador.sh");

    // ------------------------------------------------------------ situação

    public async Task<SituacaoDoBancoDto> SituacaoAsync(CancellationToken ct)
    {
        var motivo = comandos.Indisponivel();
        var scripts = motivo is null ? await ScriptsAtuais(ct) : null;
        var backups = Listar().Select(b => Dto(b, scripts)).ToList();
        return new(motivo is null, motivo, opcoes.Pasta, opcoes.Automatico, opcoes.Hora, opcoes.GuardarAutomaticos,
            MotivoDaRestauracao(motivo) is null, MotivoDaRestauracao(motivo), UltimaRestauracao(), backups);
    }

    private string? MotivoDaRestauracao(string? motivoDoBackup)
    {
        if (motivoDoBackup is not null)
            return motivoDoBackup;
        if (Restaurador is null || !File.Exists(Restaurador)
            || !File.Exists(Path.Combine(instalacao.PastaDeInstalacao!, "atualizador.sh")))
            return OperatingSystem.IsWindows()
                ? "No Windows a restauração pela tela ainda não existe. O backup continua sendo feito; para voltar " +
                  "uma cópia (.sql.gz) é preciso restaurar à mão com o MariaDB. Peça ajuda antes de apagar qualquer coisa."
                : "A restauração só funciona no GerentAll instalado (scripts/instalar-linux.sh). " +
                  "Rodando pelo código-fonte, restaure à mão com o cliente do MariaDB.";
        if (!Path.GetFullPath(opcoes.Pasta).Equals(
                Path.GetFullPath(Path.Combine(instalacao.PastaDeInstalacao!, "backups")), StringComparison.Ordinal))
            return "A restauração só aceita backups da pasta backups da instalação.";
        return null;
    }

    /// <summary>Data do backup automático mais novo, para o agendamento.</summary>
    public DateTimeOffset? UltimoAutomatico() =>
        Listar().Where(b => b.Tipo == TiposDeBackup.Automatico).Select(b => (DateTimeOffset?)b.CriadoEm).Max();

    public string? Indisponivel() => comandos.Indisponivel();

    // -------------------------------------------------------------- backup

    public async Task<BackupDto> FazerAsync(string tipo, CancellationToken ct)
    {
        if (comandos.Indisponivel() is { } motivo)
            throw new ConflitoException(motivo);
        if (!await _umPorVez.WaitAsync(0, ct))
            throw new ConflitoException("Já tem um backup sendo feito. Espere ele terminar.");
        string? parcial = null;
        try
        {
            CriarPasta();
            var agora = relogio.GetLocalNow();
            var nome = $"gerentall-{agora:yyyy-MM-dd_HHmmss}-{tipo}.sql.gz";
            var final = Path.Combine(opcoes.Pasta, nome);
            if (File.Exists(final))
                throw new ConflitoException("Já tem um backup deste mesmo segundo. Tente de novo.");

            var scripts = await comandos.ScriptsAplicadosAsync(ct);
            // Sobras de um backup interrompido (queda de energia, API parada no meio).
            foreach (var sobra in Directory.EnumerateFiles(opcoes.Pasta, ".gerentall-*.parcial"))
                File.Delete(sobra);
            parcial = Path.Combine(opcoes.Pasta, $".{nome}.parcial");
            await using (var arquivo = Criar(parcial))
            await using (var gz = new GZipStream(arquivo, CompressionLevel.Optimal))
                await comandos.GerarDumpAsync(gz, ct);

            // Só vira backup depois de conferido: gzip inteiro e o dump até o fim.
            if (await ConferirConteudo(parcial, ct) is { } defeito)
                throw new ServicoIndisponivelException($"O backup saiu incompleto ({defeito}). Nada foi guardado.");

            File.Move(parcial, final);
            parcial = null;
            var info = new InfoDoBackup(nome, agora, tipo, await Sha256(final, ct), new FileInfo(final).Length,
                scripts, ServicoDeAtualizacao.VersaoDaApi);
            await using (var json = Criar(Path.Combine(opcoes.Pasta, Sidecar(nome))))
                await JsonSerializer.SerializeAsync(json, info, Json, ct);

            Limpar(tipo);
            log.LogInformation("Backup {Tipo} do banco feito: {Nome} ({Tamanho} bytes).", tipo, nome, info.Tamanho);
            return Dto(info, scripts);
        }
        finally
        {
            if (parcial is not null)
                File.Delete(parcial);
            _umPorVez.Release();
        }
    }

    /// <summary>Apaga os mais antigos de cada tipo além do limite.</summary>
    private void Limpar(string tipo)
    {
        var guardar = tipo switch
        {
            TiposDeBackup.Automatico => opcoes.GuardarAutomaticos,
            TiposDeBackup.AntesDeRestaurar or TiposDeBackup.AntesDeConferir => opcoes.GuardarAntesDeRestaurar,
            _ => opcoes.GuardarManuais,
        };
        foreach (var velho in Listar().Where(b => b.Tipo == tipo).OrderByDescending(b => b.CriadoEm).Skip(guardar))
        {
            File.Delete(Path.Combine(opcoes.Pasta, velho.Nome));
            File.Delete(Path.Combine(opcoes.Pasta, Sidecar(velho.Nome)));
            log.LogInformation("Backup antigo apagado: {Nome}.", velho.Nome);
        }
    }

    // ---------------------------------------------------------- verificação

    public async Task<VerificacaoDto> VerificarAsync(CancellationToken ct)
    {
        var itens = new List<ItemDaVerificacaoDto>();
        var motivo = comandos.Indisponivel();
        if (motivo is not null)
            itens.Add(new("Acesso ao banco para backup", "erro", motivo));
        else
        {
            try
            {
                var (tabelas, problemas) = await comandos.ConferirTabelasAsync(ct);
                itens.Add(problemas.Count == 0
                    ? new("Tabelas do banco", "ok", $"{tabelas} tabelas conferidas (CHECK TABLE), nenhum problema.")
                    : new("Tabelas do banco", "erro",
                        $"{problemas.Count} problema(s): {string.Join("; ", problemas.Take(5))}"));
                var scripts = await comandos.ScriptsAplicadosAsync(ct);
                itens.Add(new("Atualizações do banco", "ok", scripts.Count == 0
                    ? "Nenhuma atualização registrada (banco criado com a estrutura mais nova)."
                    : $"{scripts.Count} aplicadas; a última foi {scripts[^1]}."));
            }
            catch (ServicoIndisponivelException e)
            {
                itens.Add(new("Tabelas do banco", "erro", e.Message));
            }
        }

        var backups = Listar().ToList();
        var ultimo = backups.Where(b => b.Tipo != TiposDeBackup.AntesDeRestaurar).MaxBy(b => b.CriadoEm);
        if (ultimo is null)
            itens.Add(new("Último backup", "erro", "Nenhum backup feito ainda."));
        else
        {
            var idade = relogio.GetUtcNow() - ultimo.CriadoEm;
            var quando = $"{TimeZoneInfo.ConvertTime(ultimo.CriadoEm, relogio.LocalTimeZone):dd/MM/yyyy HH:mm}";
            itens.Add(idade <= TimeSpan.FromHours(26)
                ? new("Último backup", "ok", $"Feito em {quando}.")
                : new("Último backup", "aviso",
                    $"O mais novo é de {quando}, há {(int)idade.TotalDays} dia(s)." +
                    (opcoes.Automatico ? " O computador da API ficou desligado na hora do automático?" : " O backup automático está desligado.")));
        }

        var defeituosos = new List<string>();
        foreach (var b in backups)
            if (await Conferir(b, ct) is { } defeito)
                defeituosos.Add($"{b.Nome}: {defeito}");
        if (backups.Count > 0)
            itens.Add(defeituosos.Count == 0
                ? new("Arquivos de backup", "ok", $"{backups.Count} arquivo(s) íntegro(s) (SHA-256 e conteúdo completo).")
                : new("Arquivos de backup", "erro", string.Join("; ", defeituosos.Take(5))));

        if (Directory.Exists(opcoes.Pasta))
        {
            var livre = new DriveInfo(Path.GetFullPath(opcoes.Pasta)).AvailableFreeSpace;
            var maior = backups.Select(b => b.Tamanho).DefaultIfEmpty(0).Max();
            var pouco = livre < 1L << 30 || livre < maior * 20;
            itens.Add(new("Espaço em disco", pouco ? "aviso" : "ok",
                $"{livre / 1073741824d:0.0} GB livres na pasta dos backups." +
                (pouco ? " Libere espaço ou guarde menos backups." : "")));
        }

        return new(relogio.GetUtcNow(), itens.All(i => i.Situacao == "ok"), itens);
    }

    // -------------------------------------------------------- restauração

    public async Task<RestauracaoPreparadaDto> PrepararRestauracaoAsync(string nome, CancellationToken ct)
    {
        if (MotivoDaRestauracao(comandos.Indisponivel()) is { } motivo)
            throw new ConflitoException(motivo);
        var backup = Achar(nome);
        if (await Conferir(backup, ct) is { } defeito)
            throw new ConflitoException($"Este backup está com defeito ({defeito}) e não pode ser restaurado.");
        var atuais = await comandos.ScriptsAplicadosAsync(ct);
        if (!backup.Scripts.SequenceEqual(atuais))
            throw new ConflitoException(
                "Este backup é de outra versão do banco (as atualizações aplicadas são diferentes das de agora). " +
                "Só dá para restaurar backups feitos depois da última atualização do sistema.");
        log.LogWarning("Restauração do backup {Nome} preparada; o restaurador.sh assume daqui.", backup.Nome);
        return new(Path.Combine(opcoes.Pasta, backup.Nome), Restaurador!, backup.CriadoEm);
    }

    /// <summary>Caminho do arquivo para baixar (só nomes da lista, nada de "../").</summary>
    public string CaminhoParaBaixar(string nome) => Path.Combine(opcoes.Pasta, Achar(nome).Nome);

    // -------------------------------------------------------------- apoio

    private record InfoDoBackup(
        string Nome, DateTimeOffset CriadoEm, string Tipo, string Sha256, long Tamanho,
        IReadOnlyList<string> Scripts, string? VersaoDaApi);

    private InfoDoBackup Achar(string nome)
    {
        if (!NomeDeBackup().IsMatch(nome ?? ""))
            throw new RecursoNaoEncontradoException("Backup não encontrado.");
        return Listar().FirstOrDefault(b => b.Nome == nome)
            ?? throw new RecursoNaoEncontradoException("Backup não encontrado.");
    }

    /// <summary>Backups da pasta, pelo arquivo .json de cada um, do mais novo para o mais velho.</summary>
    private IEnumerable<InfoDoBackup> Listar()
    {
        if (!Directory.Exists(opcoes.Pasta))
            return [];
        var lista = new List<InfoDoBackup>();
        foreach (var caminho in Directory.EnumerateFiles(opcoes.Pasta, "gerentall-*.json"))
        {
            try
            {
                var info = JsonSerializer.Deserialize<InfoDoBackup>(File.ReadAllText(caminho), Json);
                if (info is not null && NomeDeBackup().IsMatch(info.Nome)
                                     && Sidecar(info.Nome) == Path.GetFileName(caminho)
                                     && File.Exists(Path.Combine(opcoes.Pasta, info.Nome)))
                    lista.Add(info with { Scripts = info.Scripts ?? [] });
            }
            catch (Exception e) when (e is JsonException or IOException)
            {
                log.LogWarning(e, "Arquivo de backup ilegível: {Arquivo}.", Path.GetFileName(caminho));
            }
        }
        return lista.OrderByDescending(b => b.CriadoEm);
    }

    private static BackupDto Dto(InfoDoBackup b, IReadOnlyList<string>? scriptsAtuais) =>
        new(b.Nome, b.CriadoEm, b.Tipo, b.Tamanho, scriptsAtuais is not null && b.Scripts.SequenceEqual(scriptsAtuais));

    private async Task<IReadOnlyList<string>?> ScriptsAtuais(CancellationToken ct)
    {
        try
        {
            return await comandos.ScriptsAplicadosAsync(ct);
        }
        catch (ServicoIndisponivelException)
        {
            return null;
        }
    }

    /// <summary>null se o arquivo bate com o .json (tamanho e SHA-256) e o dump está completo.</summary>
    private async Task<string?> Conferir(InfoDoBackup b, CancellationToken ct)
    {
        var caminho = Path.Combine(opcoes.Pasta, b.Nome);
        try
        {
            if (new FileInfo(caminho).Length != b.Tamanho || await Sha256(caminho, ct) != b.Sha256)
                return "o arquivo foi alterado depois do backup (SHA-256 diferente)";
            return await ConferirConteudo(caminho, ct);
        }
        catch (Exception e) when (e is FileNotFoundException or DirectoryNotFoundException)
        {
            // Apagado no meio do caminho (a limpeza de um backup que acabou de terminar).
            return "arquivo sumiu";
        }
    }

    /// <summary>Lê o gzip inteiro: null se abre até o fim e termina com a linha final do dump.</summary>
    private static async Task<string?> ConferirConteudo(string caminho, CancellationToken ct)
    {
        try
        {
            await using var gz = new GZipStream(File.OpenRead(caminho), CompressionMode.Decompress);
            var buffer = new byte[81920];
            var cauda = new byte[512];
            int tamanho = 0, lidos;
            while ((lidos = await gz.ReadAsync(buffer, ct)) > 0)
            {
                // Guarda só os últimos 512 bytes lidos.
                var manter = Math.Min(tamanho, cauda.Length - Math.Min(lidos, cauda.Length));
                Array.Copy(cauda, tamanho - manter, cauda, 0, manter);
                var novos = Math.Min(lidos, cauda.Length);
                Array.Copy(buffer, lidos - novos, cauda, manter, novos);
                tamanho = manter + novos;
            }
            return Encoding.UTF8.GetString(cauda, 0, tamanho).Contains(FimDoDump, StringComparison.Ordinal)
                ? null
                : "o dump não chegou até o fim";
        }
        catch (InvalidDataException)
        {
            return "o arquivo compactado está corrompido";
        }
    }

    private static async Task<string> Sha256(string caminho, CancellationToken ct)
    {
        await using var arquivo = File.OpenRead(caminho);
        return Convert.ToHexStringLower(await SHA256.HashDataAsync(arquivo, ct));
    }

    public ResultadoDaRestauracaoDto? UltimaRestauracao()
    {
        if (string.IsNullOrWhiteSpace(instalacao.PastaDeInstalacao))
            return null;
        // O programa renomeia para .lido depois de mostrar o aviso ao abrir.
        var pasta = Path.Combine(instalacao.PastaDeInstalacao, "restauracao");
        var arquivo = new[] { "ultimo-resultado.json", "ultimo-resultado.json.lido" }
            .Select(n => new FileInfo(Path.Combine(pasta, n)))
            .Where(f => f.Exists)
            .MaxBy(f => f.LastWriteTimeUtc);
        if (arquivo is null)
            return null;
        try
        {
            return JsonSerializer.Deserialize<ResultadoDaRestauracaoDto>(File.ReadAllText(arquivo.FullName), Json);
        }
        catch (Exception e) when (e is JsonException or IOException)
        {
            return null;
        }
    }

    private void CriarPasta()
    {
        if (OperatingSystem.IsWindows())
            Directory.CreateDirectory(opcoes.Pasta);
        else
        {
            // Os backups têm hash de senha e dados pessoais: só o dono da API lê.
            Directory.CreateDirectory(opcoes.Pasta, SoODono | UnixFileMode.UserExecute);
            File.SetUnixFileMode(opcoes.Pasta, SoODono | UnixFileMode.UserExecute);
        }
    }

    private static FileStream Criar(string caminho)
    {
        var modo = new FileStreamOptions { Mode = FileMode.CreateNew, Access = FileAccess.Write };
        if (!OperatingSystem.IsWindows())
            modo.UnixCreateMode = SoODono;
        return new FileStream(caminho, modo);
    }

    private static string Sidecar(string nome) => nome[..^".sql.gz".Length] + ".json";

    [GeneratedRegex(@"^gerentall-\d{4}-\d{2}-\d{2}_\d{6}-(manual|automatico|antes-de-restaurar|antes-de-conferir)\.sql\.gz$")]
    private static partial Regex NomeDeBackup();
}
