using GerentAll.Domain.Enums;
using GerentAll.Domain.Precos;
using GerentAll.Domain.Relatorios;

namespace GerentAll.Application.Relatorios;

// ------------------------------------------------------------ o que o banco devolve

/// <summary>Uma venda finalizada no caixa (cupom), com o total já com desconto. Hora em UTC.</summary>
public record CupomLido(Guid Id, DateTime FinalizadaEmUtc, decimal Total);

/// <summary>
/// Um produto que saiu numa venda. Do caixa, o total é o que o cliente pagou.
/// Da venda lançada à mão no estoque (sem cupom), o banco não guarda o preço:
/// o total é estimado pelo preço de venda atual do produto (Estimado = true).
/// </summary>
public record ItemVendidoLido(Guid ProdutoId, DateTime QuandoUtc, decimal Quantidade, decimal Total, bool Estimado);

/// <summary>
/// Mercadoria perdida: avaria (inclui o vencido baixado como avaria) ou
/// diferença negativa de inventário. Quantidade positiva = o que se perdeu.
/// O custo da hora pode não estar gravado: aí vale o custo atual do produto.
/// </summary>
public record PerdaLida(Guid ProdutoId, string Tipo, decimal Quantidade, decimal? CustoUnitario, string? Motivo,
    DateTime QuandoUtc);

/// <summary>Uma linha do histórico do produto: mudança de preço de custo ou de venda.</summary>
public record MudancaDePrecoLida(Guid ProdutoId, string Campo, decimal? Antigo, decimal? Novo, DateTime QuandoUtc);

/// <summary>
/// Um item de nota fiscal já ligado a um produto: quanto se pagou, a quem e quando.
/// A emissão é gravada na hora da loja (não em UTC), como veio no XML.
/// </summary>
public record CompraLida(Guid ProdutoId, Guid FornecedorId, string Fornecedor, DateTime Emissao, decimal CustoUnitario,
    decimal Quantidade);

public interface IRelatorioRepositorio
{
    /// <summary>Vendas finalizadas do caixa entre as duas horas (UTC, fim exclusivo).</summary>
    Task<List<CupomLido>> CuponsAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct);

    /// <summary>Tudo o que foi vendido no período: itens do caixa e vendas lançadas à mão.</summary>
    Task<List<ItemVendidoLido>> ItensVendidosAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct);

    /// <summary>Avarias e ajustes de inventário para menos no período.</summary>
    Task<List<PerdaLida>> PerdasAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct);

    /// <summary>Mudanças de preço de custo e de venda desde a data.</summary>
    Task<List<MudancaDePrecoLida>> MudancasDePrecoAsync(DateTime desdeUtc, CancellationToken ct);

    /// <summary>Itens das notas não canceladas ligados a produto, com o custo na unidade da loja, desde a data.</summary>
    Task<List<CompraLida>> ComprasAsync(DateTime desde, CancellationToken ct);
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
    SituacaoDoPreco Situacao,
    // Produto sem preço de custo: a margem daria 100%, o que engana. A tela mostra "—".
    bool SemCusto = false);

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

// ------------------------------------------------------- validade (anti-desperdício)

public record RelatorioDeValidadeDto(
    int Dias,
    /// <summary>Custo da mercadoria que vence nos próximos dias (ainda dá para salvar).</summary>
    decimal ValorEmRisco,
    /// <summary>Custo do que já venceu e continua no estoque (é dar baixa).</summary>
    decimal ValorVencido,
    List<LoteParaPromocaoDto> Lotes);

public record LoteParaPromocaoDto(
    Guid LoteId,
    Guid ProdutoId,
    int Codigo,
    string Nome,
    Unidade Unidade,
    string? Lote,
    DateOnly Validade,
    int DiasParaVencer,
    decimal Saldo,
    decimal CustoUnitario,
    decimal ValorEmRisco,
    decimal PrecoVenda,
    decimal PrecoMinimo,
    decimal? PrecoSugerido,
    decimal? DescontoPercentual,
    AcaoDeValidade Acao);

// ------------------------------------------------------------------ perdas

public record RelatorioDePerdasDto(
    DateOnly De,
    DateOnly Ate,
    decimal Total,
    decimal Vencimento,
    decimal Avaria,
    decimal Inventario,
    /// <summary>Perdas ÷ faturamento do período, em %. null sem venda.</summary>
    decimal? PercentualDoFaturamento,
    List<PerdasDoMesDto> PorMes,
    List<ProdutoComPerdaDto> Produtos,
    /// <summary>Alguma perda sem custo gravado entrou pelo custo atual do produto.</summary>
    bool TemValorEstimado);

public record PerdasDoMesDto(DateOnly Mes, decimal Vencimento, decimal Avaria, decimal Inventario, decimal Total);

public record ProdutoComPerdaDto(Guid ProdutoId, int Codigo, string Nome, Unidade Unidade, decimal Quantidade,
    decimal Valor, int Ocorrencias);

// ---------------------------------------------------------- alerta de margem

/// <summary>
/// O custo subiu (nota fiscal ou cadastro) e o preço de venda não acompanhou.
/// Preço sugerido = o que devolve a margem líquida de antes da alta.
/// </summary>
public record AlertaDeMargemDto(
    Guid ProdutoId,
    int Codigo,
    string Nome,
    decimal CustoAnterior,
    decimal CustoAtual,
    decimal VariacaoPercentual,
    decimal PrecoVenda,
    decimal MargemAntesPercentual,
    decimal MargemAgoraPercentual,
    decimal? PrecoSugerido,
    SituacaoDoPreco Situacao,
    DateTime CustoMudouEmUtc);

// ---------------------------------------------------- comparar fornecedores

public record ComparacaoDeFornecedoresDto(
    Guid ProdutoId,
    int Codigo,
    string Nome,
    Unidade Unidade,
    /// <summary>De quem foi a compra mais recente e por quanto.</summary>
    string FornecedorDaUltimaCompra,
    decimal UltimoCusto,
    /// <summary>Quem tem o menor último preço.</summary>
    string MelhorFornecedor,
    decimal MelhorCusto,
    /// <summary>Quanto a última compra sairia mais barata no melhor fornecedor, em %.</summary>
    decimal EconomiaPercentual,
    List<FornecedorDoProdutoDto> Fornecedores);

public record FornecedorDoProdutoDto(
    Guid FornecedorId,
    string Nome,
    decimal UltimoCusto,
    DateOnly UltimaCompra,
    decimal MenorCusto,
    decimal MaiorCusto,
    decimal CustoMedio,
    int Compras,
    List<CompraDoProdutoDto> Historico);

public record CompraDoProdutoDto(DateOnly Data, decimal Custo, decimal Quantidade);
