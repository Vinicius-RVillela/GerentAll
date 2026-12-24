using System.Text.Json.Serialization;
using GerentAll.Application.Comum;
using GerentAll.Application.Relatorios;
using GerentAll.Application.Financeiro;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Financeiro;
using GerentAll.Domain.Vendas;

namespace GerentAll.Application.Clientes;

[JsonConverter(typeof(JsonStringEnumConverter<TipoDaLinhaDoExtrato>))]
public enum TipoDaLinhaDoExtrato
{
    /// <summary>Uma venda finalizada para o cliente (em qualquer forma de pagamento).</summary>
    Compra,
    /// <summary>Uma conta a receber lançada à mão.</summary>
    ContaLancada,
    Recebimento,
    Estorno,
    /// <summary>Uma devolução de mercadoria que abateu o fiado (não é dinheiro recebido).</summary>
    Devolucao,
}

/// <summary>
/// Uma linha do extrato. <c>Valor</c> é o valor do movimento; <c>VariacaoDoFiado</c> é o quanto ele mexeu no que o
/// cliente deve (positivo deve mais, negativo deve menos); <c>SaldoDevedor</c> é o que ele devia logo depois.
/// </summary>
public record LinhaDoExtratoDto(
    DateTime Quando, TipoDaLinhaDoExtrato Tipo, string Descricao, decimal Valor, decimal VariacaoDoFiado, decimal SaldoDevedor);

public record ExtratoDoClienteDto(
    Guid ClienteId,
    string Codigo,
    string Cliente,
    DateOnly De,
    DateOnly Ate,
    // O que ele devia antes do primeiro dia do período.
    decimal SaldoAnterior,
    // O que ele deve agora (o mesmo número de Contas a receber).
    decimal SaldoDevedor,
    decimal Vencido,
    decimal TotalComprado,
    decimal TotalRecebido,
    List<LinhaDoExtratoDto> Linhas);

public record PagamentoDoExtrato(GerentAll.Domain.Vendas.FormaDePagamento Forma, decimal Valor);

public record VendaDoExtrato(Guid Id, long Numero, DateTime EmUtc, decimal Total, List<PagamentoDoExtrato> Pagamentos);

/// <summary>Uma devolução que abateu o fiado do cliente.</summary>
public record AbatimentoDoExtrato(int Devolucao, long VendaNumero, DateTime EmUtc, decimal Valor);

public interface IExtratoRepositorio
{
    /// <summary>As devoluções que abateram o fiado do cliente.</summary>
    Task<List<AbatimentoDoExtrato>> AbatimentosDoClienteAsync(Guid clienteId, CancellationToken ct);

    /// <summary>As vendas finalizadas do cliente, com o que foi pago em cada forma (sem o troco).</summary>
    Task<List<VendaDoExtrato>> VendasDoClienteAsync(Guid clienteId, CancellationToken ct);
}

