import 'fiscal.dart';
import 'produto.dart';

double _n(Object? v) => (v as num).toDouble();
DateTime _dia(Object? v) => DateTime.parse(v as String);
List<T> _lista<T>(Object? v, T Function(Map<String, dynamic>) ler) =>
    (v as List<dynamic>? ?? []).map((e) => ler(e as Map<String, dynamic>)).toList();

// ------------------------------------------------------------------- painel

class ResumoDoPainel {
  const ResumoDoPainel({
    required this.hoje,
    this.vendas,
    required this.estoque,
    this.abaixoDoMinimo = const [],
    this.vencendo = const [],
  });

  final DateTime hoje;

  /// Null para o Operador: ele vê os alertas, não o faturamento.
  final VendasDoPainel? vendas;
  final EstoqueDoPainel estoque;
  final List<AlertaDeMinimo> abaixoDoMinimo;
  final List<AlertaDeValidade> vencendo;

  factory ResumoDoPainel.fromJson(Map<String, dynamic> j) => ResumoDoPainel(
    hoje: _dia(j['hoje']),
    vendas: j['vendas'] == null ? null : VendasDoPainel.fromJson(j['vendas'] as Map<String, dynamic>),
    estoque: EstoqueDoPainel.fromJson(j['estoque'] as Map<String, dynamic>),
    abaixoDoMinimo: _lista(j['abaixoDoMinimo'], AlertaDeMinimo.fromJson),
    vencendo: _lista(j['vencendo'], AlertaDeValidade.fromJson),
  );
}

class VendasDoPainel {
  const VendasDoPainel({
    required this.faturamentoHoje,
    required this.vendasHoje,
    required this.faturamentoMes,
    required this.vendasMes,
    required this.ticketMedioMes,
    required this.faturamentoMesAnteriorAteHoje,
    this.variacaoPercentual,
    this.ultimosDias = const [],
    this.maisVendidosMes = const [],
    this.vendasSemCupomMes = 0,
    this.temValorEstimado = false,
  });

  final double faturamentoHoje;
  final int vendasHoje;
  final double faturamentoMes;
  final int vendasMes;
  final double ticketMedioMes;
  final double faturamentoMesAnteriorAteHoje;
  final double? variacaoPercentual;
  final List<FaturamentoDoDia> ultimosDias;
  final List<ProdutoVendido> maisVendidosMes;
  final int vendasSemCupomMes;
  final bool temValorEstimado;

  factory VendasDoPainel.fromJson(Map<String, dynamic> j) => VendasDoPainel(
    faturamentoHoje: _n(j['faturamentoHoje']),
    vendasHoje: j['vendasHoje'] as int,
    faturamentoMes: _n(j['faturamentoMes']),
    vendasMes: j['vendasMes'] as int,
    ticketMedioMes: _n(j['ticketMedioMes']),
    faturamentoMesAnteriorAteHoje: _n(j['faturamentoMesAnteriorAteHoje']),
    variacaoPercentual: (j['variacaoPercentual'] as num?)?.toDouble(),
    ultimosDias: _lista(j['ultimosDias'], FaturamentoDoDia.fromJson),
    maisVendidosMes: _lista(j['maisVendidosMes'], ProdutoVendido.fromJson),
    vendasSemCupomMes: j['vendasSemCupomMes'] as int? ?? 0,
    temValorEstimado: j['temValorEstimado'] as bool? ?? false,
  );
}

class FaturamentoDoDia {
  const FaturamentoDoDia(this.dia, this.faturamento);

  final DateTime dia;
  final double faturamento;

  factory FaturamentoDoDia.fromJson(Map<String, dynamic> j) =>
      FaturamentoDoDia(_dia(j['dia']), _n(j['faturamento']));
}

class ProdutoVendido {
  const ProdutoVendido({
    required this.produtoId,
    required this.codigo,
    required this.nome,
    required this.unidade,
    required this.quantidade,
    required this.faturamento,
  });

  final String produtoId;
  final int codigo;
  final String nome;
  final Unidade unidade;
  final double quantidade;
  final double faturamento;

  factory ProdutoVendido.fromJson(Map<String, dynamic> j) => ProdutoVendido(
    produtoId: j['produtoId'] as String,
    codigo: j['codigo'] as int,
    nome: j['nome'] as String,
    unidade: deApi(Unidade.values, j['unidade']) ?? Unidade.un,
    quantidade: _n(j['quantidade']),
    faturamento: _n(j['faturamento']),
  );
}

class EstoqueDoPainel {
  const EstoqueDoPainel({
    this.valorEmEstoque,
    required this.produtosAtivos,
    required this.abaixoDoMinimo,
    required this.zerados,
    required this.comLoteVencendo,
    required this.comLoteVencido,
  });

