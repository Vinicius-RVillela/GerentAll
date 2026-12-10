/// Pedidos de compra ao fornecedor, montados pela tabela dele (o que já foi
/// comprado dele, com o preço da última nota).
library;

import 'contas.dart';
import 'fiscal.dart';
import 'produto.dart';

double _n(Object? v) => (v as num).toDouble();
double? _talvezN(Object? v) => (v as num?)?.toDouble();
DateTime? _talvezDia(Object? v) => v == null ? null : DateTime.parse(v as String);

/// O aviso que acompanha todo pedido: o preço é o da última compra.
const avisoDePreco =
    'Consulte o fornecedor: os preços de compra podem ter mudado desde a última nota. '
    'O valor do pedido é só uma estimativa.';

enum StatusDoPedido implements ValorDaApi {
  rascunho('Rascunho', 'Rascunho'),
  enviado('Enviado', 'Enviado'),
  recebido('Recebido', 'Recebido'),
  cancelado('Cancelado', 'Cancelado');

  const StatusDoPedido(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;

  /// Ainda espera a nota: dá para mudar os itens e lançar conta.
  bool get aberto => this == rascunho || this == enviado;
}

/// Um produto da tabela do fornecedor.
class ItemDoCatalogo {
  const ItemDoCatalogo({
    required this.produtoId,
    required this.produtoCodigo,
    required this.produtoNome,
    required this.unidadeDaLoja,
    required this.descricao,
    this.codigoFornecedor,
    this.unidade,
    this.fator = 1,
    this.ultimoPreco,
    this.ultimaCompra,
    required this.precoReferencia,
    this.estoque = 0,
    this.estoqueMinimo = 0,
    this.sugestao,
  });

  final String produtoId;
  final int produtoCodigo;
  final String produtoNome;
  final Unidade unidadeDaLoja;

  /// Como o fornecedor chama (da última nota) ou o nome do produto.
  final String descricao;
  final String? codigoFornecedor;

  /// CX, FD... da última nota. Null: a unidade da loja.
  final String? unidade;
  final double fator;

  /// De 1 unidade do fornecedor na última nota. Null: nunca comprado dele.
  final double? ultimoPreco;
  final DateTime? ultimaCompra;
  final double precoReferencia;
  final double estoque;
  final double estoqueMinimo;

  /// Abaixo do mínimo: quantas unidades do fornecedor faltam.
  final double? sugestao;

  /// "CX com 6 UN", ou só "UN".
  String get rotuloDaUnidade => unidadeDoFornecedor(unidade, fator, unidadeDaLoja);

  factory ItemDoCatalogo.fromJson(Map<String, dynamic> j) => ItemDoCatalogo(
    produtoId: j['produtoId'] as String,
    produtoCodigo: j['produtoCodigo'] as int,
    produtoNome: j['produtoNome'] as String,
    unidadeDaLoja: deApi(Unidade.values, j['unidadeDaLoja']) ?? Unidade.un,
    descricao: j['descricao'] as String,
    codigoFornecedor: j['codigoFornecedor'] as String?,
    unidade: j['unidade'] as String?,
    fator: _talvezN(j['fator']) ?? 1,
    ultimoPreco: _talvezN(j['ultimoPreco']),
    ultimaCompra: _talvezDia(j['ultimaCompra']),
    precoReferencia: _n(j['precoReferencia']),
    estoque: _talvezN(j['estoque']) ?? 0,
    estoqueMinimo: _talvezN(j['estoqueMinimo']) ?? 0,
    sugestao: _talvezN(j['sugestao']),
  );
}

/// "CX com 6 UN" quando o fornecedor vende em outra unidade; senão a da loja.
String unidadeDoFornecedor(String? unidade, double fator, Unidade? daLoja) {
  final loja = daLoja?.api ?? 'UN';
  if (unidade == null || (unidade == loja && fator == 1)) return loja;
  return fator == 1 ? unidade : '$unidade com ${numeroBr(fator, casas: 4)} $loja';
}

class ItemDoPedido {
  const ItemDoPedido({
    required this.produtoId,
    this.produtoCodigo,
    this.produtoNome,
    required this.descricao,
    this.codigoFornecedor,
    this.unidade,
    this.unidadeDaLoja,
    this.fator = 1,
    required this.quantidade,
    this.quantidadeNaLoja = 0,
    required this.precoEstimado,
    this.valorEstimado = 0,
  });

  final String produtoId;
  final int? produtoCodigo;
  final String? produtoNome;
  final String descricao;
  final String? codigoFornecedor;
  final String? unidade;
  final Unidade? unidadeDaLoja;
  final double fator;
  final double quantidade;
  final double quantidadeNaLoja;
  final double precoEstimado;
  final double valorEstimado;

