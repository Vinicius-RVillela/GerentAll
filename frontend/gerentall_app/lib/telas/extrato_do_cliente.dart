import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_cliente.dart';
import '../impressora.dart';
import '../modelos/extrato.dart';
import '../modelos/fiscal.dart';
import '../modelos/produto.dart';
import '../tema.dart';

/// O extrato em texto simples: serve para imprimir, copiar e mandar ao cliente.
String textoDoExtrato(ExtratoDoCliente e) {
  final b = StringBuffer()
    ..writeln('EXTRATO DE ${e.cliente.toUpperCase()}${e.codigo.isEmpty ? '' : ' (${e.codigo})'}')
    ..writeln('Período: ${dataBr(e.de)} a ${dataBr(e.ate)}')
    ..writeln('Saldo devedor no começo do período: ${dinheiro(e.saldoAnterior)}')
    ..writeln('----------------------------------------');
  for (final l in e.linhas) {
    final fiado = l.variacaoDoFiado == 0
        ? ''
        : ' (${l.variacaoDoFiado > 0 ? 'deve +' : 'deve -'}${dinheiro(l.variacaoDoFiado.abs())})';
    b.writeln('${dataBr(l.quando)}  ${l.descricao}: ${dinheiro(l.valor)}$fiado');
    if (l.variacaoDoFiado != 0) b.writeln('            Saldo devedor: ${dinheiro(l.saldoDevedor)}');
  }
  b
    ..writeln('----------------------------------------')
    ..writeln('Comprado no período: ${dinheiro(e.totalComprado)}')
    ..writeln('Pago do fiado no período: ${dinheiro(e.totalRecebido)}')
    ..writeln('Deve agora: ${dinheiro(e.saldoDevedor)}${e.vencido > 0 ? ' (vencido: ${dinheiro(e.vencido)})' : ''}');
  return b.toString();
}

/// O extrato de um cliente: compras, fiado, recebimentos e estornos, com o saldo devedor correndo.
class ExtratoDoClienteDialogo extends StatefulWidget {
  const ExtratoDoClienteDialogo({
    super.key,
    required this.api,
    required this.clienteId,
    required this.nome,
    this.imprimir = imprimirNaPadrao,
  });

  final ApiCliente api;
  final String clienteId;
  final String nome;
  final Impressora imprimir;

  @override
  State<ExtratoDoClienteDialogo> createState() => _ExtratoDoClienteDialogoState();
}

class _ExtratoDoClienteDialogoState extends State<ExtratoDoClienteDialogo> {
  static const _periodos = [(30, '30 dias'), (90, '90 dias'), (365, '1 ano'), (3650, 'Tudo')];

  var _dias = 365;
  ExtratoDoCliente? _extrato;
  String? _erro;
  String? _aviso;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _extrato = null;
      _erro = null;
    });
    try {
      final ate = DateTime.now();
      final e = await widget.api.extratoDoCliente(widget.clienteId, de: ate.subtract(Duration(days: _dias)), ate: ate);
      if (mounted) setState(() => _extrato = e);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    }
  }

  Future<void> _copiar() async {
    await Clipboard.setData(ClipboardData(text: textoDoExtrato(_extrato!)));
    if (mounted) setState(() => _aviso = 'Extrato copiado.');
  }

  Future<void> _imprimir() async {
    final erro = await widget.imprimir(textoDoExtrato(_extrato!));
    if (mounted) setState(() => _aviso = erro ?? 'Extrato enviado para a impressora.');
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final e = _extrato;
    final suave = TextStyle(color: cores.textoSuave);
    return AlertDialog(
      title: Text('Extrato de ${widget.nome}'),
      content: SizedBox(
        width: 760,
        height: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(spacing: 8, children: [
              for (final (dias, rotulo) in _periodos)
                ChoiceChip(
                  key: Key('periodoExtrato-$dias'),
                  label: Text(rotulo),
                  selected: _dias == dias,
                  onSelected: (_) {
                    setState(() => _dias = dias);
                    _carregar();
                  },
                ),
            ]),
            const SizedBox(height: 10),
            if (_erro != null)
              Text(_erro!, key: const Key('erroExtrato'), style: TextStyle(color: tema.colorScheme.error))
            else if (e == null)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else ...[
              Wrap(spacing: 22, runSpacing: 6, children: [
                _Dado('Deve agora', dinheiro(e.saldoDevedor), forte: true),
                _Dado('Vencido', dinheiro(e.vencido), alerta: e.vencido > 0),
                _Dado('Comprado no período', dinheiro(e.totalComprado)),
                _Dado('Pago do fiado', dinheiro(e.totalRecebido)),
                _Dado('Devia no começo', dinheiro(e.saldoAnterior)),
              ]),
              const Divider(height: 22),
              Expanded(
                child: e.linhas.isEmpty
                    ? Center(child: Text('Nada neste período.', key: const Key('extratoVazio'), style: suave))
                    : ListView.separated(
                        itemCount: e.linhas.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final l = e.linhas[i];
                          return Padding(
                            key: Key('linhaExtrato-$i'),
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(children: [
                              SizedBox(width: 86, child: Text(dataBr(l.quando), style: suave)),
                              SizedBox(width: 96, child: Text(l.tipo.rotulo, style: suave)),
                              Expanded(child: Text(l.descricao)),
                              SizedBox(
                                width: 96,
                                child: Text(dinheiro(l.valor), textAlign: TextAlign.right,
                                    style: const TextStyle(fontWeight: FontWeight.w600)),
                              ),
                              SizedBox(
                                width: 110,
                                child: Text(
                                  l.variacaoDoFiado == 0 ? '' : '${l.variacaoDoFiado > 0 ? '+' : '−'}${dinheiro(l.variacaoDoFiado.abs())}',
                                  textAlign: TextAlign.right,
                                  style: TextStyle(color: l.variacaoDoFiado > 0 ? tema.colorScheme.error : null),
                                ),
                              ),
                              SizedBox(
                                width: 110,
                                child: Text(l.variacaoDoFiado == 0 ? '' : dinheiro(l.saldoDevedor),
                                    textAlign: TextAlign.right, style: suave),
                              ),
                            ]),
                          );
                        },
                      ),
              ),
            ],
            if (_aviso != null)
              Padding(padding: const EdgeInsets.only(top: 8), child: Text(_aviso!, key: const Key('avisoExtrato'))),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          key: const Key('copiarExtrato'),
          onPressed: e == null ? null : _copiar,
          icon: const Icon(Icons.copy, size: 16),
          label: const Text('Copiar'),
        ),
        TextButton.icon(
          key: const Key('imprimirExtrato'),
          onPressed: e == null ? null : _imprimir,
          icon: const Icon(Icons.print_outlined, size: 16),
          label: const Text('Imprimir'),
        ),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar')),
      ],
    );
  }
}

class _Dado extends StatelessWidget {
  const _Dado(this.rotulo, this.valor, {this.forte = false, this.alerta = false});

  final String rotulo;
  final String valor;
  final bool forte;
  final bool alerta;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(rotulo, style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave)),
      Text(valor,
          style: TextStyle(
              fontWeight: forte ? FontWeight.w800 : FontWeight.w600,
              fontSize: forte ? 18 : 14,
              color: alerta ? tema.colorScheme.error : null)),
    ]);
  }
}
