import 'produto.dart';

/// O que se importa de uma planilha (CSV).
enum TipoDeImportacao {
  produtos('produtos', 'produtos', 'produto'),
  clientes('clientes', 'clientes', 'cliente');

  const TipoDeImportacao(this.api, this.plural, this.singular);

  final String api;
  final String plural;
  final String singular;

  /// Os campos que a planilha pode trazer: chave da API, nome na tela e se é obrigatório.
  List<CampoDaPlanilha> get campos => switch (this) {
    TipoDeImportacao.produtos => const [
      CampoDaPlanilha('nome', 'Nome do produto', obrigatorio: true),
      CampoDaPlanilha('precoDeVenda', 'Preço de venda', obrigatorio: true),
      CampoDaPlanilha('codigoDeBarras', 'Código de barras (EAN-13)'),
      CampoDaPlanilha('unidade', 'Unidade'),
      CampoDaPlanilha('precoDeCusto', 'Preço de custo'),
      CampoDaPlanilha('estoque', 'Estoque atual'),
      CampoDaPlanilha('estoqueMinimo', 'Estoque mínimo'),
      CampoDaPlanilha('categoria', 'Categoria'),
      CampoDaPlanilha('ncm', 'NCM'),
    ],
    TipoDeImportacao.clientes => const [
      CampoDaPlanilha('nome', 'Nome do cliente', obrigatorio: true),
      CampoDaPlanilha('cpf', 'CPF'),
      CampoDaPlanilha('cep', 'CEP'),
      CampoDaPlanilha('logradouro', 'Rua'),
      CampoDaPlanilha('numero', 'Número'),
      CampoDaPlanilha('complemento', 'Complemento'),
      CampoDaPlanilha('bairro', 'Bairro'),
      CampoDaPlanilha('cidade', 'Cidade'),
      CampoDaPlanilha('uf', 'UF'),
      CampoDaPlanilha('limiteDeCredito', 'Limite do fiado'),
      CampoDaPlanilha('prazoDias', 'Prazo do fiado (dias)'),
      CampoDaPlanilha('descontoPercentual', 'Desconto (%)'),
    ],
  };
}

class CampoDaPlanilha {
  const CampoDaPlanilha(this.chave, this.rotulo, {this.obrigatorio = false});

  final String chave;
  final String rotulo;
  final bool obrigatorio;
}

/// Uma linha da planilha como a prévia a entendeu.
class LinhaDaPlanilha {
  const LinhaDaPlanilha({
    required this.linha,
    required this.situacao,
    required this.nome,
    required this.detalhe,
    required this.problemas,
    required this.avisos,
  });

  /// Número da linha no arquivo (o cabeçalho é a 1).
  final int linha;

  /// "Nova", "JaExiste" ou "Erro".
  final String situacao;
  final String nome;
  final String detalhe;
  final List<String> problemas;
  final List<String> avisos;

  bool get comErro => situacao == 'Erro';
  bool get jaExiste => situacao == 'JaExiste';

  factory LinhaDaPlanilha.fromJson(Map<String, dynamic> j) {
    double? numero(String chave) => (j[chave] as num?)?.toDouble();
    final partes = <String>[
      if (numero('precoDeVenda') != null) dinheiro(numero('precoDeVenda')!),
      if (j['codigoDeBarras'] != null) '${j['codigoDeBarras']}',
      if (j['unidade'] != null) '${j['unidade']}',
      if (numero('estoque') != null) 'estoque ${numero('estoque')!.toString().replaceFirst(RegExp(r'\.0$'), '')}',
      if (j['categoria'] != null) '${j['categoria']}',
      if (j['cpf'] != null) 'CPF ${j['cpf']}',
      if ((numero('limiteDeCredito') ?? 0) > 0) 'fiado até ${dinheiro(numero('limiteDeCredito')!)}',
      if (j['usaEnderecoPadrao'] == true) 'endereço padrão',
    ];
    return LinhaDaPlanilha(
      linha: j['linha'] as int,
      situacao: j['situacao'] as String,
      nome: (j['nome'] as String?) ?? '',
      detalhe: partes.join(' · '),
      problemas: [for (final p in (j['problemas'] as List? ?? const [])) p as String],
      avisos: [for (final a in (j['avisos'] as List? ?? const [])) a as String],
    );
  }
}

