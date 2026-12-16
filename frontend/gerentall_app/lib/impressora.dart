import 'dart:io';

/// Manda um texto para a impressora padrão do computador (a térmica do caixa,
/// se for a padrão). No Linux e no macOS usa o `lp` do CUPS; no Windows, o
/// Bloco de Notas imprime na impressora padrão. Devolve a mensagem de erro, ou
/// null se mandou.
typedef Impressora = Future<String?> Function(String texto);

Future<String?> imprimirNaPadrao(String texto) async {
  final arquivo = File('${Directory.systemTemp.path}${Platform.pathSeparator}'
      'gerentall-cupom-${DateTime.now().millisecondsSinceEpoch}.txt');
  try {
    await arquivo.writeAsString(texto);
    final ProcessResult r;
    if (Platform.isWindows) {
      r = await Process.run('notepad.exe', ['/p', arquivo.path]);
    } else {
      r = await Process.run('lp', [arquivo.path]);
    }
    if (r.exitCode != 0) {
      final erro = '${r.stderr}'.trim();
      return erro.isEmpty ? 'A impressora recusou o cupom (código ${r.exitCode}).' : 'A impressora recusou: $erro';
    }
    return null;
  } on ProcessException {
    return 'Nenhuma impressora configurada neste computador. Instale a impressora e deixe-a como padrão.';
  } finally {
    // O lp já copiou o arquivo para a fila; no Windows o Bloco de Notas já terminou.
    try {
      await arquivo.delete();
    } on FileSystemException {
      // Fica na pasta temporária; o sistema limpa depois.
    }
  }
}
