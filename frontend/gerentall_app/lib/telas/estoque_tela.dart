import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/estoque.dart';
import '../modelos/fiscal.dart';
import '../modelos/fornecedor.dart';
import '../modelos/produto.dart';
import '../modelos/sessao.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import 'contagem_de_estoque.dart';
import 'estoque_produto.dart';

/// Saldo de todos os produtos, com os totais no topo, filtros (abaixo do
/// mínimo, zerados, vencendo) e o extrato de cada um ao clicar.
class EstoqueTela extends StatefulWidget {
  const EstoqueTela({super.key, required this.api, required this.sessao, this.aoSessaoExpirar});

  final ApiCliente api;
  final Sessao sessao;
  final VoidCallback? aoSessaoExpirar;

  @override
  State<EstoqueTela> createState() => _EstoqueTelaState();
}

class _EstoqueTelaState extends State<EstoqueTela> {
  final _busca = TextEditingController();
  Timer? _espera;
  FiltroDeSituacao _situacao = FiltroDeSituacao.todos;
  String? _categoriaId;
  String? _fornecedorId;

  bool _carregando = true;
  String? _erro;
  List<SaldoDeEstoque> _saldos = [];
  List<SaldoDeEstoque> _todos = [];   // para os totais do topo, sem filtro
  List<Categoria> _categorias = [];
  List<Fornecedor> _fornecedores = [];

  @override
  void initState() {
    super.initState();
    _carregarFiltros();
    _carregar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _busca.dispose();
    super.dispose();
  }

