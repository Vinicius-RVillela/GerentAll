namespace Mercadinho.Application.Relatorios;

/// <summary>
/// O banco grava as horas em UTC; "hoje" e "este mês" são na hora da loja (o
/// fuso do servidor da API, TZ no Docker). Sem isso, uma venda às 22h de
/// Brasília cairia no dia seguinte.
/// </summary>
internal static class HoraDaLoja
{
    public static DateOnly Hoje(this TimeProvider relogio) => DateOnly.FromDateTime(relogio.GetLocalNow().DateTime);

    public static DateOnly PrimeiroDoMes(DateOnly dia) => new(dia.Year, dia.Month, 1);

    /// <summary>O começo do dia (meia-noite na hora da loja), em UTC.</summary>
    public static DateTime InicioEmUtc(this TimeProvider relogio, DateOnly dia) =>
        TimeZoneInfo.ConvertTimeToUtc(dia.ToDateTime(TimeOnly.MinValue), relogio.LocalTimeZone);

    /// <summary>Em que dia da loja caiu uma hora gravada em UTC.</summary>
    public static DateOnly DiaDaLoja(this TimeProvider relogio, DateTime utc) =>
        DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(DateTime.SpecifyKind(utc, DateTimeKind.Utc),
            relogio.LocalTimeZone));
}
