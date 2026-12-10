import 'contas.dart';
import 'fiscal.dart';
import 'pedidos.dart';
import 'produto.dart';

DateTime? _data(Object? v) => v == null ? null : DateTime.parse(v as String);
double _n(Object? v) => (v as num).toDouble();

enum StatusDaNota implements ValorDaApi {
  importada('Importada', 'Aguardando mercadoria'),
  emTransito('EmTransito', 'Em trânsito'),
  recebida('Recebida', 'Recebida'),
  cancelada('Cancelada', 'Cancelada');

  const StatusDaNota(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

class ProdutoSugerido {
  const ProdutoSugerido({
    required this.produtoId,
    required this.codigo,
    required this.nome,
    required this.unidade,
    required this.precoCusto,
    required this.precoVenda,
    required this.comoAchou,
  });

  final String produtoId;
  final int codigo;
  final String nome;
  final Unidade unidade;
  final double precoCusto;
  final double precoVenda;
  final String comoAchou;

  factory ProdutoSugerido.fromJson(Map<String, dynamic> j) => ProdutoSugerido(
    produtoId: j['produtoId'] as String,
    codigo: j['codigo'] as int,
    nome: j['nome'] as String,
    unidade: deApi(Unidade.values, j['unidade']) ?? Unidade.un,
    precoCusto: _n(j['precoCusto']),
    precoVenda: _n(j['precoVenda']),
    comoAchou: j['comoAchou'] as String,
  );

  factory ProdutoSugerido.de(Produto p, String comoAchou) => ProdutoSugerido(
    produtoId: p.id,
    codigo: p.codigo,
    nome: p.nome,
    unidade: p.unidade,
    precoCusto: p.precoCusto,
    precoVenda: p.precoVenda,
    comoAchou: comoAchou,
  );
}

class ItemDaPrevia {
  const ItemDaPrevia({
    required this.numeroItem,
    required this.codigoFornecedor,
    required this.descricao,
    this.gtin,
    this.ncm,
    this.cfop,
    required this.unidadeComercial,
    required this.quantidadeComercial,
    required this.valorUnitario,
    required this.custoTotal,
    required this.fatorSugerido,
    this.lote,
    this.validade,
    this.creditoIcms = 0,
    this.icmsSt = 0,
    this.produtoSugerido,
  });

  final int numeroItem;
  final String codigoFornecedor;
  final String descricao;
  final String? gtin;
  final String? ncm;
  final String? cfop;
  final String unidadeComercial;
  final double quantidadeComercial;
  final double valorUnitario;

  /// Quanto o item custou de verdade: produtos + frete + IPI + ST − desconto.
  final double custoTotal;
  final double fatorSugerido;
  final String? lote;
  final DateTime? validade;
  final double creditoIcms;
  final double icmsSt;
  final ProdutoSugerido? produtoSugerido;

  factory ItemDaPrevia.fromJson(Map<String, dynamic> j) => ItemDaPrevia(
    numeroItem: j['numeroItem'] as int,
    codigoFornecedor: j['codigoFornecedor'] as String,
    descricao: j['descricao'] as String,
    gtin: j['gtin'] as String?,
    ncm: j['ncm'] as String?,
    cfop: j['cfop'] as String?,
    unidadeComercial: j['unidadeComercial'] as String,
    quantidadeComercial: _n(j['quantidadeComercial']),
    valorUnitario: _n(j['valorUnitario']),
    custoTotal: _n(j['custoTotal']),
    fatorSugerido: _n(j['fatorSugerido']),
    lote: j['lote'] as String?,
    validade: _data(j['validade']),
    creditoIcms: (j['creditoIcms'] as num?)?.toDouble() ?? 0,
    icmsSt: (j['icmsSt'] as num?)?.toDouble() ?? 0,
    produtoSugerido: j['produtoSugerido'] == null
        ? null
        : ProdutoSugerido.fromJson(j['produtoSugerido'] as Map<String, dynamic>),
  );
}

class FornecedorDaNota {
  const FornecedorDaNota({
    this.id,
    this.codigo,
    required this.documento,
    required this.nome,
    this.nomeFantasia,
    this.uf,
    this.municipio,
    this.regime,
    this.novo = false,
  });

  final String? id;
  final int? codigo;
  final String documento;
  final String nome;
  final String? nomeFantasia;
  final String? uf;
  final String? municipio;
  final RegimeTributario? regime;
  final bool novo;

  factory FornecedorDaNota.fromJson(Map<String, dynamic> j) => FornecedorDaNota(
    id: j['id'] as String?,
    codigo: j['codigo'] as int?,
    documento: j['documento'] as String,
    nome: j['nome'] as String,
    nomeFantasia: j['nomeFantasia'] as String?,
    uf: j['uf'] as String?,
    municipio: j['municipio'] as String?,
    regime: deApi(RegimeTributario.values, j['regime']),
    novo: j['novo'] as bool? ?? false,
  );
}

enum SituacaoDaAssinatura { valida, semAssinatura, alterada, deOutroCnpj, foraDaValidade }

enum CadeiaDoCertificado { icpBrasil, naoConfiavel, naoConferida }

/// A conferência da assinatura digital do XML, feita pela API.
class AssinaturaDaNota {
  const AssinaturaDaNota({
    required this.situacao,
    required this.cadeia,
    this.titular,
    this.cnpjDoCertificado,
    this.emissor,
    this.validoAte,
    required this.mensagem,
    this.bloqueia = false,
  });

  final SituacaoDaAssinatura situacao;
  final CadeiaDoCertificado cadeia;
  final String? titular;
  final String? cnpjDoCertificado;
  final String? emissor;
  final DateTime? validoAte;
  final String mensagem;

  /// XML mexido, de outro CNPJ ou com certificado vencido: a API não importa.
  /// Quem decide é a API; o programa só mostra.
  final bool bloqueia;

  factory AssinaturaDaNota.fromJson(Map<String, dynamic> j) => AssinaturaDaNota(
    situacao: switch (j['situacao']) {
      'Valida' => SituacaoDaAssinatura.valida,
      'Alterada' => SituacaoDaAssinatura.alterada,
      'DeOutroCnpj' => SituacaoDaAssinatura.deOutroCnpj,
      'ForaDaValidade' => SituacaoDaAssinatura.foraDaValidade,
      _ => SituacaoDaAssinatura.semAssinatura,
    },
    cadeia: switch (j['cadeia']) {
      'IcpBrasil' => CadeiaDoCertificado.icpBrasil,
      'NaoConfiavel' => CadeiaDoCertificado.naoConfiavel,
      _ => CadeiaDoCertificado.naoConferida,
    },
    titular: j['titular'] as String?,
    cnpjDoCertificado: j['cnpjDoCertificado'] as String?,
    emissor: j['emissor'] as String?,
    validoAte: _data(j['validoAte']),
    mensagem: j['mensagem'] as String,
    bloqueia: j['bloqueia'] as bool? ?? false,
  );
}

class PreviaDaNota {
  const PreviaDaNota({
    required this.chave,
    required this.numero,
    required this.serie,
    required this.emissao,
    required this.valorTotal,
    required this.autorizada,
    required this.assinatura,
    required this.fornecedor,
    required this.avisos,
    required this.itens,
    this.parcelas = const [],
    this.forma,
    this.pedidos = const [],
  });

  final String chave;
  final int numero;
  final int serie;
  final DateTime emissao;
  final double valorTotal;
  final bool autorizada;
  final AssinaturaDaNota assinatura;
  final FornecedorDaNota fornecedor;
  final List<AvisoFiscal> avisos;
  final List<ItemDaPrevia> itens;

  /// As contas que a importação vai criar (sem duplicata no XML: uma, do total).
  final List<ParcelaDaNota> parcelas;

  /// O meio de pagamento da nota (tPag), se veio.
  final FormaDePagamento? forma;

  /// Pedidos de compra do fornecedor que esperam nota.
  final List<PedidoAberto> pedidos;

  factory PreviaDaNota.fromJson(Map<String, dynamic> j) => PreviaDaNota(
    chave: j['chave'] as String,
    numero: j['numero'] as int,
    serie: j['serie'] as int,
    emissao: DateTime.parse(j['emissao'] as String),
    valorTotal: _n(j['valorTotal']),
    autorizada: j['autorizada'] as bool,
    assinatura: AssinaturaDaNota.fromJson(j['assinatura'] as Map<String, dynamic>),
    fornecedor: FornecedorDaNota.fromJson(j['fornecedor'] as Map<String, dynamic>),
    avisos: [
      for (final a in j['avisos'] as List<dynamic>)
        AvisoFiscal.fromJson({...a as Map<String, dynamic>, 'tema': 'Nota'}),
    ],
    itens: [for (final i in j['itens'] as List<dynamic>) ItemDaPrevia.fromJson(i as Map<String, dynamic>)],
    parcelas: [
      for (final p in j['parcelas'] as List<dynamic>? ?? const []) ParcelaDaNota.fromJson(p as Map<String, dynamic>),
    ],
    forma: deApi(FormaDePagamento.values, j['forma']),
    pedidos: [
      for (final p in j['pedidos'] as List<dynamic>? ?? const []) PedidoAberto.fromJson(p as Map<String, dynamic>),
    ],
  );
}

class ItemDaNota {
  const ItemDaNota({
    required this.numeroItem,
    required this.descricao,
    this.gtin,
    this.unidadeComercial,
    required this.quantidade,
    required this.fator,
    required this.quantidadeNaLoja,
    this.custoUnitarioLoja,
    this.produtoId,
    this.produtoCodigo,
    this.produtoNome,
    this.produtoUnidade,
    this.lote,
    this.validade,
  });

  final int numeroItem;
  final String descricao;

  /// EAN/DUN da unidade comercial da nota (cEAN do XML): numa nota em caixas,
  /// é o código da caixa. A conferência pelo celular usa para achar o item.
  final String? gtin;
  final String? unidadeComercial;
  final double quantidade;
  final double fator;
  final double quantidadeNaLoja;
  final double? custoUnitarioLoja;
  final String? produtoId;
  final int? produtoCodigo;
  final String? produtoNome;
  final Unidade? produtoUnidade;
  final String? lote;
  final DateTime? validade;

  factory ItemDaNota.fromJson(Map<String, dynamic> j) => ItemDaNota(
    numeroItem: j['numeroItem'] as int,
    descricao: j['descricao'] as String,
    gtin: j['gtin'] as String?,
    unidadeComercial: j['unidadeComercial'] as String?,
    quantidade: _n(j['quantidade']),
    fator: _n(j['fator']),
    quantidadeNaLoja: _n(j['quantidadeNaLoja']),
    custoUnitarioLoja: (j['custoUnitarioLoja'] as num?)?.toDouble(),
    produtoId: j['produtoId'] as String?,
    produtoCodigo: j['produtoCodigo'] as int?,
    produtoNome: j['produtoNome'] as String?,
    produtoUnidade: deApi(Unidade.values, j['produtoUnidade']),
    lote: j['lote'] as String?,
    validade: _data(j['validade']),
  );
}

class Nota {
  const Nota({
    required this.id,
    required this.chave,
    required this.numero,
    required this.serie,
    required this.emissao,
    required this.valorTotal,
    required this.status,
    this.fornecedorCodigo,
    this.fornecedorNome,
    required this.importadaEm,
    this.recebidaEm,
    required this.quantidadeDeItens,
    this.itens,
    this.devolucoes = const [],
  });

  final String id;
  final String chave;
  final int numero;
  final int serie;
  final DateTime emissao;
  final double valorTotal;
  final StatusDaNota status;
  final int? fornecedorCodigo;
  final String? fornecedorNome;
  final DateTime importadaEm;
  final DateTime? recebidaEm;
  final int quantidadeDeItens;
  final List<ItemDaNota>? itens;

  /// O que faltou no recebimento e voltou ao fornecedor.
  final List<Devolucao> devolucoes;

  factory Nota.fromJson(Map<String, dynamic> j) => Nota(
    id: j['id'] as String,
    chave: j['chave'] as String,
    numero: j['numero'] as int,
    serie: j['serie'] as int,
    emissao: DateTime.parse(j['emissao'] as String),
    valorTotal: _n(j['valorTotal']),
    status: deApi(StatusDaNota.values, j['status']) ?? StatusDaNota.importada,
    fornecedorCodigo: j['fornecedorCodigo'] as int?,
    fornecedorNome: j['fornecedorNome'] as String?,
    importadaEm: DateTime.parse(j['importadaEm'] as String).toLocal(),
    recebidaEm: _data(j['recebidaEm'])?.toLocal(),
    quantidadeDeItens: j['quantidadeDeItens'] as int,
    itens: j['itens'] == null
        ? null
        : [for (final i in j['itens'] as List<dynamic>) ItemDaNota.fromJson(i as Map<String, dynamic>)],
    devolucoes: [
      for (final d in j['devolucoes'] as List<dynamic>? ?? const []) Devolucao.fromJson(d as Map<String, dynamic>),
    ],
  );
}

/// "3126 1111 2223 ..." como no DANFE.
String chaveFormatada(String chave) =>
    [for (var i = 0; i < chave.length; i += 4) chave.substring(i, i + 4 > chave.length ? chave.length : i + 4)].join(' ');
