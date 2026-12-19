/// Uma conta vencida na cobrança, com o que custaria pagar hoje.
class ContaParaCobranca {
  const ContaParaCobranca({
    required this.numero,
    required this.descricao,
    required this.vencimento,
    required this.diasDeAtraso,
    required this.saldo,
    required this.multa,
    required this.juros,
  });

  final int numero;
  final String descricao;
  final DateTime vencimento;
  final int diasDeAtraso;
  final double saldo;
  final double multa;
  final double juros;

  factory ContaParaCobranca.fromJson(Map<String, dynamic> j) => ContaParaCobranca(
    numero: (j['numero'] as num).toInt(),
    descricao: j['descricao'] as String,
    vencimento: DateTime.parse(j['vencimento'] as String),
    diasDeAtraso: (j['diasDeAtraso'] as num).toInt(),
    saldo: (j['saldo'] as num).toDouble(),
    multa: (j['multa'] as num).toDouble(),
    juros: (j['juros'] as num).toDouble(),
  );
}

/// Um cliente com fiado vencido, com a mensagem de cobrança pronta para copiar.
class ClienteParaCobranca {
  const ClienteParaCobranca({
    required this.clienteId,
    required this.codigo,
    required this.cliente,
    required this.contas,
    required this.maiorAtraso,
    required this.saldo,
    required this.encargos,
    required this.total,
    required this.mensagem,
    required this.itens,
  });

  final String clienteId;
  final String codigo;
  final String cliente;
  final int contas;
  final int maiorAtraso;
  final double saldo;
  final double encargos;
  final double total;
  final String mensagem;
  final List<ContaParaCobranca> itens;

  factory ClienteParaCobranca.fromJson(Map<String, dynamic> j) => ClienteParaCobranca(
    clienteId: j['clienteId'] as String,
    codigo: j['codigo'] as String? ?? '',
    cliente: j['cliente'] as String,
    contas: (j['contas'] as num).toInt(),
    maiorAtraso: (j['maiorAtraso'] as num).toInt(),
    saldo: (j['saldo'] as num).toDouble(),
    encargos: (j['encargos'] as num).toDouble(),
    total: (j['total'] as num).toDouble(),
    mensagem: j['mensagem'] as String,
    itens: [for (final i in j['itens'] as List<dynamic>) ContaParaCobranca.fromJson(i as Map<String, dynamic>)],
  );
}

class CobrancaDoFiado {
  const CobrancaDoFiado({required this.clientes, required this.total, required this.lista});

  final int clientes;
  final double total;
  final List<ClienteParaCobranca> lista;

  factory CobrancaDoFiado.fromJson(Map<String, dynamic> j) => CobrancaDoFiado(
    clientes: (j['clientes'] as num).toInt(),
    total: (j['total'] as num).toDouble(),
    lista: [for (final c in j['lista'] as List<dynamic>) ClienteParaCobranca.fromJson(c as Map<String, dynamic>)],
  );
}
