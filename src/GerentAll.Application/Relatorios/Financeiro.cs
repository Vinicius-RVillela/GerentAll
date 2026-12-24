using System.Text.Json.Serialization;
using GerentAll.Application.Vendas;
using GerentAll.Domain.Estoque;
using GerentAll.Domain.Vendas;
using FormaDaConta = GerentAll.Domain.Financeiro.FormaDePagamento;

namespace GerentAll.Application.Relatorios;

// ------------------------------------------------------------ o que o banco devolve

/// <summary>Um produto que voltou numa devolução de cliente (para tirar do custo das mercadorias vendidas).</summary>
public record ItemDevolvidoLido(Guid ProdutoId, decimal Quantidade, Guid? LoteId);

/// <summary>
/// Devolução de cliente: o valor, como foi ressarcido (só dinheiro e Pix saem do caixa) e quanto dele apenas
/// abateu o fiado, sem voltar para o cliente.
/// </summary>
public record DevolucaoLida(DateTime QuandoUtc, decimal Valor, FormaDeRessarcimento Ressarcimento,
    IReadOnlyList<ItemDevolvidoLido> Itens, decimal AbatidoNoFiado = 0);

/// <summary>
/// Um pagamento de conta a pagar. <see cref="DeMercadoria"/>: a conta é de uma
/// nota de entrada ou de um pedido de compra (a mercadoria já entra no custo
/// das vendas; só os juros dela são despesa).
/// </summary>
public record PagamentoDeContaLido(DateOnly PagoEm, decimal Valor, decimal Juros, FormaDaConta Forma,
    string Descricao, string? Fornecedor, bool DeMercadoria);

/// <summary>Conta a pagar com saldo, para a projeção.</summary>
public record ContaEmAbertoLida(Guid Id, string Descricao, string? Fornecedor, DateOnly Vencimento, decimal Saldo);

/// <summary>Um turno de caixa com os totais de sangria e suprimento. Horas em UTC.</summary>
public record SessaoLida(
    Guid Id,
    string Caixa,
    Guid OperadorId,
    DateTime AbertaEmUtc,
    DateTime? FechadaEmUtc,
    decimal ValorAbertura,
    decimal? ValorContado,
    string? Justificativa,
    int Sangrias,
    decimal TotalSangrias,
    int Suprimentos,
    decimal TotalSuprimentos,
    bool TemFotografia = false,
    // Fiado que os clientes pagaram em dinheiro durante o turno (entra na gaveta; sem os estornados).
    decimal RecebimentosEmDinheiro = 0m);

/// <summary>Um recebimento de fiado que não foi estornado: dinheiro que entrou de verdade.</summary>
public record RecebimentoLido(DateTime QuandoUtc, FormaDePagamento Forma, decimal Valor, long ContaNumero, string Cliente,
    // Multa e juros dentro do Valor, já sem o que foi dispensado.
    decimal Encargos = 0);

/// <summary>Conta a receber com saldo, para a projeção.</summary>
public record ContaAReceberEmAbertoLida(long Numero, string Cliente, DateOnly Vencimento, decimal Saldo);

/// <summary>Leituras do banco para o resultado, o fluxo de caixa e o relatório dos operadores.</summary>
public interface IResultadoRepositorio
{
    /// <summary>Vendas finalizadas entre as duas horas (UTC, fim exclusivo), com itens e pagamentos.</summary>
    Task<List<Venda>> VendasAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct);

    /// <summary>Vendas finalizadas destes turnos, com itens e pagamentos.</summary>
    Task<List<Venda>> VendasDasSessoesAsync(IReadOnlyCollection<Guid> sessoes, CancellationToken ct);

    /// <summary>O custo de entrada de cada lote (os lotes sem custo gravado ficam de fora).</summary>
    Task<Dictionary<Guid, decimal>> CustoDosLotesAsync(IReadOnlyCollection<Guid> lotes, CancellationToken ct);

    Task<List<DevolucaoLida>> DevolucoesAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct);

    /// <summary>Pagamentos de contas feitos entre os dois dias (inclusive).</summary>
    Task<List<PagamentoDeContaLido>> PagamentosDeContasAsync(DateOnly de, DateOnly ate, CancellationToken ct);

    Task<List<ContaEmAbertoLida>> ContasEmAbertoAsync(CancellationToken ct);

    /// <summary>Fiado recebido entre as duas horas (UTC, fim exclusivo), sem os recebimentos estornados.</summary>
    Task<List<RecebimentoLido>> RecebimentosAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct);

    /// <summary>Contas a receber com saldo (abertas ou parciais).</summary>
    Task<List<ContaAReceberEmAbertoLida>> ContasAReceberEmAbertoAsync(CancellationToken ct);

    /// <summary>Turnos abertos entre as duas horas (UTC, fim exclusivo).</summary>
    Task<List<SessaoLida>> SessoesAsync(DateTime deUtc, DateTime ateUtc, CancellationToken ct);

    Task<Dictionary<Guid, string>> NomesDosUsuariosAsync(IReadOnlyCollection<Guid> usuarios, CancellationToken ct);
}

/// <summary>Taxa e prazo guardados de cada forma de pagamento (sem linha: o padrão).</summary>
public interface ICondicaoDaFormaRepositorio
{
    Task<List<CondicaoDaForma>> ListarAsync(CancellationToken ct);
    void Adicionar(CondicaoDaForma condicao);
    Task SalvarAsync(CancellationToken ct);
}

// ------------------------------------------------------------ taxas e prazos das formas

