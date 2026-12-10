using Mercadinho.Application.Financeiro;
using Mercadinho.Domain.Compras;
using Mercadinho.Domain.Entities;
using Mercadinho.Domain.Enums;

namespace Mercadinho.Application.Compras;

public record ItemDoPedidoDto(
    long Id,
    Guid ProdutoId,
    int? ProdutoCodigo,
    string? ProdutoNome,
    string Descricao,
    string? CodigoFornecedor,
    /// <summary>CX, FD... Null: a unidade da loja.</summary>
    string? Unidade,
    Unidade? UnidadeDaLoja,
    decimal Fator,
    decimal Quantidade,
    decimal QuantidadeNaLoja,
    decimal PrecoEstimado,
    decimal ValorEstimado);

public record PedidoDto(
    Guid Id,
    int Numero,
    Guid FornecedorId,
    string FornecedorNome,
    string? FornecedorDocumento,
    string? FornecedorTelefone,
    string? FornecedorEmail,
    StatusDoPedido Status,
    DateOnly? PrevisaoEntrega,
    string? Observacao,
    Guid? NotaEntradaId,
    int? NotaNumero,
    DateTime CriadoEm,
    DateTime? EnviadoEm,
    int QuantidadeDeItens,
    decimal ValorEstimado,
    /// <summary>Só no detalhe: os itens e as contas lançadas para o pedido.</summary>
    IReadOnlyList<ItemDoPedidoDto>? Itens = null,
    IReadOnlyList<ContaAPagarDto>? Contas = null);

/// <summary>Um item pedido. Sem preço, vale o da tabela do fornecedor (a última compra).</summary>
public record ItemPedidoRequest(Guid ProdutoId, decimal Quantidade, decimal? PrecoEstimado = null);

public record SalvarPedidoRequest(
    Guid FornecedorId,
    IReadOnlyList<ItemPedidoRequest> Itens,
    DateOnly? PrevisaoEntrega = null,
    string? Observacao = null);

/// <summary>
/// Um produto da tabela do fornecedor: o que já foi comprado dele (com a
/// unidade e o preço da última nota) ou o que tem ele como fornecedor principal.
/// </summary>
public record ItemDoCatalogoDto(
    Guid ProdutoId,
    int ProdutoCodigo,
    string ProdutoNome,
    Unidade UnidadeDaLoja,
    string Descricao,
    string? CodigoFornecedor,
    string? Unidade,
    decimal Fator,
    /// <summary>De 1 unidade do fornecedor na última nota (sem frete e impostos). Null: nunca comprado dele.</summary>
    decimal? UltimoPreco,
    DateOnly? UltimaCompra,
    /// <summary>O preço que entra no pedido: o último pago ou, sem compra, o custo do cadastro vezes o fator.</summary>
    decimal PrecoReferencia,
    decimal Estoque,
    decimal EstoqueMinimo,
    /// <summary>Abaixo do mínimo: quantas unidades do fornecedor faltam para chegar nele.</summary>
    decimal? Sugestao);

/// <summary>Pedido em aberto do fornecedor, para ligar à nota na importação.</summary>
public record PedidoAbertoDto(
    Guid Id,
    int Numero,
    StatusDoPedido Status,
    DateTime CriadoEm,
    decimal ValorEstimado,
    int QuantidadeDeContas,
    decimal ValorDasContas);

/// <summary>O pedido com o fornecedor e o número da nota que o atendeu.</summary>
public record PedidoCompleto(PedidoDeCompra Pedido, Fornecedor Fornecedor, int? NotaNumero);

/// <summary>A última vez que um produto veio deste fornecedor.</summary>
public record UltimaCompra(Guid ProdutoId, string CodigoFornecedor, string Descricao, string? Unidade, decimal Fator,
    decimal ValorUnitario, DateTime Emissao);

public interface IPedidoDeCompraRepositorio
{
    /// <summary>Com os itens e o fornecedor, rastreado (para alterar).</summary>
    Task<PedidoCompleto?> BuscarAsync(Guid id, CancellationToken ct);

    /// <summary>Os mais recentes primeiro, com os itens.</summary>
    Task<List<PedidoCompleto>> ListarAsync(StatusDoPedido? status, Guid? fornecedorId, CancellationToken ct);

    /// <summary>Rascunhos e enviados do fornecedor, rastreados.</summary>
    Task<List<PedidoDeCompra>> AbertosAsync(Guid fornecedorId, CancellationToken ct);

    /// <summary>De cada produto ligado nas notas deste fornecedor, a compra mais recente.</summary>
    Task<List<UltimaCompra>> UltimasComprasAsync(Guid fornecedorId, CancellationToken ct);

    /// <summary>
    /// Os produtos destes ids (ativos ou não) e, com <paramref name="fornecedorPrincipal"/>,
    /// os ativos que têm esse fornecedor como principal.
    /// </summary>
    Task<List<Produto>> ProdutosAsync(IReadOnlyCollection<Guid> ids, Guid? fornecedorPrincipal, CancellationToken ct);

    void Adicionar(PedidoDeCompra pedido);
    void Remover(PedidoDeCompra pedido);
    Task SalvarAsync(CancellationToken ct);
}