  /// null para o Operador (é o custo da mercadoria).
  final double? valorEmEstoque;
  final int produtosAtivos;
  final int abaixoDoMinimo;
  final int zerados;
  final int comLoteVencendo;
  final int comLoteVencido;

  factory EstoqueDoPainel.fromJson(Map<String, dynamic> j) => EstoqueDoPainel(
    valorEmEstoque: (j['valorEmEstoque'] as num?)?.toDouble(),
    produtosAtivos: j['produtosAtivos'] as int,
    abaixoDoMinimo: j['abaixoDoMinimo'] as int,
    zerados: j['zerados'] as int,
    comLoteVencendo: j['comLoteVencendo'] as int,
    comLoteVencido: j['comLoteVencido'] as int,
  );
}

class AlertaDeMinimo {
  const AlertaDeMinimo({
    required this.produtoId,
    required this.codigo,
    required this.nome,
    required this.unidade,
    required this.saldo,
    required this.estoqueMinimo,
    required this.zerado,
  });

  final String produtoId;
  final int codigo;
  final String nome;
  final Unidade unidade;
  final double saldo;
  final double estoqueMinimo;
  final bool zerado;

  factory AlertaDeMinimo.fromJson(Map<String, dynamic> j) => AlertaDeMinimo(
    produtoId: j['produtoId'] as String,
    codigo: j['codigo'] as int,
    nome: j['nome'] as String,
    unidade: deApi(Unidade.values, j['unidade']) ?? Unidade.un,
    saldo: _n(j['saldo']),
    estoqueMinimo: _n(j['estoqueMinimo']),
    zerado: j['zerado'] as bool? ?? false,
  );
}

class AlertaDeValidade {
  const AlertaDeValidade({
    required this.produtoId,
    required this.codigo,
    required this.nome,
    required this.validade,
    required this.diasParaVencer,
    required this.lotes,
  });

  final String produtoId;
  final int codigo;
  final String nome;
  final DateTime validade;
  final int diasParaVencer;
  final int lotes;

  factory AlertaDeValidade.fromJson(Map<String, dynamic> j) => AlertaDeValidade(
    produtoId: j['produtoId'] as String,
    codigo: j['codigo'] as int,
    nome: j['nome'] as String,
    validade: _dia(j['validade']),
    diasParaVencer: j['diasParaVencer'] as int,
    lotes: j['lotes'] as int? ?? 1,
  );
}

// ------------------------------------------------------------ relatório de vendas

enum ClasseAbc { a, b, c }

class RelatorioDeVendas {
  const RelatorioDeVendas({
    required this.de,
    required this.ate,
    required this.faturamento,
    required this.vendas,
    required this.ticketMedio,
    required this.lucroBrutoEstimado,
    this.porMes = const [],
    this.produtos = const [],
    this.vendasSemCupom = 0,
    this.temValorEstimado = false,
  });

  final DateTime de;
  final DateTime ate;
  final double faturamento;
  final int vendas;
  final double ticketMedio;
  final double lucroBrutoEstimado;
  final List<VendasDoMes> porMes;
  final List<ProdutoNaCurva> produtos;
  final int vendasSemCupom;
  final bool temValorEstimado;

  factory RelatorioDeVendas.fromJson(Map<String, dynamic> j) => RelatorioDeVendas(
    de: _dia(j['de']),
    ate: _dia(j['ate']),
    faturamento: _n(j['faturamento']),
    vendas: j['vendas'] as int,
    ticketMedio: _n(j['ticketMedio']),
    lucroBrutoEstimado: _n(j['lucroBrutoEstimado']),
    porMes: _lista(j['porMes'], VendasDoMes.fromJson),
    produtos: _lista(j['produtos'], ProdutoNaCurva.fromJson),
    vendasSemCupom: j['vendasSemCupom'] as int? ?? 0,
    temValorEstimado: j['temValorEstimado'] as bool? ?? false,
  );
}

class VendasDoMes {
  const VendasDoMes(this.mes, this.faturamento, this.vendas);

  final DateTime mes;
  final double faturamento;
  final int vendas;

  factory VendasDoMes.fromJson(Map<String, dynamic> j) =>
      VendasDoMes(_dia(j['mes']), _n(j['faturamento']), j['vendas'] as int);
}

class ProdutoNaCurva {
  const ProdutoNaCurva({
    required this.produtoId,
    required this.codigo,
    required this.nome,
    required this.unidade,
    required this.quantidade,
    required this.faturamento,
    required this.participacaoPercentual,
    required this.acumuladoPercentual,
    required this.classe,
    required this.lucroBrutoEstimado,
  });

