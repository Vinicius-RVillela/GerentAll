using System.Diagnostics;
using System.Text;
using System.Text.RegularExpressions;
using GerentAll.Application.Comum;

namespace GerentAll.Api.Banco;

/// <summary>
/// O que o backup precisa do MariaDB. A conta da API (gerentall_app) não
/// consegue fazer um dump completo (triggers e funções), então quem fala
/// com o banco aqui são os programas do cliente do MariaDB, com o usuário
/// das atualizações (migracao.cnf). Nos testes entra uma versão de mentira.
/// </summary>
public interface IComandosDoBanco
{
    /// <summary>Por que o backup não funciona nesta máquina, ou null se funciona.</summary>
    string? Indisponivel();

    /// <summary>Scripts de atualizacao/ que já rodaram no banco: a "versão" do banco.</summary>
    Task<IReadOnlyList<string>> ScriptsAplicadosAsync(CancellationToken ct);

    /// <summary>Escreve o dump (SQL puro) em <paramref name="destino"/>.</summary>
    Task GerarDumpAsync(Stream destino, CancellationToken ct);

    /// <summary>Roda CHECK TABLE em todas as tabelas. Devolve quantas conferiu e os problemas.</summary>
    Task<(int Tabelas, IReadOnlyList<string> Problemas)> ConferirTabelasAsync(CancellationToken ct);
}

/// <summary>mariadb-dump e mariadb (ou mysqldump e mysql) desta máquina.</summary>
public partial class ComandosMariaDb(OpcoesDeBackup opcoes, ILogger<ComandosMariaDb> log) : IComandosDoBanco
{
    private static readonly TimeSpan TempoMaximo = TimeSpan.FromMinutes(10);

    public string? Indisponivel()
    {
        if (!NomeDeBancoValido().IsMatch(opcoes.Banco))
            return "O nome do banco na configuração (Backup:Banco) é inválido.";
        if (!File.Exists(opcoes.Credenciais))
            return $"Falta o arquivo {opcoes.Credenciais} com o usuário do banco para backup e atualizações " +
                   "(o instalador mostra como criar).";
        if (Programa("mariadb-dump", "mysqldump") is null || Programa("mariadb", "mysql") is null)
            return "O cliente do MariaDB (mariadb-dump) não está instalado nesta máquina. " +
                   "No Docker, faça o backup pelo container do banco.";
        return null;
    }

    public async Task<IReadOnlyList<string>> ScriptsAplicadosAsync(CancellationToken ct)
    {
        var saida = await Consultar(
            "SELECT arquivo FROM atualizacao_banco ORDER BY CAST(arquivo AS BINARY)", ct);
        return saida.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
    }

