using Mercadinho.Domain.Enums;
using Mercadinho.Domain.Precos;
using Mercadinho.Domain.Relatorios;

namespace Mercadinho.Application.Relatorios;

// ------------------------------------------------------------ o que o banco devolve

/// <summary>Uma venda finalizada no caixa (cupom), com o total já com desconto. Hora em UTC.</summary>
public record CupomLido(Guid Id, DateTime FinalizadaEmUtc, decimal Total);

/// <summary>
/// Um produto que saiu numa venda. Do caixa, o total é o que o cliente pagou.
/// Da venda lançada à mão no estoque (sem cupom), o banco não guarda o preço:
/// o total é estimado pelo preço de venda atual do produto (Estimado = true).
/// </summary>
public record ItemVendidoLido(Guid ProdutoId, DateTime QuandoUtc, decimal Quantidade, decimal Total, bool Estimado);

public interface IRelatorioRepositorio
{
    /// <summary>Vendas finalizadas do caixa entre as duas horas (UTC, fim exclusivo).</summary>
    Task<List<CupomLido>> CuponsAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct);

    /// <summary>Tudo o que foi vendido no período: itens do caixa e vendas lançadas à mão.</summary>
    Task<List<ItemVendidoLido>> ItensVendidosAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct);
}

// ------------------------------------------------------------------- painel

/// <summary>A tela inicial. Os números de venda só vão para Gerente e Admin.</summary>
public record PainelDto(
    DateOnly Hoje,
    VendasDoPainelDto? Vendas,
    EstoqueDoPainelDto Estoque,
    List<AlertaDeMinimoDto> AbaixoDoMinimo,
    List<AlertaDeValidadeDto> Vencendo);

public record VendasDoPainelDto(
    decimal FaturamentoHoje,
    int VendasHoje,
    decimal FaturamentoMes,
    int VendasMes,
    decimal TicketMedioMes,
    /// <summary>Mesmo pedaço do mês passado (do dia 1 até o mesmo dia), para comparar.</summary>
    decimal FaturamentoMesAnteriorAteHoje,
    decimal? VariacaoPercentual,
    List<FaturamentoDoDiaDto> UltimosDias,
    List<ProdutoVendidoDto> MaisVendidosMes,
    int VendasSemCupomMes,
    bool TemValorEstimado);

public record FaturamentoDoDiaDto(DateOnly Dia, decimal Faturamento);

public record ProdutoVendidoDto(Guid ProdutoId, int Codigo, string Nome, Unidade Unidade, decimal Quantidade,
    decimal Faturamento);

public record EstoqueDoPainelDto(
    /// <summary>null para o Operador (é o custo da mercadoria).</summary>
    decimal? ValorEmEstoque,
    int ProdutosAtivos,
    int AbaixoDoMinimo,
    int Zerados,
    int ComLoteVencendo,
    int ComLoteVencido);

public record AlertaDeMinimoDto(Guid ProdutoId, int Codigo, string Nome, Unidade Unidade, decimal Saldo,
    decimal EstoqueMinimo, bool Zerado);

public record AlertaDeValidadeDto(Guid ProdutoId, int Codigo, string Nome, DateOnly Validade, int DiasParaVencer,
    int Lotes);

// ------------------------------------------------------------- relatório de vendas

public record RelatorioDeVendasDto(
    DateOnly De,
    DateOnly Ate,
    decimal Faturamento,
    int Vendas,
    decimal TicketMedio,
    /// <summary>Faturamento menos o custo atual de cada produto: aproximado, o custo muda com o tempo.</summary>
    decimal LucroBrutoEstimado,
    List<VendasDoMesDto> PorMes,
    List<ProdutoNaCurvaDto> Produtos,
    int VendasSemCupom,
    bool TemValorEstimado);

public record VendasDoMesDto(DateOnly Mes, decimal Faturamento, int Vendas);

public record ProdutoNaCurvaDto(
    Guid ProdutoId,
    int Codigo,
    string Nome,
    Unidade Unidade,
    decimal Quantidade,
    decimal Faturamento,
    decimal ParticipacaoPercentual,
    decimal AcumuladoPercentual,
    ClasseAbc Classe,
    decimal LucroBrutoEstimado);

// ------------------------------------------------------------------- margens

public record MargemDoProdutoDto(
    Guid ProdutoId,
    int Codigo,
    string Nome,
    string? Categoria,
    decimal PrecoCusto,
    decimal PrecoVenda,
    decimal LucroBruto,
    decimal MargemBrutaPercentual,
    decimal LucroLiquido,
    decimal MargemLiquidaPercentual,
    decimal? PrecoMinimo,
    SituacaoDoPreco Situacao);

// ------------------------------------------------------------------ projeção

public record ProjecaoDoProdutoDto(
    Guid ProdutoId,
    int Codigo,
    string Nome,
    Unidade Unidade,
    /// <summary>Primeiro dia do mês projetado (o mês atual).</summary>
    DateOnly Mes,
    decimal QuantidadeMes1,
    decimal QuantidadeMes2,
    decimal QuantidadeMes3,
    decimal Projecao,
    decimal Saldo,
    decimal EstoqueMinimo,
    decimal SugestaoDeCompra,
    int? DiasDeCobertura);