  final String produtoId;
  final int codigo;
  final String nome;
  final Unidade unidade;
  final double quantidade;
  final double faturamento;
  final double participacaoPercentual;
  final double acumuladoPercentual;
  final ClasseAbc classe;
  final double lucroBrutoEstimado;

  factory ProdutoNaCurva.fromJson(Map<String, dynamic> j) => ProdutoNaCurva(
    produtoId: j['produtoId'] as String,
    codigo: j['codigo'] as int,
    nome: j['nome'] as String,
    unidade: deApi(Unidade.values, j['unidade']) ?? Unidade.un,
    quantidade: _n(j['quantidade']),
    faturamento: _n(j['faturamento']),
    participacaoPercentual: _n(j['participacaoPercentual']),
    acumuladoPercentual: _n(j['acumuladoPercentual']),
    classe: switch (j['classe']) {
      'A' => ClasseAbc.a,
      'B' => ClasseAbc.b,
      _ => ClasseAbc.c,
    },
    lucroBrutoEstimado: _n(j['lucroBrutoEstimado']),
  );
}

// ------------------------------------------------------------------- margens

class MargemDoProduto {
  const MargemDoProduto({
    required this.produtoId,
    required this.codigo,
    required this.nome,
    this.categoria,
    required this.precoCusto,
    required this.precoVenda,
    required this.lucroBruto,
    required this.margemBrutaPercentual,
    required this.lucroLiquido,
    required this.margemLiquidaPercentual,
    this.precoMinimo,
    required this.situacao,
  });

  final String produtoId;
  final int codigo;
  final String nome;
  final String? categoria;
  final double precoCusto;
  final double precoVenda;
  final double lucroBruto;
  final double margemBrutaPercentual;
  final double lucroLiquido;
  final double margemLiquidaPercentual;
  final double? precoMinimo;

  /// "Lucro", "Empate", "PrejuizoNasDespesas" ou "PrejuizoNaCompra".
  final String situacao;

  bool get temPrejuizo => situacao.startsWith('Prejuizo');

  factory MargemDoProduto.fromJson(Map<String, dynamic> j) => MargemDoProduto(
    produtoId: j['produtoId'] as String,
    codigo: j['codigo'] as int,
    nome: j['nome'] as String,
    categoria: j['categoria'] as String?,
    precoCusto: _n(j['precoCusto']),
    precoVenda: _n(j['precoVenda']),
    lucroBruto: _n(j['lucroBruto']),
    margemBrutaPercentual: _n(j['margemBrutaPercentual']),
    lucroLiquido: _n(j['lucroLiquido']),
    margemLiquidaPercentual: _n(j['margemLiquidaPercentual']),
    precoMinimo: (j['precoMinimo'] as num?)?.toDouble(),
    situacao: j['situacao'] as String? ?? 'Lucro',
  );
}

// ------------------------------------------------------------------ projeção

class ProjecaoDoProduto {
  const ProjecaoDoProduto({
    required this.produtoId,
    required this.codigo,
    required this.nome,
    required this.unidade,
    required this.mes,
    required this.quantidadeMes1,
    required this.quantidadeMes2,
    required this.quantidadeMes3,
    required this.projecao,
    required this.saldo,
    required this.estoqueMinimo,
    required this.sugestaoDeCompra,
    this.diasDeCobertura,
  });

  final String produtoId;
  final int codigo;
  final String nome;
  final Unidade unidade;
  final DateTime mes;
  final double quantidadeMes1;
  final double quantidadeMes2;
  final double quantidadeMes3;
  final double projecao;
  final double saldo;
  final double estoqueMinimo;
  final double sugestaoDeCompra;
  final int? diasDeCobertura;

  factory ProjecaoDoProduto.fromJson(Map<String, dynamic> j) => ProjecaoDoProduto(
    produtoId: j['produtoId'] as String,
    codigo: j['codigo'] as int,
    nome: j['nome'] as String,
    unidade: deApi(Unidade.values, j['unidade']) ?? Unidade.un,
    mes: _dia(j['mes']),
    quantidadeMes1: _n(j['quantidadeMes1']),
    quantidadeMes2: _n(j['quantidadeMes2']),
    quantidadeMes3: _n(j['quantidadeMes3']),
    projecao: _n(j['projecao']),
    saldo: _n(j['saldo']),
    estoqueMinimo: _n(j['estoqueMinimo']),
    sugestaoDeCompra: _n(j['sugestaoDeCompra']),
    diasDeCobertura: j['diasDeCobertura'] as int?,
  );
}

const _meses = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];

/// 2026-08-01 vira "ago/26".
String mesCurto(DateTime d) => '${_meses[d.month - 1]}/${(d.year % 100).toString().padLeft(2, '0')}';

/// 12.345 vira "12,3%".
String percentual(double v, {int casas = 1}) => '${numeroBr(v, casas: casas)}%';
