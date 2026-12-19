import 'fiscal.dart';

/// Como o produto é vendido e contado (UN, KG, ROLO...). Não é um enum: a
/// empresa cria as suas (tela Unidades) e a API manda só a sigla. Uma sigla
/// que o app não conhece continua com a sigla dela; nunca vira UN, senão
/// salvar o produto trocaria a unidade sem ninguém ver.
class Unidade implements ValorDaApi {
  const Unidade(this.api, this.rotulo);

  @override
  final String api;
  @override
  final String rotulo;

  static const un = Unidade('UN', 'Unidade');
  static const kg = Unidade('KG', 'Quilo');
  static const l = Unidade('L', 'Litro');
  static const cx = Unidade('CX', 'Caixa');
  static const fd = Unidade('FD', 'Fardo');

  /// As do sistema que o app já conhece; a lista de verdade vem de
  /// `GET /api/unidades` (o formulário do produto a carrega).
  static const values = [un, kg, l, cx, fd];

  /// A unidade da sigla que a API mandou; sigla desconhecida fica como veio.
  factory Unidade.daApi(Object? sigla) =>
      daApiOuNula(sigla) ?? (sigla is String && sigla.isNotEmpty ? Unidade(sigla, sigla) : un);

  static Unidade? daApiOuNula(Object? sigla) {
    if (sigla is! String || sigla.isEmpty) return null;
    for (final u in values) {
      if (u.api == sigla) return u;
    }
    return Unidade(sigla, sigla);
  }

  @override
  bool operator ==(Object other) => other is Unidade && other.api == api;

  @override
  int get hashCode => api.hashCode;

  @override
  String toString() => api;
}

/// Produto tem estoque; serviço é vendido sem estoque (módulo Serviços).
enum TipoDeItem implements ValorDaApi {
  produto('Produto', 'Produto'),
  servico('Servico', 'Serviço');

