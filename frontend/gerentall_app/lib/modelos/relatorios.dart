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

// ------------------------------------------------------- validade (anti-desperdício)

/// O que fazer com o lote: dar baixa (vencido), liquidar no mínimo, promoção ou acompanhar.
enum AcaoDeValidade {
  darBaixa('DarBaixa', 'Dar baixa'),
  liquidarNoMinimo('LiquidarNoMinimo', 'Liquidar no mínimo'),
  promocao('Promocao', 'Promoção'),
  acompanhar('Acompanhar', 'Acompanhar');

  const AcaoDeValidade(this.api, this.rotulo);
  final String api;
  final String rotulo;

  static AcaoDeValidade deApi(Object? v) =>
      AcaoDeValidade.values.firstWhere((a) => a.api == v, orElse: () => AcaoDeValidade.acompanhar);
}

class RelatorioDeValidade {
  const RelatorioDeValidade({required this.dias, required this.valorEmRisco, required this.valorVencido, this.lotes = const []});

  final int dias;
  final double valorEmRisco;
  final double valorVencido;
  final List<LoteParaPromocao> lotes;

  factory RelatorioDeValidade.fromJson(Map<String, dynamic> j) => RelatorioDeValidade(
    dias: j['dias'] as int,
    valorEmRisco: _n(j['valorEmRisco']),
    valorVencido: _n(j['valorVencido']),
    lotes: _lista(j['lotes'], LoteParaPromocao.fromJson),
  );
}

class LoteParaPromocao {
  const LoteParaPromocao({
    required this.loteId,
    required this.produtoId,
    required this.codigo,
    required this.nome,
    required this.unidade,
    this.lote,
    required this.validade,
    required this.diasParaVencer,
    required this.saldo,
    required this.custoUnitario,
    required this.valorEmRisco,
    required this.precoVenda,
    required this.precoMinimo,
    this.precoSugerido,
    this.descontoPercentual,
    required this.acao,
  });

  final String loteId;
  final String produtoId;
  final int codigo;
  final String nome;
  final Unidade unidade;
  final String? lote;
  final DateTime validade;
  final int diasParaVencer;
  final double saldo;
  final double custoUnitario;
  final double valorEmRisco;
  final double precoVenda;
  final double precoMinimo;
  final double? precoSugerido;
  final double? descontoPercentual;
  final AcaoDeValidade acao;

  factory LoteParaPromocao.fromJson(Map<String, dynamic> j) => LoteParaPromocao(
    loteId: j['loteId'] as String,
    produtoId: j['produtoId'] as String,
    codigo: j['codigo'] as int,
    nome: j['nome'] as String,
    unidade: deApi(Unidade.values, j['unidade']) ?? Unidade.un,
    lote: j['lote'] as String?,
    validade: _dia(j['validade']),
    diasParaVencer: j['diasParaVencer'] as int,
    saldo: _n(j['saldo']),
    custoUnitario: _n(j['custoUnitario']),
    valorEmRisco: _n(j['valorEmRisco']),
    precoVenda: _n(j['precoVenda']),
    precoMinimo: _n(j['precoMinimo']),
    precoSugerido: (j['precoSugerido'] as num?)?.toDouble(),
    descontoPercentual: (j['descontoPercentual'] as num?)?.toDouble(),
    acao: AcaoDeValidade.deApi(j['acao']),
  );
}

// ------------------------------------------------------------------ perdas

class RelatorioDePerdas {
  const RelatorioDePerdas({
    required this.de,
    required this.ate,
    required this.total,
    required this.vencimento,
    required this.avaria,
    required this.inventario,
    this.percentualDoFaturamento,
    this.porMes = const [],
    this.produtos = const [],
    this.temValorEstimado = false,
  });

  final DateTime de;
  final DateTime ate;
  final double total;
  final double vencimento;
  final double avaria;
  final double inventario;
  final double? percentualDoFaturamento;
  final List<PerdasDoMes> porMes;
  final List<ProdutoComPerda> produtos;
  final bool temValorEstimado;

  factory RelatorioDePerdas.fromJson(Map<String, dynamic> j) => RelatorioDePerdas(
    de: _dia(j['de']),
    ate: _dia(j['ate']),
    total: _n(j['total']),
    vencimento: _n(j['vencimento']),
    avaria: _n(j['avaria']),
    inventario: _n(j['inventario']),
    percentualDoFaturamento: (j['percentualDoFaturamento'] as num?)?.toDouble(),
    porMes: _lista(j['porMes'], PerdasDoMes.fromJson),
    produtos: _lista(j['produtos'], ProdutoComPerda.fromJson),
    temValorEstimado: j['temValorEstimado'] as bool? ?? false,
  );
}

class PerdasDoMes {
  const PerdasDoMes(this.mes, this.vencimento, this.avaria, this.inventario, this.total);

  final DateTime mes;
  final double vencimento;
  final double avaria;
  final double inventario;
  final double total;

  factory PerdasDoMes.fromJson(Map<String, dynamic> j) => PerdasDoMes(
      _dia(j['mes']), _n(j['vencimento']), _n(j['avaria']), _n(j['inventario']), _n(j['total']));
}

class ProdutoComPerda {
  const ProdutoComPerda({
    required this.produtoId,
    required this.codigo,
    required this.nome,
    required this.unidade,
    required this.quantidade,
    required this.valor,
    required this.ocorrencias,
  });

  final String produtoId;
  final int codigo;
  final String nome;
  final Unidade unidade;
  final double quantidade;
  final double valor;
  final int ocorrencias;

