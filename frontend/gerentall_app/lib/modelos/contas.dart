/// Contas a pagar (parcelas das notas e lançadas à mão) e devoluções ao
/// fornecedor (o que veio na nota e não chegou).
library;

import 'fiscal.dart';

double _n(Object? v) => (v as num).toDouble();
DateTime _dia(Object? v) => DateTime.parse(v as String);
DateTime? _talvez(Object? v) => v == null ? null : DateTime.parse(v as String);

enum FormaDePagamento implements ValorDaApi {
  boleto('Boleto', 'Boleto'),
  pix('Pix', 'PIX'),
  dinheiro('Dinheiro', 'Dinheiro'),
  transferencia('Transferencia', 'Transferência'),
  deposito('Deposito', 'Depósito'),
  cartaoDebito('CartaoDebito', 'Cartão de débito'),
  cartaoCredito('CartaoCredito', 'Cartão de crédito'),
  cheque('Cheque', 'Cheque'),
  creditoLoja('CreditoLoja', 'Crédito na loja'),
  outro('Outro', 'Outro'),

  /// Abatimento por devolução: a API lança sozinha, não aparece para escolher.
  devolucao('Devolucao', 'Devolução');

  const FormaDePagamento(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;

  /// As que a pessoa escolhe (sem a devolução).
  static List<FormaDePagamento> get escolhiveis => values.where((f) => f != devolucao).toList();

  /// Boleto tem linha digitável e PIX tem copia-e-cola.
  bool get temCodigo => this == boleto || this == pix;
}

enum SituacaoDaConta implements ValorDaApi {
  aberta('Aberta', 'Em aberto'),
  parcial('Parcial', 'Paga em parte'),
  vencida('Vencida', 'Vencida'),
  paga('Paga', 'Paga');

