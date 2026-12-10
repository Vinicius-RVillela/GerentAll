using System.Text.Json.Serialization;
using Mercadinho.Domain.Financeiro;

namespace Mercadinho.Application.Financeiro;

public record PagamentoDaContaDto(
    long Id,
    DateOnly PagoEm,
    decimal Valor,
    decimal Juros,
    FormaDePagamento Forma,
    Guid? DevolucaoId,
    string? Observacao,
    DateTime RegistradoEm);

public record ContaAPagarDto(
    Guid Id,
    string Descricao,
    Guid? FornecedorId,
    string? FornecedorNome,
    Guid? NotaEntradaId,
    int? NotaNumero,
    string? Parcela,
    DateOnly Vencimento,
    decimal Valor,
    decimal TotalPago,
    decimal JurosPagos,
    decimal Saldo,
    SituacaoDaConta Situacao,
    /// <summary>Negativo: venceu há tantos dias.</summary>
    int DiasParaVencer,
    FormaDePagamento? Forma,
    string? CodigoPagamento,
    string? Observacao,
    DateTime CriadaEm,
    IReadOnlyList<PagamentoDaContaDto>? Pagamentos,
    Guid? PedidoCompraId = null,
    int? PedidoNumero = null,
    /// <summary>Parcela criada na importação: a nota e o fornecedor não mudam.</summary>
    bool CriadaPelaNota = false);

/// <summary>
/// Conta lançada à mão (ou a alteração de qualquer conta). <paramref name="NotaEntradaId"/>
/// liga a conta a uma nota já importada (null na alteração desliga); <paramref name="PedidoCompraId"/>
/// lança a conta para um pedido de compra em aberto e não muda depois.
/// </summary>
public record SalvarContaRequest(
    string Descricao,
    DateOnly Vencimento,
    decimal Valor,
    Guid? FornecedorId = null,
    string? Parcela = null,
    FormaDePagamento? Forma = null,
    string? CodigoPagamento = null,
    string? Observacao = null,
    Guid? NotaEntradaId = null,
    Guid? PedidoCompraId = null);

/// <summary>Um pagamento, inteiro ou parcial. Juros e multa vão separados do que abate a dívida.</summary>
public record PagarContaRequest(
    DateOnly PagoEm,
    decimal Valor,
    FormaDePagamento Forma,
    decimal Juros = 0,
    string? Observacao = null);

[JsonConverter(typeof(JsonStringEnumConverter<FiltroDeSituacao>))]
public enum FiltroDeSituacao
{
    /// <summary>Com saldo (abertas, parciais e vencidas).</summary>
    EmAberto,
    Vencidas,
    Pagas,
    Todas,
}

public record FiltroDeContas(
    FiltroDeSituacao Situacao = FiltroDeSituacao.EmAberto,
    DateOnly? VencimentoDe = null,
    DateOnly? VencimentoAte = null,
    Guid? FornecedorId = null,
    Guid? NotaEntradaId = null,
    string? Busca = null,
    Guid? PedidoCompraId = null);

public record TotalDeContasDto(int Quantidade, decimal Valor);

/// <summary>O que o painel mostra das contas: vencidas, de hoje, dos próximos 7 dias e as próximas.</summary>
public record ResumoDeContasDto(
    TotalDeContasDto Vencidas,
    TotalDeContasDto VencemHoje,
    TotalDeContasDto ProximosSeteDias,
    TotalDeContasDto EmAberto,
    IReadOnlyList<ContaAPagarDto> Proximas);

/// <summary>A conta com o nome do fornecedor e os números da nota e do pedido (para a lista).</summary>
public record ContaResumida(ContaAPagar Conta, string? Fornecedor, int? NotaNumero, int? PedidoNumero = null);

public interface IContaAPagarRepositorio
{
    /// <summary>Com os pagamentos, rastreada (para alterar).</summary>
    Task<ContaResumida?> BuscarAsync(Guid id, CancellationToken ct);

    /// <summary>
    /// Com os pagamentos. <paramref name="comSaldo"/>: true, só as que ainda têm o que pagar
    /// (da que vence primeiro); false, só as quitadas (da mais recente); null, todas.
    /// </summary>
    Task<List<ContaResumida>> ListarAsync(DateOnly? vencimentoDe, DateOnly? vencimentoAte, Guid? fornecedorId,
        Guid? notaEntradaId, bool? comSaldo, CancellationToken ct, Guid? pedidoCompraId = null);

    /// <summary>As contas de uma nota, com os pagamentos, rastreadas.</summary>
    Task<List<ContaAPagar>> DaNotaAsync(Guid notaEntradaId, CancellationToken ct);

    /// <summary>As contas lançadas para um pedido, com os pagamentos, rastreadas.</summary>
    Task<List<ContaAPagar>> DoPedidoAsync(Guid pedidoCompraId, CancellationToken ct);

    void Adicionar(ContaAPagar conta);
    void Remover(ContaAPagar conta);
    Task SalvarAsync(CancellationToken ct);
}
