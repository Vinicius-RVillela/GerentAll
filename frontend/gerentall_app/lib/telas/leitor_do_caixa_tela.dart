import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/produto.dart' show dinheiro;
import '../tema.dart';
import '../widgets/fundo.dart';
import '../widgets/leitor_de_codigo.dart';
import 'painel_tela.dart' show IconeEmCaixa;

/// O celular como pistola do caixa: lê pela câmera e manda o código ao PDV
/// aberto no computador, que lança o produto na venda. Bom para testar o
/// caixa sem pistola USB. Dá para digitar o código também.
class LeitorDoCaixaTela extends StatefulWidget {
  const LeitorDoCaixaTela({super.key, required this.api, required this.abrirLeitor});

  final ApiCliente api;
  final AbrirLeitor abrirLeitor;

  @override
  State<LeitorDoCaixaTela> createState() => _LeitorDoCaixaTelaState();
}

class _LeitorDoCaixaTelaState extends State<LeitorDoCaixaTela> {
  final _codigo = TextEditingController();

  /// O que já foi mandado, o mais novo primeiro (só nesta tela, some ao sair).
  final List<({String texto, bool ok})> _enviados = [];
  bool _enviando = false;

  @override
  void dispose() {
    _codigo.dispose();
    super.dispose();
  }

  /// Manda ao caixa e devolve o recado (aparece embaixo da câmera também).
  Future<String> _enviar(String codigo) async {
    final limpo = codigo.trim();
    if (limpo.isEmpty) return '';
    setState(() => _enviando = true);
    String recado;
    var ok = false;
    try {
      final r = await widget.api.enviarAoCaixa(limpo);
      recado = '${r.produto} · ${dinheiro(r.preco)} → ${r.caixa}';
      ok = true;
    } on ApiException catch (e) {
      recado = e.mensagem;
    }
    if (mounted) {
      setState(() {
        _enviando = false;
        _enviados.insert(0, (texto: recado, ok: ok));
        if (_enviados.length > 30) _enviados.removeLast();
      });
    }
    return recado;
  }

  Future<void> _digitado() async {
    final texto = _codigo.text;
    _codigo.clear();
    await _enviar(texto);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Painel(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconeEmCaixa(Icons.point_of_sale, cor: Paleta.destaque, tamanho: 42),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Pistola do caixa', style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                        Text('Leia o produto aqui e ele entra na venda do caixa aberto no computador.',
                            style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                key: const Key('lerParaOCaixa'),
                onPressed: () => widget.abrirLeitor(context, aoLer: _enviar, continuo: true),
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Ler pela câmera'),
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 18)),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const Key('codigoParaOCaixa'),
                controller: _codigo,
                enabled: !_enviando,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.send,
                decoration: const InputDecoration(
                  labelText: 'Ou digite o código',
                  prefixIcon: Icon(Icons.dialpad),
                ),
                onSubmitted: (_) => _digitado(),
              ),
            ],
          ),
        ),
        if (_enviados.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('ENVIADOS AO CAIXA',
              style: tema.textTheme.labelSmall?.copyWith(color: cores.textoSuave, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          for (final e in _enviados)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(e.ok ? Icons.check_circle : Icons.error_outline,
                  color: e.ok ? Colors.green.shade600 : tema.colorScheme.error),
              title: Text(e.texto),
            ),
        ],
      ],
    );
  }
}
