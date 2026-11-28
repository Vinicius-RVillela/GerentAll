import 'dart:ui';

import 'package:flutter/material.dart';

import '../aparencia.dart';
import '../tema.dart';

/// O fundo da janela: o degradê da paleta e, no modo vidro, três manchas
/// de cor desfocadas. O vidro só "aparece" quando há cor atrás dele para
/// borrar; num fundo liso ele ficaria igual a um painel comum.
class Fundo extends StatelessWidget {
  const Fundo({super.key});

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final vidro = Aparencia.of(context).vidro;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: cores.fundo,
        ),
      ),
      child: AnimatedOpacity(
        opacity: vidro ? 1 : 0,
        duration: const Duration(milliseconds: 400),
        child: ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 90, sigmaY: 90),
          child: Stack(
            children: [
              _Mancha(cor: cores.manchas[0], alinhamento: const Alignment(0.9, 0.85), tamanho: 380),
              _Mancha(cor: cores.manchas[1], alinhamento: const Alignment(0.25, -0.9), tamanho: 300),
              _Mancha(cor: cores.manchas[2], alinhamento: const Alignment(-0.85, 0.6), tamanho: 340),
            ],
          ),
        ),
      ),
    );
  }
}

class _Mancha extends StatelessWidget {
  const _Mancha({required this.cor, required this.alinhamento, required this.tamanho});

  final Color cor;
  final Alignment alinhamento;
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alinhamento,
      child: Container(
        width: tamanho,
        height: tamanho,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: cor.withValues(alpha: 0.55),
        ),
      ),
    );
  }
}

/// Um painel do app (menu lateral, barra superior, área de conteúdo).
/// No modo vidro: fundo translúcido com desfoque do que está atrás
/// (BackdropFilter), borda clara e um brilho no canto, como no macOS.
/// No modo comum: fundo sólido.
class Painel extends StatelessWidget {
  const Painel({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.raio = 18,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double raio;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final vidro = Aparencia.of(context).vidro;
    final borda = BorderRadius.circular(raio);

    final conteudo = AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: borda,
        color: vidro ? cores.painelVidro : cores.painelSolido,
        border: Border.all(color: vidro ? cores.bordaVidro : cores.bordaSolida),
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

    return ClipRRect(
      borderRadius: borda,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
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
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: vidro ? cores.cartaoVidro : cores.cartaoSolido,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: vidro ? cores.bordaVidro : cores.bordaSolida),
      ),
      child: child,
    );
  }
}
