/// O que a API achou ao procurar versão nova.
class Atualizacao {
  const Atualizacao({
    required this.disponivel,
    required this.versaoDaApi,
    this.versaoNova,
    required this.atualizaApi,
    required this.atualizaApp,
    this.apiNova,
    this.appNovo,
    this.notas,
    required this.tamanhoMb,
    required this.instalado,
    required this.mensagem,
  });

  final bool disponivel;
  final String versaoDaApi;
  final String? versaoNova;
  final bool atualizaApi;
  final bool atualizaApp;
  final String? apiNova;
  final String? appNovo;
  final String? notas;
  final double tamanhoMb;

  /// false quando a API roda pelo código-fonte: aí só dá para ver, não instalar.
  final bool instalado;
  final String mensagem;

  factory Atualizacao.fromJson(Map<String, dynamic> j) => Atualizacao(
    disponivel: j['disponivel'] as bool,
    versaoDaApi: j['versaoDaApi'] as String,
    versaoNova: j['versaoNova'] as String?,
    atualizaApi: j['atualizaApi'] as bool,
    atualizaApp: j['atualizaApp'] as bool,
    apiNova: j['apiNova'] as String?,
    appNovo: j['appNovo'] as String?,
    notas: j['notas'] as String?,
    tamanhoMb: (j['tamanhoMb'] as num).toDouble(),
    instalado: j['instalado'] as bool,
    mensagem: j['mensagem'] as String,
  );
}

/// A atualização baixada e conferida, pronta para o atualizador.
class AtualizacaoPreparada {
  const AtualizacaoPreparada({required this.versaoNova, required this.pasta, required this.atualizador});

  final String versaoNova;
  final String pasta;
  final String atualizador;

  factory AtualizacaoPreparada.fromJson(Map<String, dynamic> j) => AtualizacaoPreparada(
    versaoNova: j['versaoNova'] as String,
    pasta: j['pasta'] as String,
    atualizador: j['atualizador'] as String,
  );
}
