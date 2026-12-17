import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_cliente.dart';
import '../modelos/gestao.dart';
import '../tema.dart';
import 'cabecalho_de_tela.dart';
import 'relatorios_tela.dart' show Carregavel, TabelaDeRelatorio, cabecalhoDeRelatorio, celulaDeRelatorio, etiquetaDeRelatorio;

/// Unidades de venda e estoque (só o Admin muda). As do sistema (UN, KG...)
/// não mudam nem saem; as da empresa (ROLO, SACO...) têm sigla e casas
/// decimais próprias. A sigla não muda depois: está nos produtos e no histórico.
class UnidadesTela extends StatefulWidget {
  const UnidadesTela({super.key, required this.api, this.aoSessaoExpirar});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  @override
  State<UnidadesTela> createState() => _UnidadesTelaState();
}

class _UnidadesTelaState extends State<UnidadesTela> with Carregavel<UnidadesTela, List<UnidadeCadastrada>> {
  @override
  VoidCallback? get aoSessaoExpirar => widget.aoSessaoExpirar;

  @override
  String get falhaGenerica => 'Não deu para carregar as unidades.';

  @override
  void initState() {
    super.initState();
    carregar();
  }

  @override
  Future<List<UnidadeCadastrada>> buscar() => widget.api.listarUnidadesCadastradas();

  Future<void> _abrir([UnidadeCadastrada? unidade]) async {
    final mudou = await showDialog<bool>(
      context: context,
      builder: (_) => _UnidadeDialogo(api: widget.api, unidade: unidade),
    );
    if (mudou == true) carregar();
  }

  Future<void> _desativarOuAtivar(UnidadeCadastrada u) async {
    try {
      if (u.ativa) {
        await widget.api.desativarUnidade(u.id);
      } else {
        await widget.api.ativarUnidade(u.id);
      }
      await carregar();
    } on Object catch (e) {
      if (mounted) avisarErro(context, e);
    }
  }

  Future<void> _apagar(UnidadeCadastrada u) async {
    final sim = await confirmar(context,
        titulo: 'Apagar a unidade ${u.sigla}?',
        texto: 'Ela não é usada em nenhum produto. Apagar não dá para desfazer.',
        confirmar: 'Apagar',
        perigoso: true);
    if (!sim) return;
    try {
      await widget.api.apagarUnidade(u.id);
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
          titulo: 'Unidades',
          subtitulo: 'Como cada produto é vendido e contado',
          acoes: [
            FilledButton.icon(
              key: const Key('novaUnidade'),
              onPressed: () => _abrir(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Nova unidade'),
            ),
          ],
        ),
        Expanded(child: estado(_conteudo)),
      ]),
    );
  }

  Widget _conteudo(List<UnidadeCadastrada> lista) {
    final cores = CoresGerentAll.of(context);
    final cab = cabecalhoDeRelatorio(context);
    return ListView(padding: const EdgeInsets.only(bottom: 20), children: [
      TabelaDeRelatorio(
        vazio: 'Nenhuma unidade.',
        cabecalho: [
          celulaDeRelatorio('SIGLA', 80, estilo: cab),
          celulaDeRelatorio('NOME', null, estilo: cab),
          celulaDeRelatorio('CASAS', 70, direita: true, estilo: cab),
          celulaDeRelatorio('PRODUTOS', 90, direita: true, estilo: cab),
          const SizedBox(width: 110),
          const SizedBox(width: 300),
        ],
        linhas: [
          for (final u in lista)
            Row(key: Key('unidade-${u.sigla}'), children: [
              celulaDeRelatorio(u.sigla, 80, estilo: TextStyle(color: Paleta.destaque, fontWeight: FontWeight.w800)),
              celulaDeRelatorio(u.nome, null, estilo: const TextStyle(fontWeight: FontWeight.w600)),
              celulaDeRelatorio('${u.casasDecimais}', 70, direita: true),
              celulaDeRelatorio('${u.produtosUsando}', 90, direita: true),
              SizedBox(
                width: 110,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: u.doSistema
                      ? etiquetaDeRelatorio('Do sistema', cores.textoSuave)
                      : etiquetaDeRelatorio(u.ativa ? 'Ativa' : 'Inativa', u.ativa ? Paleta.destaque : cores.textoSuave),
                ),
              ),
              SizedBox(
                width: 300,
                child: u.doSistema
                    ? const SizedBox.shrink()
                    : Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                        TextButton(key: Key('editarUnidade-${u.sigla}'), onPressed: () => _abrir(u), child: const Text('Editar')),
                        TextButton(
                          key: Key('ativarUnidade-${u.sigla}'),
                          onPressed: () => _desativarOuAtivar(u),
                          child: Text(u.ativa ? 'Desativar' : 'Ativar'),
                        ),
                        if (u.produtosUsando == 0)
                          TextButton(
                            key: Key('apagarUnidade-${u.sigla}'),
                            onPressed: () => _apagar(u),
                            child: Text('Apagar', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                          ),
                      ]),
              ),
            ]),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        'Casas decimais: 0 só aceita quantidade inteira (1 lata); 3 aceita 0,350 kg. '
        'Unidade desativada não entra em produto novo, e quem já usa continua normal.',
        style: TextStyle(color: cores.textoSuave, fontSize: 12),
      ),
    ]);
  }
}

