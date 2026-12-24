using System.Text.Json.Serialization;
using GerentAll.Domain.Enums;
using GerentAll.Domain.Estoque;

namespace GerentAll.Application.Estoque;

[JsonConverter(typeof(JsonStringEnumConverter<SituacaoDoEstoque>))]
public enum SituacaoDoEstoque { Ok, AbaixoDoMinimo, Zerado }

[JsonConverter(typeof(JsonStringEnumConverter<FiltroDeSituacao>))]
public enum FiltroDeSituacao { Todos, AbaixoDoMinimo, Zerado, Vencendo }

public record FiltroDeEstoque(
    string? Busca = null,
    Guid? CategoriaId = null,
    Guid? FornecedorId = null,
    FiltroDeSituacao Situacao = FiltroDeSituacao.Todos,
    bool IncluirInativos = false);

/// <summary>Uma linha da tela de estoque.</summary>
public record SaldoDto(
    Guid ProdutoId,
    int Codigo,
    string Nome,
    Unidade Unidade,
    string? CategoriaNome,
    int? FornecedorCodigo,
    string? FornecedorNome,
    decimal Saldo,
    decimal EstoqueMinimo,
    SituacaoDoEstoque Situacao,
    // Vão vazios (null) para o Operador.
    decimal? PrecoCusto,
    decimal? ValorEmEstoque,
    DateOnly? ProximaValidade,
    int? DiasParaVencer,
    int LotesVencendo,
    bool Ativo)
{
    public SaldoDto SemCusto() => this with { PrecoCusto = null, ValorEmEstoque = null };
}

public record MovimentacaoDto(
    long Id,
    TipoDeMovimentacao Tipo,
    decimal Quantidade,
    decimal SaldoDepois,
    decimal? CustoUnitario,
    string? Motivo,
    string? Lote,
    DateOnly? Validade,
    Guid? NotaEntradaId,
    string? Usuario,
    DateTime OcorridoEm)
{
    public MovimentacaoDto SemCusto() => this with { CustoUnitario = null };
}

public record LoteDto(Guid Id, string? Codigo, DateOnly? Validade, int? DiasParaVencer, decimal Saldo);

public record EntradaRequest(
    decimal Quantidade,
    decimal? CustoUnitario = null,
    bool AtualizarCusto = false,
    string? LoteCodigo = null,
    DateOnly? Validade = null,
    string? Motivo = null);

public record AvariaRequest(decimal Quantidade, string Motivo, Guid? LoteId = null);

public record VendaRequest(decimal Quantidade, string? Motivo = null, Guid? LoteId = null);

/// <summary>
/// Cliente devolveu produtos de uma venda do caixa. Tudo entra numa transação
/// só: ou voltam todos os itens, ou nenhum. O valor ressarcido quem calcula é a
/// API, pelo que o cliente pagou.
/// </summary>
public record NovaDevolucaoRequest(
    Guid VendaId,
    FormaDeRessarcimento Ressarcimento,
    string Motivo,
    IReadOnlyList<ItemDevolvidoRequest> Itens,
    // De qual caixa sai o dinheiro. Só precisa no ressarcimento em dinheiro, com mais de um caixa aberto.
    byte? CaixaId = null);

/// <summary>Um produto que voltou. O lote é o de onde ele saiu na venda (quando saiu de um só).</summary>
public record ItemDevolvidoRequest(Guid ProdutoId, decimal Quantidade, Guid? LoteId = null);

/// <summary>Uma devolução de cliente, para o histórico.</summary>
public record DevolucaoDeClienteDto(
    Guid Id,
    int Numero,
    long VendaNumero,
    FormaDeRessarcimento Ressarcimento,
    decimal Valor,
    string Motivo,
    string? Usuario,
    // Em UTC.
    DateTime OcorridaEm,
    IReadOnlyList<ItemDevolvidoDto> Itens,
    // A parte do valor que abateu o fiado da venda: o cliente recebeu de volta Valor - AbatidoNoFiado.
    decimal AbatidoNoFiado = 0,
    // O caixa de onde o dinheiro saiu (só na resposta de quem acabou de registrar em dinheiro).
    string? SaiuDoCaixa = null);

public record ItemDevolvidoDto(int ProdutoCodigo, string ProdutoNome, Unidade Unidade, decimal Quantidade, string? LoteCodigo);

/// <summary>Inventário: quanto foi contado na prateleira.</summary>
public record AjusteRequest(decimal SaldoContado, string Motivo);

public record LoteComSaldo(Lote Lote, decimal Saldo);

public record MovimentacaoLida(MovimentacaoDeEstoque Movimentacao, string? Usuario);

[JsonConverter(typeof(JsonStringEnumConverter<SituacaoDaVenda>))]
public enum SituacaoDaVenda { Aberta, Finalizada, Cancelada }

/// <summary>
/// Uma venda do caixa achada pelo número, para a tela de devolução. Cada
/// produto aparece uma vez, com o total vendido e o que já voltou.
/// </summary>
public record VendaParaDevolucaoDto(
    Guid Id,
    long Numero,
    SituacaoDaVenda Situacao,
    // Quando foi finalizada (ou aberta, se não chegou a fechar), em UTC.
    DateTime Data,
    decimal Total,
    IReadOnlyList<ItemParaDevolucaoDto> Itens,
    // O que o cliente ainda deve desta venda no fiado: a devolução abate isso primeiro.
    decimal FiadoEmAberto = 0)
{
    /// <summary>Só venda finalizada tem devolução.</summary>
    public bool PodeDevolver => Situacao == SituacaoDaVenda.Finalizada;
}

