import 'fiscal.dart';

enum Unidade implements ValorDaApi {
  un('UN', 'Unidade'),
  kg('KG', 'Quilo'),
  l('L', 'Litro'),
  cx('CX', 'Caixa'),
  fd('FD', 'Fardo');

  const Unidade(this.api, this.rotulo);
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

  factory Produto.fromJson(Map<String, dynamic> j) => Produto(
    id: j['id'] as String,
    codigo: j['codigo'] as int,
    nome: j['nome'] as String,
    descricao: j['descricao'] as String?,
    codigoBarras: j['codigoBarras'] as String?,
    unidade: deApi(Unidade.values, j['unidade']) ?? Unidade.un,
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
String numeroBr(double valor, {int casas = 2}) {
  var texto = valor.toStringAsFixed(casas);
  if (texto.contains('.')) texto = texto.replaceFirst(RegExp(r'\.?0+$'), '');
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