    public async Task GerarDumpAsync(Stream destino, CancellationToken ct)
    {
        // Views ficam de fora, como no atualizador.sh: não guardam dados,
        // continuam valendo quando as tabelas voltam, e o dump não consegue
        // recriar as que usam UUID.
        var views = await Consultar(
            "SELECT table_name FROM information_schema.views WHERE table_schema = DATABASE()", ct);
        var argumentos = new List<string>
        {
            $"--defaults-extra-file={opcoes.Credenciais}",
            "--single-transaction", "--routines", "--triggers",
        };
        foreach (var view in views.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
            argumentos.Add($"--ignore-table={opcoes.Banco}.{view}");
        argumentos.Add(opcoes.Banco);
        await Rodar(Programa("mariadb-dump", "mysqldump")!, argumentos, destino, ct);
    }

    public async Task<(int Tabelas, IReadOnlyList<string> Problemas)> ConferirTabelasAsync(CancellationToken ct)
    {
        var tabelas = (await Consultar(
                "SELECT table_name FROM information_schema.tables " +
                "WHERE table_schema = DATABASE() AND table_type = 'BASE TABLE' ORDER BY table_name", ct))
            .Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        if (tabelas.Length == 0)
            return (0, ["O banco não tem nenhuma tabela."]);

        var lista = string.Join(", ", tabelas.Select(t => $"`{t.Replace("`", "``")}`"));
        var saida = await Consultar($"CHECK TABLE {lista}", ct);
        // Colunas (separadas por tab): Table, Op, Msg_type, Msg_text.
        var problemas = new List<string>();
        foreach (var linha in saida.Split('\n', StringSplitOptions.RemoveEmptyEntries))
        {
            var c = linha.Split('\t');
            if (c.Length < 4)
                continue;
            var (tabela, tipo, texto) = (c[0], c[2], c[3].Trim());
            var ok = tipo.Equals("status", StringComparison.OrdinalIgnoreCase)
                     && texto.Equals("OK", StringComparison.OrdinalIgnoreCase);
            var aviso = tipo.Equals("note", StringComparison.OrdinalIgnoreCase);
            if (!ok && !aviso)
                problemas.Add($"{tabela.Split('.').Last()}: {texto}");
        }
        return (tabelas.Length, problemas);
    }

    private async Task<string> Consultar(string sql, CancellationToken ct)
    {
        using var saida = new MemoryStream();
        await Rodar(Programa("mariadb", "mysql")!,
            [$"--defaults-extra-file={opcoes.Credenciais}", "-N", "-B", "-e", sql, opcoes.Banco], saida, ct);
        return Encoding.UTF8.GetString(saida.ToArray());
    }

    /// <summary>
    /// Roda o programa sem shell (argumentos separados, nada é interpretado)
    /// e copia a saída para <paramref name="destino"/>. Erro vira mensagem
    /// curta; o texto completo do programa fica só no log.
    /// </summary>
    private async Task Rodar(string programa, IReadOnlyList<string> argumentos, Stream destino, CancellationToken ct)
    {
        var inicio = new ProcessStartInfo(programa)
        {
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
        };
        foreach (var a in argumentos)
            inicio.ArgumentList.Add(a);

        using var limite = CancellationTokenSource.CreateLinkedTokenSource(ct);
        limite.CancelAfter(TempoMaximo);
        using var processo = Process.Start(inicio)
            ?? throw new ServicoIndisponivelException($"Não deu para iniciar o {Path.GetFileName(programa)}.");
        try
        {
            var erro = processo.StandardError.ReadToEndAsync(limite.Token);
            await processo.StandardOutput.BaseStream.CopyToAsync(destino, limite.Token);
            await processo.WaitForExitAsync(limite.Token);
            var textoDoErro = await erro;
            if (processo.ExitCode != 0)
            {
                log.LogWarning("{Programa} terminou com código {Codigo}: {Erro}",
                    Path.GetFileName(programa), processo.ExitCode, textoDoErro.Trim());
                throw new ServicoIndisponivelException(
                    $"O {Path.GetFileName(programa)} falhou (código {processo.ExitCode}). " +
                    "Confira o usuário do banco no migracao.cnf; o detalhe ficou no log da API.");
            }
        }
        catch (OperationCanceledException)
        {
            Parar(processo);
            if (ct.IsCancellationRequested)
                throw;
            throw new ServicoIndisponivelException(
                $"O {Path.GetFileName(programa)} passou de {TempoMaximo.TotalMinutes:0} minutos e foi parado.");
        }
        catch
        {
            // Disco cheio ao gravar o backup, por exemplo: o programa não pode
            // ficar vivo segurando a transação do dump.
            Parar(processo);
            throw;
        }
    }

    private static void Parar(Process processo)
    {
        try
        {
            if (!processo.HasExited)
                processo.Kill(entireProcessTree: true);
        }
        catch (InvalidOperationException) { }
    }

    /// <summary>Caminho do primeiro programa achado no PATH (o nome novo do MariaDB primeiro).</summary>
    private static string? Programa(params string[] nomes)
    {
        // GERENTALL_MARIADB_BIN: o instalador do Windows diz onde o MariaDB ficou (o serviço não vê o PATH do usuário).
        var pastas = new[] { Environment.GetEnvironmentVariable("GERENTALL_MARIADB_BIN") ?? "" }
            .Concat((Environment.GetEnvironmentVariable("PATH") ?? "").Split(Path.PathSeparator))
            .Where(p => !string.IsNullOrWhiteSpace(p))
            .ToArray();
        foreach (var nome in nomes)
            foreach (var pasta in pastas)
            {
                var caminho = Path.Combine(pasta, OperatingSystem.IsWindows() ? nome + ".exe" : nome);
                if (File.Exists(caminho))
                    return caminho;
            }
        return null;
    }

    [GeneratedRegex("^[A-Za-z0-9_]+$")]
    private static partial Regex NomeDeBancoValido();
}
