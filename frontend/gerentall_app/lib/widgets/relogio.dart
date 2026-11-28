import 'dart:async';

import 'package:flutter/material.dart';

import '../tema.dart';

const _dias = ['seg', 'ter', 'qua', 'qui', 'sex', 'sáb', 'dom'];
const _meses = [
  'jan', 'fev', 'mar', 'abr', 'mai', 'jun',
  'jul', 'ago', 'set', 'out', 'nov', 'dez',
];

String _doisDigitos(int n) => n.toString().padLeft(2, '0');

/// "09:05:03"
String formatarHora(DateTime t) =>
    '${_doisDigitos(t.hour)}:${_doisDigitos(t.minute)}:${_doisDigitos(t.second)}';

/// "sex, 27 nov 2026". DateTime.weekday vai de 1 (segunda) a 7 (domingo).
String formatarData(DateTime t) =>
    '${_dias[t.weekday - 1]}, ${t.day} ${_meses[t.month - 1]} ${t.year}';

/// Hora e data do computador (ou celular) que está rodando o app.
/// DateTime.now() já usa o fuso horário configurado no sistema.
class Relogio extends StatefulWidget {
  const Relogio({super.key, this.aoVivo = true});

  /// false nos testes: sem timer rodando, a tela fica estável.
  final bool aoVivo;

  @override
  State<Relogio> createState() => _RelogioState();
}

class _RelogioState extends State<Relogio> {
  DateTime _agora = DateTime.now();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.aoVivo) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        setState(() => _agora = DateTime.now());
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Semantics(
      label: 'Hora atual ${formatarHora(_agora)}, ${formatarData(_agora)}',
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            formatarHora(_agora),
            style: tema.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              // Números de largura fixa: o relógio não "pula" a cada segundo.
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            formatarData(_agora),
            style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave),
          ),
        ],
      ),
    );
  }
}
