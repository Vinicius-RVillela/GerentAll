import 'package:flutter/material.dart';

/// A paleta do GerentAll. Troque um valor aqui e o app inteiro acompanha.
abstract final class Paleta {
  static const laranja = Color(0xFFF96436); // ação principal, seleção
  static const pessego = Color(0xFFFFDDA3); // destaques, etiqueta "Ativo"
  static const lavanda = Color(0xFFC4C4E2); // texto suave no escuro, fundo claro
  static const ardosia = Color(0xFF4E4E73); // texto no claro, etiqueta "Inativo"

  // O grafite do fundo escuro, em degradê (canto superior esquerdo → inferior direito).
  static const grafiteClaro = Color(0xFF22222F);
  static const grafiteEscuro = Color(0xFF0D0D14);
}

/// Cores próprias do GerentAll que o ThemeData do Material não tem:
/// o degradê do fundo, os painéis de vidro e as etiquetas.
/// É uma ThemeExtension: cada tema (claro/escuro) traz a sua versão,
/// e a tela lê com `CoresGerentAll.of(context)`.
class CoresGerentAll extends ThemeExtension<CoresGerentAll> {
  const CoresGerentAll({
    required this.fundo,
    required this.manchas,
    required this.painelSolido,
    required this.painelVidro,
    required this.bordaSolida,
    required this.bordaVidro,
    required this.cartaoSolido,
    required this.cartaoVidro,
    required this.textoSuave,
    required this.etiquetaAtivo,
    required this.etiquetaAtivoTexto,
    required this.etiquetaInativo,
    required this.etiquetaInativoTexto,
    required this.controleFundo,
    required this.controleBorda,
  });

  final List<Color> fundo;
  final List<Color> manchas;
  final Color painelSolido;
  final Color painelVidro;
  final Color bordaSolida;
  final Color bordaVidro;
  final Color cartaoSolido;
  final Color cartaoVidro;
  final Color textoSuave;
  final Color etiquetaAtivo;
  final Color etiquetaAtivoTexto;
  final Color etiquetaInativo;
  final Color etiquetaInativoTexto;

  /// Fundo e borda dos controles (busca, filtros, botões, interruptor).
  /// Precisam aparecer tanto sobre o vidro quanto sobre o painel sólido.
  final Color controleFundo;
  final Color controleBorda;

  static CoresGerentAll of(BuildContext context) =>
      Theme.of(context).extension<CoresGerentAll>()!;

  static const escuro = CoresGerentAll(
    fundo: [Paleta.grafiteClaro, Paleta.grafiteEscuro],
    manchas: [Paleta.laranja, Paleta.pessego, Paleta.lavanda],
    painelSolido: Color(0xFF1C1C28),
    painelVidro: Color(0x1FFFFFFF),
    bordaSolida: Color(0xFF34344C),
    bordaVidro: Color(0x33FFFFFF),
    cartaoSolido: Color(0xFF25253A),
    cartaoVidro: Color(0x14FFFFFF),
    textoSuave: Paleta.lavanda,
    etiquetaAtivo: Paleta.pessego,
    etiquetaAtivoTexto: Color(0xFF5C3700),
    etiquetaInativo: Paleta.ardosia,
    etiquetaInativoTexto: Paleta.lavanda,
    controleFundo: Color(0x14FFFFFF),
    controleBorda: Color(0x40FFFFFF),
  );

  static const claro = CoresGerentAll(
    fundo: [Color(0xFFF1F1FA), Paleta.lavanda],
    manchas: [Paleta.laranja, Paleta.pessego, Color(0xFF8C8CD0)],
    painelSolido: Colors.white,
    painelVidro: Color(0x8CFFFFFF),
    bordaSolida: Color(0xFFDCDCEE),
    bordaVidro: Color(0xB3FFFFFF),
    cartaoSolido: Color(0xFFF6F6FC),
    cartaoVidro: Color(0x80FFFFFF),
    textoSuave: Paleta.ardosia,
    etiquetaAtivo: Paleta.pessego,
    etiquetaAtivoTexto: Color(0xFF5C3700),
    etiquetaInativo: Color(0xFFDCDCEE),
    etiquetaInativoTexto: Paleta.ardosia,
    controleFundo: Color(0xFFF3F3FA),
    controleBorda: Color(0xFFC9C9E3),
  );

