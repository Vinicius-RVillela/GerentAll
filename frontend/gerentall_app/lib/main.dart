import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/api_cliente.dart';
import 'app.dart';
import 'aparencia.dart';
import 'servidores.dart';
import 'telas/atualizacao_dialogo.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final servidor = await PreferenciasDeServidor.carregar();
  final aparencia = AparenciaController(prefs: await SharedPreferences.getInstance());
  runApp(
    GerentAllApp(
      api: ApiCliente(),
      caixaNoApp: false,
      servidor: servidor,
      aparencia: aparencia,
      avisoInicial: lerResultadoDaUltimaAtualizacao() ?? lerResultadoDoScript('restauracao'),
    ),
  );
}
