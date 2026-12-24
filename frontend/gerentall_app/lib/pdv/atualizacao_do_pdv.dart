import 'dart:io';
import 'dart:typed_data';

import '../atualizador_local.dart';

/// O atualizador que está na pasta deste PDV, ou o motivo de não dar para atualizar por aqui.
typedef AtualizadorNaPasta = ({String? script, String? motivo});

/// A parte da atualização do PDV que mexe no computador (os testes trocam).
class AtualizadorDoPdv {
  const AtualizadorDoPdv({this.procurar = _procurar, this.instalar = _instalar, this.sistema});

  final AtualizadorNaPasta Function() procurar;

  /// Grava os arquivos baixados, chama o atualizador e fecha o programa.
  final Future<void> Function(String script, Map<String, Uint8List> arquivos) instalar;

  /// "linux" ou "windows"; nulo: o deste computador.
  final String? sistema;

  String get sistemaDoCaixa => sistema ?? (Platform.isWindows ? 'windows' : 'linux');

  static AtualizadorNaPasta _procurar() {
    final pasta = File(Platform.resolvedExecutable).parent;
    final script = File('${pasta.path}${Platform.pathSeparator}atualizador-pdv.${Platform.isWindows ? 'ps1' : 'sh'}');
    if (!script.existsSync()) {
      return (script: null, motivo: 'Este PDV não tem o atualizador. Atualize uma vez pelo instalador.');
    }
    // O atualizador troca a pasta inteira do PDV: precisa poder criar pastas ao lado dela.
    try {
      pasta.parent.createTempSync('.gerentall-teste-').deleteSync();
    } on FileSystemException {
      return (script: null, motivo: 'Este PDV fica na pasta do servidor e é atualizado junto com ele.');
    }
    return (script: script.path, motivo: null);
  }

  static Future<void> _instalar(String script, Map<String, Uint8List> arquivos) async {
    final baixado = Directory.systemTemp.createTempSync('gerentall-pdv-baixado-');
    for (final MapEntry(key: nome, value: bytes) in arquivos.entries) {
      File('${baixado.path}${Platform.pathSeparator}$nome').writeAsBytesSync(bytes, flush: true);
    }
    await iniciarSolto(
      script,
      script.endsWith('.ps1') ? ['-Pasta', baixado.path, '-ProcessoDoPrograma', '$pid'] : [baixado.path, '$pid'],
    );
    exit(0);
  }
}

/// Os nomes vêm do servidor: só um nome de arquivo simples pode ser gravado.
bool nomeDeArquivoSeguro(String nome) => RegExp(r'^[0-9A-Za-z][0-9A-Za-z._-]*$').hasMatch(nome);
