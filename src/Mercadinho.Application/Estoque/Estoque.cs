using System.Text.Json.Serialization;
using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Estoque;

namespace Mercadinho.Application.Estoque;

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

/// <summary>Inventário: quanto foi contado na prateleira.</summary>
public record AjusteRequest(decimal SaldoContado, string Motivo);

public record LoteComSaldo(Lote Lote, decimal Saldo);

public record MovimentacaoLida(MovimentacaoDeEstoque Movimentacao, string? Usuario);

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

    void Adicionar(MovimentacaoDeEstoque movimentacao);
    void Adicionar(Lote lote);

    /// <summary>
    /// Roda a ação numa transação com a linha do produto travada: quem for
    /// mexer no estoque dele ao mesmo tempo espera, e o saldo lido não muda
    /// até a ação gravar.
    /// </summary>
    Task<T> ComProdutoTravadoAsync<T>(Guid produtoId, Func<Task<T>> acao, CancellationToken ct);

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