  String get rotuloDaUnidade => unidadeDoFornecedor(unidade, fator, unidadeDaLoja);

  factory ItemDoPedido.fromJson(Map<String, dynamic> j) => ItemDoPedido(
    produtoId: j['produtoId'] as String,
    produtoCodigo: j['produtoCodigo'] as int?,
    produtoNome: j['produtoNome'] as String?,
    descricao: j['descricao'] as String,
    codigoFornecedor: j['codigoFornecedor'] as String?,
    unidade: j['unidade'] as String?,
    unidadeDaLoja: deApi(Unidade.values, j['unidadeDaLoja']),
    fator: _talvezN(j['fator']) ?? 1,
    quantidade: _n(j['quantidade']),
    quantidadeNaLoja: _talvezN(j['quantidadeNaLoja']) ?? 0,
    precoEstimado: _n(j['precoEstimado']),
    valorEstimado: _talvezN(j['valorEstimado']) ?? 0,
  );
}

class Pedido {
  const Pedido({
    required this.id,
    required this.numero,
    required this.fornecedorId,
    required this.fornecedorNome,
    this.fornecedorDocumento,
    this.fornecedorTelefone,
    this.fornecedorEmail,
    required this.status,
    this.previsaoEntrega,
    this.observacao,
    this.notaEntradaId,
    this.notaNumero,
    required this.criadoEm,
    this.enviadoEm,
    this.quantidadeDeItens = 0,
    this.valorEstimado = 0,
    this.itens,
    this.contas,
  });

  final String id;
  final int numero;
  final String fornecedorId;
  final String fornecedorNome;
  final String? fornecedorDocumento;
  final String? fornecedorTelefone;
  final String? fornecedorEmail;
  final StatusDoPedido status;
  final DateTime? previsaoEntrega;
  final String? observacao;
  final String? notaEntradaId;
  final int? notaNumero;
  final DateTime criadoEm;
  final DateTime? enviadoEm;
  final int quantidadeDeItens;
  final double valorEstimado;

  /// Só no detalhe.
  final List<ItemDoPedido>? itens;
  final List<ContaAPagar>? contas;

  factory Pedido.fromJson(Map<String, dynamic> j) => Pedido(
    id: j['id'] as String,
    numero: j['numero'] as int,
    fornecedorId: j['fornecedorId'] as String,
    fornecedorNome: j['fornecedorNome'] as String,
    fornecedorDocumento: j['fornecedorDocumento'] as String?,
    fornecedorTelefone: j['fornecedorTelefone'] as String?,
    fornecedorEmail: j['fornecedorEmail'] as String?,
    status: deApi(StatusDoPedido.values, j['status']) ?? StatusDoPedido.rascunho,
    previsaoEntrega: _talvezDia(j['previsaoEntrega']),
    observacao: j['observacao'] as String?,
    notaEntradaId: j['notaEntradaId'] as String?,
    notaNumero: j['notaNumero'] as int?,
    criadoEm: DateTime.parse(j['criadoEm'] as String).toLocal(),
    enviadoEm: j['enviadoEm'] == null ? null : DateTime.parse(j['enviadoEm'] as String).toLocal(),
    quantidadeDeItens: j['quantidadeDeItens'] as int? ?? 0,
    valorEstimado: _talvezN(j['valorEstimado']) ?? 0,
    itens: j['itens'] == null
        ? null
        : [for (final i in j['itens'] as List<dynamic>) ItemDoPedido.fromJson(i as Map<String, dynamic>)],
    contas: j['contas'] == null
        ? null
        : [for (final c in j['contas'] as List<dynamic>) ContaAPagar.fromJson(c as Map<String, dynamic>)],
  );
}

/// Pedido do fornecedor que espera nota (na prévia da importação).
class PedidoAberto {
  const PedidoAberto({
    required this.id,
    required this.numero,
    required this.status,
    required this.criadoEm,
    this.valorEstimado = 0,
    this.quantidadeDeContas = 0,
    this.valorDasContas = 0,
  });

  final String id;
  final int numero;
  final StatusDoPedido status;
  final DateTime criadoEm;
  final double valorEstimado;
  final int quantidadeDeContas;
  final double valorDasContas;

  factory PedidoAberto.fromJson(Map<String, dynamic> j) => PedidoAberto(
    id: j['id'] as String,
    numero: j['numero'] as int,
    status: deApi(StatusDoPedido.values, j['status']) ?? StatusDoPedido.rascunho,
    criadoEm: DateTime.parse(j['criadoEm'] as String).toLocal(),
    valorEstimado: _talvezN(j['valorEstimado']) ?? 0,
    quantidadeDeContas: j['quantidadeDeContas'] as int? ?? 0,
    valorDasContas: _talvezN(j['valorDasContas']) ?? 0,
  );
}
