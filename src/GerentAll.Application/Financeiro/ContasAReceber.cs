using System.Text.Json.Serialization;
using GerentAll.Application.Comum;
using GerentAll.Domain.Clientes;
using GerentAll.Domain.Entities;
using GerentAll.Domain.Financeiro;

namespace GerentAll.Application.Financeiro;

[JsonConverter(typeof(JsonStringEnumConverter<FiltroDeContaAReceber>))]
public enum FiltroDeContaAReceber { EmAberto, Vencidas, Pagas, Todas }

/// <summary>Como está o fiado de um cliente agora (o que o caixa e a gestão mostram).</summary>
public record CreditoDoClienteDto(
    Guid ClienteId,
    bool FiadoLiberado,
    decimal Limite,
    decimal EmAberto,
    decimal Disponivel,
    decimal Vencido,
    int PrazoDias,
    // Preenchido quando o cliente não pode comprar no fiado agora.
    string? Motivo)
{
    public bool PodeComprar => Motivo is null;
}

public record RecebimentoDto(
    Guid Id,
    decimal ValorPrincipal,
    decimal Multa,
    decimal Juros,
    decimal Desconto,
    decimal TotalCobrado,
    FormaDeRecebimento Forma,
    DateTime RecebidoEm,
    bool Estornado,
    DateTime? EstornadoEm,
    string? MotivoDoEstorno);

public record ContaAReceberDto(
    Guid Id,
    long Numero,
    Guid ClienteId,
    string Cliente,
    OrigemDaContaAReceber Origem,
    string Descricao,
    decimal Valor,
    decimal Abatido,
    decimal Saldo,
    DateOnly Vencimento,
    SituacaoDaContaAReceber Situacao,
    bool Vencida,
    int DiasDeAtraso,
    bool LimiteAutorizado,
    DateTime CriadaEm,
    List<RecebimentoDto> Recebimentos,
    // O que devoluções de mercadoria tiraram da dívida (não é dinheiro recebido).
    decimal Devolvido = 0);

/// <summary>Quanto custaria receber <c>valor</c> hoje: a conta mostra isto antes de o caixa confirmar.</summary>
public record SimulacaoDeRecebimentoDto(decimal ValorPrincipal, int DiasDeAtraso, decimal Multa, decimal Juros, decimal Total);

public record LancarContaAReceberRequest(Guid ClienteId, string Descricao, decimal Valor, DateOnly Vencimento);

/// <summary>
/// Receber (parcial ou total) de uma conta. <c>DispensarEncargos</c> só com a senha do gerente
/// (o Gerente logado já é a autorização; o Operador não chega a esta rota).
/// </summary>
/// <summary>CaixaId: em qual caixa o dinheiro entrou. Só precisa quando há mais de um caixa aberto.</summary>
public record ReceberRequest(decimal Valor, FormaDeRecebimento Forma, bool DispensarEncargos = false, byte? CaixaId = null);

/// <summary>Um caixa com turno aberto: onde o fiado recebido em dinheiro pode entrar.</summary>
public record CaixaAbertoDto(byte CaixaId, string Caixa, Guid SessaoId);

/// <summary>Em qual caixa aberto o dinheiro entra ou sai: o único; havendo vários, o que foi escolhido.</summary>
public static class EscolhaDoCaixa
{
    public static CaixaAbertoDto Escolher(IReadOnlyList<CaixaAbertoDto> abertos, byte? caixaId, string semCaixaAberto,
        string pergunta)
    {
        if (abertos.Count == 0)
            throw new ConflitoException(semCaixaAberto);
        if (caixaId is { } pedido)
            return abertos.FirstOrDefault(a => a.CaixaId == pedido)
                ?? throw new ConflitoException("O caixa escolhido não está aberto.");
        if (abertos.Count == 1)
            return abertos[0];
        throw new ArgumentException(
            $"Há {abertos.Count} caixas abertos ({string.Join(", ", abertos.Select(a => a.Caixa))}): {pergunta}.",
            "caixaId");
    }
}

public record EstornarRecebimentoRequest(string Motivo);