  factory ProdutoComPerda.fromJson(Map<String, dynamic> j) => ProdutoComPerda(
    produtoId: j['produtoId'] as String,
    codigo: j['codigo'] as int,
    nome: j['nome'] as String,
    unidade: deApi(Unidade.values, j['unidade']) ?? Unidade.un,
    quantidade: _n(j['quantidade']),
    valor: _n(j['valor']),
    ocorrencias: j['ocorrencias'] as int? ?? 1,
  );
}

// ---------------------------------------------------------- alerta de margem

class AlertaDeMargem {
  const AlertaDeMargem({
    required this.produtoId,
    required this.codigo,
    required this.nome,
    required this.custoAnterior,
    required this.custoAtual,
    required this.variacaoPercentual,
    required this.precoVenda,
    required this.margemAntesPercentual,
    required this.margemAgoraPercentual,
    this.precoSugerido,
    required this.situacao,
  });

  final String produtoId;
  final int codigo;
  final String nome;
  final double custoAnterior;
  final double custoAtual;
  final double variacaoPercentual;
  final double precoVenda;
  final double margemAntesPercentual;
  final double margemAgoraPercentual;
  final double? precoSugerido;
  final String situacao;

  /// "Custo do Arroz 5kg subiu 20%: a margem caiu de 18,3% para 5%."
  String get frase => 'Custo subiu ${percentual(variacaoPercentual)} '
      '(${dinheiro(custoAnterior)} → ${dinheiro(custoAtual)}): a margem caiu de '
      '${percentual(margemAntesPercentual)} para ${percentual(margemAgoraPercentual)}.';

  factory AlertaDeMargem.fromJson(Map<String, dynamic> j) => AlertaDeMargem(
    produtoId: j['produtoId'] as String,
    codigo: j['codigo'] as int,
    nome: j['nome'] as String,
    custoAnterior: _n(j['custoAnterior']),
    custoAtual: _n(j['custoAtual']),
    variacaoPercentual: _n(j['variacaoPercentual']),
    precoVenda: _n(j['precoVenda']),
    margemAntesPercentual: _n(j['margemAntesPercentual']),
    margemAgoraPercentual: _n(j['margemAgoraPercentual']),
    precoSugerido: (j['precoSugerido'] as num?)?.toDouble(),
    situacao: j['situacao'] as String? ?? 'Lucro',
  );
}

// ---------------------------------------------------- comparar fornecedores

class ComparacaoDeFornecedores {
  const ComparacaoDeFornecedores({
    required this.produtoId,
    required this.codigo,
    required this.nome,
    required this.unidade,
    required this.fornecedorDaUltimaCompra,
    required this.ultimoCusto,
    required this.melhorFornecedor,
    required this.melhorCusto,
    required this.economiaPercentual,
    this.fornecedores = const [],
  });

  final String produtoId;
  final int codigo;
  final String nome;
  final Unidade unidade;
  final String fornecedorDaUltimaCompra;
  final double ultimoCusto;
  final String melhorFornecedor;
  final double melhorCusto;
  final double economiaPercentual;
  final List<FornecedorDoProduto> fornecedores;

  factory ComparacaoDeFornecedores.fromJson(Map<String, dynamic> j) => ComparacaoDeFornecedores(
    produtoId: j['produtoId'] as String,
    codigo: j['codigo'] as int,
    nome: j['nome'] as String,
    unidade: deApi(Unidade.values, j['unidade']) ?? Unidade.un,
    fornecedorDaUltimaCompra: j['fornecedorDaUltimaCompra'] as String,
    ultimoCusto: _n(j['ultimoCusto']),
    melhorFornecedor: j['melhorFornecedor'] as String,
    melhorCusto: _n(j['melhorCusto']),
    economiaPercentual: _n(j['economiaPercentual']),
    fornecedores: _lista(j['fornecedores'], FornecedorDoProduto.fromJson),
  );
}

class FornecedorDoProduto {
  const FornecedorDoProduto({
    required this.fornecedorId,
    required this.nome,
    required this.ultimoCusto,
    required this.ultimaCompra,
    required this.menorCusto,
    required this.maiorCusto,
    required this.custoMedio,
    required this.compras,
    this.historico = const [],
  });

  final String fornecedorId;
  final String nome;
  final double ultimoCusto;
  final DateTime ultimaCompra;
  final double menorCusto;
  final double maiorCusto;
  final double custoMedio;
  final int compras;
  final List<CompraDoProduto> historico;

  factory FornecedorDoProduto.fromJson(Map<String, dynamic> j) => FornecedorDoProduto(
    fornecedorId: j['fornecedorId'] as String,
    nome: j['nome'] as String,
    ultimoCusto: _n(j['ultimoCusto']),
    ultimaCompra: _dia(j['ultimaCompra']),
    menorCusto: _n(j['menorCusto']),
    maiorCusto: _n(j['maiorCusto']),
    custoMedio: _n(j['custoMedio']),
    compras: j['compras'] as int,
    historico: _lista(j['historico'], CompraDoProduto.fromJson),
  );
}

class CompraDoProduto {
  const CompraDoProduto(this.data, this.custo, this.quantidade);

  final DateTime data;
  final double custo;
  final double quantidade;

  factory CompraDoProduto.fromJson(Map<String, dynamic> j) =>
      CompraDoProduto(_dia(j['data']), _n(j['custo']), _n(j['quantidade']));
}
