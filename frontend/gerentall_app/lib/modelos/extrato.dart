/// O que cada linha do extrato é.
enum TipoDaLinhaDoExtrato {
  compra('Compra'),
  contaLancada('Conta lançada'),
  recebimento('Recebimento'),
  estorno('Estorno'),
  devolucao('Devolução');

  const TipoDaLinhaDoExtrato(this.rotulo);
  final String rotulo;

  static TipoDaLinhaDoExtrato deApi(String api) => switch (api) {
    'Compra' => compra,
    'ContaLancada' => contaLancada,
    'Recebimento' => recebimento,
    'Devolucao' => devolucao,
    _ => estorno,
  };
}

class LinhaDoExtrato {
  const LinhaDoExtrato({
    required this.quando,
    required this.tipo,
    required this.descricao,
    required this.valor,
    required this.variacaoDoFiado,
    required this.saldoDevedor,
  });

  final DateTime quando;
  final TipoDaLinhaDoExtrato tipo;
  final String descricao;
  final double valor;

  /// Quanto esta linha mexeu no que o cliente deve (positivo deve mais, negativo deve menos).
  final double variacaoDoFiado;
  final double saldoDevedor;

  factory LinhaDoExtrato.fromJson(Map<String, dynamic> j) => LinhaDoExtrato(
    quando: DateTime.parse(j['quando'] as String).toLocal(),
    tipo: TipoDaLinhaDoExtrato.deApi(j['tipo'] as String),
    descricao: j['descricao'] as String,
    valor: (j['valor'] as num).toDouble(),
    variacaoDoFiado: (j['variacaoDoFiado'] as num).toDouble(),
    saldoDevedor: (j['saldoDevedor'] as num).toDouble(),
  );
}

class ExtratoDoCliente {
  const ExtratoDoCliente({
    required this.clienteId,
    required this.codigo,
    required this.cliente,
    required this.de,
    required this.ate,
    required this.saldoAnterior,
    required this.saldoDevedor,
    required this.vencido,
    required this.totalComprado,
    required this.totalRecebido,
    required this.linhas,
  });

  final String clienteId;
  final String codigo;
  final String cliente;
  final DateTime de;
  final DateTime ate;
  final double saldoAnterior;
  final double saldoDevedor;
  final double vencido;
  final double totalComprado;
  final double totalRecebido;
  final List<LinhaDoExtrato> linhas;

  factory ExtratoDoCliente.fromJson(Map<String, dynamic> j) => ExtratoDoCliente(
    clienteId: j['clienteId'] as String,
    codigo: j['codigo'] as String? ?? '',
    cliente: j['cliente'] as String,
    de: DateTime.parse(j['de'] as String),
    ate: DateTime.parse(j['ate'] as String),
    saldoAnterior: (j['saldoAnterior'] as num).toDouble(),
    saldoDevedor: (j['saldoDevedor'] as num).toDouble(),
    vencido: (j['vencido'] as num).toDouble(),
    totalComprado: (j['totalComprado'] as num).toDouble(),
    totalRecebido: (j['totalRecebido'] as num).toDouble(),
    linhas: [for (final l in j['linhas'] as List<dynamic>) LinhaDoExtrato.fromJson(l as Map<String, dynamic>)],
  );
}
