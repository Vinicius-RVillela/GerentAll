import 'fiscal.dart';

/// Quais contas a receber a lista mostra.
enum FiltroDeContaAReceber implements ValorDaApi {
  emAberto('EmAberto', 'Em aberto'),
  vencidas('Vencidas', 'Vencidas'),
  pagas('Pagas', 'Pagas'),
  todas('Todas', 'Todas');

  const FiltroDeContaAReceber(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

/// Como o cliente pagou o que devia.
enum FormaDeRecebimento implements ValorDaApi {
  dinheiro('Dinheiro', 'Dinheiro'),
  pix('Pix', 'Pix'),
  debito('Debito', 'Débito'),
  credito('Credito', 'Crédito');

  const FormaDeRecebimento(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

class Recebimento {
  const Recebimento({
    required this.id,
    required this.valorPrincipal,
    required this.multa,
    required this.juros,
    required this.desconto,
    required this.totalCobrado,
    required this.forma,
    required this.recebidoEm,
    required this.estornado,
    this.motivoDoEstorno,
  });

  final String id;
  final double valorPrincipal;
  final double multa;
  final double juros;
  final double desconto;
  final double totalCobrado;
  final FormaDeRecebimento forma;
  final DateTime recebidoEm;
  final bool estornado;
  final String? motivoDoEstorno;

  factory Recebimento.fromJson(Map<String, dynamic> j) => Recebimento(
    id: j['id'] as String,
    valorPrincipal: (j['valorPrincipal'] as num).toDouble(),
    multa: (j['multa'] as num).toDouble(),
    juros: (j['juros'] as num).toDouble(),
    desconto: (j['desconto'] as num).toDouble(),
    totalCobrado: (j['totalCobrado'] as num).toDouble(),
    forma: deApi(FormaDeRecebimento.values, j['forma']) ?? FormaDeRecebimento.dinheiro,
    recebidoEm: DateTime.parse(j['recebidoEm'] as String).toLocal(),
    estornado: j['estornado'] as bool? ?? false,
    motivoDoEstorno: j['motivoDoEstorno'] as String?,
  );
}

/// Uma conta a receber (fiado de uma venda ou lançamento manual).
class ContaAReceber {
  const ContaAReceber({
    required this.id,
    required this.numero,
    required this.clienteId,
    required this.cliente,
    required this.descricao,
    required this.valor,
    required this.abatido,
    required this.saldo,
    required this.vencimento,
    required this.situacao,
    required this.vencida,
    required this.diasDeAtraso,
    required this.recebimentos,
    this.devolvido = 0,
  });

  final String id;
  final int numero;
  final String clienteId;
  final String cliente;
  final String descricao;
  final double valor;
  final double abatido;
  final double saldo;
  final DateTime vencimento;

  /// Aberta, Parcial, Paga ou Cancelada.
  final String situacao;
  final bool vencida;
  final int diasDeAtraso;
  final List<Recebimento> recebimentos;

  /// O que devoluções de mercadoria tiraram da dívida.
  final double devolvido;

  bool get quitada => situacao == 'Paga' || situacao == 'Cancelada';

  factory ContaAReceber.fromJson(Map<String, dynamic> j) => ContaAReceber(
    id: j['id'] as String,
    numero: j['numero'] as int,
    clienteId: j['clienteId'] as String,
    cliente: j['cliente'] as String,
    descricao: j['descricao'] as String,
    valor: (j['valor'] as num).toDouble(),
    abatido: (j['abatido'] as num).toDouble(),
    saldo: (j['saldo'] as num).toDouble(),
    vencimento: DateTime.parse(j['vencimento'] as String),
    situacao: j['situacao'] as String,
    vencida: j['vencida'] as bool? ?? false,
    diasDeAtraso: j['diasDeAtraso'] as int? ?? 0,
    devolvido: (j['devolvido'] as num? ?? 0).toDouble(),
    recebimentos: [
      for (final r in (j['recebimentos'] as List<dynamic>? ?? [])) Recebimento.fromJson(r as Map<String, dynamic>),
    ],
  );
}

/// O que custaria receber um valor hoje (multa e juros incluídos).
class SimulacaoDeRecebimento {
  const SimulacaoDeRecebimento({
    required this.diasDeAtraso,
    required this.multa,
    required this.juros,
    required this.total,
  });

  final int diasDeAtraso;
  final double multa;
  final double juros;
  final double total;

  factory SimulacaoDeRecebimento.fromJson(Map<String, dynamic> j) => SimulacaoDeRecebimento(
    diasDeAtraso: j['diasDeAtraso'] as int,
    multa: (j['multa'] as num).toDouble(),
    juros: (j['juros'] as num).toDouble(),
    total: (j['total'] as num).toDouble(),
  );
}

class ResumoDeContasAReceber {
  const ResumoDeContasAReceber({
    required this.emAberto,
    required this.vencido,
    required this.contasVencidas,
    required this.clientesComFiado,
  });

  final double emAberto;
  final double vencido;
  final int contasVencidas;
  final int clientesComFiado;

  factory ResumoDeContasAReceber.fromJson(Map<String, dynamic> j) => ResumoDeContasAReceber(
    emAberto: (j['emAberto'] as num).toDouble(),
    vencido: (j['vencido'] as num).toDouble(),
    contasVencidas: j['contasVencidas'] as int,
    clientesComFiado: j['clientesComFiado'] as int,
  );
}
