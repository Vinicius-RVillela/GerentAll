using System.Text.RegularExpressions;

namespace GerentAll.Api.Tests;

/// <summary>
/// O 01_estrutura.sql já traz tudo que os scripts de atualização fazem e lista os nomes deles em
/// atualizacao_banco. Se um script novo faltar na lista, o instalador roda de novo num banco recém-criado.
/// </summary>
public partial class ScriptsDeAtualizacaoTests
{
    [GeneratedRegex(@"\('([0-9A-Za-z._-]+\.sql)'\)")]
    private static partial Regex NomeDeScript();

    [Fact]
    public void Todo_script_de_atualizacao_esta_na_lista_do_esquema_inicial()
    {
        var pasta = new DirectoryInfo(AppContext.BaseDirectory);
        while (pasta is not null && !File.Exists(Path.Combine(pasta.FullName, "database", "mariadb", "01_estrutura.sql")))
            pasta = pasta.Parent;
        Assert.NotNull(pasta);
        var banco = Path.Combine(pasta.FullName, "database", "mariadb");
        var estrutura = File.ReadAllText(Path.Combine(banco, "01_estrutura.sql"));
        var inicio = estrutura.IndexOf("INSERT INTO atualizacao_banco", StringComparison.Ordinal);
        Assert.True(inicio >= 0, "O 01_estrutura.sql não registra os scripts em atualizacao_banco.");
        var registrados = NomeDeScript().Matches(estrutura[inicio..]).Select(m => m.Groups[1].Value).ToHashSet();

        var faltando = Directory.GetFiles(Path.Combine(banco, "atualizacoes"), "*.sql")
            .Select(Path.GetFileName).Where(n => !registrados.Contains(n!)).Order().ToList();

        Assert.True(faltando.Count == 0,
            $"Faltam na lista de atualizacao_banco do 01_estrutura.sql: {string.Join(", ", faltando)}");
    }
}
