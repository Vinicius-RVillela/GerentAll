// Usado por atualizacao_test.dart: abre o script como o programa faz e fecha em seguida.
import 'dart:io';

import 'package:gerentall_app/atualizador_local.dart';

Future<void> main(List<String> argumentos) async {
  await iniciarSolto(argumentos.first, argumentos.sublist(1));
  exit(0);
}
