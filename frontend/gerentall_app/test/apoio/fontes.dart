import 'dart:io';

import 'package:flutter/services.dart';

/// Só para as capturas do README (CAPTURAS=1): carrega Roboto e os ícones do SDK, porque o teste
/// desenha texto em quadrados e ícones em caixas se nenhuma fonte for carregada.
Future<void> carregarFontes() async {
  final pasta = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  Future<ByteData> ler(String nome) async => ByteData.sublistView(Uint8List.fromList(await File('$pasta/$nome').readAsBytes()));
  // O tema pede "Inter" e cai em outras fontes do sistema; no teste, tudo sai em Roboto.
  for (final familia in ['Inter', 'Noto Sans', 'Liberation Sans', 'DejaVu Sans', 'Roboto']) {
    final f = FontLoader(familia)
      ..addFont(ler('Roboto-Regular.ttf'))
      ..addFont(ler('Roboto-Medium.ttf'))
      ..addFont(ler('Roboto-Bold.ttf'));
    await f.load();
  }
  // Sem isto os ícones saem como quadrados.
  await (FontLoader('MaterialIcons')..addFont(ler('MaterialIcons-Regular.otf'))).load();
}

