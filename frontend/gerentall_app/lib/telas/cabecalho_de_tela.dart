import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../tema.dart';

/// O topo das telas de gestão: título, uma linha explicando e, à direita, as ações.
class CabecalhoDeTela extends StatelessWidget {
  const CabecalhoDeTela({super.key, required this.titulo, required this.subtitulo, this.acoes = const []});

  final String titulo;
  final String subtitulo;
  final List<Widget> acoes;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Text(titulo, style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const Spacer(),
        ...acoes,
      ]),
      const SizedBox(height: 2),
      Text(subtitulo, style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave)),
      const SizedBox(height: 18),
    ]);
  }
}

/// Pergunta de confirmação com o texto do que vai acontecer. Devolve true se confirmou.
Future<bool> confirmar(
  BuildContext context, {
  required String titulo,
  required String texto,
  String confirmar = 'Confirmar',
  bool perigoso = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(titulo),
        content: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Text(texto)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Voltar')),
          FilledButton(
            key: const Key('confirmarAcao'),
            style: perigoso ? FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error) : null,
            onPressed: () => Navigator.pop(c, true),
            child: Text(confirmar),
          ),
        ],
      ),
    ) ??
    false;

/// Mostra o motivo da recusa da API (ou o texto padrão) numa faixa embaixo.
void avisarErro(BuildContext context, Object erro, [String padrao = 'Não deu certo. Tente de novo.']) {
  final texto = erro is ApiException ? erro.mensagem : padrao;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
}
