using System.Globalization;
using System.Text;

namespace GerentAll.Application.Importacao;

/// <summary>
/// Uma planilha lida de um arquivo de texto (CSV): a primeira linha é o cabeçalho. Aceita ";", ",", tab ou "|" entre
/// as colunas, aspas para texto com separador dentro ("Arroz, tipo 1") e "" para aspas dentro do texto.
/// </summary>
public sealed class Planilha
{
    public const int TamanhoMaximoDoTexto = 5_000_000;
    public const int MaximoDeLinhas = 5_000;
    public const int MaximoDeColunas = 60;

    private static readonly char[] Separadores = [';', ',', '\t', '|'];

    public IReadOnlyList<string> Colunas { get; }

    /// <summary>As linhas de dados (sem o cabeçalho) com o número da linha no arquivo (o cabeçalho é a 1).</summary>
    public IReadOnlyList<(int Linha, string[] Celulas)> Linhas { get; }

    public char Delimitador { get; }

    private Planilha(IReadOnlyList<string> colunas, IReadOnlyList<(int, string[])> linhas, char delimitador)
    {
        Colunas = colunas;
        Linhas = linhas;
        Delimitador = delimitador;
    }

    public static Planilha Ler(string? texto)
    {
        if (string.IsNullOrWhiteSpace(texto))
            throw new ArgumentException("O arquivo está vazio.", "conteudo");
        if (texto.Length > TamanhoMaximoDoTexto)
            throw new ArgumentException("O arquivo é grande demais (o limite é de 5 MB de texto).", "conteudo");
        texto = texto.TrimStart('\uFEFF');
        if (texto.Contains('\0'))
            throw new ArgumentException(
                "O arquivo não parece ser um CSV de texto (pode ser Excel .xlsx ou texto Unicode). Salve como CSV e tente de novo.",
                "conteudo");

        // O Excel às vezes grava "sep=;" na primeira linha para dizer qual é o separador: vale e a linha não é dado.
        var linhaInicial = 1;
        char? declarado = null;
        if (texto.StartsWith("sep=", StringComparison.OrdinalIgnoreCase) && texto.Length > 4 && Separadores.Contains(texto[4])
            && (texto.Length == 5 || texto[5] is '\r' or '\n'))
        {
            declarado = texto[4];
            var fim = texto.IndexOf('\n');
            texto = fim < 0 ? "" : texto[(fim + 1)..];
            linhaInicial = 2;
            if (string.IsNullOrWhiteSpace(texto))
                throw new ArgumentException("O arquivo está vazio.", "conteudo");
        }

        var delimitador = declarado ?? DescobrirDelimitador(texto);
        var registros = Quebrar(texto, delimitador, linhaInicial);
        if (registros.Count == 0)
            throw new ArgumentException("O arquivo está vazio.", "conteudo");

        var cabecalho = registros[0].Celulas.Select(c => c.Trim()).ToList();
        while (cabecalho.Count > 0 && cabecalho[^1].Length == 0)
            cabecalho.RemoveAt(cabecalho.Count - 1);
        if (cabecalho.Count == 0)
            throw new ArgumentException("A primeira linha do arquivo precisa ter os nomes das colunas.", "conteudo");
        if (cabecalho.Count > MaximoDeColunas)
            throw new ArgumentException($"O arquivo tem colunas demais (o limite é {MaximoDeColunas}).", "conteudo");
        if (cabecalho.Any(c => c.Length == 0))
            throw new ArgumentException("Há uma coluna sem nome na primeira linha do arquivo.", "conteudo");
        if (cabecalho.Select(c => c.ToLowerInvariant()).Distinct().Count() != cabecalho.Count)
            throw new ArgumentException("Há duas colunas com o mesmo nome na primeira linha do arquivo.", "conteudo");

        var linhas = new List<(int, string[])>();
        foreach (var (linha, celulas) in registros.Skip(1))
        {
            if (celulas.All(c => string.IsNullOrWhiteSpace(c)))
                continue;
            if (linhas.Count >= MaximoDeLinhas)
                throw new ArgumentException($"O arquivo tem mais de {MaximoDeLinhas:N0} linhas. Divida em partes menores.", "conteudo");
            var ajustadas = new string[cabecalho.Count];
            for (var i = 0; i < ajustadas.Length; i++)
                ajustadas[i] = i < celulas.Length ? celulas[i].Trim() : "";
            linhas.Add((linha, ajustadas));
        }
        return new Planilha(cabecalho, linhas, delimitador);
    }

