import 'fiscal.dart';
import 'produto.dart';

enum SituacaoDoEstoque { ok, abaixoDoMinimo, zerado }

enum FiltroDeSituacao implements ValorDaApi {
  todos('Todos', 'Todos'),
  abaixoDoMinimo('AbaixoDoMinimo', 'Abaixo do mínimo'),
  zerado('Zerado', 'Zerados'),
  vencendo('Vencendo', 'Vencendo');

  const FiltroDeSituacao(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

enum TipoDeMovimentacao implements ValorDaApi {
  entrada('Entrada', 'Entrada'),
  venda('Venda', 'Venda'),
  avaria('Avaria', 'Avaria'),
  devolucaoFornecedor('DevolucaoFornecedor', 'Devolução ao fornecedor'),
  devolucaoCliente('DevolucaoCliente', 'Devolução de cliente'),
  ajuste('Ajuste', 'Ajuste de inventário');

  const TipoDeMovimentacao(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

DateTime? _data(Object? v) => v == null ? null : DateTime.parse(v as String);
double _n(Object? v) => (v as num).toDouble();

/// Uma linha da tela de estoque.
class SaldoDeEstoque {
  const SaldoDeEstoque({
    required this.produtoId,
    required this.codigo,
    required this.nome,
    required this.unidade,
    this.categoriaNome,
    this.fornecedorCodigo,
    this.fornecedorNome,
    required this.saldo,
    required this.estoqueMinimo,
    required this.situacao,
    required this.precoCusto,
    required this.valorEmEstoque,
    this.proximaValidade,
    this.diasParaVencer,
    this.lotesVencendo = 0,
    this.ativo = true,
  });

  final String produtoId;
  final int codigo;
  final String nome;
  final Unidade unidade;
  final String? categoriaNome;
  final int? fornecedorCodigo;
  final String? fornecedorNome;
  final double saldo;
  final double estoqueMinimo;
  final SituacaoDoEstoque situacao;
  final double precoCusto;
  final double valorEmEstoque;
  final DateTime? proximaValidade;
  final int? diasParaVencer;
  final int lotesVencendo;
  final bool ativo;

  factory SaldoDeEstoque.fromJson(Map<String, dynamic> j) => SaldoDeEstoque(
    produtoId: j['produtoId'] as String,
    codigo: j['codigo'] as int,
    nome: j['nome'] as String,
    unidade: Unidade.daApi(j['unidade']),
    categoriaNome: j['categoriaNome'] as String?,
    fornecedorCodigo: j['fornecedorCodigo'] as int?,
    fornecedorNome: j['fornecedorNome'] as String?,
    saldo: _n(j['saldo']),
    estoqueMinimo: _n(j['estoqueMinimo']),
    situacao: switch (j['situacao']) {
      'Zerado' => SituacaoDoEstoque.zerado,
      'AbaixoDoMinimo' => SituacaoDoEstoque.abaixoDoMinimo,
      _ => SituacaoDoEstoque.ok,
    },
    // null para o Operador (a API não manda o custo): a tela nem mostra.
    precoCusto: (j['precoCusto'] as num?)?.toDouble() ?? 0,
    valorEmEstoque: (j['valorEmEstoque'] as num?)?.toDouble() ?? 0,
    proximaValidade: _data(j['proximaValidade']),
    diasParaVencer: j['diasParaVencer'] as int?,
    lotesVencendo: j['lotesVencendo'] as int? ?? 0,
    ativo: j['ativo'] as bool? ?? true,
  );
}

class Movimentacao {
  const Movimentacao({
    required this.id,
    required this.tipo,
    required this.quantidade,
    required this.saldoDepois,
    this.custoUnitario,
    this.motivo,
    this.lote,
    this.validade,
    this.notaEntradaId,
    this.usuario,
    required this.ocorridoEm,
  });

  final int id;
  final TipoDeMovimentacao tipo;
  final double quantidade;
  final double saldoDepois;
  final double? custoUnitario;
  final String? motivo;
  final String? lote;
  final DateTime? validade;
  final String? notaEntradaId;
  final String? usuario;
  final DateTime ocorridoEm;

  factory Movimentacao.fromJson(Map<String, dynamic> j) => Movimentacao(
    id: j['id'] as int,
    tipo: deApi(TipoDeMovimentacao.values, j['tipo']) ?? TipoDeMovimentacao.ajuste,
    quantidade: _n(j['quantidade']),
    saldoDepois: _n(j['saldoDepois']),
    custoUnitario: (j['custoUnitario'] as num?)?.toDouble(),
    motivo: j['motivo'] as String?,
    lote: j['lote'] as String?,
    validade: _data(j['validade']),
    notaEntradaId: j['notaEntradaId'] as String?,
    usuario: j['usuario'] as String?,
    // A API grava em UTC; na tela vai a hora local.
    ocorridoEm: DateTime.parse(j['ocorridoEm'] as String).toLocal(),
  );
}

class LoteDeEstoque {
  const LoteDeEstoque({required this.id, this.codigo, this.validade, this.diasParaVencer, required this.saldo});

  final String id;
  final String? codigo;
  final DateTime? validade;
  final int? diasParaVencer;
  final double saldo;

  String get descricao => [
    if (codigo != null) 'Lote $codigo',
    if (validade != null) 'vence ${dataBr(validade!)}',
  ].join(' · ');

  factory LoteDeEstoque.fromJson(Map<String, dynamic> j) => LoteDeEstoque(
    id: j['id'] as String,
    codigo: j['codigo'] as String?,
    validade: _data(j['validade']),
    diasParaVencer: j['diasParaVencer'] as int?,
    saldo: _n(j['saldo']),
  );
}

/// 12 vira "12"; 0.35 vira "0,35"; 4.35 KG vira "4,35".
String quantidade(double v) => numeroBr(v, casas: 3);

/// KG e L aceitam 0,350; o resto só número inteiro.
bool aceitaFracao(Unidade u) => u == Unidade.kg || u == Unidade.l;

enum SituacaoDaVenda implements ValorDaApi {
  aberta('Aberta', 'Aberta'),
  finalizada('Finalizada', 'Finalizada'),
  cancelada('Cancelada', 'Cancelada');

  const SituacaoDaVenda(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

/// Uma venda do caixa achada pelo número do cupom, para a devolução de cliente.
class VendaParaDevolucao {
  const VendaParaDevolucao({
    required this.id,
    required this.numero,
    required this.situacao,
    required this.data,
    required this.total,
    required this.itens,
    this.fiadoEmAberto = 0,
  });

  final String id;
  final int numero;
  final SituacaoDaVenda situacao;
  final DateTime data;
  final double total;
  final List<ItemParaDevolucao> itens;

  /// O que o cliente ainda deve desta venda no fiado: a devolução abate isso primeiro.
  final double fiadoEmAberto;

  /// Só venda finalizada tem devolução.
  bool get podeDevolver => situacao == SituacaoDaVenda.finalizada;

  factory VendaParaDevolucao.fromJson(Map<String, dynamic> j) => VendaParaDevolucao(
    id: j['id'] as String,
    numero: j['numero'] as int,
    situacao: deApi(SituacaoDaVenda.values, j['situacao']) ?? SituacaoDaVenda.aberta,
    data: DateTime.parse(j['data'] as String).toLocal(),
    total: _n(j['total']),
    itens: [for (final i in j['itens'] as List<dynamic>) ItemParaDevolucao.fromJson(i as Map<String, dynamic>)],
    fiadoEmAberto: _n(j['fiadoEmAberto'] ?? 0),
  );
}

/// Um produto da venda: quanto saiu, quanto já voltou e o lote (quando saiu de um lote só).
class ItemParaDevolucao {
  const ItemParaDevolucao({
    required this.produtoId,
    required this.produtoCodigo,
    required this.produtoNome,
    required this.unidade,
    required this.vendido,
    required this.devolvido,
    required this.disponivel,
    required this.valor,
    this.loteId,
    this.loteCodigo,
    this.loteValidade,
  });

  final String produtoId;
  final int produtoCodigo;
  final String produtoNome;
  final Unidade unidade;
  final double vendido;
  final double devolvido;
  final double disponivel;
  final double valor;
  final String? loteId;
  final String? loteCodigo;
  final DateTime? loteValidade;

  String get descricaoDoLote => [
    if (loteCodigo != null) 'Lote $loteCodigo',
    if (loteValidade != null) 'vence ${dataBr(loteValidade!)}',
  ].join(' · ');

  factory ItemParaDevolucao.fromJson(Map<String, dynamic> j) => ItemParaDevolucao(
    produtoId: j['produtoId'] as String,
    produtoCodigo: j['produtoCodigo'] as int,
    produtoNome: j['produtoNome'] as String,
    unidade: Unidade.daApi(j['unidade']),
    vendido: _n(j['vendido']),
    devolvido: _n(j['devolvido']),
    disponivel: _n(j['disponivel']),
    valor: _n(j['valor']),
    loteId: j['loteId'] as String?,
    loteCodigo: j['loteCodigo'] as String?,
    loteValidade: _data(j['loteValidade']),
  );
}
