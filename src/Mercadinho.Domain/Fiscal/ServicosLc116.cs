namespace Mercadinho.Domain.Fiscal;

/// <summary>
/// Regras da LC 116/2003 sobre onde o ISS é devido e quem responde por ele.
/// Regra geral (art. 3º): no município do estabelecimento do prestador.
/// As exceções dos incisos I a XXV mandam o imposto para o local da
/// execução ou para o domicílio do tomador.
/// </summary>
public static class ServicosLc116
{
    /// <param name="Inciso">Inciso do art. 3º.</param>
    /// <param name="Onde">Local onde o ISS é devido, escrito para o usuário.</param>
    /// <param name="SempreNoTomador">
    /// true quando a lei manda para o domicílio ou estabelecimento do tomador,
    /// seja onde for feito o serviço.
    /// </param>
    public sealed record Excecao(string Inciso, string Onde, bool SempreNoTomador);

    private static readonly Dictionary<string, Excecao> Excecoes = new()
    {
        ["3.05"]  = new("II", "no local da instalação dos andaimes, palcos ou estruturas", false),
        ["7.02"]  = new("III", "no local da obra", false),
        ["7.19"]  = new("III", "no local da obra", false),
        ["14.14"] = new("III", "no local da obra", false),
        ["7.04"]  = new("IV", "no local da demolição", false),
        ["7.05"]  = new("V", "no local da edificação, estrada, ponte ou porto", false),
        ["7.09"]  = new("VI", "no local da coleta e tratamento do lixo", false),
        ["7.10"]  = new("VII", "no local da limpeza e conservação", false),
        ["7.11"]  = new("VIII", "no local da decoração, jardinagem ou poda", false),
        ["7.12"]  = new("IX", "no local do controle e tratamento de efluentes", false),
        ["7.16"]  = new("XII", "no local do florestamento ou reflorestamento", false),
        ["7.17"]  = new("XIII", "no local do escoramento ou contenção de encostas", false),
        ["7.18"]  = new("XIV", "no local da limpeza e dragagem", false),
        ["11.01"] = new("XV", "onde o bem fica guardado ou estacionado", false),
        ["11.02"] = new("XVI", "onde estão os bens ou as pessoas vigiados", false),
        ["11.04"] = new("XVII", "no local do armazenamento, carga e descarga", false),
        ["17.05"] = new("XX", "no estabelecimento do tomador da mão de obra", true),
        ["17.10"] = new("XXI", "no local da feira, exposição ou congresso", false),
        ["4.22"]  = new("XXIII", "no domicílio do tomador", true),
        ["4.23"]  = new("XXIII", "no domicílio do tomador", true),
        ["5.09"]  = new("XXIII", "no domicílio do tomador", true),
        ["15.01"] = new("XXIV", "no domicílio do tomador", true),
        ["15.09"] = new("XXV", "no domicílio do tomador", true),
    };

    // Art. 6º, § 2º, II: a própria LC 116 põe o ISS destes serviços na conta
    // do tomador pessoa jurídica, mesmo sem lei do município dizendo isso.
    private static readonly HashSet<string> TomadorResponsavel =
        ["3.05", "7.02", "7.04", "7.05", "7.09", "7.10", "7.12", "7.16", "7.17", "7.19", "11.02", "17.05", "17.10"];

    // Art. 8º-A, § 1º: os únicos que podem ficar abaixo do mínimo de 2%.
    private static readonly HashSet<string> PodemFicarAbaixoDoMinimo = ["7.02", "7.05", "16.01"];

    public const decimal AliquotaMinima = 2m;   // art. 8º-A
    public const decimal AliquotaMaxima = 5m;   // art. 8º, II

    /// <summary>Aceita "7.02", "07.02" ou "7,02" e devolve no formato da lista: "7.02".</summary>
    public static bool TentarNormalizar(string? texto, out string codigo)
    {
        codigo = "";
        if (string.IsNullOrWhiteSpace(texto))
            return false;

        var partes = texto.Trim().Replace(',', '.').Split('.');
        if (partes.Length != 2
            || !int.TryParse(partes[0], out var item) || partes[0].Length > 2
            || !int.TryParse(partes[1], out var subitem) || partes[1].Length != 2)
            return false;

        // A lista anexa à LC 116 vai do item 1 ao 40.
        if (item is < 1 or > 40 || subitem < 1)
            return false;

        codigo = $"{item}.{subitem:00}";
        return true;
    }

    public static Excecao? LocalDiferenteDoPrestador(string codigo)
    {
        if (Excecoes.TryGetValue(codigo, out var excecao))
            return excecao;

        var item = codigo.Split('.')[0];
        return item switch
        {
            "12" when codigo != "12.13" => new("XVIII", "no local da diversão, lazer ou evento", false),
            "16" => new("XIX", "no município onde o transporte é feito", false),
            "20" => new("XXII", "no porto, aeroporto ou terminal", false),
            _ => null,
        };
    }

    public static bool TomadorResponsavelPelaLei(string codigo) => TomadorResponsavel.Contains(codigo);

    public static bool PodeFicarAbaixoDoMinimo(string codigo) => PodemFicarAbaixoDoMinimo.Contains(codigo);
}