    /// <summary>Escolhe o separador que mais aparece na primeira linha, fora das aspas.</summary>
    private static char DescobrirDelimitador(string texto)
    {
        var contagem = Separadores.ToDictionary(s => s, _ => 0);
        var dentro = false;
        var inicioDaCelula = true;   // aspas só abrem texto entre aspas no começo da célula (como em Quebrar)
        foreach (var c in texto)
        {
            if (dentro)
            {
                if (c == '"')
                    dentro = false;
                continue;
            }
            if (c is '\n' or '\r')
                break;
            if (c == '"' && inicioDaCelula)
                dentro = true;
            else if (contagem.ContainsKey(c))
            {
                contagem[c]++;
                inicioDaCelula = true;
            }
            else if (!char.IsWhiteSpace(c))
                inicioDaCelula = false;
        }
        var melhor = contagem.OrderByDescending(p => p.Value).First();
        return melhor.Value == 0 ? ';' : melhor.Key;
    }

    private static List<(int Linha, string[] Celulas)> Quebrar(string texto, char delimitador, int linhaInicial)
    {
        var registros = new List<(int, string[])>();
        var celulas = new List<string>();
        var atual = new StringBuilder();
        var dentro = false;
        var linha = linhaInicial;
        var linhaDoRegistro = linhaInicial;

        void FecharCelula()
        {
            celulas.Add(atual.ToString());
            atual.Clear();
        }

        void FecharRegistro()
        {
            FecharCelula();
            registros.Add((linhaDoRegistro, celulas.ToArray()));
            celulas.Clear();
            linhaDoRegistro = linha;
        }

        for (var i = 0; i < texto.Length; i++)
        {
            var c = texto[i];
            if (dentro)
            {
                if (c == '"' && i + 1 < texto.Length && texto[i + 1] == '"')
                {
                    atual.Append('"');
                    i++;
                }
                else if (c == '"')
                    dentro = false;
                else
                {
                    if (c == '\n')
                        linha++;
                    atual.Append(c);
                }
            }
            else if (c == '"' && atual.ToString().All(char.IsWhiteSpace))
            {
                // Aspas só abrem texto entre aspas no começo da célula. No meio ("Tubo 3/4" PVC") são letra comum,
                // como nas exportações que não põem aspas (mysql -B, sqlcmd...).
                atual.Clear();
                dentro = true;
            }
            else if (c == delimitador)
                FecharCelula();
            else if (c == '\r' || c == '\n')
            {
                if (c == '\r' && i + 1 < texto.Length && texto[i + 1] == '\n')
                    i++;
                linha++;
                FecharRegistro();
            }
            else
                atual.Append(c);
        }
        if (atual.Length > 0 || celulas.Count > 0)
            FecharRegistro();
        return registros;
    }
}

/// <summary>Lê números do jeito que aparecem nas planilhas brasileiras: "1.234,56", "12,5", "R$ 5,99", "5.99".</summary>
public static class LeitorDeNumero
{
    /// <summary>
    /// "1.250": o ponto é lido como milhar (1250), mas numa planilha que usa ponto decimal (ou num estoque em kg com
    /// três casas) seria 1,25. Só este formato é ambíguo; "5.99" e "1.234.567" não.
    /// </summary>
    public static bool PontoAmbiguo(string? texto)
    {
        var t = (texto ?? "").Replace("R$", "", StringComparison.OrdinalIgnoreCase).Replace("\u00A0", "").Replace(" ", "").Trim();
        if (t.Contains(',') || t.Count(c => c == '.') != 1)
            return false;
        var partes = t.Split('.');
        return partes[1].Length == 3 && partes[0].TrimStart('-').Length is >= 1 and <= 3 && partes[0].TrimStart('-') != "0"
               && TentarLer(t, out _);
    }

