import 'package:flutter/material.dart';

import 'aparencia.dart';

/// A paleta do GerentAll.
abstract final class Paleta {
  /// A cor principal (ação, seleção), escolhida em Configurações → Aparência.
  /// Não é const: muda quando o usuário troca a cor, e o app inteiro é
  /// redesenhado (ver `_GerentAllAppState._aoMudarAparencia`).
  static Color destaque = CorPrincipal.roxo.cor;

  static const pessego = Color(
    0xFFFFDDA3,
  ); // etiqueta "Servidor de teste", avatar
  static const lavanda = Color(0xFFC4C4E2); // texto suave no escuro
  static const ardosia = Color(
    0xFF4E4E73,
  ); // texto no claro, etiqueta "Inativo"

  // O grafite do fundo escuro, em degradê (canto superior esquerdo → inferior direito).
  static const grafiteClaro = Color(0xFF22222F);
  static const grafiteEscuro = Color(0xFF0D0D14);
}

/// Muda o tom (giro na roda de cores) e a claridade de uma cor.
Color _variar(
  Color cor, {
  double tom = 0,
  double claridade = 0,
  double saturacao = 1,
}) {
  final hsl = HSLColor.fromColor(cor);
  return hsl
      .withHue((hsl.hue + tom) % 360)
      .withLightness((hsl.lightness + claridade).clamp(0.08, 0.92))
      .withSaturation((hsl.saturation * saturacao).clamp(0.0, 1.0))
      .toColor();
}

/// Uma cor clara para fundo de etiqueta, tirada da cor principal.
Color _tingir(Color cor, double quanto, Color base) =>
    Color.alphaBlend(cor.withValues(alpha: quanto), base);