  const TipoDeItem(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

class Categoria {
  const Categoria({required this.id, required this.nome, this.ativo = true});

  final String id;
  final String nome;
  final bool ativo;

  factory Categoria.fromJson(Map<String, dynamic> j) => Categoria(
    id: j['id'] as String,
    nome: j['nome'] as String,
    ativo: j['ativo'] as bool? ?? true,
  );
}

/// Origem da mercadoria (campo orig da nota), com os números da SEFAZ.
enum OrigemDaMercadoria implements ValorDaApi {
  nacional('Nacional', '0 · Nacional'),
  estrangeiraImportacaoDireta('EstrangeiraImportacaoDireta', '1 · Estrangeira, importação direta'),
  estrangeiraMercadoInterno('EstrangeiraMercadoInterno', '2 · Estrangeira, comprada no Brasil'),
  nacionalConteudoImportadoAcima40('NacionalConteudoImportadoAcima40', '3 · Nacional, mais de 40% importado'),
  nacionalProcessoBasico('NacionalProcessoBasico', '4 · Nacional, processo produtivo básico'),
  nacionalConteudoImportadoAte40('NacionalConteudoImportadoAte40', '5 · Nacional, até 40% importado'),
  estrangeiraImportacaoDiretaSemSimilar('EstrangeiraImportacaoDiretaSemSimilar', '6 · Estrangeira direta, sem similar'),
  estrangeiraMercadoInternoSemSimilar('EstrangeiraMercadoInternoSemSimilar', '7 · Estrangeira no Brasil, sem similar'),
  nacionalConteudoImportadoAcima70('NacionalConteudoImportadoAcima70', '8 · Nacional, mais de 70% importado');

  const OrigemDaMercadoria(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

enum TributacaoIcms implements ValorDaApi {
  tributado('Tributado', 'Tributado (venda normal)'),
  substituicaoTributaria('SubstituicaoTributaria', 'Substituição tributária (ICMS já pago)'),
  isento('Isento', 'Isento ou não tributado');

  const TributacaoIcms(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

enum TributacaoPisCofins implements ValorDaApi {
  normal('Normal', 'Normal'),
  monofasico('Monofasico', 'Monofásico (bebidas, cosméticos...)'),
  aliquotaZero('AliquotaZero', 'Alíquota zero ou isento');

  const TributacaoPisCofins(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

/// NCM, CEST, origem e tributação do produto: o que a NFC-e precisa.
/// cfop, situacaoIcms, situacaoPisCofins e pendencias vêm calculados pela API.
class FiscalDoProduto {
  const FiscalDoProduto({
    this.ncm,
    this.cest,
    this.origem = OrigemDaMercadoria.nacional,
    this.icms = TributacaoIcms.tributado,
    this.aliquotaIcms,
    this.pisCofins = TributacaoPisCofins.normal,
    this.cfop,
    this.situacaoIcms,
    this.situacaoPisCofins,
    this.pendencias = const [],
  });

  final String? ncm;
  final String? cest;
  final OrigemDaMercadoria origem;
  final TributacaoIcms icms;
  final double? aliquotaIcms;
  final TributacaoPisCofins pisCofins;
  final String? cfop;

  /// "CSOSN 102" (Simples e MEI) ou "CST 00" (outros regimes).
  final String? situacaoIcms;
  final String? situacaoPisCofins;

  /// O que falta para o produto sair numa NFC-e. Vazio = completo.
  final List<String> pendencias;

  factory FiscalDoProduto.fromJson(Map<String, dynamic> j) => FiscalDoProduto(
    ncm: j['ncm'] as String?,
    cest: j['cest'] as String?,
    origem: deApi(OrigemDaMercadoria.values, j['origem']) ?? OrigemDaMercadoria.nacional,
    icms: deApi(TributacaoIcms.values, j['icms']) ?? TributacaoIcms.tributado,
    aliquotaIcms: (j['aliquotaIcms'] as num?)?.toDouble(),
    pisCofins: deApi(TributacaoPisCofins.values, j['pisCofins']) ?? TributacaoPisCofins.normal,
    cfop: j['cfop'] as String?,
    situacaoIcms: j['situacaoIcms'] as String?,
    situacaoPisCofins: j['situacaoPisCofins'] as String?,
    pendencias: [for (final p in (j['pendencias'] as List<dynamic>? ?? const [])) p as String],
  );

  Map<String, Object?> toJson() => {
    'ncm': ncm,
    'cest': cest,
    'origem': origem.api,
    'icms': icms.api,
    'aliquotaIcms': aliquotaIcms,
    'pisCofins': pisCofins.api,
  };
}

/// Os códigos da NFC-e pelo regime da loja, como a API calcula
/// (FiscalDoProduto.Codigos do C#). Sem o regime, null.
({String cfop, String icms, String pisCofins})? codigosDaNfce(
    TributacaoIcms icms, TributacaoPisCofins pisCofins, RegimeTributario? regime) {
  if (regime == null) return null;
  final simples = regime == RegimeTributario.simplesNacional || regime == RegimeTributario.mei;
  return (
    cfop: icms == TributacaoIcms.substituicaoTributaria ? '5405' : '5102',
    icms: switch (icms) {
      TributacaoIcms.substituicaoTributaria => simples ? 'CSOSN 500' : 'CST 60',
      TributacaoIcms.isento => simples ? 'CSOSN 400' : 'CST 40',
      TributacaoIcms.tributado => simples ? 'CSOSN 102' : 'CST 00',
    },
    pisCofins: switch (pisCofins) {
      TributacaoPisCofins.monofasico => '04',
      TributacaoPisCofins.aliquotaZero => '06',
      TributacaoPisCofins.normal => simples ? '49' : '01',
    },
  );
}

/// "10063021" vira "1006.30.21".
String ncmFormatado(String ncm) =>
    ncm.length == 8 ? '${ncm.substring(0, 4)}.${ncm.substring(4, 6)}.${ncm.substring(6)}' : ncm;

/// "0300700" vira "03.007.00".
String cestFormatado(String cest) =>
    cest.length == 7 ? '${cest.substring(0, 2)}.${cest.substring(2, 5)}.${cest.substring(5)}' : cest;

/// Um produto, do jeito que a API devolve (o ProdutoDto do C#).
class Produto {
  const Produto({
    required this.id,
    required this.codigo,
    required this.nome,
    this.descricao,
    this.codigoBarras,
    required this.unidade,
    this.categoriaId,
    this.categoriaNome,
    this.fornecedorId,
    this.fornecedorCodigo,
    this.fornecedorNome,
    required this.precoCusto,
    required this.precoVenda,
    required this.margemPercentual,
    this.markupPercentual,
    this.perdaPercentual = 0,
    required this.estoqueMinimo,
    required this.ativo,
    this.preco,
    this.fiscal = const FiscalDoProduto(),
    this.tipo = TipoDeItem.produto,
  });

  final String id;

  /// Código interno (1, 2, 3...), o que as pessoas usam.
  final int codigo;
  final String nome;
  final String? descricao;
  final String? codigoBarras;
  final Unidade unidade;
  final String? categoriaId;
  final String? categoriaNome;
  final String? fornecedorId;
  final int? fornecedorCodigo;
  final String? fornecedorNome;
  final double precoCusto;
  final double precoVenda;
  /// Margem bruta, sobre o preço de venda.
  final double margemPercentual;

  /// Markup, sobre o custo. Null quando o custo é zero.
  final double? markupPercentual;
  final double perdaPercentual;
  final double estoqueMinimo;
  final bool ativo;

  /// A conta completa feita pela API, com as despesas da loja.
  final ContaDoPreco? preco;

  final FiscalDoProduto fiscal;

  /// Serviço não tem estoque, lote nem validade.
  final TipoDeItem tipo;

  bool get ehServico => tipo == TipoDeItem.servico;

  factory Produto.fromJson(Map<String, dynamic> j) => Produto(
    id: j['id'] as String,
    codigo: j['codigo'] as int,
    nome: j['nome'] as String,
    descricao: j['descricao'] as String?,
    codigoBarras: j['codigoBarras'] as String?,
    unidade: Unidade.daApi(j['unidade']),
    categoriaId: j['categoriaId'] as String?,
    categoriaNome: j['categoriaNome'] as String?,
    fornecedorId: j['fornecedorId'] as String?,
    fornecedorCodigo: j['fornecedorCodigo'] as int?,
    fornecedorNome: j['fornecedorNome'] as String?,
    // Custo e margem vêm null para o Operador: a tela dele nem mostra essas colunas.
    precoCusto: (j['precoCusto'] as num?)?.toDouble() ?? 0,
    precoVenda: (j['precoVenda'] as num).toDouble(),
    margemPercentual: (j['margemPercentual'] as num?)?.toDouble() ?? 0,
    markupPercentual: (j['markupPercentual'] as num?)?.toDouble(),
    perdaPercentual: (j['perdaPercentual'] as num?)?.toDouble() ?? 0,
    estoqueMinimo: (j['estoqueMinimo'] as num).toDouble(),
    ativo: j['ativo'] as bool,
    preco: j['preco'] == null ? null : ContaDoPreco.fromJson(j['preco'] as Map<String, dynamic>),
    fiscal: j['fiscal'] == null
        ? const FiscalDoProduto()
        : FiscalDoProduto.fromJson(j['fiscal'] as Map<String, dynamic>),
    tipo: deApi(TipoDeItem.values, j['tipo']) ?? TipoDeItem.produto,
  );
}

enum SituacaoDoPreco { lucro, empate, prejuizoNasDespesas, prejuizoNaCompra }

/// Imposto, taxa de cartão e despesas fixas da loja, em % da venda.
class DespesasDaVenda {
  const DespesasDaVenda({this.imposto = 0, this.taxaCartao = 0, this.fixas = 0});

  DespesasDaVenda.da(Loja? loja)
      : imposto = loja?.impostoVendaPercentual ?? 0,
        taxaCartao = loja?.taxaCartaoPercentual ?? 0,
        fixas = loja?.despesasFixasPercentual ?? 0;

  final double imposto;
  final double taxaCartao;
  final double fixas;

  double get total => imposto + taxaCartao + fixas;
  bool get informadas => total > 0;
}

/// A conta de um preço de venda, por unidade. É a mesma do CalculoDePreco
/// do C#: os testes dos dois lados usam os mesmos números.
class ContaDoPreco {
  const ContaDoPreco({
    required this.custoComPerda,
    required this.valorPerda,
    required this.lucroBruto,
    required this.margemBrutaPercentual,
    required this.markupPercentual,
    required this.valorImposto,
    required this.valorTaxaCartao,
    required this.valorDespesasFixas,
    required this.lucroLiquido,
    required this.margemLiquidaPercentual,
    required this.precoMinimo,
    required this.situacao,
  });

  final double custoComPerda;
  final double valorPerda;
  final double lucroBruto;
  final double margemBrutaPercentual;
  final double? markupPercentual;
  final double valorImposto;
  final double valorTaxaCartao;
  final double valorDespesasFixas;
  final double lucroLiquido;
  final double margemLiquidaPercentual;
  final double? precoMinimo;
  final SituacaoDoPreco situacao;

  /// Perda: se 5% estraga, cada unidade vendida carrega custo ÷ 0,95.
  /// Preço mínimo pelo markup divisor: custo efetivo ÷ (1 − despesas).
  factory ContaDoPreco.calcular({
    required double custo,
    required double venda,
    double perdaPercentual = 0,
    DespesasDaVenda despesas = const DespesasDaVenda(),
  }) {
    final custoEfetivo = custo / (1 - perdaPercentual / 100);
    final liquido = venda - custoEfetivo - venda * despesas.total / 100;
    final divisor = 1 - despesas.total / 100;
    final lucroLiquido = _dinheiro(liquido);
    return ContaDoPreco(
      custoComPerda: _dinheiro(custoEfetivo),
      valorPerda: _dinheiro(custoEfetivo - custo),
      lucroBruto: _dinheiro(venda - custo),
      margemBrutaPercentual: venda == 0 ? 0 : _dinheiro((venda - custo) / venda * 100),
      markupPercentual: custo == 0 ? null : _dinheiro((venda - custo) / custo * 100),
      valorImposto: _dinheiro(venda * despesas.imposto / 100),
      valorTaxaCartao: _dinheiro(venda * despesas.taxaCartao / 100),
      valorDespesasFixas: _dinheiro(venda * despesas.fixas / 100),
      lucroLiquido: lucroLiquido,
      margemLiquidaPercentual: venda == 0 ? 0 : _dinheiro(liquido / venda * 100),
      precoMinimo: divisor <= 0 ? null : _dinheiro(custoEfetivo / divisor),
      situacao: venda < custo
          ? SituacaoDoPreco.prejuizoNaCompra
          : lucroLiquido > 0
          ? SituacaoDoPreco.lucro
          : lucroLiquido == 0
          ? SituacaoDoPreco.empate
          : SituacaoDoPreco.prejuizoNasDespesas,
    );
  }

  /// Preço para sobrar a margem líquida pedida; null se não houver.
  static double? precoSugerido({
    required double custo,
    required double margemLiquidaPercentual,
    double perdaPercentual = 0,
    DespesasDaVenda despesas = const DespesasDaVenda(),
  }) {
    final divisor = 1 - (despesas.total + margemLiquidaPercentual) / 100;
    if (divisor <= 0) return null;
    return _dinheiro(custo / (1 - perdaPercentual / 100) / divisor);
  }

  factory ContaDoPreco.fromJson(Map<String, dynamic> j) {
    double n(String c) => (j[c] as num).toDouble();
    return ContaDoPreco(
      custoComPerda: n('custoComPerda'),
      valorPerda: n('valorPerda'),
      lucroBruto: n('lucroBruto'),
      margemBrutaPercentual: n('margemBrutaPercentual'),
      markupPercentual: (j['markupPercentual'] as num?)?.toDouble(),
      valorImposto: n('valorImposto'),
      valorTaxaCartao: n('valorTaxaCartao'),
      valorDespesasFixas: n('valorDespesasFixas'),
      lucroLiquido: n('lucroLiquido'),
      margemLiquidaPercentual: n('margemLiquidaPercentual'),
      precoMinimo: (j['precoMinimo'] as num?)?.toDouble(),
      situacao: switch (j['situacao']) {
        'Empate' => SituacaoDoPreco.empate,
        'PrejuizoNasDespesas' => SituacaoDoPreco.prejuizoNasDespesas,
        'PrejuizoNaCompra' => SituacaoDoPreco.prejuizoNaCompra,
        _ => SituacaoDoPreco.lucro,
      },
    );
  }
}

// Arredonda em centavos como o C# (MidpointRounding.AwayFromZero).
double _dinheiro(double v) {
  final centavos = (v.abs() * 100 + 1e-9).round() / 100;
  return v < 0 ? -centavos : centavos;
}

/// 1234.5 vira "R$ 1.234,50".
String dinheiro(double valor) {
  final partes = valor.toStringAsFixed(2).split('.');
  final inteiro = partes[0].replaceFirst('-', '');
  final milhar = StringBuffer();
  for (var i = 0; i < inteiro.length; i++) {
    if (i > 0 && (inteiro.length - i) % 3 == 0) milhar.write('.');
    milhar.write(inteiro[i]);
  }
  return '${valor < 0 ? '-' : ''}R\$ $milhar,${partes[1]}';
}

/// 12.5 vira "12,5"; 10.0 vira "10".
String numeroBr(double valor, {int casas = 2, bool fixo = false, int casasMinimas = 0}) {
  var texto = valor.toStringAsFixed(casas);
  // fixo: dinheiro ("6,50"), sem cortar os zeros dos centavos.
  if (!fixo && texto.contains('.')) texto = texto.replaceFirst(RegExp(r'\.?0+$'), '');
  // casasMinimas: preço com até 4 casas, mas nunca menos que os centavos ("6,50", "6,1234").
  if (casasMinimas > 0) {
    final ponto = texto.indexOf('.');
    final atuais = ponto < 0 ? 0 : texto.length - ponto - 1;
    if (atuais < casasMinimas) texto = (ponto < 0 ? '$texto.' : texto) + '0' * (casasMinimas - atuais);
  }
  return texto.replaceAll('.', ',');
}

/// Lê "1.234,50", "1234,5" ou "1234.5". Devolve null se não for número.
double? lerNumeroBr(String texto) {
  var t = texto.trim().replaceAll('R\$', '').replaceAll(' ', '');
  if (t.isEmpty) return null;
  if (t.contains(',')) t = t.replaceAll('.', '').replaceAll(',', '.');
  return double.tryParse(t);
}

/// Código com zeros à esquerda, como fica na etiqueta: 7 vira "00007".
String codigoInterno(int codigo) => codigo.toString().padLeft(5, '0');

/// Uma mudança do produto: o que era, o que ficou, quem mudou e quando.
class AlteracaoDoProduto {
  const AlteracaoDoProduto({required this.campo, this.de, this.para, this.usuario, required this.alteradoEm});

  final String campo;
  final String? de;
  final String? para;
  final String? usuario;
  final DateTime alteradoEm;

  factory AlteracaoDoProduto.fromJson(Map<String, dynamic> j) => AlteracaoDoProduto(
    campo: j['campo'] as String,
    de: j['de'] as String?,
    para: j['para'] as String?,
    usuario: j['usuario'] as String?,
    alteradoEm: DateTime.parse(j['alteradoEm'] as String).toLocal(),
  );
}
