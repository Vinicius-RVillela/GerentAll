using System.Globalization;
using System.Text;

namespace GerentAll.Application.Vendas;

/// <summary>
/// O relatório de fechamento em 40 colunas, para a mesma impressora do cupom
/// (RN-4.10). Sem acentos: nem toda impressora térmica imprime acento direito.
/// </summary>
public static class ImpressaoDoFechamento
{
    public const int Colunas = 40;
    private static readonly CultureInfo Br = CultureInfo.GetCultureInfo("pt-BR");
    private static readonly string Dupla = new('=', Colunas);
    private static readonly string Simples = new('-', Colunas);

    public static List<string> Linhas(FechamentoDeCaixaDto f, TimeZoneInfo fuso)
    {
        var linhas = new List<string>
        {
            Dupla,
            Centro("GERENTALL - FECHAMENTO"),
            Centro($"{f.Caixa} - {f.Operador}"),
            Centro($"Aberto {Hora(f.AbertaEm, fuso)}  Fechado {Hora(f.FechadaEm, fuso)}"),
            Simples,
            Valor($"Vendas ({f.Vendas})", f.TotalVendido),
        };
        foreach (var forma in f.PorForma)
            linhas.Add(Valor($"  {Pdv.NomeDaForma(forma.Forma)}", forma.Valor));
        if (f.Descontos != 0)
            linhas.Add(Valor("Descontos", -f.Descontos));
        linhas.Add(Simples);
        linhas.Add("GAVETA");
        linhas.Add(Valor("  Abertura", f.ValorAbertura));
        linhas.Add(Valor("  Vendas em dinheiro",
            f.PorForma.Where(p => p.Forma == Domain.Vendas.FormaDePagamento.Dinheiro).Sum(p => p.Valor)));
        if (f.RecebimentosEmDinheiro != 0)
            linhas.Add(Valor("  Fiado recebido", f.RecebimentosEmDinheiro));
        if (f.TotalSuprimentos != 0)
            linhas.Add(Valor("  Suprimentos", f.TotalSuprimentos));
        if (f.TotalSangrias != 0)
            linhas.Add(Valor("  Sangrias", -f.TotalSangrias));
        linhas.Add(Valor("  Esperado", f.DinheiroEsperado));
        linhas.Add(Valor("  Contado", f.ValorContado));
        linhas.Add(Valor("  Diferenca", f.Diferenca));
        if (f.Justificativa is { } justificativa)
        {
            linhas.Add(Simples);
            linhas.AddRange(Quebrar("Justificativa: " + justificativa));
        }
        linhas.Add(Dupla);
        return linhas.Select(SemAcento).ToList();
    }

    /// <summary>A 2ª via: a mesma fotografia, com a data da reimpressão logo no topo (RN-4.9).</summary>
    public static List<string> SegundaVia(IReadOnlyList<string> originais, DateTime reimpressoEmUtc, TimeZoneInfo fuso,
        bool integro)
    {
        var linhas = new List<string>(originais);
        var topo = linhas.Count > 0 && linhas[0] == Dupla ? 1 : 0;
        linhas.Insert(topo, Centro("2a VIA - " + Hora(reimpressoEmUtc, fuso, comAno: true)));
        if (!integro)
            linhas.Insert(topo, Centro("ATENCAO: ALTERADO NO BANCO"));
        return linhas;
    }

    private static string Hora(DateTime utc, TimeZoneInfo fuso, bool comAno = false) =>
        TimeZoneInfo.ConvertTimeFromUtc(DateTime.SpecifyKind(utc, DateTimeKind.Utc), fuso)
            .ToString(comAno ? "dd/MM/yyyy HH:mm" : "dd/MM HH:mm", Br);

    private static string Centro(string texto)
    {
        texto = Cortar(SemAcento(texto));
        return new string(' ', (Colunas - texto.Length) / 2) + texto;
    }

    private static string Valor(string rotulo, decimal valor)
    {
        var numero = valor.ToString("N2", Br);
        rotulo = Cortar(SemAcento(rotulo), Colunas - numero.Length - 1);
        return rotulo + new string(' ', Colunas - rotulo.Length - numero.Length) + numero;
    }

    private static IEnumerable<string> Quebrar(string texto)
    {
        var linha = new StringBuilder();
        foreach (var palavra in SemAcento(texto).Split(' ', StringSplitOptions.RemoveEmptyEntries))
        {
            for (var resto = palavra; resto.Length > 0;)
            {
                var cabe = Colunas - linha.Length - (linha.Length > 0 ? 1 : 0);
                if (resto.Length <= cabe)
                {
                    if (linha.Length > 0)
                        linha.Append(' ');
                    linha.Append(resto);
                    resto = "";
                }
                else if (linha.Length > 0)
                {
                    yield return linha.ToString();
                    linha.Clear();
                }
                else
                {
                    yield return resto[..Colunas];
                    resto = resto[Colunas..];
                }
            }
        }
        if (linha.Length > 0)
            yield return linha.ToString();
    }

    private static string Cortar(string texto, int maximo = Colunas) => texto.Length <= maximo ? texto : texto[..maximo];

    private static string SemAcento(string texto)
    {
        var sb = new StringBuilder(texto.Length);
        foreach (var c in texto.Normalize(NormalizationForm.FormD))
            if (CharUnicodeInfo.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark)
                sb.Append(c is >= ' ' and <= '~' ? c : '?');
        return sb.ToString();
    }
}