  const SituacaoDaConta(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

/// O filtro da lista (o mesmo nome da API).
enum FiltroDeContas implements ValorDaApi {
  emAberto('EmAberto', 'Em aberto'),
  vencidas('Vencidas', 'Vencidas'),
  pagas('Pagas', 'Pagas'),
  todas('Todas', 'Todas');

  const FiltroDeContas(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

class PagamentoDaConta {
  const PagamentoDaConta({
    required this.id,
    required this.pagoEm,
    required this.valor,
    required this.juros,
    required this.forma,
    this.devolucaoId,
    this.observacao,
  });

  final int id;
  final DateTime pagoEm;
  final double valor;
  final double juros;
  final FormaDePagamento forma;
  final String? devolucaoId;
  final String? observacao;

  bool get ehDevolucao => devolucaoId != null;

  factory PagamentoDaConta.fromJson(Map<String, dynamic> j) => PagamentoDaConta(
    id: j['id'] as int,
    pagoEm: _dia(j['pagoEm']),
    valor: _n(j['valor']),
    juros: _n(j['juros']),
    forma: deApi(FormaDePagamento.values, j['forma']) ?? FormaDePagamento.outro,
    devolucaoId: j['devolucaoId'] as String?,
    observacao: j['observacao'] as String?,
  );
}

class ContaAPagar {
  const ContaAPagar({
    required this.id,
    required this.descricao,
    this.fornecedorId,
    this.fornecedorNome,
    this.notaEntradaId,
    this.notaNumero,
    this.parcela,
    required this.vencimento,
    required this.valor,
    required this.totalPago,
    this.jurosPagos = 0,
    required this.saldo,
    required this.situacao,
    required this.diasParaVencer,
    this.forma,
    this.codigoPagamento,
    this.observacao,
    this.pagamentos,
    this.pedidoCompraId,
    this.pedidoNumero,
    this.criadaPelaNota = false,
  });

  final String id;
  final String descricao;
  final String? fornecedorId;
  final String? fornecedorNome;
  final String? notaEntradaId;
  final int? notaNumero;
  final String? parcela;
  final DateTime vencimento;
  final double valor;
  final double totalPago;
  final double jurosPagos;
  final double saldo;
  final SituacaoDaConta situacao;

  /// Negativo: venceu há tantos dias.
  final int diasParaVencer;
  final FormaDePagamento? forma;
  final String? codigoPagamento;
  final String? observacao;
  final List<PagamentoDaConta>? pagamentos;

  /// Lançada para um pedido de compra (continua, depois de ir para a nota).
  final String? pedidoCompraId;
  final int? pedidoNumero;

  /// Parcela criada na importação: a nota e o fornecedor não mudam.
  final bool criadaPelaNota;

  bool get daNota => notaEntradaId != null;

  factory ContaAPagar.fromJson(Map<String, dynamic> j) => ContaAPagar(
    id: j['id'] as String,
    descricao: j['descricao'] as String,
    fornecedorId: j['fornecedorId'] as String?,
    fornecedorNome: j['fornecedorNome'] as String?,
    notaEntradaId: j['notaEntradaId'] as String?,
    notaNumero: j['notaNumero'] as int?,
    parcela: j['parcela'] as String?,
    vencimento: _dia(j['vencimento']),
    valor: _n(j['valor']),
    totalPago: _n(j['totalPago']),
    jurosPagos: (j['jurosPagos'] as num?)?.toDouble() ?? 0,
    saldo: _n(j['saldo']),
    situacao: deApi(SituacaoDaConta.values, j['situacao']) ?? SituacaoDaConta.aberta,
    diasParaVencer: j['diasParaVencer'] as int,
    forma: deApi(FormaDePagamento.values, j['forma']),
    codigoPagamento: j['codigoPagamento'] as String?,
    observacao: j['observacao'] as String?,
    pagamentos: j['pagamentos'] == null
        ? null
        : [for (final p in j['pagamentos'] as List<dynamic>) PagamentoDaConta.fromJson(p as Map<String, dynamic>)],
    pedidoCompraId: j['pedidoCompraId'] as String?,
    pedidoNumero: j['pedidoNumero'] as int?,
    criadaPelaNota: j['criadaPelaNota'] as bool? ?? false,
  );
}

class TotalDeContas {
  const TotalDeContas(this.quantidade, this.valor);
  final int quantidade;
  final double valor;

  factory TotalDeContas.fromJson(Map<String, dynamic> j) => TotalDeContas(j['quantidade'] as int, _n(j['valor']));
}

/// O que o painel mostra das contas.
class ResumoDeContas {
  const ResumoDeContas({
    required this.vencidas,
    required this.vencemHoje,
    required this.proximosSeteDias,
    required this.emAberto,
    required this.proximas,
  });

  final TotalDeContas vencidas;
  final TotalDeContas vencemHoje;
  final TotalDeContas proximosSeteDias;
  final TotalDeContas emAberto;
  final List<ContaAPagar> proximas;

  factory ResumoDeContas.fromJson(Map<String, dynamic> j) => ResumoDeContas(
    vencidas: TotalDeContas.fromJson(j['vencidas'] as Map<String, dynamic>),
    vencemHoje: TotalDeContas.fromJson(j['vencemHoje'] as Map<String, dynamic>),
    proximosSeteDias: TotalDeContas.fromJson(j['proximosSeteDias'] as Map<String, dynamic>),
    emAberto: TotalDeContas.fromJson(j['emAberto'] as Map<String, dynamic>),
    proximas: [for (final c in j['proximas'] as List<dynamic>) ContaAPagar.fromJson(c as Map<String, dynamic>)],
  );
}

/// Uma parcela que veio no XML (grupo cobr), na prévia da importação.
class ParcelaDaNota {
  const ParcelaDaNota({this.numero, required this.vencimento, required this.valor});
  final String? numero;
  final DateTime vencimento;
  final double valor;

  factory ParcelaDaNota.fromJson(Map<String, dynamic> j) =>
      ParcelaDaNota(numero: j['numero'] as String?, vencimento: _dia(j['vencimento']), valor: _n(j['valor']));
}

// ------------------------------------------------------------ devoluções

enum StatusDaDevolucao implements ValorDaApi {
  aEmitir('AEmitir', 'Falta emitir a nota'),
  emitida('Emitida', 'Nota emitida'),
  cancelada('Cancelada', 'Cancelada');

  const StatusDaDevolucao(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

class ItemDaDevolucao {
  const ItemDaDevolucao({
    required this.numeroItem,
    required this.codigoFornecedor,
    required this.descricao,
    this.gtin,
    this.unidadeComercial,
    required this.quantidade,
    required this.quantidadeNaLoja,
    required this.valorUnitario,
    required this.valorTotal,
  });

  final int numeroItem;
  final String codigoFornecedor;
  final String descricao;
  final String? gtin;
  final String? unidadeComercial;

  /// Na unidade do fornecedor (a da NF-e de devolução).
  final double quantidade;

  /// Na unidade da loja (o que faltou na contagem).
  final double quantidadeNaLoja;
  final double valorUnitario;
  final double valorTotal;

  factory ItemDaDevolucao.fromJson(Map<String, dynamic> j) => ItemDaDevolucao(
    numeroItem: j['numeroItem'] as int,
    codigoFornecedor: j['codigoFornecedor'] as String,
    descricao: j['descricao'] as String,
    gtin: j['gtin'] as String?,
    unidadeComercial: j['unidadeComercial'] as String?,
    quantidade: _n(j['quantidade']),
    quantidadeNaLoja: _n(j['quantidadeNaLoja']),
    valorUnitario: _n(j['valorUnitario']),
    valorTotal: _n(j['valorTotal']),
  );
}

class Devolucao {
  const Devolucao({
    required this.id,
    required this.notaEntradaId,
    required this.notaNumero,
    required this.notaSerie,
    required this.notaChave,
    required this.notaEmissao,
    required this.fornecedor,
    required this.fornecedorDocumento,
    required this.status,
    required this.motivo,
    required this.valorTotal,
    required this.valorAbatido,
    required this.creditoComFornecedor,
    this.numeroNota,
    this.chaveAcesso,
    required this.criadaEm,
    this.emitidaEm,
    this.itens,
  });

  final String id;
  final String notaEntradaId;
  final int notaNumero;
  final int notaSerie;
  final String notaChave;
  final DateTime notaEmissao;
  final String fornecedor;
  final String fornecedorDocumento;
  final StatusDaDevolucao status;
  final String motivo;
  final double valorTotal;

  /// Quanto abateu das contas da nota.
  final double valorAbatido;

  /// O que não coube nas contas (já estavam pagas): a receber do fornecedor.
  final double creditoComFornecedor;
  final int? numeroNota;
  final String? chaveAcesso;
  final DateTime criadaEm;
  final DateTime? emitidaEm;
  final List<ItemDaDevolucao>? itens;

  factory Devolucao.fromJson(Map<String, dynamic> j) => Devolucao(
    id: j['id'] as String,
    notaEntradaId: j['notaEntradaId'] as String,
    notaNumero: j['notaNumero'] as int,
    notaSerie: j['notaSerie'] as int,
    notaChave: j['notaChave'] as String,
    notaEmissao: DateTime.parse(j['notaEmissao'] as String),
    fornecedor: j['fornecedor'] as String,
    fornecedorDocumento: j['fornecedorDocumento'] as String,
    status: deApi(StatusDaDevolucao.values, j['status']) ?? StatusDaDevolucao.aEmitir,
    motivo: j['motivo'] as String,
    valorTotal: _n(j['valorTotal']),
    valorAbatido: _n(j['valorAbatido']),
    creditoComFornecedor: _n(j['creditoComFornecedor']),
    numeroNota: j['numeroNota'] as int?,
    chaveAcesso: j['chaveAcesso'] as String?,
    criadaEm: DateTime.parse(j['criadaEm'] as String).toLocal(),
    emitidaEm: _talvez(j['emitidaEm'])?.toLocal(),
    itens: j['itens'] == null
        ? null
        : [for (final i in j['itens'] as List<dynamic>) ItemDaDevolucao.fromJson(i as Map<String, dynamic>)],
  );
}
