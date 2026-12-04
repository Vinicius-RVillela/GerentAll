import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/produto.dart';
import '../tema.dart';
import '../widgets/fundo.dart';

/// Categorias dos produtos (Bebidas, Frios...), com quantos produtos cada
/// uma tem. Clicar no cartão abre para renomear ou desativar.
class CategoriasTela extends StatefulWidget {
  const CategoriasTela({super.key, required this.api, this.aoSessaoExpirar});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  @override
  State<CategoriasTela> createState() => _CategoriasTelaState();
}

class _CategoriasTelaState extends State<CategoriasTela> {
  /// Admin e Gerente cadastram; o Operador só consulta.
  bool get _gestao => widget.api.sessao?.ehGestao ?? false;

  final _busca = TextEditingController();
  bool _incluirInativas = false;
  bool _carregando = true;
  String? _erro;
  List<Categoria> _categorias = [];
  Map<String, int> _produtosPorCategoria = {};

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final (categorias, produtos) = await (
        widget.api.listarCategorias(incluirInativas: _incluirInativas),
        widget.api.listarProdutos(incluirInativos: true),
      ).wait;
      if (!mounted) return;
      final contagem = <String, int>{};
      for (final p in produtos) {
        if (p.categoriaId != null) contagem[p.categoriaId!] = (contagem[p.categoriaId!] ?? 0) + 1;
      }
      setState(() {
        _categorias = categorias;
        _produtosPorCategoria = contagem;
      });
    } on ParallelWaitError<(List<Categoria>?, List<Produto>?), (AsyncError?, AsyncError?)> catch (e) {
      final erro = e.errors.$1?.error ?? e.errors.$2?.error;
      if (!mounted) return;
      if (erro is ApiException && erro.sessaoExpirada && widget.aoSessaoExpirar != null) {
        widget.aoSessaoExpirar!();
        return;
      }
      setState(() => _erro = erro is ApiException ? erro.mensagem : 'Não deu para carregar as categorias.');
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  List<Categoria> get _filtradas {
    final termo = _semAcento(_busca.text.trim().toLowerCase());
    if (termo.isEmpty) return _categorias;
    return _categorias.where((c) => _semAcento(c.nome.toLowerCase()).contains(termo)).toList();
  }

  Future<void> _abrir([Categoria? categoria]) async {
    final mudou = await showDialog<bool>(
      context: context,
      builder: (_) => _CategoriaDialogo(
        api: widget.api,
        categoria: categoria,
        produtos: categoria == null ? 0 : (_produtosPorCategoria[categoria.id] ?? 0),
      ),
    );
    if (mudou == true) _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final lista = _filtradas;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Text('Categorias', style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const Spacer(),
            if (_gestao)
              FilledButton.icon(
                key: const Key('novaCategoria'),
                onPressed: () => _abrir(),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Nova categoria'),
              ),
          ]),
          const SizedBox(height: 2),
          Text('Como os produtos ficam agrupados', style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave)),
          const SizedBox(height: 18),
          Row(children: [
            SizedBox(
              width: 320,
              child: TextField(
                key: const Key('buscaCategoria'),
                controller: _busca,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(hintText: 'Buscar categoria…', prefixIcon: Icon(Icons.search, size: 20)),
              ),
            ),
            const SizedBox(width: 12),
            FilterChip(
              label: const Text('Mostrar inativas'),
              selected: _incluirInativas,
              onSelected: (v) {
                setState(() => _incluirInativas = v);
                _carregar();
              },
            ),
          ]),
          const SizedBox(height: 18),
          Expanded(
            child: _carregando && _categorias.isEmpty
                ? const Center(child: CircularProgressIndicator(color: Paleta.laranja))
                : _erro != null
                    ? Center(child: Text(_erro!, style: TextStyle(color: tema.colorScheme.error)))
                    : lista.isEmpty
                        ? Center(
                            child: Text(
                              _categorias.isEmpty ? 'Nenhuma categoria ainda. Crie a primeira.' : 'Nenhuma categoria com esse nome.',
                              style: TextStyle(color: cores.textoSuave),
                            ),
                          )
                        : GridView.builder(
                            padding: const EdgeInsets.only(bottom: 24),
                            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 300,
                              mainAxisExtent: 104,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 12,
                            ),
                            itemCount: lista.length,
                            itemBuilder: (_, i) => _CartaoCategoria(
                              categoria: lista[i],
                              produtos: _produtosPorCategoria[lista[i].id] ?? 0,
                              aoClicar: _gestao ? () => _abrir(lista[i]) : null,
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}

String _semAcento(String texto) {
  const de = 'áàâãäéèêëíìîïóòôõöúùûüç';
  const para = 'aaaaaeeeeiiiiooooouuuuc';
  final b = StringBuffer();
  for (final c in texto.split('')) {
    final i = de.indexOf(c);
    b.write(i < 0 ? c : para[i]);
  }
  return b.toString();
}

class _CartaoCategoria extends StatelessWidget {
  const _CartaoCategoria({required this.categoria, required this.produtos, this.aoClicar});

  final Categoria categoria;
  final int produtos;

  /// null: o Operador só consulta, o cartão não abre a edição.
  final VoidCallback? aoClicar;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final c = categoria;
    return InkWell(
      onTap: aoClicar,
      borderRadius: BorderRadius.circular(12),
      child: Opacity(
        opacity: c.ativo ? 1 : .6,
        child: Cartao(
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: Paleta.laranja.withValues(alpha: .18),
                child: Text(c.nome.characters.first.toUpperCase(),
                    style: const TextStyle(color: Paleta.laranja, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.nome, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    const SizedBox(height: 2),
                    Text(
                      '$produtos ${produtos == 1 ? 'produto' : 'produtos'}${c.ativo ? '' : ' · inativa'}',
                      style: TextStyle(color: cores.textoSuave, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Criar ou renomear; na edição, também desativar ou reativar.
class _CategoriaDialogo extends StatefulWidget {
  const _CategoriaDialogo({required this.api, this.categoria, required this.produtos});

  final ApiCliente api;
  final Categoria? categoria;
  final int produtos;

  @override
  State<_CategoriaDialogo> createState() => _CategoriaDialogoState();
}

class _CategoriaDialogoState extends State<_CategoriaDialogo> {
  late final _nome = TextEditingController(text: widget.categoria?.nome ?? '');
  bool _salvando = false;
  String? _erro;

  Categoria? get _c => widget.categoria;

  @override
  void dispose() {
    _nome.dispose();
    super.dispose();
  }

  Future<void> _executar(Future<void> Function() acao) async {
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      await acao();
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  void _salvar() {
    final nome = _nome.text.trim();
    if (nome.isEmpty) {
      setState(() => _erro = 'Informe o nome da categoria.');
      return;
    }
    _executar(() => _c == null ? widget.api.criarCategoria(nome) : widget.api.renomearCategoria(_c!.id, nome));
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return AlertDialog(
      title: Text(_c == null ? 'Nova categoria' : 'Editar categoria'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('nomeCategoria'),
              controller: _nome,
              autofocus: true,
              onSubmitted: (_) => _salvar(),
              decoration: const InputDecoration(labelText: 'Nome', hintText: 'ex.: Bebidas'),
            ),
            if (_c != null) ...[
              const SizedBox(height: 10),
              Text(
                widget.produtos == 0
                    ? 'Nenhum produto nesta categoria.'
                    : '${widget.produtos} ${widget.produtos == 1 ? 'produto usa' : 'produtos usam'} esta categoria. '
                        'Desativar não muda esses produtos: ela só some das listas.',
                style: TextStyle(color: cores.textoSuave, fontSize: 12.5, height: 1.35),
              ),
            ],
            if (_erro != null) ...[
              const SizedBox(height: 8),
              Text(_erro!, key: const Key('erroCategoria'), style: TextStyle(color: tema.colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        if (_c != null)
          TextButton(
            key: const Key('ativarOuDesativarCategoria'),
            onPressed: _salvando
                ? null
                : () => _executar(() => _c!.ativo ? widget.api.desativarCategoria(_c!.id) : widget.api.ativarCategoria(_c!.id)),
            child: Text(_c!.ativo ? 'Desativar' : 'Reativar'),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
        FilledButton(key: const Key('salvarCategoria'), onPressed: _salvando ? null : _salvar, child: const Text('Salvar')),
      ],
    );
  }
}