  Future<void> _carregarFiltros() async {
    try {
      final (c, f) = await (widget.api.listarCategorias(), widget.api.listarFornecedores()).wait;
      if (mounted) {
        setState(() {
          _categorias = c;
          _fornecedores = f;
        });
      }
    } on Object {
      // sem filtros, a tabela funciona igual
    }
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      // Com filtro, os totais do topo vêm da lista inteira: as duas ao mesmo tempo.
      final filtrada = widget.api.listarEstoque(
        busca: _busca.text,
        categoriaId: _categoriaId,
        fornecedorId: _fornecedorId,
        situacao: _situacao,
      );
      final inteira = _temFiltro ? widget.api.listarEstoque() : filtrada;
      final (lista, todos) = await (filtrada, inteira).wait;
      if (!mounted) return;
      setState(() {
        _saldos = lista;
        _todos = todos;
      });
    } on ApiException catch (e) {
      _tratarErro(e);
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  void _tratarErro(ApiException erro) {
    if (!mounted) return;
    if (erro.sessaoExpirada && widget.aoSessaoExpirar != null) {
      widget.aoSessaoExpirar!();
      return;
    }
    setState(() => _erro = erro.mensagem);
  }

  bool get _gestao => widget.sessao.ehGestao;

  bool get _temFiltro =>
      _busca.text.trim().isNotEmpty || _categoriaId != null || _fornecedorId != null || _situacao != FiltroDeSituacao.todos;

  void _aoDigitar(String _) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 400), _carregar);
  }

  Future<void> _abrir(SaldoDeEstoque s) async {
    await EstoqueDoProduto.abrir(context, widget.api, s, podeAjustar: widget.sessao.podeAjustarEstoque);
    _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final valorTotal = _todos.fold<double>(0, (t, s) => t + s.valorEmEstoque);

    return LayoutBuilder(
      builder: (context, limites) => limites.maxWidth < _larguraDeCelular ? _compacta() : _completa(tema, cores, valorTotal),
    );
  }

  /// Abaixo disto (celular em pé) a tabela não cabe: vira lista.
  static const _larguraDeCelular = 700.0;

  /// Celular: busca, filtro de situação e uma lista de cartões. Totais,
  /// categoria e fornecedor ficam no computador.
  Widget _compacta() {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Estoque', style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          TextField(
            key: const Key('buscaEstoque'),
            controller: _busca,
            onChanged: _aoDigitar,
            decoration: const InputDecoration(
              hintText: 'Nome, código interno ou de barras…',
              prefixIcon: Icon(Icons.search, size: 20),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<FiltroDeSituacao>(
              key: const Key('filtroSituacao'),
              showSelectedIcon: false,
              segments: [
                for (final f in FiltroDeSituacao.values) ButtonSegment(value: f, label: Text(f.rotulo)),
              ],
              selected: {_situacao},
              onSelectionChanged: (s) => _filtrar(s.first),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(child: _conteudo(compacta: true)),
        ],
      ),
    );
  }

  Widget _completa(ThemeData tema, CoresGerentAll cores, double valorTotal) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Estoque', style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text('Saldo de cada produto, validade e movimentações',
              style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave)),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              // Custo da mercadoria: a API só manda para Gerente e Admin.
              if (_gestao)
                _Total(
                  chave: 'totalValor',
                  icone: Icons.payments_outlined,
                  titulo: 'Valor em estoque (custo)',
                  valor: dinheiro(valorTotal),
                ),
              _Total(
                chave: 'totalAbaixo',
                icone: Icons.trending_down,
                titulo: 'Abaixo do mínimo',
                valor: '${_todos.where((s) => s.situacao == SituacaoDoEstoque.abaixoDoMinimo).length}',
                cor: Paleta.destaque,
                aoTocar: () => _filtrar(FiltroDeSituacao.abaixoDoMinimo),
              ),
              _Total(
                chave: 'totalZerados',
                icone: Icons.remove_shopping_cart_outlined,
                titulo: 'Zerados',
                valor: '${_todos.where((s) => s.situacao == SituacaoDoEstoque.zerado).length}',
                cor: tema.colorScheme.error,
                aoTocar: () => _filtrar(FiltroDeSituacao.zerado),
              ),
              _Total(
                chave: 'totalVencendo',
                icone: Icons.event_busy_outlined,
                titulo: 'Com lote vencendo',
                valor: '${_todos.where((s) => s.lotesVencendo > 0).length}',
                cor: tema.colorScheme.error,
                aoTocar: () => _filtrar(FiltroDeSituacao.vencendo),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 320,
                child: TextField(
                  key: const Key('buscaEstoque'),
                  controller: _busca,
                  onChanged: _aoDigitar,
                  decoration: const InputDecoration(
                    hintText: 'Nome, código interno ou de barras…',
                    prefixIcon: Icon(Icons.search, size: 20),
                  ),
                ),
              ),
              SizedBox(
                width: 190,
                child: DropdownButtonFormField<String>(
                  initialValue: _categoriaId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Categoria'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Todas')),
                    for (final c in _categorias) DropdownMenuItem(value: c.id, child: Text(c.nome)),
                  ],
                  onChanged: (v) {
                    _categoriaId = v;
                    _carregar();
                  },
                ),
              ),
              SizedBox(
                width: 230,
                child: DropdownButtonFormField<String>(
                  initialValue: _fornecedorId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Fornecedor'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Todos')),
                    for (final f in _fornecedores)
                      DropdownMenuItem(
                        value: f.id,
                        child: Text('#${f.codigo} · ${f.nomeExibicao}', overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) {
                    _fornecedorId = v;
                    _carregar();
                  },
                ),
              ),
              SegmentedButton<FiltroDeSituacao>(
                key: const Key('filtroSituacao'),
                showSelectedIcon: false,
                segments: [
                  for (final f in FiltroDeSituacao.values) ButtonSegment(value: f, label: Text(f.rotulo)),
                ],
                selected: {_situacao},
                onSelectionChanged: (s) => _filtrar(s.first),
              ),
              if (_gestao)
                OutlinedButton.icon(
                  key: const Key('abrirInventario'),
                  onPressed: () async {
                    await showDialog<void>(context: context, builder: (_) => ContagemDeEstoqueDialogo(api: widget.api));
                    if (mounted) _carregar();
                  },
                  icon: const Icon(Icons.fact_check_outlined, size: 18),
                  label: const Text('Inventário'),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(child: _conteudo()),
        ],
      ),
    );
  }

  void _filtrar(FiltroDeSituacao f) {
    setState(() => _situacao = f);
    _carregar();
  }

  Widget _conteudo({bool compacta = false}) {
    final cores = CoresGerentAll.of(context);
    if (_carregando && _saldos.isEmpty) {
      return Center(child: CircularProgressIndicator(color: Paleta.destaque));
    }
    if (_erro != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_erro!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 10),
          FilledButton(onPressed: _carregar, child: const Text('Tentar de novo')),
        ]),
      );
    }
    if (_saldos.isEmpty) {
      return Center(child: Text('Nenhum produto com esse filtro.', style: TextStyle(color: cores.textoSuave)));
    }
    if (compacta) {
      return ListView.separated(
        padding: const EdgeInsets.only(bottom: 20),
        itemCount: _saldos.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) => _LinhaCompacta(saldo: _saldos[i], aoClicar: () => _abrir(_saldos[i])),
      );
    }
    final estilo = TextStyle(color: cores.textoSuave, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .4);
    Widget cab(String t, double? w, {bool direita = false}) {
      final texto = Text(t.toUpperCase(), style: estilo, textAlign: direita ? TextAlign.right : TextAlign.left);
      return w == null ? Expanded(child: texto) : SizedBox(width: w, child: texto);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Cartao(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
              child: Row(children: [
                cab('Código', 72),
                cab('Produto', null),
                cab('Fornecedor', 200),
                cab('Saldo', 100, direita: true),
                cab('Mínimo', 80, direita: true),
                if (_gestao) cab('Valor', 110, direita: true),
                cab('Próxima validade', 150, direita: true),
                const SizedBox(width: 130),
              ]),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                itemCount: _saldos.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) =>
                    _Linha(saldo: _saldos[i], comValor: _gestao, aoClicar: () => _abrir(_saldos[i])),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.chave, required this.icone, required this.titulo, required this.valor, this.cor, this.aoTocar});

  final String chave;
  final IconData icone;
  final String titulo;
  final String valor;
  final Color? cor;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return SizedBox(
      width: 230,
      child: InkWell(
        onTap: aoTocar,
        borderRadius: BorderRadius.circular(12),
        child: Cartao(
          child: Row(
            children: [
              Icon(icone, color: cor ?? Paleta.destaque),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: TextStyle(color: cores.textoSuave, fontSize: 12)),
                    Text(valor, key: Key(chave), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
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

class _Linha extends StatelessWidget {
  const _Linha({required this.saldo, required this.aoClicar, this.comValor = true});

  final SaldoDeEstoque saldo;
  final bool comValor;
  final VoidCallback aoClicar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final s = saldo;
    const numeros = [FontFeature.tabularFigures()];
    final suave = TextStyle(color: cores.textoSuave, fontSize: 12.5, fontFeatures: numeros);
    final erro = tema.colorScheme.error;

    final (etiqueta, corEtiqueta) = switch (s.situacao) {
      SituacaoDoEstoque.zerado => ('Zerado', erro),
      SituacaoDoEstoque.abaixoDoMinimo => ('Abaixo do mínimo', Paleta.destaque),
      SituacaoDoEstoque.ok => ('OK', cores.textoSuave),
    };
    final vencendo = s.lotesVencendo > 0;

    return InkWell(
      onTap: aoClicar,
      child: Opacity(
        opacity: s.ativo ? 1 : .55,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          child: Row(
            children: [
              SizedBox(
                width: 72,
                child: Text(codigoInterno(s.codigo),
                    style: TextStyle(color: Paleta.destaque, fontWeight: FontWeight.w700, fontFeatures: numeros)),
              ),
              Expanded(
                child: Text(s.nome, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              SizedBox(
                width: 200,
                child: Text(s.fornecedorNome == null ? '—' : '#${s.fornecedorCodigo} · ${s.fornecedorNome}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: suave),
              ),
              SizedBox(
                width: 100,
                child: Text('${quantidade(s.saldo)} ${s.unidade.api}',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontFeatures: numeros,
                      color: s.situacao == SituacaoDoEstoque.ok ? null : corEtiqueta,
                    )),
              ),
              SizedBox(width: 80, child: Text(quantidade(s.estoqueMinimo), textAlign: TextAlign.right, style: suave)),
              if (comValor)
                SizedBox(width: 110, child: Text(dinheiro(s.valorEmEstoque), textAlign: TextAlign.right, style: suave)),
              SizedBox(
                width: 150,
                child: Text(
                  s.proximaValidade == null
                      ? '—'
                      : '${dataBr(s.proximaValidade!)}${s.diasParaVencer! < 0 ? ' (vencido)' : ' (${s.diasParaVencer}d)'}',
                  textAlign: TextAlign.right,
                  style: suave.copyWith(color: vencendo ? erro : null, fontWeight: vencendo ? FontWeight.w700 : null),
                ),
              ),
              SizedBox(
                width: 130,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: corEtiqueta.withValues(alpha: .15),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(etiqueta,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: corEtiqueta)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Uma linha do estoque no celular: nome e código em cima, saldo à direita,
/// validade embaixo quando houver.
class _LinhaCompacta extends StatelessWidget {
  const _LinhaCompacta({required this.saldo, required this.aoClicar});

  final SaldoDeEstoque saldo;
  final VoidCallback aoClicar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final s = saldo;
    const numeros = [FontFeature.tabularFigures()];
    final suave = TextStyle(color: cores.textoSuave, fontSize: 12.5, fontFeatures: numeros);
    final erro = tema.colorScheme.error;
    final corSaldo = switch (s.situacao) {
      SituacaoDoEstoque.zerado => erro,
      SituacaoDoEstoque.abaixoDoMinimo => Paleta.destaque,
      SituacaoDoEstoque.ok => null,
    };
    final vencendo = s.lotesVencendo > 0;

    return InkWell(
      onTap: aoClicar,
      child: Opacity(
        opacity: s.ativo ? 1 : .55,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.nome, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(
                      [
                        codigoInterno(s.codigo),
                        if (s.proximaValidade != null)
                          'val. ${dataBr(s.proximaValidade!)}${s.diasParaVencer! < 0 ? ' (vencido)' : ''}',
                      ].join(' · '),
                      style: suave.copyWith(color: vencendo ? erro : null, fontWeight: vencendo ? FontWeight.w700 : null),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${quantidade(s.saldo)} ${s.unidade.api}',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, fontFeatures: numeros, color: corSaldo)),
                  Text('mín. ${quantidade(s.estoqueMinimo)}', style: suave),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
