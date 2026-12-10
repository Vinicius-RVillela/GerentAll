/// Um backup do banco guardado no computador da API.
class BackupDoBanco {
  const BackupDoBanco({
    required this.nome,
    required this.criadoEm,
    required this.tipo,
    required this.tamanho,
    required this.compativel,
  });

  final String nome;
  final DateTime criadoEm;

  /// manual, automatico ou antes-de-restaurar.
  final String tipo;
  final int tamanho;

  /// false quando o banco foi atualizado depois deste backup: não dá para restaurar.
  final bool compativel;

  String get rotuloDoTipo => switch (tipo) {
        'automatico' => 'Automático',
        'antes-de-restaurar' => 'Antes de restaurar',
        _ => 'Manual',
      };

  factory BackupDoBanco.fromJson(Map<String, dynamic> j) => BackupDoBanco(
        nome: j['nome'] as String,
        criadoEm: DateTime.parse(j['criadoEm'] as String).toLocal(),
        tipo: j['tipo'] as String,
        tamanho: (j['tamanho'] as num).toInt(),
        compativel: j['compativel'] as bool,
      );
}

/// O que o restaurador.sh deixou da última vez.
class ResultadoDaRestauracao {
  const ResultadoDaRestauracao({required this.sucesso, required this.mensagem, this.em});

  final bool sucesso;
  final String mensagem;
  final DateTime? em;

  factory ResultadoDaRestauracao.fromJson(Map<String, dynamic> j) => ResultadoDaRestauracao(
        sucesso: j['sucesso'] as bool,
        mensagem: j['mensagem'] as String,
        em: j['em'] == null ? null : DateTime.parse(j['em'] as String).toLocal(),
      );
}

/// Situação da tela Banco de dados.
class SituacaoDoBanco {
  const SituacaoDoBanco({
    required this.backupDisponivel,
    this.motivo,
    required this.pasta,
    required this.automatico,
    required this.hora,
    required this.guardarAutomaticos,
    required this.restauracaoDisponivel,
    this.motivoDaRestauracao,
    this.ultimaRestauracao,
    required this.backups,
  });

  final bool backupDisponivel;
  final String? motivo;
  final String pasta;
  final bool automatico;
  final int hora;
  final int guardarAutomaticos;
  final bool restauracaoDisponivel;
  final String? motivoDaRestauracao;
  final ResultadoDaRestauracao? ultimaRestauracao;
  final List<BackupDoBanco> backups;

  factory SituacaoDoBanco.fromJson(Map<String, dynamic> j) => SituacaoDoBanco(
        backupDisponivel: j['backupDisponivel'] as bool,
        motivo: j['motivo'] as String?,
        pasta: j['pasta'] as String,
        automatico: j['automatico'] as bool,
        hora: (j['hora'] as num).toInt(),
        guardarAutomaticos: (j['guardarAutomaticos'] as num).toInt(),
        restauracaoDisponivel: j['restauracaoDisponivel'] as bool,
        motivoDaRestauracao: j['motivoDaRestauracao'] as String?,
        ultimaRestauracao: j['ultimaRestauracao'] == null
            ? null
            : ResultadoDaRestauracao.fromJson(j['ultimaRestauracao'] as Map<String, dynamic>),
        backups: [
          for (final b in j['backups'] as List<dynamic>) BackupDoBanco.fromJson(b as Map<String, dynamic>),
        ],
      );
}

/// Um item da verificação: situacao é ok, aviso ou erro.
class ItemDaVerificacao {
  const ItemDaVerificacao({required this.titulo, required this.situacao, required this.detalhe});

  final String titulo;
  final String situacao;
  final String detalhe;

  factory ItemDaVerificacao.fromJson(Map<String, dynamic> j) => ItemDaVerificacao(
        titulo: j['titulo'] as String,
        situacao: j['situacao'] as String,
        detalhe: j['detalhe'] as String,
      );
}

class VerificacaoDoBanco {
  const VerificacaoDoBanco({required this.tudoCerto, required this.itens});

  final bool tudoCerto;
  final List<ItemDaVerificacao> itens;

  factory VerificacaoDoBanco.fromJson(Map<String, dynamic> j) => VerificacaoDoBanco(
        tudoCerto: j['tudoCerto'] as bool,
        itens: [
          for (final i in j['itens'] as List<dynamic>) ItemDaVerificacao.fromJson(i as Map<String, dynamic>),
        ],
      );
}

/// O backup conferido pela API, pronto para o restaurador.sh.
class RestauracaoPreparada {
  const RestauracaoPreparada({required this.arquivo, required this.restaurador});

  final String arquivo;
  final String restaurador;

  factory RestauracaoPreparada.fromJson(Map<String, dynamic> j) => RestauracaoPreparada(
        arquivo: j['arquivo'] as String,
        restaurador: j['restaurador'] as String,
      );
}
