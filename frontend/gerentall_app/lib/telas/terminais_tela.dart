import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/caixa.dart';
import '../modelos/fiscal.dart';
import '../modelos/gestao.dart';
import '../tema.dart';
import 'cabecalho_de_tela.dart';
import 'caixas_dialogo.dart';
import 'relatorios_tela.dart' show Carregavel, TabelaDeRelatorio, cabecalhoDeRelatorio, celulaDeRelatorio, etiquetaDeRelatorio;

/// Os computadores registrados como caixa (só o Admin). Cada um tem um token
/// guardado no próprio computador; sem registro, o PDV não abre caixa nem vende.
/// O código de 6 números aparece uma vez só, e vale 10 minutos.
class TerminaisTela extends StatefulWidget {
  const TerminaisTela({super.key, required this.api, this.aoSessaoExpirar});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  @override
  State<TerminaisTela> createState() => _TerminaisTelaState();
}

class _TerminaisTelaState extends State<TerminaisTela> with Carregavel<TerminaisTela, List<TerminalDoPdv>> {
  @override
  VoidCallback? get aoSessaoExpirar => widget.aoSessaoExpirar;

  @override
  String get falhaGenerica => 'Não deu para carregar os terminais.';

  @override
  void initState() {
    super.initState();
    carregar();
  }

  @override
  Future<List<TerminalDoPdv>> buscar() => widget.api.listarTerminais();

  Future<void> _novo() async {
    await showDialog<void>(context: context, builder: (_) => _NovoTerminalDialogo(api: widget.api));
    if (mounted) carregar();
  }

  Future<void> _caixas() async {
    await showDialog<bool>(context: context, builder: (_) => CaixasDialogo(api: widget.api));
    if (mounted) carregar();
  }

  Future<void> _revogar(TerminalDoPdv t) async {
    final sim = await confirmar(context,
        titulo: 'Revogar ${t.nome}?',
        texto: 'Este computador deixa de abrir caixa e vender. Para voltar, será preciso registrá-lo de novo '
            'com um código novo. Vendas que ele já fez continuam valendo.',
        confirmar: 'Revogar',
        perigoso: true);
    if (!sim) return;
    try {
      await widget.api.revogarTerminal(t.id);
      await carregar();
    } on Object catch (e) {
      if (mounted) avisarErro(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CabecalhoDeTela(
          titulo: 'Terminais',
          subtitulo: 'Os computadores que podem ser caixa',
          acoes: [
            OutlinedButton.icon(
              key: const Key('gerenciarCaixas'),
              onPressed: _caixas,
              icon: const Icon(Icons.point_of_sale_outlined, size: 18),
              label: const Text('Caixas'),
            ),
            FilledButton.icon(
              key: const Key('novoTerminal'),
              onPressed: _novo,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Registrar computador'),
            ),
          ],
        ),
        Expanded(child: estado(_conteudo)),
      ]),
    );
  }

  /// Os revogados ficam escondidos: só atrapalham quem procura um caixa em uso.
  bool _verRevogados = false;

  Widget _conteudo(List<TerminalDoPdv> todos) {
    final revogados = todos.where((t) => t.revogado).length;
    final lista = _verRevogados ? todos : todos.where((t) => !t.revogado).toList();
    final cores = CoresGerentAll.of(context);
    final erro = Theme.of(context).colorScheme.error;
    final cab = cabecalhoDeRelatorio(context);
    Color corDa(TerminalDoPdv t) => t.ativo ? Paleta.destaque : (t.revogado ? erro : cores.textoSuave);
    String quando(TerminalDoPdv t) {
      if (t.revogadoEm != null) return 'Revogado em ${dataHoraBr(t.revogadoEm!)}';
      if (t.pareadoEm != null) return 'Registrado em ${dataHoraBr(t.pareadoEm!)}';
      if (t.codigoExpiraEm != null) return 'Código vale até ${dataHoraBr(t.codigoExpiraEm!)}';
      return 'Criado em ${dataHoraBr(t.criadoEm)}';
    }

    return ListView(padding: const EdgeInsets.only(bottom: 20), children: [
      if (revogados > 0)
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FilterChip(
              key: const Key('verRevogados'),
              selected: _verRevogados,
              onSelected: (v) => setState(() => _verRevogados = v),
              label: Text('Mostrar revogados ($revogados)'),
            ),
          ),
        ),
      TabelaDeRelatorio(
        vazio: revogados > 0
            ? 'Nenhum computador em uso (os revogados estão escondidos). Use "Registrar computador".'
            : 'Nenhum computador registrado ainda. Use "Registrar computador" e digite o código no PDV.',
        cabecalho: [
          celulaDeRelatorio('NOME', null, estilo: cab),
          celulaDeRelatorio('CAIXA', 130, estilo: cab),
          celulaDeRelatorio('SITUAÇÃO', 170, estilo: cab),
          celulaDeRelatorio('QUANDO', 240, estilo: cab),
          const SizedBox(width: 100),
        ],
        linhas: [
          for (final t in lista)
            Row(key: Key('terminal-${t.id}'), children: [
              celulaDeRelatorio(t.nome, null, estilo: const TextStyle(fontWeight: FontWeight.w700)),
              celulaDeRelatorio(t.caixa ?? '${t.caixaId}', 130),
              SizedBox(width: 170, child: Align(alignment: Alignment.centerLeft, child: etiquetaDeRelatorio(t.situacao, corDa(t)))),
              celulaDeRelatorio(quando(t), 240, estilo: TextStyle(color: cores.textoSuave)),
              SizedBox(
                width: 100,
                child: t.revogado
                    ? const SizedBox.shrink()
                    : TextButton(
                        key: Key('revogarTerminal-${t.id}'),
                        onPressed: () => _revogar(t),
                        child: Text('Revogar', style: TextStyle(color: erro)),
                      ),
              ),
            ]),
        ],
      ),
    ]);
  }
}

