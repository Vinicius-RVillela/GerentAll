import 'dart:io';

/// Abre o atualizador (atualizador.sh no Linux, .ps1 no Windows) como um processo solto, que continua depois que
/// este programa fecha.
Future<void> iniciarSolto(String script, List<String> argumentos) async {
  final windows = script.toLowerCase().endsWith('.ps1');
  await Process.start(
    windows ? 'powershell.exe' : '/bin/bash',
    [
      if (windows) ...['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File'],
      script,
      ...argumentos,
    ],
    // Fora da pasta do programa: no Windows não dá para renomear a pasta de trabalho de um processo.
    workingDirectory: Directory.systemTemp.path,
    mode: ProcessStartMode.detached,
  );
}