class ErroDeLinha {
  const ErroDeLinha(this.linha, this.mensagem);

  final int linha;
  final String mensagem;

  factory ErroDeLinha.fromJson(Map<String, dynamic> j) => ErroDeLinha(j['linha'] as int, j['mensagem'] as String);
}

/// O que a API leu e conferiu da planilha, sem gravar nada.
class PreviaDaPlanilha {
  const PreviaDaPlanilha({
    required this.colunas,
    required this.mapeamento,
    required this.camposQueFaltam,
    required this.totalDeLinhas,
    required this.novas,
    required this.jaExistem,
    required this.comErro,
    required this.comAviso,
    required this.categoriasNovas,
    required this.amostra,
    required this.erros,
  });

  final List<String> colunas;

  /// Campo → coluna do arquivo (null: não importa este campo).
  final Map<String, String?> mapeamento;
  final List<String> camposQueFaltam;
  final int totalDeLinhas;
  final int novas;
  final int jaExistem;
  final int comErro;
  final int comAviso;
  final int categoriasNovas;
  final List<LinhaDaPlanilha> amostra;
  final List<ErroDeLinha> erros;

  factory PreviaDaPlanilha.fromJson(Map<String, dynamic> j) => PreviaDaPlanilha(
    colunas: [for (final c in j['colunas'] as List) c as String],
    mapeamento: {for (final e in (j['mapeamento'] as Map<String, dynamic>).entries) e.key: e.value as String?},
    camposQueFaltam: [for (final c in (j['camposQueFaltam'] as List)) c as String],
    totalDeLinhas: j['totalDeLinhas'] as int,
    novas: j['novas'] as int,
    jaExistem: j['jaExistem'] as int,
    comErro: j['comErro'] as int,
    comAviso: j['comAviso'] as int,
    categoriasNovas: (j['categoriasNovas'] as int?) ?? 0,
    amostra: [for (final l in j['amostra'] as List) LinhaDaPlanilha.fromJson(l as Map<String, dynamic>)],
    erros: [for (final e in j['erros'] as List) ErroDeLinha.fromJson(e as Map<String, dynamic>)],
  );
}

/// O que ficou gravado depois de importar.
class ResultadoDaImportacao {
  const ResultadoDaImportacao({
    required this.criados,
    required this.jaExistiam,
    required this.comErro,
    required this.estoqueLancado,
    required this.categoriasCriadas,
    required this.interrompida,
    required this.motivoDaInterrupcao,
    required this.erros,
  });

  final int criados;
  final int jaExistiam;
  final int comErro;
  final int estoqueLancado;
  final int categoriasCriadas;

  /// Parou no meio por um problema que não é da linha; o que já entrou ficou.
  final bool interrompida;
  final String? motivoDaInterrupcao;
  final List<ErroDeLinha> erros;

  factory ResultadoDaImportacao.fromJson(Map<String, dynamic> j) => ResultadoDaImportacao(
    criados: j['criados'] as int,
    jaExistiam: j['jaExistiam'] as int,
    comErro: j['comErro'] as int,
    estoqueLancado: (j['estoqueLancado'] as int?) ?? 0,
    categoriasCriadas: (j['categoriasCriadas'] as int?) ?? 0,
    interrompida: j['interrompida'] as bool,
    motivoDaInterrupcao: j['motivoDaInterrupcao'] as String?,
    erros: [for (final e in j['erros'] as List) ErroDeLinha.fromJson(e as Map<String, dynamic>)],
  );
}
