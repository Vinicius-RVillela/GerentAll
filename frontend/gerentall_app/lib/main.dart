import 'package:flutter/material.dart';

import 'api/api_cliente.dart';
import 'app.dart';
import 'servidores.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final servidor = await PreferenciasDeServidor.carregar();
  runApp(GerentAllApp(api: ApiCliente(), servidor: servidor));
}
