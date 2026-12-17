import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/api_cliente.dart';
import 'aparencia.dart';
import 'pdv/armazenamento_do_terminal.dart';
import 'pdv/pdv_app.dart';

/// GerentAll PDV (9.1): `flutter build linux -t lib/main_pdv.dart`. Só o caixa, sem as telas de gestão.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final aparencia = AparenciaController(prefs: await SharedPreferences.getInstance());
  runApp(PdvApp(
    api: ApiCliente(),
    dados: DadosDoTerminal(ArmazenamentoSeguro()),
    aparencia: aparencia,
  ));
}