public record CondicaoDaFormaDto(FormaDePagamento Forma, decimal TaxaPercentual, int PrazoDias);

public record AlterarCondicoesRequest(List<CondicaoDaFormaDto> Formas);

// ------------------------------------------------------------ resultado (DRE gerencial)

public record DespesaDoPeriodoDto(string Descricao, decimal Valor);

public record TaxaDaFormaDto(FormaDePagamento Forma, decimal Recebido, decimal TaxaPercentual, decimal Taxa);

public record ResultadoDto(
    DateOnly De,
    DateOnly Ate,
    int Vendas,
    // Soma dos itens, antes de qualquer desconto.
    decimal ReceitaBruta,
    decimal DescontosNosItens,
    decimal DescontosDoCliente,
    decimal DescontosNaVenda,
    decimal Descontos,
    decimal Devolucoes,
    decimal ReceitaLiquida,
    decimal CustoDasMercadorias,
    decimal LucroBruto,
    // Lucro bruto ÷ receita líquida × 100 (null sem receita).
    decimal? MargemBrutaPercentual,
    List<DespesaDoPeriodoDto> Despesas,
    decimal TotalDeDespesas,
    List<TaxaDaFormaDto> Taxas,
    decimal TotalDeTaxas,
    decimal Resultado,
    // RN-4.1: itens que não tinham o custo do lote e usaram o do cadastro naquela data.
    int ItensComCustoDoCadastro,
    List<string> Avisos,
    // Fiado no período. Multa e juros recebidos somam no Resultado; os outros dois são só informação, porque a
    // venda já está na receita e receber não é vender de novo.
    decimal EncargosDoFiado = 0,
    decimal VendidoNoFiado = 0,
    decimal RecebidoDoFiado = 0);

// ------------------------------------------------------------ fluxo de caixa

[JsonConverter(typeof(JsonStringEnumConverter<TipoDoLancamento>))]
public enum TipoDoLancamento
{
    Venda,
    Repasse,
    Devolucao,
    ContaPaga,
    ContaAPagar,
    ContaAtrasada,
    /// <summary>Fiado recebido de cliente (dinheiro que entrou de verdade).</summary>
    Recebimento,
    /// <summary>Conta a receber ainda em aberto, pelo vencimento.</summary>
    ContaAReceber,
}

public record LancamentoDoFluxoDto(DateOnly Dia, TipoDoLancamento Tipo, string Descricao, decimal Valor);

public record DiaDoFluxoDto(DateOnly Dia, decimal Entradas, decimal Saidas, decimal Saldo, bool Negativo,
    // Com o saldo negativo: a maior saída do dia, a conta que abre o buraco (RN-4.4).
    string? Causa);

public record FluxoRealizadoDto(DateOnly De, DateOnly Ate, decimal Entradas, decimal Saidas, decimal Saldo,
    List<DiaDoFluxoDto> Dias);

public record FluxoProjetadoDto(
    DateOnly De,
    DateOnly Ate,
    // O dinheiro que a empresa diz ter hoje (caixa + banco); começa em 0.
    decimal SaldoInicial,
    decimal Entradas,
    decimal Saidas,
    decimal SaldoFinal,
    // RN-4.3: venceram e não foram pagas; entram no primeiro dia como saída atrasada.
    List<LancamentoDoFluxoDto> Atrasadas,
    List<DiaDoFluxoDto> Dias,
    List<LancamentoDoFluxoDto> Lancamentos,
    DateOnly? PrimeiroDiaNegativo);

public record FluxoDeCaixaDto(FluxoRealizadoDto Realizado, FluxoProjetadoDto Projetado);

// ------------------------------------------------------------ relatório dos operadores

[JsonConverter(typeof(JsonStringEnumConverter<PeriodoDoRelatorio>))]
public enum PeriodoDoRelatorio
{
    Dia,
    Semana,
    Mes,
}

public record AutorizacaoDoPeriodoDto(string Gerente, int Quantidade, decimal Valor);

public record SessaoDoOperadorDto(
    Guid Id,
    string Caixa,
    DateTime AbertaEm,
    DateTime? FechadaEm,
    decimal? Esperado,
    decimal? Contado,
    decimal? Diferenca,
    bool AcimaDaTolerancia,
    string? Justificativa);

public record RelatorioDoOperadorDto(
    Guid OperadorId,
    string Operador,
    int Sessoes,
    int Vendas,
    decimal Total,
    decimal TicketMedio,
    decimal ItensPorVenda,
    List<TotalPorFormaDto> PorForma,
    decimal DescontosNosItens,
    decimal DescontosDoCliente,
    decimal DescontosNaVenda,
    List<AutorizacaoDoPeriodoDto> Autorizacoes,
    int Sangrias,
    decimal TotalSangrias,
    int Suprimentos,
    decimal TotalSuprimentos,
    // Contado − esperado, somado nos turnos fechados (negativo é falta).
    decimal Diferenca,
    int SessoesAcimaDaTolerancia,
    List<SessaoDoOperadorDto> Turnos);

public record RelatorioDosOperadoresDto(
    PeriodoDoRelatorio Periodo,
    DateOnly De,
    DateOnly Ate,
    decimal Tolerancia,
    List<RelatorioDoOperadorDto> Operadores);

// ------------------------------------------------------------ fechamentos

public record FechamentoDaListaDto(
    Guid SessaoId,
    string Caixa,
    string Operador,
    DateTime AbertaEm,
    DateTime FechadaEm,
    decimal Diferenca,
    bool AcimaDaTolerancia,
    bool TemFotografia);
