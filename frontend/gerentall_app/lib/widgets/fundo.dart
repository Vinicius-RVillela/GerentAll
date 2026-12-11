import 'dart:ui';

import 'package:flutter/material.dart';

import '../aparencia.dart';
import '../tema.dart';

/// O fundo da janela: o degradê do tema e, no modo vidro, três manchas de
/// cor. O vidro só "aparece" quando há cor atrás dele para borrar; num fundo
/// liso ele ficaria igual a um painel comum.
///
/// Leve de propósito: as manchas são degradês radiais (do centro colorido
/// até transparente), que já nascem "desfocados". Antes era um círculo com
/// desfoque de 90 por cima, que custava muito mais para a placa de vídeo.
/// O RepaintBoundary guarda o fundo pronto: rolar uma lista não o redesenha.
class Fundo extends StatelessWidget {
  const Fundo({super.key});

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final vidro = Aparencia.of(context).vidro;

    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: cores.fundo,
          ),
        ),
        child: vidro
            ? Stack(
                children: [
                  _Mancha(
                    cor: cores.manchas[0],
                    alinhamento: const Alignment(0.9, 0.85),
                    tamanho: 760,
                  ),
                  _Mancha(
                    cor: cores.manchas[1],
                    alinhamento: const Alignment(0.25, -0.9),
                    tamanho: 620,
                  ),
                  _Mancha(
                    cor: cores.manchas[2],
                    alinhamento: const Alignment(-0.85, 0.6),
                    tamanho: 680,
                  ),
                ],
              )
            : const SizedBox.expand(),
      ),
    );
  }
}

class _Mancha extends StatelessWidget {
  const _Mancha({
    required this.cor,
    required this.alinhamento,
    required this.tamanho,
  });

  final Color cor;
  final Alignment alinhamento;
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alinhamento,
      child: SizedBox.square(
        dimension: tamanho,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [cor.withValues(alpha: 0.5), cor.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
  }
}

/// Um painel do app (menu lateral, barra superior, área de conteúdo).
/// No modo vidro: fundo translúcido com desfoque do que está atrás
/// (BackdropFilter), borda clara e um brilho no canto, como no macOS.
/// No modo comum: fundo sólido, com uma sombra bem leve no tema claro.
///
/// [menu]: o menu lateral, que no tema claro fica direto sobre o fundo.
class Painel extends StatelessWidget {
  const Painel({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.raio = 18,
    this.menu = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double raio;
  final bool menu;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final vidro = Aparencia.of(context).vidro;
    final claro = Theme.of(context).brightness == Brightness.light;
    final borda = BorderRadius.circular(raio);
    final semMoldura = menu && !vidro && cores.menu.a == 0;

    final conteudo = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: borda,
        color: vidro
            ? cores.painelVidro
            : (menu ? cores.menu : cores.painelSolido),
        border: semMoldura
            ? null
            : Border.all(color: vidro ? cores.bordaVidro : cores.bordaSolida),
        boxShadow: !vidro && claro && !semMoldura
            ? const [
                BoxShadow(
                  color: Color(0x0F2B2470),
                  blurRadius: 18,
                  offset: Offset(0, 4),
                ),
              ]
            : null,
        gradient: vidro
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: 0.14),
                  Colors.white.withValues(alpha: 0.03),
                ],
              )
            : null,
      ),
      child: child,
    );

    if (!vidro) return conteudo;

    // .grouped: os painéis da janela dividem um desfoque só (BackdropGroup no
    // ShellPrincipal), em vez de cada um ler e borrar a tela de novo.
    return ClipRRect(
      borderRadius: borda,
      child: BackdropFilter.grouped(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: conteudo,
      ),
    );
  }
}

/// Cartão dentro de um painel (um fornecedor, por exemplo). Não desfoca
/// de novo: o painel embaixo já desfocou, e desfocar duas vezes pesa.
class Cartao extends StatelessWidget {
  const Cartao({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final vidro = Aparencia.of(context).vidro;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: vidro ? cores.cartaoVidro : cores.cartaoSolido,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: vidro ? cores.bordaVidro : cores.bordaSolida),
      ),
      child: child,
    );
  }
}
