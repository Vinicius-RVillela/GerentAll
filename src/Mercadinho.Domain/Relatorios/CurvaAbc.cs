using System.Text.Json.Serialization;

namespace Mercadinho.Domain.Relatorios;

[JsonConverter(typeof(JsonStringEnumConverter<ClasseAbc>))]
public enum ClasseAbc { A, B, C }

/// <summary>Um produto na curva ABC, já com a classe dele.</summary>
public sealed record PosicaoNaCurva<T>(T Item, decimal Valor, decimal ParticipacaoPercentual,
    decimal AcumuladoPercentual, ClasseAbc Classe);

/// <summary>
/// Curva ABC do faturamento: ordena do que mais vende para o que menos vende e
/// classifica pela fatia acumulada. É a mesma regra da view vw_curva_abc do banco:
/// o produto é A se, ANTES dele, o acumulado ainda não chegou a 80%; B se não
/// chegou a 95%; o resto é C. Assim o produto que cruza a linha dos 80% ainda é A.
/// </summary>
public static class CurvaAbc
{
    public const decimal LimiteA = 80m;
    public const decimal LimiteB = 95m;

    public static List<PosicaoNaCurva<T>> Classificar<T>(IEnumerable<T> itens, Func<T, decimal> valor)
    {
        var ordenados = itens
            .Select(i => (Item: i, Valor: valor(i)))
            .Where(x => x.Valor > 0)
            .OrderByDescending(x => x.Valor)
            .ToList();
        var total = ordenados.Sum(x => x.Valor);
        if (total == 0)
            return [];

        var resultado = new List<PosicaoNaCurva<T>>(ordenados.Count);
        var acumulado = 0m;
        foreach (var (item, v) in ordenados)
        {
            var antes = acumulado / total * 100;
            acumulado += v;
            var classe = antes < LimiteA ? ClasseAbc.A : antes < LimiteB ? ClasseAbc.B : ClasseAbc.C;
            resultado.Add(new PosicaoNaCurva<T>(item, v,
                decimal.Round(v / total * 100, 2), decimal.Round(acumulado / total * 100, 2), classe));
        }
        return resultado;
    }
}