    public static bool TentarLer(string? texto, out decimal valor)
    {
        valor = 0;
        var t = (texto ?? "").Replace("R$", "", StringComparison.OrdinalIgnoreCase).Replace(" ", "").Replace(" ", "").Trim();
        if (t.Length == 0 || t.Any(c => !(char.IsAsciiDigit(c) || c is '.' or ',' or '-')) || t.LastIndexOf('-') > 0)
            return false;

        var virgula = t.LastIndexOf(',');
        var ponto = t.LastIndexOf('.');
        string normal;
        if (virgula >= 0 && ponto >= 0)
        {
            // O último dos dois é o decimal: "1.234,56" (BR) ou "1,234.56" (EUA).
            var decimalEhVirgula = virgula > ponto;
            normal = decimalEhVirgula
                ? t.Replace(".", "").Replace(',', '.')
                : t.Replace(",", "");
        }
        else if (virgula >= 0)
        {
            if (t.Count(c => c == ',') > 1)
                return false;
            normal = t.Replace(',', '.');
        }
        else if (ponto >= 0)
        {
            // Só pontos: vários são milhar ("1.234.567"); um só com 3 dígitos depois e algo antes também
            // ("1.234" é mil duzentos e trinta e quatro, como no Brasil). Do contrário é decimal ("5.99", "0.500").
            var partes = t.Split('.');
            var milhar = partes.Length > 2
                || (partes.Length == 2 && partes[1].Length == 3 && partes[0].TrimStart('-').Length is >= 1 and <= 3 && partes[0].TrimStart('-') != "0");
            normal = milhar ? t.Replace(".", "") : t;
        }
        else
            normal = t;

        return decimal.TryParse(normal, NumberStyles.AllowLeadingSign | NumberStyles.AllowDecimalPoint,
            CultureInfo.InvariantCulture, out valor);
    }
}

/// <summary>Compara nomes de coluna sem se importar com acento, maiúscula, espaço ou pontuação.</summary>
public static class NomeDeColuna
{
    public static string Normalizar(string? texto)
    {
        var decomposto = (texto ?? "").Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder();
        foreach (var c in decomposto)
        {
            if (CharUnicodeInfo.GetUnicodeCategory(c) == UnicodeCategory.NonSpacingMark)
                continue;
            if (char.IsLetterOrDigit(c))
                sb.Append(char.ToLowerInvariant(c));
        }
        return sb.ToString();
    }
}

/// <summary>
/// Compara nomes como o banco compara (collation utf8mb4_unicode_ci): maiúscula e acento não fazem diferença
/// ("Pão" = "PAO"), mas espaço e pontuação fazem. Sem isto, a importação acharia "Pao" uma categoria nova e o banco
/// recusaria por já existir "Pão".
/// </summary>
public static class NomeParaComparar
{
    public static string Chave(string? texto)
    {
        var decomposto = (texto ?? "").Trim().Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(decomposto.Length);
        foreach (var c in decomposto)
            if (CharUnicodeInfo.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark)
                sb.Append(char.ToLowerInvariant(c));
        return sb.ToString();
    }

    public static bool Igual(string? a, string? b) => Chave(a) == Chave(b);

    public static readonly IEqualityComparer<string> Comparador = new ComparadorDeNomes();

    private sealed class ComparadorDeNomes : IEqualityComparer<string>
    {
        public bool Equals(string? x, string? y) => Igual(x, y);
        public int GetHashCode(string obj) => Chave(obj).GetHashCode();
    }
}
