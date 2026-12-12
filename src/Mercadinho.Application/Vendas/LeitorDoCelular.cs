namespace Mercadinho.Application.Vendas;

/// <summary>O celular leu um código para o caixa.</summary>
public record LeituraDoCelularRequest(string? Codigo);

/// <summary>Resposta ao celular: o produto que foi para o caixa.</summary>
public record LeituraEnviadaDto(string Caixa, string Produto, decimal Preco);

/// <summary>O que o caixa recebe: os códigos novos e o número da última leitura.</summary>
public record LeiturasDoCelularDto(long Ultima, List<string> Codigos);

/// <summary>
/// O celular como pistola de código de barras: o celular manda o código lido
/// pela câmera e o PDV, que fica perguntando ("long polling"), recebe e lança.
/// Fica só na memória da API (some se ela reiniciar) e guarda as últimas
/// <see cref="Maximo"/> leituras, cada uma por <see cref="Validade"/>: um
/// código velho nunca entra numa venda nova.
/// </summary>
public sealed class LeitorDoCelular(TimeProvider relogio)
{
    public const int Maximo = 50;
    public static readonly TimeSpan Validade = TimeSpan.FromSeconds(30);

    private readonly object _trava = new();
    private readonly List<(long Numero, string Codigo, DateTimeOffset Quando)> _leituras = [];
    private long _ultima;
    private TaskCompletionSource _novidade = new(TaskCreationOptions.RunContinuationsAsynchronously);

    public void Enviar(string codigo)
    {
        TaskCompletionSource avisar;
        lock (_trava)
        {
            _leituras.Add((++_ultima, codigo, relogio.GetUtcNow()));
            if (_leituras.Count > Maximo)
                _leituras.RemoveRange(0, _leituras.Count - Maximo);
            avisar = _novidade;
            _novidade = new(TaskCreationOptions.RunContinuationsAsynchronously);
        }
        avisar.TrySetResult();
    }

    /// <summary>
    /// As leituras depois de <paramref name="depois"/>. Sem nenhuma, espera até
    /// <paramref name="espera"/> por uma. Com <paramref name="depois"/> negativo
    /// (o caixa acabou de abrir) só devolve o número da última, sem códigos.
    /// </summary>
    public async Task<LeiturasDoCelularDto> EsperarAsync(long depois, TimeSpan espera, CancellationToken ct)
    {
        Task novidade;
        lock (_trava)
        {
            if (depois < 0)
                return new LeiturasDoCelularDto(_ultima, []);
            if (Novas(depois) is { Codigos.Count: > 0 } prontas)
                return prontas;
            novidade = _novidade.Task;
        }
        try
        {
            await novidade.WaitAsync(espera, relogio, ct);
        }
        catch (TimeoutException)
        {
            // Ninguém leu nada: o caixa pergunta de novo.
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            // O caixa fechou (ou caiu a rede) no meio da espera: não é erro.
            return new LeiturasDoCelularDto(depois, []);
        }
        lock (_trava)
            return Novas(depois);
    }

    private LeiturasDoCelularDto Novas(long depois)
    {
        var limite = relogio.GetUtcNow() - Validade;
        // Se a API reiniciou, o número do caixa é maior que o daqui: recomeça do zero.
        var desde = depois > _ultima ? 0 : depois;
        return new LeiturasDoCelularDto(_ultima,
            _leituras.Where(l => l.Numero > desde && l.Quando >= limite).Select(l => l.Codigo).ToList());
    }
}
