import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/caixa.dart';
import '../tema.dart';

/// Os caixas da loja (só o Admin mexe): criar, renomear, desativar. Cada computador registrado em
/// "Terminais" representa um caixa, com o seu turno, a sua gaveta e o seu fechamento.
class CaixasDialogo extends StatefulWidget {
  const CaixasDialogo({super.key, required this.api});

  final ApiCliente api;

  @override
  State<CaixasDialogo> createState() => _CaixasDialogoState();
}

class _CaixasDialogoState extends State<CaixasDialogo> {
  final _novo = TextEditingController();
  List<Caixa>? _caixas;
  bool _ocupado = false;
  String? _erro;
  bool _mudou = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _novo.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    try {
      final lista = await widget.api.listarCaixas();
      if (mounted) setState(() => _caixas = lista);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    }
  }

  Future<void> _rodar(Future<void> Function() acao) async {
    setState(() {
      _ocupado = true;
      _erro = null;
    });
    try {
      await acao();
      _mudou = true;
      await _carregar();
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _criar() async {
    final nome = _novo.text.trim();
    if (nome.isEmpty) return setState(() => _erro = 'Dê um nome ao caixa (Caixa 2, Balcão...).');
    await _rodar(() async {
      await widget.api.criarCaixa(nome);
      _novo.clear();
    });
  }

  Future<void> _renomear(Caixa c) async {
    final campo = TextEditingController(text: c.nome);
    final nome = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Renomear ${c.nome}'),
        content: TextField(
          key: const Key('novoNomeDoCaixa'),
          controller: campo,
          autofocus: true,
          maxLength: 40,
          onSubmitted: (v) => Navigator.pop(d, v),
          decoration: const InputDecoration(labelText: 'Nome do caixa'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
          FilledButton(key: const Key('salvarNomeDoCaixa'), onPressed: () => Navigator.pop(d, campo.text), child: const Text('Salvar')),
        ],
      ),
    );
    if (nome != null && nome.trim().isNotEmpty && nome.trim() != c.nome) {
      await _rodar(() => widget.api.renomearCaixa(c.id, nome.trim()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final lista = _caixas;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (saiu, _) {
        if (!saiu) Navigator.of(context).pop(_mudou);
      },
      child: AlertDialog(
        title: const Text('Caixas da loja'),
        content: SizedBox(
          width: 560,
          height: 420,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
              'Cada computador registrado em Terminais vira um destes caixas, com o turno e a gaveta dele.',
              style: TextStyle(color: cores.textoSuave),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextField(
                  key: const Key('nomeDoNovoCaixa'),
                  controller: _novo,
                  maxLength: 40,
                  onSubmitted: (_) => _criar(),
                  decoration: const InputDecoration(labelText: 'Novo caixa', hintText: 'ex.: Caixa 2', counterText: ''),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                key: const Key('criarCaixa'),
                onPressed: _ocupado ? null : _criar,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Criar'),
              ),
            ]),
            if (_erro != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_erro!, key: const Key('erroCaixas'), style: TextStyle(color: tema.colorScheme.error)),
              ),
            const Divider(height: 24),
            Expanded(
              child: lista == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(children: [
                      for (final c in lista)
                        ListTile(
                          key: Key('caixa-${c.id}'),
                          dense: true,
                          title: Text(c.nome, style: TextStyle(color: c.ativo ? null : cores.textoSuave)),
                          subtitle: Text([
                            if (!c.ativo) 'Desativado',
                            if (c.aberto) 'Aberto agora',
                            '${c.terminais} computador(es)',
                          ].join(' · ')),
                          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                            TextButton(
                              key: Key('renomearCaixa-${c.id}'),
                              onPressed: _ocupado ? null : () => _renomear(c),
                              child: const Text('Renomear'),
                            ),
                            TextButton(
                              key: Key('alternarCaixa-${c.id}'),
                              onPressed: _ocupado
                                  ? null
                                  : () => _rodar(() => c.ativo ? widget.api.desativarCaixa(c.id) : widget.api.ativarCaixa(c.id)),
                              child: Text(c.ativo ? 'Desativar' : 'Ativar'),
                            ),
                          ]),
                        ),
                    ]),
            ),
          ]),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(context, _mudou), child: const Text('Fechar'))],
      ),
    );
  }
}
