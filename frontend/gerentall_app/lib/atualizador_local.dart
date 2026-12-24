import 'dart:io';

/// Abre o atualizador (atualizador.sh no Linux, .ps1 no Windows) como um processo que continua depois que este
/// programa fecha.
Future<void> iniciarSolto(String script, List<String> argumentos) async {
  final windows = script.toLowerCase().endsWith('.ps1');
  final processo = await Process.start(
    windows ? 'powershell.exe' : '/bin/bash',
    [
      if (windows) ...['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File'],
      script,
      ...argumentos,
    ],
    // Fora da pasta do programa: no Windows não dá para renomear a pasta de trabalho de um processo.
    workingDirectory: Directory.systemTemp.path,
    // No Windows o modo "detached" cria o processo sem console nenhum, e o PowerShell não roda assim. No modo
    // normal ele ganha um console escondido, e o Windows não encerra os filhos junto com o pai.
    mode: windows ? ProcessStartMode.normal : ProcessStartMode.detached,
  );
  if (windows) {
    processo.stdin.close().ignore();
    processo.stdout.drain<void>().ignore();
    processo.stderr.drain<void>().ignore();
  }
}