  // Tudo branco: fundo liso, sem manchas, e só bordas cinza para separar.
  static const branco = CoresGerentAll(
    fundo: [Colors.white, Colors.white],
    manchas: [Colors.white, Colors.white, Colors.white],
    painelSolido: Colors.white,
    painelVidro: Colors.white,
    bordaSolida: Color(0xFFE4E4EC),
    bordaVidro: Color(0xFFE4E4EC),
    cartaoSolido: Colors.white,
    cartaoVidro: Colors.white,
    textoSuave: Color(0xFF5E5E78),
    etiquetaAtivo: Paleta.pessego,
    etiquetaAtivoTexto: Color(0xFF5C3700),
    etiquetaInativo: Color(0xFFEDEDF3),
    etiquetaInativoTexto: Paleta.ardosia,
    controleFundo: Colors.white,
    controleBorda: Color(0xFFD3D3E0),
  );

  @override
  CoresGerentAll copyWith() => this;

  // Interpola as cores na troca claro ↔ escuro, para a transição ser suave.
  @override
  CoresGerentAll lerp(CoresGerentAll? outro, double t) {
    if (outro == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    List<Color> l(List<Color> a, List<Color> b) =>
        [for (var i = 0; i < a.length; i++) c(a[i], b[i])];
    return CoresGerentAll(
      fundo: l(fundo, outro.fundo),
      manchas: l(manchas, outro.manchas),
      painelSolido: c(painelSolido, outro.painelSolido),
      painelVidro: c(painelVidro, outro.painelVidro),
      bordaSolida: c(bordaSolida, outro.bordaSolida),
      bordaVidro: c(bordaVidro, outro.bordaVidro),
      cartaoSolido: c(cartaoSolido, outro.cartaoSolido),
      cartaoVidro: c(cartaoVidro, outro.cartaoVidro),
      textoSuave: c(textoSuave, outro.textoSuave),
      etiquetaAtivo: c(etiquetaAtivo, outro.etiquetaAtivo),
      etiquetaAtivoTexto: c(etiquetaAtivoTexto, outro.etiquetaAtivoTexto),
      etiquetaInativo: c(etiquetaInativo, outro.etiquetaInativo),
      etiquetaInativoTexto: c(etiquetaInativoTexto, outro.etiquetaInativoTexto),
      controleFundo: c(controleFundo, outro.controleFundo),
      controleBorda: c(controleBorda, outro.controleBorda),
    );
  }
}

ThemeData temaEscuro({CoresGerentAll cores = CoresGerentAll.escuro}) => _tema(
      brilho: Brightness.dark,
      texto: const Color(0xFFF1F1FA),
      superficie: cores.painelSolido,
      cores: cores,
    );

ThemeData temaClaro({CoresGerentAll cores = CoresGerentAll.claro}) => _tema(
      brilho: Brightness.light,
      texto: const Color(0xFF23233F),
      superficie: Colors.white,
      cores: cores,
    );

ThemeData _tema({
  required Brightness brilho,
  required Color texto,
  required Color superficie,
  required CoresGerentAll cores,
}) {
  final esquema = ColorScheme(
    brightness: brilho,
    primary: Paleta.laranja,
    onPrimary: Colors.white,
    secondary: Paleta.pessego,
    onSecondary: const Color(0xFF5C3700),
    tertiary: Paleta.lavanda,
    onTertiary: Paleta.ardosia,
    error: const Color(0xFFFF6B6B),
    onError: Colors.white,
    surface: superficie,
    onSurface: texto,
    onSurfaceVariant: cores.textoSuave,
    outline: cores.bordaSolida,
    outlineVariant: cores.bordaSolida,
    surfaceContainerHigh: cores.cartaoSolido,
  );

  return ThemeData(
    colorScheme: esquema,
    // A fonte Inter vem do sistema quando está instalada; senão, a padrão.
    fontFamily: 'Inter',
    scaffoldBackgroundColor: Colors.transparent,
    extensions: [cores],
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: Paleta.ardosia,
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: const TextStyle(color: Colors.white, fontSize: 12),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cores.controleFundo,
      isDense: true,
      hintStyle: TextStyle(color: cores.textoSuave),
      prefixIconColor: cores.textoSuave,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: cores.controleBorda),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: cores.controleBorda),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Paleta.laranja, width: 1.6),
      ),
    ),
    chipTheme: ChipThemeData(
      side: BorderSide(color: cores.controleBorda),
      checkmarkColor: Paleta.laranja,
      color: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? Paleta.laranja.withValues(alpha: 0.22)
            : cores.controleFundo,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStatePropertyAll(BorderSide(color: cores.controleBorda)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? Paleta.laranja
              : cores.controleFundo,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : texto,
        ),
        visualDensity: VisualDensity.compact,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Colors.white : cores.textoSuave,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? Paleta.laranja
            : cores.controleFundo,
      ),
      trackOutlineColor: WidgetStatePropertyAll(cores.controleBorda),
    ),
  );
}