class _UnidadeDialogo extends StatefulWidget {
  const _UnidadeDialogo({required this.api, this.unidade});

  final ApiCliente api;
  final UnidadeCadastrada? unidade;

  @override
  State<_UnidadeDialogo> createState() => _UnidadeDialogoState();
}

class _UnidadeDialogoState extends State<_UnidadeDialogo> {
  late final _sigla = TextEditingController(text: widget.unidade?.sigla ?? '');
  late final _nome = TextEditingController(text: widget.unidade?.nome ?? '');
  late int _casas = widget.unidade?.casasDecimais ?? 0;
  bool _salvando = false;
  String? _erro;

  bool get _editando => widget.unidade != null;

  @override
  void dispose() {
    _sigla.dispose();
    _nome.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    final sigla = _sigla.text.trim().toUpperCase();
    final nome = _nome.text.trim();
    if (!_editando && sigla.isEmpty) return setState(() => _erro = 'Escreva a sigla (ex.: ROLO).');
    if (nome.isEmpty) return setState(() => _erro = 'Escreva o nome (ex.: Rolo).');
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      if (_editando) {
        await widget.api.alterarUnidade(widget.unidade!.id, nome: nome, casasDecimais: _casas);
      } else {
        await widget.api.criarUnidade(sigla: sigla, nome: nome, casasDecimais: _casas);
      }
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return AlertDialog(
      title: Text(_editando ? 'Editar ${widget.unidade!.sigla}' : 'Nova unidade'),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            key: const Key('siglaDaUnidade'),
            controller: _sigla,
            enabled: !_editando,
            maxLength: 6,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]'))],
            decoration: InputDecoration(
              labelText: 'Sigla',
              helperText: _editando ? 'A sigla não muda: está nos produtos e no histórico.' : 'Até 6 letras ou números.',
            ),
          ),
          TextField(
            key: const Key('nomeDaUnidade'),
            controller: _nome,
            maxLength: 50,
            decoration: const InputDecoration(labelText: 'Nome', hintText: 'ex.: Rolo'),
          ),
          const SizedBox(height: 4),
          DropdownButtonFormField<int>(
            key: const Key('casasDaUnidade'),
            initialValue: _casas,
            decoration: const InputDecoration(labelText: 'Casas decimais da quantidade'),
            items: [
              for (var c = 0; c <= 3; c++)
                DropdownMenuItem(value: c, child: Text(c == 0 ? '0 (só inteiro)' : '$c')),
            ],
            onChanged: (v) => setState(() => _casas = v ?? _casas),
          ),
          if (_erro != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(_erro!, key: const Key('erroDaUnidade'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (_editando && widget.unidade!.produtosUsando > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Está em ${widget.unidade!.produtosUsando} produto(s): as casas só podem aumentar.',
                  style: TextStyle(color: cores.textoSuave, fontSize: 12)),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: _salvando ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(key: const Key('salvarUnidade'), onPressed: _salvando ? null : _salvar, child: const Text('Salvar')),
      ],
    );
  }
}