/// <summary>
/// Um produto da venda. O lote vem quando todo o produto saiu de um lote só:
/// a devolução volta para ele.
/// </summary>
public record ItemParaDevolucaoDto(
    Guid ProdutoId,
    int ProdutoCodigo,
    string ProdutoNome,
    Unidade Unidade,
    decimal Vendido,
    decimal Devolvido,
    // O que o cliente pagou pelo produto nesta venda: com o desconto do item e a parte dele no desconto da venda.
    decimal Valor,
    Guid? LoteId,
    string? LoteCodigo,
    DateOnly? LoteValidade)
{
    public decimal Disponivel => Math.Max(0, Vendido - Devolvido);
}

/// <summary>
/// O que a devolução precisa saber da venda: se fechou, quanto do produto saiu e já voltou,
/// de quais lotes ele saiu (vazio: a venda não registrou lote) e quanto o cliente pagou por
/// tudo o que levou dele (com os descontos).
/// </summary>
public record DadosVendaParaDevolucao(
    bool Finalizada,
    bool ProdutoEstaNaVenda,
    decimal QuantidadeVendida,
    decimal QuantidadeJaDevolvida,
    IReadOnlyList<Guid>? LotesDaVenda = null,
    decimal ValorPago = 0,
    long VendaNumero = 0);

public interface IEstoqueRepositorio
{
    /// <summary>Saldo de cada produto pedido (null = todos). Quem não tem movimentação fica de fora.</summary>
    Task<Dictionary<Guid, decimal>> SaldosAsync(IReadOnlyCollection<Guid>? produtos, CancellationToken ct);

    Task<decimal> SaldoAsync(Guid produtoId, CancellationToken ct);

    /// <summary>Lotes com o saldo de cada um. Sem produto, traz os de todos.</summary>
    Task<List<LoteComSaldo>> LotesAsync(Guid? produtoId, bool soComSaldo, CancellationToken ct);

    /// <summary>Validade dos lotes com saldo de cada produto pedido (lote sem validade fica de fora).</summary>
    Task<Dictionary<Guid, List<DateOnly>>> ValidadesComSaldoAsync(IReadOnlyCollection<Guid> produtos, CancellationToken ct);

    /// <summary>O lote deste produto com o mesmo código e validade, se já existir.</summary>
    Task<Lote?> AcharLoteAsync(Guid produtoId, string? codigo, DateOnly? validade, CancellationToken ct);

    /// <summary>As últimas movimentações do produto, da mais nova para a mais antiga.</summary>
    Task<List<MovimentacaoLida>> MovimentacoesAsync(Guid produtoId, int limite, CancellationToken ct);

    /// <summary>A venda e o quanto dela é deste produto, para conferir a devolução. Null: a venda não existe.</summary>
    Task<DadosVendaParaDevolucao?> ObterDadosVendaParaDevolucaoAsync(Guid vendaId, Guid produtoId, CancellationToken ct);

    /// <summary>A venda do caixa com este número e os produtos dela. Null: não existe.</summary>
    Task<VendaParaDevolucaoDto?> VendaParaDevolucaoAsync(long numero, CancellationToken ct);

    /// <summary>As devoluções de cliente feitas no período (UTC, [de, ate)), da mais nova para a mais antiga.</summary>
    Task<List<DevolucaoDeClienteDto>> DevolucoesAsync(DateTime de, DateTime ate, CancellationToken ct);

    void Adicionar(MovimentacaoDeEstoque movimentacao);
    void Adicionar(Lote lote);

    /// <summary>Grava a devolução junto com as movimentações dos itens.</summary>
    void Adicionar(DevolucaoDeCliente devolucao);

    /// <summary>
    /// Roda a ação numa transação com a linha do produto travada: quem for
    /// mexer no estoque dele ao mesmo tempo espera, e o saldo lido não muda
    /// até a ação gravar.
    /// </summary>
    Task<T> ComProdutoTravadoAsync<T>(Guid produtoId, Func<Task<T>> acao, CancellationToken ct);

    /// <summary>
    /// O mesmo, travando a linha da venda: duas devoluções da mesma venda ao mesmo
    /// tempo esperam uma pela outra e não devolvem duas vezes o que saiu.
    /// </summary>
    Task<T> ComVendaTravadaAsync<T>(Guid vendaId, Func<Task<T>> acao, CancellationToken ct);

    /// <summary>Grava; se o banco recusar por regra (trigger), lança RegraDoBancoException.</summary>
    Task SalvarAsync(CancellationToken ct);
}

public static class LotesDaEntrada
{
    /// <summary>
    /// O lote com o mesmo código e validade (já gravado ou criado nesta
    /// mesma requisição) ou um novo. Sem código nem validade: entrada sem lote.
    /// </summary>
    public static async Task<Lote?> LoteParaEntradaAsync(this IEstoqueRepositorio estoque, Guid produtoId,
        string? codigo, DateOnly? validade, CancellationToken ct)
    {
        var limpo = string.IsNullOrWhiteSpace(codigo) ? null : codigo.Trim();
        if (limpo is null && validade is null)
            return null;
        if (await estoque.AcharLoteAsync(produtoId, limpo, validade, ct) is { } existente)
            return existente;
        var novo = new Lote(produtoId, limpo, validade);
        estoque.Adicionar(novo);
        return novo;
    }
}