/// Cores próprias do GerentAll que o ThemeData do Material não tem:
/// o degradê do fundo, o menu, a faixa do Início, os painéis de vidro e as
/// etiquetas. É uma ThemeExtension: cada tema traz a sua versão, e a tela lê
/// com `CoresGerentAll.of(context)`.
class CoresGerentAll extends ThemeExtension<CoresGerentAll> {
  const CoresGerentAll({
    required this.fundo,
    required this.manchas,
    required this.menu,
    required this.faixa,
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

  /// Fundo do menu lateral quando não é vidro.
  final Color menu;

  /// O degradê da faixa de boas-vindas do Início (e do logo).
  final List<Color> faixa;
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

  static List<Color> _faixa(Color d) => [
    _variar(d, tom: -6, claridade: -0.1),
    d,
    _variar(d, tom: 30, claridade: 0.14),
  ];

  /// O padrão: fundo lavanda bem claro, menu sobre o fundo, painéis brancos.
  static CoresGerentAll claro(Color d) => CoresGerentAll(
    fundo: [const Color(0xFFF7F6FC), _tingir(d, 0.06, const Color(0xFFF1F0F8))],
    manchas: [
      d,
      _variar(d, tom: 40, claridade: 0.15),
      _variar(d, tom: -40, claridade: 0.1),
    ],
    menu: Colors.transparent,
    faixa: _faixa(d),
    painelSolido: Colors.white,
    painelVidro: const Color(0x99FFFFFF),
    bordaSolida: const Color(0xFFE7E5F2),
    bordaVidro: const Color(0xB3FFFFFF),
    cartaoSolido: Colors.white,
    cartaoVidro: const Color(0x80FFFFFF),
    textoSuave: const Color(0xFF6B6987),
    etiquetaAtivo: _tingir(d, 0.16, Colors.white),
    etiquetaAtivoTexto: _variar(d, claridade: -0.25),
    etiquetaInativo: const Color(0xFFECEBF3),
    etiquetaInativoTexto: Paleta.ardosia,
    controleFundo: const Color(0xFFF8F7FC),
    controleBorda: const Color(0xFFDCD9EC),
  );

  static CoresGerentAll escuro(Color d) => CoresGerentAll(
    fundo: const [Paleta.grafiteClaro, Paleta.grafiteEscuro],
    manchas: [d, _variar(d, tom: 40, claridade: 0.15), Paleta.lavanda],
    menu: const Color(0xFF1C1C28),
    faixa: _faixa(d),
    painelSolido: const Color(0xFF1C1C28),
    painelVidro: const Color(0x1FFFFFFF),
    bordaSolida: const Color(0xFF34344C),
    bordaVidro: const Color(0x33FFFFFF),
    cartaoSolido: const Color(0xFF25253A),
    cartaoVidro: const Color(0x14FFFFFF),
    textoSuave: Paleta.lavanda,
    etiquetaAtivo: _tingir(d, 0.3, const Color(0xFF25253A)),
    etiquetaAtivoTexto: _variar(d, claridade: 0.3),
    etiquetaInativo: Paleta.ardosia,
    etiquetaInativoTexto: Paleta.lavanda,
    controleFundo: const Color(0x14FFFFFF),
    controleBorda: const Color(0x40FFFFFF),
  );

  // Tudo branco: fundo liso, sem manchas, e só bordas cinza para separar.
  static CoresGerentAll branco(Color d) => CoresGerentAll(
    fundo: const [Colors.white, Colors.white],
    manchas: const [Colors.white, Colors.white, Colors.white],
    menu: Colors.white,
    faixa: _faixa(d),
    painelSolido: Colors.white,
    painelVidro: Colors.white,
    bordaSolida: const Color(0xFFE4E4EC),
    bordaVidro: const Color(0xFFE4E4EC),
    cartaoSolido: Colors.white,
    cartaoVidro: Colors.white,
    textoSuave: const Color(0xFF5E5E78),
    etiquetaAtivo: _tingir(d, 0.16, Colors.white),
    etiquetaAtivoTexto: _variar(d, claridade: -0.25),
    etiquetaInativo: const Color(0xFFEDEDF3),
    etiquetaInativoTexto: Paleta.ardosia,
    controleFundo: Colors.white,
    controleBorda: const Color(0xFFD3D3E0),
  );

  @override
  CoresGerentAll copyWith() => this;

  // Interpola as cores na troca claro ↔ escuro, para a transição ser suave.
  @override
  CoresGerentAll lerp(CoresGerentAll? outro, double t) {
    if (outro == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    List<Color> l(List<Color> a, List<Color> b) => [
      for (var i = 0; i < a.length; i++) c(a[i], b[i]),
    ];
    return CoresGerentAll(
      fundo: l(fundo, outro.fundo),
      manchas: l(manchas, outro.manchas),
      menu: c(menu, outro.menu),
      faixa: l(faixa, outro.faixa),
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

/// O tema do jeito que o usuário escolheu em Configurações → Aparência.
ThemeData temaDoApp(AparenciaController a) {
  final d = a.cor.cor;
  return switch (a.modo) {
    ModoDoTema.escuro => temaEscuro(destaque: d, fonte: a.fonte),
    ModoDoTema.branco => temaClaro(
      destaque: d,
      fonte: a.fonte,
      cores: CoresGerentAll.branco(d),
    ),
    ModoDoTema.claro => temaClaro(destaque: d, fonte: a.fonte),
  };
}

ThemeData temaEscuro({Color? destaque, FonteDoApp fonte = FonteDoApp.inter}) {
  final d = destaque ?? Paleta.destaque;
  final cores = CoresGerentAll.escuro(d);
  return _tema(
    brilho: Brightness.dark,
    texto: const Color(0xFFF1F1FA),
    superficie: cores.painelSolido,
    cores: cores,
    destaque: d,
    fonte: fonte,
  );
}

ThemeData temaClaro({
  Color? destaque,
  FonteDoApp fonte = FonteDoApp.inter,
  CoresGerentAll? cores,
}) {
  final d = destaque ?? Paleta.destaque;
  return _tema(
    brilho: Brightness.light,
    texto: const Color(0xFF23233F),
    superficie: Colors.white,
    cores: cores ?? CoresGerentAll.claro(d),
    destaque: d,
    fonte: fonte,
  );
}

ThemeData _tema({
  required Brightness brilho,
  required Color texto,
  required Color superficie,
  required CoresGerentAll cores,
  required Color destaque,
  required FonteDoApp fonte,
}) {
  final esquema = ColorScheme(
    brightness: brilho,
    primary: destaque,
    onPrimary: Colors.white,
    secondary: cores.etiquetaAtivo,
    onSecondary: cores.etiquetaAtivoTexto,
    tertiary: Paleta.lavanda,
    onTertiary: Paleta.ardosia,
    error: const Color(0xFFE5484D),
    onError: Colors.white,
    surface: superficie,
    onSurface: texto,
    onSurfaceVariant: cores.textoSuave,
    outline: cores.bordaSolida,
    outlineVariant: cores.bordaSolida,
    surfaceContainerHigh: cores.cartaoSolido,
  );
  final cantos = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(10),
  );

  return ThemeData(
    colorScheme: esquema,
    // A fonte vem do sistema; se faltar, usa a próxima da reserva.
    fontFamily: fonte.familia,
    fontFamilyFallback: fontesReserva,
    scaffoldBackgroundColor: Colors.transparent,
    extensions: [cores],
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: cantos),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: cantos,
        side: BorderSide(color: cores.controleBorda),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: superficie,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: destaque),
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
        borderSide: BorderSide(color: destaque, width: 1.6),
      ),
    ),
    chipTheme: ChipThemeData(
      side: BorderSide(color: cores.controleBorda),
      checkmarkColor: destaque,
      color: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? destaque.withValues(alpha: 0.18)
            : cores.controleFundo,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStatePropertyAll(BorderSide(color: cores.controleBorda)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? destaque : cores.controleFundo,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : texto,
        ),
        visualDensity: VisualDensity.compact,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.selected) ? Colors.white : cores.textoSuave,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.selected) ? destaque : cores.controleFundo,
      ),
      trackOutlineColor: WidgetStatePropertyAll(cores.controleBorda),
    ),
  );
}
