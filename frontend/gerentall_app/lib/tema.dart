import 'package:flutter/material.dart';

/// Cor principal do GerentAll. Troque aqui e o app inteiro acompanha:
/// botões, seleção do menu, chips, campos de texto...
const Color corDaMarca = Color(0xFF1F8A5B);

ThemeData temaClaro() => _tema(Brightness.light);

ThemeData temaEscuro() => _tema(Brightness.dark);

ThemeData _tema(Brightness brilho) {
  final cores = ColorScheme.fromSeed(seedColor: corDaMarca, brightness: brilho);
  return ThemeData(
    colorScheme: cores,
    scaffoldBackgroundColor: cores.surfaceContainerLowest,
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: cores.outlineVariant),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cores.surfaceContainerHigh,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
    ),
  );
}
