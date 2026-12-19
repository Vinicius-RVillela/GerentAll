import 'produto.dart';

enum SituacaoDoInventario {
  aberto('Aberto'),
  aplicado('Aplicado'),
  cancelado('Cancelado');

  const SituacaoDoInventario(this.rotulo);
  final String rotulo;

  static SituacaoDoInventario deApi(String api) => switch (api) {
    'Aplicado' => aplicado,
    'Cancelado' => cancelado,
    _ => aberto,
  };
}

/// O que foi contado de um produto e o que o sistema dizia ter na hora da contagem.
class ItemDoInventario {
  const ItemDoInventario({
    required this.produtoId,
    required this.produtoCodigo,
    required this.produtoNome,
    required this.unidade,
    required this.contado,
    required this.saldoNaContagem,
    required this.diferenca,
    required this.valorDaDiferenca,
    required this.contadoEm,
  });

  final String produtoId;
  final int produtoCodigo;
  final String produtoNome;
  final Unidade unidade;
  final double contado;
  final double saldoNaContagem;

  /// Positiva: sobrou; negativa: faltou.
  final double diferenca;

  /// A diferença pelo custo do produto.
  final double valorDaDiferenca;
  final DateTime contadoEm;

  factory ItemDoInventario.fromJson(Map<String, dynamic> j) => ItemDoInventario(
    produtoId: j['produtoId'] as String,
    produtoCodigo: j['produtoCodigo'] as int,
    produtoNome: j['produtoNome'] as String,
    unidade: Unidade.daApi(j['unidade']),
    contado: (j['contado'] as num).toDouble(),
    saldoNaContagem: (j['saldoNaContagem'] as num).toDouble(),
    diferenca: (j['diferenca'] as num).toDouble(),
    valorDaDiferenca: (j['valorDaDiferenca'] as num).toDouble(),
    contadoEm: DateTime.parse(j['contadoEm'] as String).toLocal(),
  );
}

class Inventario {
  const Inventario({
    required this.id,
    required this.numero,
    required this.situacao,
    this.observacao,
    this.abertoPor,
    required this.abertoEm,
    this.encerradoPor,
    this.encerradoEm,
    required this.itensContados,
    required this.itensComDiferenca,
    required this.valorDaDiferenca,
    required this.itens,
  });

  final String id;
  final int numero;
  final SituacaoDoInventario situacao;
  final String? observacao;
  final String? abertoPor;
  final DateTime abertoEm;
  final String? encerradoPor;
  final DateTime? encerradoEm;
  final int itensContados;
  final int itensComDiferenca;
  final double valorDaDiferenca;
  final List<ItemDoInventario> itens;

  bool get aberto => situacao == SituacaoDoInventario.aberto;

  factory Inventario.fromJson(Map<String, dynamic> j) => Inventario(
    id: j['id'] as String,
    numero: j['numero'] as int,
    situacao: SituacaoDoInventario.deApi(j['situacao'] as String),
    observacao: j['observacao'] as String?,
    abertoPor: j['abertoPor'] as String?,
    abertoEm: DateTime.parse(j['abertoEm'] as String).toLocal(),
    encerradoPor: j['encerradoPor'] as String?,
    encerradoEm: j['encerradoEm'] == null ? null : DateTime.parse(j['encerradoEm'] as String).toLocal(),
    itensContados: j['itensContados'] as int,
    itensComDiferenca: j['itensComDiferenca'] as int,
    valorDaDiferenca: (j['valorDaDiferenca'] as num).toDouble(),
    itens: [for (final i in j['itens'] as List<dynamic>) ItemDoInventario.fromJson(i as Map<String, dynamic>)],
  );
}