/// Pede o nome do computador e mostra o código de 6 números (só aparece aqui).
class _NovoTerminalDialogo extends StatefulWidget {
  const _NovoTerminalDialogo({required this.api});

  final ApiCliente api;

  @override
  State<_NovoTerminalDialogo> createState() => _NovoTerminalDialogoState();
}

class _NovoTerminalDialogoState extends State<_NovoTerminalDialogo> {
  final _nome = TextEditingController();
  CodigoDePareamento? _codigo;
  bool _gerando = false;
  String? _erro;
  List<Caixa> _caixasAtivos = [];
  int? _caixaId;

  @override
  void initState() {
    super.initState();
    _carregarCaixas();
  }

  /// Com um caixa só não há o que escolher; com vários, o computador nasce no caixa escolhido.
  Future<void> _carregarCaixas() async {
    try {
      final lista = (await widget.api.listarCaixas()).where((c) => c.ativo).toList();
      if (mounted) setState(() => _caixasAtivos = lista);
    } on Object {
      // sem a lista, o código sai para o caixa padrão
    }
  }

  @override
  void dispose() {
    _nome.dispose();
    super.dispose();
  }

  Future<void> _gerar() async {
    final nome = _nome.text.trim();
    if (nome.isEmpty) return setState(() => _erro = 'Dê um nome ao computador (ex.: Caixa 1).');
    setState(() {
      _gerando = true;
      _erro = null;
    });
    try {
      final c = await widget.api.gerarCodigoDeTerminal(nome, caixaId: _caixasAtivos.length > 1 ? _caixaId : null);
      if (mounted) setState(() => _codigo = c);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _gerando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final codigo = _codigo;
    return AlertDialog(
      title: Text(codigo == null ? 'Registrar computador' : 'Código de ${codigo.nome}'),
      content: SizedBox(
        width: 380,
        child: codigo == null
            ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TextField(
                  key: const Key('nomeDoTerminal'),
                  controller: _nome,
                  autofocus: true,
                  onSubmitted: (_) => _gerar(),
                  decoration: const InputDecoration(labelText: 'Nome do computador', hintText: 'ex.: Caixa 1'),
                ),
                if (_caixasAtivos.length > 1) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    key: const Key('caixaDoTerminal'),
                    initialValue: _caixaId ?? _caixasAtivos.first.id,
                    decoration: const InputDecoration(labelText: 'Caixa deste computador'),
                    items: [for (final c in _caixasAtivos) DropdownMenuItem(value: c.id, child: Text(c.nome))],
                    onChanged: (v) => _caixaId = v,
                  ),
                ],
                if (_erro != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(_erro!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
              ])
            : Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Digite este código na tela de registro do GerentAll PDV:'),
                const SizedBox(height: 12),
                SelectableText(
                  codigo.codigo,
                  key: const Key('codigoDePareamento'),
                  style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, letterSpacing: 8, color: Paleta.destaque),
                ),
                const SizedBox(height: 12),
                Text(
                  'Vale até ${dataHoraBr(codigo.expiraEm)} e só funciona uma vez. '
                  'Ele não aparece de novo: se perder, gere outro.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cores.textoSuave),
                ),
              ]),
      ),
      actions: [
        if (codigo == null) TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        if (codigo == null)
          FilledButton(key: const Key('gerarCodigo'), onPressed: _gerando ? null : _gerar, child: const Text('Gerar código'))
        else
          FilledButton(key: const Key('fecharCodigo'), onPressed: () => Navigator.pop(context), child: const Text('Pronto')),
      ],
    );
  }
}
