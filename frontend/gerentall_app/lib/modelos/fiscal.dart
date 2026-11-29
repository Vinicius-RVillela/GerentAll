/// Tipos fiscais do fornecedor. Cada enum guarda o texto que a API usa
/// ("SimplesNacional") e o rótulo que aparece na tela.
library;

abstract interface class ValorDaApi {
  String get api;
  String get rotulo;
}

T? deApi<T extends ValorDaApi>(List<T> valores, Object? texto) {
  for (final v in valores) {
    if (v.api == texto) return v;
  }
  return null;
}

enum TipoDeFornecedor implements ValorDaApi {
  empresa('Empresa', 'Empresa'),
  mei('Mei', 'MEI'),
  pessoaFisica('PessoaFisica', 'Pessoa física');

  const TipoDeFornecedor(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;

  bool get temCnpj => this != pessoaFisica;
}

enum SituacaoCadastral implements ValorDaApi {
  ativa('Ativa', 'Ativa'),
  suspensa('Suspensa', 'Suspensa'),
  inapta('Inapta', 'Inapta'),
  baixada('Baixada', 'Baixada'),
  nula('Nula', 'Nula');

  const SituacaoCadastral(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

enum RegimeTributario implements ValorDaApi {
  mei('Mei', 'MEI'),
  simplesNacional('SimplesNacional', 'Simples Nacional'),
  lucroPresumido('LucroPresumido', 'Lucro Presumido'),
  lucroReal('LucroReal', 'Lucro Real');

  const RegimeTributario(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;

  bool get doSimples => this == mei || this == simplesNacional;
}

/// O indIEDest da NF-e: 1, 2 ou 9.
enum ContribuinteIcms implements ValorDaApi {
  contribuinte('Contribuinte', '1 · Contribuinte (tem IE)'),
  isento('Isento', '2 · Isento de inscrição'),
  naoContribuinte('NaoContribuinte', '9 · Não contribuinte');

  const ContribuinteIcms(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;
}

enum Fornecimento implements ValorDaApi {
  mercadorias('Mercadorias', 'Mercadorias'),
  servicos('Servicos', 'Serviços'),
  ambos('Ambos', 'Os dois');

  const Fornecimento(this.api, this.rotulo);
  @override
  final String api;
  @override
  final String rotulo;

  bool get vendeMercadorias => this != servicos;
  bool get prestaServicos => this != mercadorias;
}

enum NivelDoAviso { info, atencao, alerta }

const ufs = [
  'AC',
  'AL',
  'AM',
  'AP',
  'BA',
  'CE',
  'DF',
  'ES',
  'GO',
  'MA',
  'MG',
  'MS',
  'MT',
  'PA',
  'PB',
  'PE',
  'PI',
  'PR',
  'RJ',
  'RN',
  'RO',
  'RR',
  'RS',
  'SC',
  'SE',
  'SP',
  'TO',
];

/// Espelha o DadosFiscais do C#.
class DadosFiscais {
  const DadosFiscais({
    this.regime,
    this.contribuinteIcms,
    this.inscricaoEstadual,
    this.inscricaoMunicipal,
    this.uf,
    this.municipio,
    this.codigoMunicipio,
    this.fornecimento = Fornecimento.mercadorias,
    this.aliquotaCreditoIcms,
    this.ibsCbsRegimeRegular = false,
    this.codigoServico,
    this.aliquotaIss,
    this.retemIr = false,
    this.retemCsrf = false,
    this.retemInss = false,
  });

  final RegimeTributario? regime;
  final ContribuinteIcms? contribuinteIcms;
  final String? inscricaoEstadual;
  final String? inscricaoMunicipal;
  final String? uf;
  final String? municipio;
  final String? codigoMunicipio;
  final Fornecimento fornecimento;
  final double? aliquotaCreditoIcms;
  final bool ibsCbsRegimeRegular;
  final String? codigoServico;
  final double? aliquotaIss;
  final bool retemIr;
  final bool retemCsrf;
  final bool retemInss;

  factory DadosFiscais.fromJson(Map<String, dynamic> j) => DadosFiscais(
    regime: deApi(RegimeTributario.values, j['regime']),
    contribuinteIcms: deApi(ContribuinteIcms.values, j['contribuinteIcms']),
    inscricaoEstadual: j['inscricaoEstadual'] as String?,
    inscricaoMunicipal: j['inscricaoMunicipal'] as String?,
    uf: j['uf'] as String?,
    municipio: j['municipio'] as String?,
    codigoMunicipio: j['codigoMunicipio'] as String?,
    fornecimento:
        deApi(Fornecimento.values, j['fornecimento']) ??
        Fornecimento.mercadorias,
    aliquotaCreditoIcms: (j['aliquotaCreditoIcms'] as num?)?.toDouble(),
    ibsCbsRegimeRegular: j['ibsCbsRegimeRegular'] as bool? ?? false,
    codigoServico: j['codigoServico'] as String?,
    aliquotaIss: (j['aliquotaIss'] as num?)?.toDouble(),
    retemIr: j['retemIr'] as bool? ?? false,
    retemCsrf: j['retemCsrf'] as bool? ?? false,
    retemInss: j['retemInss'] as bool? ?? false,
  );

  Map<String, Object?> toJson() => {
    'regime': regime?.api,
    'contribuinteIcms': contribuinteIcms?.api,
    'inscricaoEstadual': inscricaoEstadual,
    'inscricaoMunicipal': inscricaoMunicipal,
    'uf': uf,
    'municipio': municipio,
    'codigoMunicipio': codigoMunicipio,
    'fornecimento': fornecimento.api,
    'aliquotaCreditoIcms': aliquotaCreditoIcms,
    'ibsCbsRegimeRegular': ibsCbsRegimeRegular,
    'codigoServico': codigoServico,
    'aliquotaIss': aliquotaIss,
    'retemIr': retemIr,
    'retemCsrf': retemCsrf,
    'retemInss': retemInss,
  };
}

/// Um item do resumo fiscal que a API monta.
class AvisoFiscal {
  const AvisoFiscal({
    required this.tema,
    required this.titulo,
    required this.texto,
    required this.nivel,
  });

  final String tema;
  final String titulo;
  final String texto;
  final NivelDoAviso nivel;

  factory AvisoFiscal.fromJson(Map<String, dynamic> j) => AvisoFiscal(
    tema: j['tema'] as String,
    titulo: j['titulo'] as String,
    texto: j['texto'] as String,
    nivel: switch (j['nivel']) {
      'Alerta' => NivelDoAviso.alerta,
      'Atencao' => NivelDoAviso.atencao,
      _ => NivelDoAviso.info,
    },
  );
}

/// O que a Receita tem sobre um CNPJ (consulta pela API).
class DadosDaReceita {
  const DadosDaReceita({
    required this.cnpj,
    required this.razaoSocial,
    this.nomeFantasia,
    required this.tipo,
    this.situacao,
    this.regime,
    this.uf,
    this.municipio,
    this.codigoMunicipio,
    this.telefone,
    this.email,
    this.atividadePrincipal,
    required this.consultadoEm,
  });

  final String cnpj;
  final String razaoSocial;
  final String? nomeFantasia;
  final TipoDeFornecedor tipo;
  final SituacaoCadastral? situacao;
  final RegimeTributario? regime;
  final String? uf;
  final String? municipio;
  final String? codigoMunicipio;
  final String? telefone;
  final String? email;
  final String? atividadePrincipal;
  final DateTime consultadoEm;

  factory DadosDaReceita.fromJson(Map<String, dynamic> j) => DadosDaReceita(
    cnpj: j['cnpj'] as String,
    razaoSocial: j['razaoSocial'] as String,
    nomeFantasia: j['nomeFantasia'] as String?,
    tipo: deApi(TipoDeFornecedor.values, j['tipo']) ?? TipoDeFornecedor.empresa,
    situacao: deApi(SituacaoCadastral.values, j['situacao']),
    regime: deApi(RegimeTributario.values, j['regime']),
    uf: j['uf'] as String?,
    municipio: j['municipio'] as String?,
    codigoMunicipio: j['codigoMunicipio'] as String?,
    telefone: j['telefone'] as String?,
    email: j['email'] as String?,
    atividadePrincipal: j['atividadePrincipal'] as String?,
    consultadoEm: DateTime.parse(j['consultadoEm'] as String),
  );
}

/// Dados da própria loja.
class Loja {
  const Loja({
    required this.nome,
    this.cnpj,
    this.uf,
    this.municipio,
    this.codigoMunicipio,
    this.regime,
    this.impostoVendaPercentual = 0,
    this.taxaCartaoPercentual = 0,
    this.despesasFixasPercentual = 0,
  });

  final String nome;
  final String? cnpj;
  final String? uf;
  final String? municipio;
  final String? codigoMunicipio;
  final RegimeTributario? regime;

  /// Imposto sobre a venda, taxa média de cartão e despesas fixas, em %.
  final double impostoVendaPercentual;
  final double taxaCartaoPercentual;
  final double despesasFixasPercentual;

  factory Loja.fromJson(Map<String, dynamic> j) => Loja(
    nome: j['nome'] as String,
    cnpj: j['cnpj'] as String?,
    uf: j['uf'] as String?,
    municipio: j['municipio'] as String?,
    codigoMunicipio: j['codigoMunicipio'] as String?,
    regime: deApi(RegimeTributario.values, j['regime']),
    impostoVendaPercentual: (j['impostoVendaPercentual'] as num?)?.toDouble() ?? 0,
    taxaCartaoPercentual: (j['taxaCartaoPercentual'] as num?)?.toDouble() ?? 0,
    despesasFixasPercentual: (j['despesasFixasPercentual'] as num?)?.toDouble() ?? 0,
  );

  Map<String, Object?> toJson() => {
    'nome': nome,
    'cnpj': cnpj,
    'uf': uf,
    'municipio': municipio,
    'codigoMunicipio': codigoMunicipio,
    'regime': regime?.api,
    'impostoVendaPercentual': impostoVendaPercentual,
    'taxaCartaoPercentual': taxaCartaoPercentual,
    'despesasFixasPercentual': despesasFixasPercentual,
  };
}

String dataBr(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// "28/11/2026 15:04", na hora deste computador.
String dataHoraBr(DateTime d) {
  final l = d.toLocal();
  return '${dataBr(l)} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

/// "2026-11-28", como o DateOnly do C#.
String dataIso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
