import 'dart:convert';
import 'dart:math';

final _aleatorio = Random.secure();

/// UUID v4 (RFC 4122) de 16 bytes aleatórios do sistema: a chave de idempotência (RN-6.6).
String novoUuid([Random? fonte]) {
  final r = fonte ?? _aleatorio;
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40; // versão 4
  b[8] = (b[8] & 0x3f) | 0x80; // variante RFC 4122
  String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
  return '${h(0)}${h(1)}${h(2)}${h(3)}-${h(4)}${h(5)}-${h(6)}${h(7)}-${h(8)}${h(9)}-'
      '${h(10)}${h(11)}${h(12)}${h(13)}${h(14)}${h(15)}';
}

/// A chave de uma operação que pode ser reenviada (venda, sangria, suprimento).
///
/// - A **mesma** operação, tentada de novo (a rede caiu, o operador abriu o
///   diálogo outra vez, o PDV reenviou à reserva), usa a **mesma** chave: a API
///   devolve a venda já gravada em vez de gravar duas.
/// - Se o **conteúdo mudou** depois de uma tentativa (tirou um pagamento,
///   trocou o valor), a chave muda: a mesma chave com outro conteúdo é conflito.
/// - Só [concluir] (a API respondeu com sucesso) apaga a chave.
class ChaveDeEnvio {
  ChaveDeEnvio({String Function()? gerar}) : _gerar = gerar ?? novoUuid;

  final String Function() _gerar;
  String? _chave;
  String? _conteudo;

  /// A chave para este [conteudo]. Igual ao da tentativa anterior: a mesma chave.
  String para(Object? conteudo) {
    final texto = jsonEncode(conteudo);
    if (_chave == null || texto != _conteudo) {
      _chave = _gerar();
      _conteudo = texto;
    }
    return _chave!;
  }

  /// Deu certo: a próxima operação começa com chave nova.
  void concluir() {
    _chave = null;
    _conteudo = null;
  }

  /// Há uma tentativa sem resposta de sucesso (a chave ainda vale).
  bool get pendente => _chave != null;
}
