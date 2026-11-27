import 'package:flutter/material.dart';

/// Marcador para as telas que ainda vão ser feitas.
class EmConstrucaoTela extends StatelessWidget {
  const EmConstrucaoTela({super.key, required this.titulo});

  final String titulo;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.construction, size: 56, color: tema.colorScheme.outline),
          const SizedBox(height: 12),
          Text(titulo, style: tema.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text('Em construção', style: tema.textTheme.bodyMedium),
        ],
      ),
    );
  }
}
