import 'package:flutter/material.dart';

import '../tema.dart';

/// Uma barra do gráfico: o rótulo embaixo (pode ficar vazio) e a dica ao
/// passar o mouse.
class Barra {
  const Barra({required this.valor, this.rotulo = '', required this.dica, this.destaque = false});

  final double valor;
  final String rotulo;
  final String dica;

  /// Pinta a barra com a cor cheia (ex.: o dia de hoje).
  final bool destaque;
}

/// Gráfico de barras simples, sem pacote de fora: barras proporcionais ao
/// maior valor, dica no mouse e rótulos embaixo.
class GraficoDeBarras extends StatelessWidget {
  const GraficoDeBarras({super.key, required this.barras, this.altura = 140, this.espaco = 4});

  final List<Barra> barras;
  final double altura;
  final double espaco;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final maior = barras.fold<double>(0, (m, b) => b.valor > m ? b.valor : m);
    final temRotulo = barras.any((b) => b.rotulo.isNotEmpty);

    return SizedBox(
      height: altura + (temRotulo ? 20 : 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final b in barras)
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: espaco / 2),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Tooltip(
                      message: b.dica,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 350),
                        curve: Curves.easeOutCubic,
                        // Valor zero ainda aparece como um traço, para o dia não sumir.
                        height: maior == 0 ? 2 : (b.valor / maior * altura).clamp(2, altura),
                        decoration: BoxDecoration(
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                          color: b.destaque
                              ? Paleta.destaque
                              : b.valor == 0
                                  ? cores.textoSuave.withValues(alpha: .25)
                                  : Paleta.destaque.withValues(alpha: .55),
                        ),
                      ),
                    ),
                    if (temRotulo)
                      SizedBox(
                        height: 20,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Text(
                            b.rotulo,
                            maxLines: 1,
                            overflow: TextOverflow.visible,
                            softWrap: false,
                            style: TextStyle(fontSize: 11, color: cores.textoSuave),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