public record ResumoDeContasAReceberDto(decimal EmAberto, decimal Vencido, int ContasVencidas, int ClientesComFiado);

/// <summary>As regras do fiado da loja (multa, juros e tolerância).</summary>
public record RegrasDoFiadoDto(decimal MultaPercentual, decimal JurosAoMesPercentual, int DiasDeTolerancia);

public interface IContaAReceberRepositorio
{
    Task<ContaAReceber?> BuscarAsync(Guid id, CancellationToken ct);

    /// <summary>As contas ainda devendo (aberta ou parcial) do cliente, com os recebimentos.</summary>
    Task<List<ContaAReceber>> EmAbertoDoClienteAsync(Guid clienteId, CancellationToken ct);

    /// <summary>As contas (todas as situações) com os recebimentos, a que vence primeiro antes.</summary>
    Task<List<ContaAReceber>> ListarAsync(Guid? clienteId, CancellationToken ct);

    /// <summary>As contas ainda devendo de todos os clientes, com os recebimentos.</summary>
    Task<List<ContaAReceber>> EmAbertoAsync(CancellationToken ct);

    Task<ContaAReceber?> DaVendaAsync(Guid vendaId, CancellationToken ct);

    /// <summary>
    /// A conta do fiado da venda, travada até o fim da transação já aberta (a devolução a usa). Null se a venda
    /// não teve fiado.
    /// </summary>
    Task<ContaAReceber?> TravarDaVendaAsync(Guid vendaId, CancellationToken ct);

    /// <summary>Os turnos abertos (um por caixa): o recebimento em dinheiro entra na gaveta de um deles.</summary>
    Task<List<CaixaAbertoDto>> SessoesAbertasAsync(CancellationToken ct);

    void Adicionar(ContaAReceber conta);
    Task SalvarAsync(CancellationToken ct);

    /// <summary>
    /// Executa <paramref name="acao"/> com a conta travada no banco (<c>FOR UPDATE</c>) até gravar: dois recebimentos
    /// ou estornos ao mesmo tempo esperam um pelo outro. A conta deve ser LIDA dentro da ação, depois da trava,
    /// para enxergar o que a outra operação acabou de gravar.
    /// </summary>
    Task<T> ComContaTravadaAsync<T>(Guid id, Func<Task<T>> acao, CancellationToken ct);
}

/// <summary>
/// As regras de quem pode comprar no fiado e quanto (RN-3.2 a RN-3.5, RN-3.13), em um lugar só para o
/// caixa e a gestão não discordarem. A suspensão é sempre recalculada pelas contas: nunca fica velha.
/// </summary>
public static class RegrasDoFiado
{
    public static CreditoDoClienteDto Avaliar(Cliente cliente, IReadOnlyCollection<ContaAReceber> emAberto, Loja loja,
        DateOnly hoje, DateTime agoraUtc)
    {
        var devendo = emAberto.Where(c => c.Saldo > 0).ToList();
        var total = devendo.Sum(c => c.Saldo);
        var vencido = devendo.Where(c => c.Vencida(hoje)).Sum(c => c.Saldo);
        var maisAntiga = devendo.Count == 0 ? (DateOnly?)null : devendo.Min(c => c.Vencimento);
        var diasAlemDoVencimento = maisAntiga is { } v ? hoje.DayNumber - v.DayNumber : 0;
        var suspenso = diasAlemDoVencimento > loja.DiasToleranciaDoFiado;

        // O carimbo no cadastro acompanha o cálculo: quem consultar sem as contas vê o mesmo.
        if (suspenso)
            cliente.SuspenderFiado(agoraUtc);
        else
            cliente.ReativarFiado();

        var motivo = cliente.Bloqueado ? "Cliente bloqueado."
            : !cliente.FiadoLiberado ? "Este cliente não tem o fiado liberado."
            : suspenso ? $"Fiado suspenso: há conta vencida há {diasAlemDoVencimento} dias."
            : null;
        return new CreditoDoClienteDto(cliente.Id, cliente.FiadoLiberado, cliente.LimiteDeCredito, total,
            Math.Max(0m, cliente.LimiteDeCredito - total), vencido, cliente.PrazoDias, motivo);
    }
}
