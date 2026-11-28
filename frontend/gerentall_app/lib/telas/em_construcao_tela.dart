import 'package:flutter/material.dart';

import '../tema.dart';

/// Marcador para as telas que ainda vão ser feitas.
class EmConstrucaoTela extends StatelessWidget {
  const EmConstrucaoTela({super.key, required this.titulo});

  final String titulo;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Paleta.laranja.withValues(alpha: 0.16),
            ),
            child: const Icon(Icons.construction, size: 34, color: Paleta.laranja),
          ),
          const SizedBox(height: 16),
          Text(titulo,
              style: tema.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('Em construção', style: TextStyle(color: cores.textoSuave)),
        ],
      ),
    );
  }
}