/// <summary>
/// O que o cliente comprou, pagou e ainda deve, em ordem de data, com o saldo devedor correndo linha a linha.
/// Só gestão vê: é o histórico de compras de uma pessoa.
/// </summary>
public class ExtratoDoClienteService(
    IClienteRepositorio clientes,
    IContaAReceberRepositorio contas,
    IExtratoRepositorio vendas,
    TimeProvider relogio)
{
    private const int MaximoDeDias = 3650;

    public async Task<ExtratoDoClienteDto> ExtratoAsync(Guid clienteId, DateOnly? de, DateOnly? ate, CancellationToken ct)
    {
        var cliente = await clientes.BuscarAsync(clienteId, ct)
            ?? throw new RecursoNaoEncontradoException("Cliente não encontrado.");
        var hoje = relogio.Hoje();
        var fim = ate ?? hoje;
        var inicio = de ?? fim.AddYears(-1);
        if (inicio > fim)
            throw new ArgumentException("A data inicial vem depois da final.", "de");
        if (fim.DayNumber - inicio.DayNumber > MaximoDeDias)
            throw new ArgumentException("Escolha um período de até 10 anos.", "de");

        var lidas = await vendas.VendasDoClienteAsync(clienteId, ct);
        var doCliente = await contas.ListarAsync(clienteId, ct);
        var todas = Montar(lidas, doCliente, await vendas.AbatimentosDoClienteAsync(clienteId, ct), relogio);

        var antes = todas.Where(l => relogio.DiaDaLoja(l.Quando) < inicio).ToList();
        var noPeriodo = todas.Where(l => relogio.DiaDaLoja(l.Quando) >= inicio && relogio.DiaDaLoja(l.Quando) <= fim).ToList();
        var abertas = doCliente.Where(c => c.Situacao is not SituacaoDaContaAReceber.Cancelada).ToList();

        return new ExtratoDoClienteDto(cliente.Id, cliente.Codigo.ToString(), cliente.Nome, inicio, fim,
            antes.Count == 0 ? 0m : antes[^1].SaldoDevedor,
            abertas.Sum(c => c.Saldo),
            abertas.Where(c => c.Vencida(hoje)).Sum(c => c.Saldo),
            noPeriodo.Where(l => l.Tipo == TipoDaLinhaDoExtrato.Compra).Sum(l => l.Valor),
            noPeriodo.Where(l => l.Tipo == TipoDaLinhaDoExtrato.Recebimento).Sum(l => -l.VariacaoDoFiado)
                - noPeriodo.Where(l => l.Tipo == TipoDaLinhaDoExtrato.Estorno).Sum(l => l.VariacaoDoFiado),
            noPeriodo);
    }

    /// <summary>Todas as linhas, da mais antiga para a mais nova, com o saldo devedor acumulado.</summary>
    public static List<LinhaDoExtratoDto> Montar(IReadOnlyList<VendaDoExtrato> vendas, IReadOnlyList<ContaAReceber> contas,
        IReadOnlyList<AbatimentoDoExtrato> abatimentos, TimeProvider relogio)
    {
        var contaDaVenda = contas.Where(c => c.VendaId is not null).ToLookup(c => c.VendaId!.Value);
        var vendasPorId = vendas.Select(v => v.Id).ToHashSet();
        var soltas = new List<(DateTime Quando, int Ordem, TipoDaLinhaDoExtrato Tipo, string Descricao, decimal Valor, decimal Variacao)>();

        foreach (var v in vendas)
        {
            var fiado = contaDaVenda[v.Id].Sum(c => c.Valor);
            var formas = string.Join(", ", v.Pagamentos.Where(p => p.Valor > 0)
                .Select(p => $"{Pdv.NomeDaForma(p.Forma)} {Dinheiro(p.Valor)}"));
            soltas.Add((v.EmUtc, 0, TipoDaLinhaDoExtrato.Compra,
                formas.Length == 0 ? $"Venda nº {v.Numero}" : $"Venda nº {v.Numero} · {formas}", v.Total, fiado));
        }

        foreach (var c in contas.Where(c => c.Situacao is not SituacaoDaContaAReceber.Cancelada))
        {
            // O fiado de uma venda já aparece na linha da compra; só entra à parte o lançado à mão (ou o sem venda).
            if (c.VendaId is { } venda && vendasPorId.Contains(venda))
                continue;
            soltas.Add((c.CriadaEm, 1, TipoDaLinhaDoExtrato.ContaLancada, $"Conta nº {c.Numero}: {c.Descricao}", c.Valor, c.Valor));
        }

        foreach (var c in contas)
        foreach (var r in c.Recebimentos)
        {
            soltas.Add((r.RecebidoEm, 2, TipoDaLinhaDoExtrato.Recebimento,
                $"Recebido da conta nº {c.Numero} ({r.Forma})", r.TotalCobrado, -r.ValorPrincipal));
            if (r.EstornadoEm is { } quando)
                soltas.Add((quando, 3, TipoDaLinhaDoExtrato.Estorno,
                    $"Estorno do recebimento da conta nº {c.Numero}: {r.MotivoDoEstorno}", r.TotalCobrado, r.ValorPrincipal));
        }

        foreach (var a in abatimentos)
            soltas.Add((a.EmUtc, 2, TipoDaLinhaDoExtrato.Devolucao,
                $"Devolução nº {a.Devolucao} da venda nº {a.VendaNumero}: abatida do fiado", a.Valor, -a.Valor));

        var saldo = 0m;
        var linhas = new List<LinhaDoExtratoDto>();
        foreach (var l in soltas.OrderBy(l => l.Quando).ThenBy(l => l.Ordem))
        {
            saldo += l.Variacao;
            linhas.Add(new LinhaDoExtratoDto(l.Quando, l.Tipo, l.Descricao, l.Valor, l.Variacao, saldo));
        }
        return linhas;
    }

    private static string Dinheiro(decimal valor) =>
        valor.ToString("C2", System.Globalization.CultureInfo.GetCultureInfo("pt-BR"));
}
