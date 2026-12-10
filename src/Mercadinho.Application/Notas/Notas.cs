using Mercadinho.Domain.Financeiro;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Fiscal;
using Mercadinho.Domain.Notas;

namespace Mercadinho.Application.Notas;

public record XmlDaNotaRequest(string Xml);

public record FornecedorDaNotaDto(
    Guid? Id,
    int? Codigo,
    string Documento,
    string Nome,
    string? NomeFantasia,
    string? Uf,
    string? Municipio,
    RegimeTributario? Regime,
    SituacaoCadastral? Situacao,
    bool Novo);

public record ProdutoSugeridoDto(
    Guid ProdutoId, int Codigo, string Nome, Unidade Unidade, decimal PrecoCusto, decimal PrecoVenda, string ComoAchou);

public record ItemDaPreviaDto(
    int NumeroItem,
    string CodigoFornecedor,
    string Descricao,
    string? Gtin,
    string? Ncm,
    string? Cfop,
    string UnidadeComercial,
    decimal QuantidadeComercial,
    decimal ValorUnitario,
    decimal CustoTotal,
    decimal FatorSugerido,
    string? Lote,
    DateOnly? Validade,
    decimal CreditoIcms,
    decimal IcmsSt,
    ProdutoSugeridoDto? ProdutoSugerido);

public record AvisoDaNota(string Titulo, string Texto, NivelDoAviso Nivel);

public record PreviaDaNotaDto(
    string Chave,
    int Numero,
    int Serie,
    DateTime Emissao,
    decimal ValorTotal,
    bool Autorizada,
    AssinaturaDaNota Assinatura,
    FornecedorDaNotaDto Fornecedor,
    IReadOnlyList<AvisoDaNota> Avisos,
    IReadOnlyList<ItemDaPreviaDto> Itens,
    /// <summary>As contas a pagar que a importação vai criar.</summary>
    IReadOnlyList<ParcelaDaNotaDto>? Parcelas = null,
    FormaDePagamento? Forma = null,
    /// <summary>Pedidos de compra do fornecedor que esperam nota: escolha um para as contas dele passarem para a nota.</summary>
    IReadOnlyList<Compras.PedidoAbertoDto>? Pedidos = null);

/// <summary>Uma parcela da nota. Sem parcela no XML, a nota toda vence na emissão.</summary>
public record ParcelaDaNotaDto(string? Numero, DateOnly Vencimento, decimal Valor);

public record NovoProdutoDaNota(
    string Nome,
    Unidade Unidade,
    decimal PrecoVenda,
    Guid? CategoriaId = null,
    bool UsarCodigoDeBarras = true);

/// <summary>O que fazer com cada item: ligar a um produto, cadastrar um novo ou ignorar.</summary>
public record ItemParaImportar(
    int NumeroItem,
    Guid? ProdutoId = null,
    NovoProdutoDaNota? NovoProduto = null,
    decimal Fator = 1,
    bool AtualizarCusto = true,
    bool Ignorar = false);

/// <summary><paramref name="PedidoCompraId"/>: o pedido que esta nota atende (fica recebido e as contas dele passam para a nota).</summary>
public record ImportarNotaRequest(string Xml, bool DarEntrada, IReadOnlyList<ItemParaImportar> Itens,
    Guid? PedidoCompraId = null);

public record ItemDaNotaDto(
    int NumeroItem,
    string CodigoFornecedor,
    string Descricao,
    string? Gtin,
    string? UnidadeComercial,
    decimal Quantidade,
    decimal ValorUnitario,
    decimal Fator,
    decimal QuantidadeNaLoja,
    decimal? CustoUnitarioLoja,
    Guid? ProdutoId,
    int? ProdutoCodigo,
    string? ProdutoNome,
    Unidade? ProdutoUnidade,
    string? Lote,
    DateOnly? Validade);

public record NotaDto(
    Guid Id,
    string Chave,
    int Numero,
    int Serie,
    DateTime Emissao,
    decimal ValorTotal,
    StatusDaNota Status,
    Guid FornecedorId,
    int? FornecedorCodigo,
    string? FornecedorNome,
    DateTime ImportadaEm,
    DateTime? RecebidaEm,
    int QuantidadeDeItens,
    IReadOnlyList<ItemDaNotaDto>? Itens,
    /// <summary>Devoluções geradas no recebimento (só no detalhe da nota).</summary>
    IReadOnlyList<DevolucaoDto>? Devolucoes = null);

public record VinculoAnterior(Guid ProdutoId, decimal Fator, string? UnidadeComercial);

public interface INotaRepositorio
{
    Task<NotaDeEntrada?> BuscarPorChaveAsync(string chave, CancellationToken ct);

    /// <summary>A nota com os itens e o fornecedor.</summary>
    Task<NotaDeEntrada?> BuscarAsync(Guid id, CancellationToken ct);

    /// <summary>As notas mais recentes, sem os itens (só quantos são).</summary>
    Task<List<NotaResumida>> ListarAsync(StatusDaNota? status, CancellationToken ct, Guid? fornecedorId = null);

    /// <summary>
    /// Como este código do fornecedor foi ligado da última vez: o produto
    /// da loja e o fator. Assim a próxima nota já vem ligada.
    /// </summary>
    Task<VinculoAnterior?> UltimoVinculoAsync(Guid fornecedorId, string codigoFornecedor, CancellationToken ct);

    void Adicionar(NotaDeEntrada nota);

    Task SalvarAsync(CancellationToken ct);
}

/// <summary>Uma nota da lista: o cabeçalho, com o fornecedor, e quantos itens ela tem.</summary>
public record NotaResumida(NotaDeEntrada Nota, int QuantidadeDeItens);
