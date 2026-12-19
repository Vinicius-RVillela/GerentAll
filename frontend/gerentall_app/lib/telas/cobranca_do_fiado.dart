import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_cliente.dart';
import '../modelos/cobranca.dart';
import '../modelos/produto.dart';
import '../tema.dart';

/// Quem está com o fiado vencido, do que deve mais para o que deve menos, com a mensagem de cobrança
/// pronta. O sistema não envia nada: a pessoa copia o texto e manda pelo meio que preferir.
class CobrancaDoFiadoDialogo extends StatefulWidget {
  const CobrancaDoFiadoDialogo({super.key, required this.api});

  final ApiCliente api;

  @override
  State<CobrancaDoFiadoDialogo> createState() => _CobrancaDoFiadoDialogoState();
}

class _CobrancaDoFiadoDialogoState extends State<CobrancaDoFiadoDialogo> {
  CobrancaDoFiado? _cobranca;
  String? _erro;
  String? _copiado;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    try {
      final c = await widget.api.cobrancaDoFiado();
      if (mounted) setState(() => _cobranca = c);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    }
  }

  Future<void> _copiar(ClienteParaCobranca c) async {
    await Clipboard.setData(ClipboardData(text: c.mensagem));
    if (mounted) setState(() => _copiado = c.clienteId);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final cobranca = _cobranca;
    return AlertDialog(
      title: const Text('Cobrança do fiado'),
      content: SizedBox(
        width: 640,
        height: 460,
        child: _erro != null
            ? Text(_erro!, key: const Key('erroCobranca'), style: TextStyle(color: tema.colorScheme.error))
            : cobranca == null
                ? const Center(child: CircularProgressIndicator())
                : cobranca.lista.isEmpty
                    ? const Center(child: Text('Ninguém está com o fiado vencido.', key: Key('cobrancaVazia')))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '${cobranca.clientes} cliente(s) com fiado vencido · ${dinheiro(cobranca.total)} para receber hoje, '
                            'com multa e juros.',
                            style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave),
                          ),
                          const SizedBox(height: 10),
                          Expanded(
                            child: ListView.separated(
                              itemCount: cobranca.lista.length,
                              separatorBuilder: (_, _) => const Divider(height: 1),
                              itemBuilder: (_, i) {
                                final c = cobranca.lista[i];
                                return ExpansionTile(
                                  key: Key('cobranca-${c.clienteId}'),
                                  tilePadding: EdgeInsets.zero,
                                  title: Text(c.cliente, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  subtitle: Text(
                                    '${c.contas} conta(s) · ${c.maiorAtraso} dia(s) de atraso · '
                                    '${dinheiro(c.saldo)} + ${dinheiro(c.encargos)} de multa e juros',
                                    style: TextStyle(color: cores.textoSuave),
                                  ),
                                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                                    Text(dinheiro(c.total), style: const TextStyle(fontWeight: FontWeight.w800)),
                                    const SizedBox(width: 8),
                                    FilledButton.tonalIcon(
                                      key: Key('copiarCobranca-${c.clienteId}'),
                                      onPressed: () => _copiar(c),
                                      icon: Icon(_copiado == c.clienteId ? Icons.check : Icons.copy, size: 16),
                                      label: Text(_copiado == c.clienteId ? 'Copiada' : 'Copiar mensagem'),
                                    ),
                                  ]),
                                  children: [
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: Padding(
                                        padding: const EdgeInsets.only(bottom: 10),
                                        child: SelectableText(c.mensagem, style: tema.textTheme.bodySmall),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ],
                      ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar'))],
    );
  }
}
