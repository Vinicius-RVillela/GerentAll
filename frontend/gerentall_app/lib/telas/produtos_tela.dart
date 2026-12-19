import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/fornecedor.dart';
import '../modelos/importacao.dart';
import '../modelos/produto.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import 'importar_planilha.dart';
import 'produto_formulario.dart';

enum _Ordem { codigo, nome, venda, margem, lucro }

/// Tabela de produtos: busca por nome, código interno ou código de barras,
/// filtro por categoria e fornecedor, ordenação pelas colunas. Clicar na
/// linha abre a edição.
class ProdutosTela extends StatefulWidget {
  const ProdutosTela({
    super.key,
    required this.api,
    this.aoSessaoExpirar,
    this.escolherPlanilha = escolherPlanilhaNoComputador,
  });

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  /// Nos testes, entra uma planilha pronta no lugar do seletor de arquivos.
  final EscolherPlanilha escolherPlanilha;

  @override
  State<ProdutosTela> createState() => _ProdutosTelaState();
}

class _ProdutosTelaState extends State<ProdutosTela> {
  /// Admin e Gerente cadastram e veem o custo; o Operador só consulta.
  bool get _gestao => widget.api.sessao?.ehGestao ?? false;

  final _busca = TextEditingController();
  Timer? _espera;
  bool _incluirInativos = false;
  bool _soPendenciaFiscal = false;
  String? _categoriaId;
  String? _fornecedorId;
  _Ordem _ordem = _Ordem.nome;
  bool _crescente = true;

  bool _carregando = true;
  String? _erro;
  List<Produto> _produtos = [];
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
      final (categorias, fornecedores) = await (
        widget.api.listarCategorias(),
        widget.api.listarFornecedores(),
      ).wait;
      if (mounted) {
        setState(() {
          _categorias = categorias;
          _fornecedores = fornecedores;
        });
      }
    } on Object {
      // Sem os filtros a tabela ainda funciona; o erro aparece em _carregar.
    }
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final lista = await widget.api.listarProdutos(
        busca: _busca.text,
        categoriaId: _categoriaId,
        fornecedorId: _fornecedorId,
        incluirInativos: _incluirInativos,
      );
      if (mounted) setState(() => _produtos = lista);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.sessaoExpirada && widget.aoSessaoExpirar != null) {
        widget.aoSessaoExpirar!();
        return;
      }
      setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  void _aoDigitar(String _) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 400), _carregar);
  }

  Future<void> _abrir([Produto? produto]) async {
    if (await ProdutoFormulario.abrir(context, widget.api, produto: produto)) {
      _carregar();
    }
  }

  Future<void> _importarPlanilha() async {
    if (await ImportarPlanilha.abrir(context, widget.api, TipoDeImportacao.produtos, widget.escolherPlanilha)) {
      _carregar();
    }
  }

  void _ordenarPor(_Ordem ordem) => setState(() {
    _crescente = _ordem == ordem ? !_crescente : true;
    _ordem = ordem;
  });

  List<Produto> get _ordenados {
    final lista = [
      for (final p in _produtos)
        if (!_soPendenciaFiscal || p.fiscal.pendencias.isNotEmpty) p,
    ];
    int comparar(Produto a, Produto b) => switch (_ordem) {
      _Ordem.codigo => a.codigo.compareTo(b.codigo),
      _Ordem.nome => a.nome.toLowerCase().compareTo(b.nome.toLowerCase()),
      _Ordem.venda => a.precoVenda.compareTo(b.precoVenda),
      _Ordem.margem => a.margemPercentual.compareTo(b.margemPercentual),
      _Ordem.lucro => (a.preco?.lucroLiquido ?? 0).compareTo(b.preco?.lucroLiquido ?? 0),
    };
    lista.sort((a, b) => _crescente ? comparar(a, b) : comparar(b, a));
    return lista;
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Produtos',
                style: tema.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 10),
              if (!_carregando && _erro == null)
                _Contador(quantidade: _produtos.length),
              const Spacer(),
              if (_gestao) ...[
                OutlinedButton.icon(
                  key: const Key('importarPlanilhaProdutos'),
                  onPressed: _importarPlanilha,
                  icon: const Icon(Icons.upload_file, size: 18),
                  label: const Text('Importar planilha'),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  key: const Key('novoProduto'),
                  onPressed: () => _abrir(),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Novo produto'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'Cadastro e tabela de preços',
            style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 340,
                child: TextField(
                  key: const Key('buscaProduto'),
                  controller: _busca,
                  onChanged: _aoDigitar,
                  decoration: const InputDecoration(
                    hintText: 'Nome, código interno ou de barras…',
                    prefixIcon: Icon(Icons.search, size: 20),
                  ),
                ),
              ),
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<String>(
                  key: const Key('filtroCategoria'),
                  initialValue: _categoriaId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Categoria',
                    prefixIcon: Icon(Icons.category_outlined, size: 18),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('Todas'),
                    ),
                    for (final c in _categorias)
                      DropdownMenuItem(value: c.id, child: Text(c.nome)),
                  ],
                  onChanged: (v) {
                    _categoriaId = v;
                    _carregar();
                  },
                ),
              ),
              SizedBox(
                width: 240,
                child: DropdownButtonFormField<String>(
                  key: const Key('filtroFornecedor'),
                  initialValue: _fornecedorId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Fornecedor',
                    prefixIcon: Icon(Icons.local_shipping_outlined, size: 18),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('Todos'),
                    ),
                    for (final f in _fornecedores)
                      DropdownMenuItem(
                        value: f.id,
                        child: Text(
                          '#${f.codigo} · ${f.nomeExibicao}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    _fornecedorId = v;
                    _carregar();
                  },
                ),
              ),
              FilterChip(
                label: const Text('Mostrar inativos'),
                selected: _incluirInativos,
                onSelected: (v) {
                  setState(() => _incluirInativos = v);
                  _carregar();
                },
              ),
              if (_gestao)
                FilterChip(
                  key: const Key('pendenciaFiscal'),
                  avatar: const Icon(Icons.receipt_long_outlined, size: 18),
                  label: Text('Sem dados fiscais (${_produtos.where((p) => p.fiscal.pendencias.isNotEmpty).length})'),
                  tooltip: 'Produtos que ainda não podem sair numa NFC-e',
                  selected: _soPendenciaFiscal,
                  onSelected: (v) => setState(() => _soPendenciaFiscal = v),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(child: _conteudo()),
        ],
      ),
    );
  }

  Widget _conteudo() {
    if (_carregando && _produtos.isEmpty) {
      return Center(
        child: CircularProgressIndicator(color: Paleta.destaque),
      );
    }
    if (_erro != null) {
      return _Aviso(
        icone: Icons.cloud_off,
        titulo: 'Não deu para carregar',
        texto: _erro!,
        acao: FilledButton.icon(
          onPressed: _carregar,
          icon: const Icon(Icons.refresh),
          label: const Text('Tentar de novo'),
        ),
      );
    }
    if (_soPendenciaFiscal && _produtos.isNotEmpty && _ordenados.isEmpty) {
      return const _Aviso(
        icone: Icons.verified_outlined,
        titulo: 'Todos com dados fiscais',
        texto: 'Nenhum produto desta lista está faltando NCM, CEST ou alíquota.',
      );
    }
    if (_produtos.isEmpty) {
      return const _Aviso(
        icone: Icons.inventory_2_outlined,
        titulo: 'Nenhum produto encontrado',
        texto: 'Tente outra busca ou cadastre um produto.',
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Cartao(
        child: LayoutBuilder(
          builder: (_, c) {
            // Em janelas estreitas, saem as colunas menos usadas.
            final colunas = _Colunas(larga: c.maxWidth >= 1000, comCusto: _gestao);
            final lista = _ordenados;
            return Column(
              children: [
                _Cabecalho(
                  colunas: colunas,
                  ordem: _ordem,
                  crescente: _crescente,
                  aoOrdenar: _ordenarPor,
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.separated(
                    itemCount: lista.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) => _Linha(
                      produto: lista[i],
                      colunas: colunas,
                      mostrarFiscal: _gestao,
                      aoClicar: _gestao ? () => _abrir(lista[i]) : null,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Colunas {
  const _Colunas({required this.larga, this.comCusto = true});
  final bool larga;

  /// Custo, margem e lucro: só para a Gestão (a API manda vazio para o Operador).
  final bool comCusto;
}

class _Cabecalho extends StatelessWidget {
  const _Cabecalho({
    required this.colunas,
    required this.ordem,
    required this.crescente,
    required this.aoOrdenar,
  });

  final _Colunas colunas;
  final _Ordem ordem;
  final bool crescente;
  final ValueChanged<_Ordem> aoOrdenar;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final estilo = TextStyle(
      color: cores.textoSuave,
      fontSize: 12,
      fontWeight: FontWeight.w800,
      letterSpacing: .4,
    );

    Widget titulo(
      String texto, {
      _Ordem? por,
      TextAlign alinhar = TextAlign.left,
    }) {
      final ativo = por != null && por == ordem;
      final rotulo = Row(
        mainAxisAlignment: alinhar == TextAlign.right
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          Flexible(
            child: Text(
              texto.toUpperCase(),
              style: estilo,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (ativo)
            Icon(
              crescente ? Icons.arrow_upward : Icons.arrow_downward,
              size: 14,
              color: Paleta.destaque,
            ),
        ],
      );
      return por == null
          ? rotulo
          : InkWell(onTap: () => aoOrdenar(por), child: rotulo);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
      child: Row(
        children: [
          SizedBox(width: 78, child: titulo('Código', por: _Ordem.codigo)),
          Expanded(flex: 4, child: titulo('Produto', por: _Ordem.nome)),
          if (colunas.larga)
            SizedBox(width: 130, child: titulo('Cód. de barras')),
          SizedBox(width: 44, child: titulo('Un.')),
          if (colunas.larga) Expanded(flex: 2, child: titulo('Categoria')),
          Expanded(flex: 3, child: titulo('Fornecedor')),
          if (colunas.comCusto) SizedBox(width: 96, child: titulo('Custo', alinhar: TextAlign.right)),
          SizedBox(
            width: 96,
            child: titulo('Venda', por: _Ordem.venda, alinhar: TextAlign.right),
          ),
          if (colunas.comCusto) ...[
          SizedBox(
            width: 84,
            child: titulo(
              'Margem',
              por: _Ordem.margem,
              alinhar: TextAlign.right,
            ),
          ),
          SizedBox(
            width: 96,
            child: titulo('Lucro líq.', por: _Ordem.lucro, alinhar: TextAlign.right),
          ),
          ],
          const SizedBox(width: 82),
        ],
      ),
    );
  }
}

class _Linha extends StatelessWidget {
  const _Linha({
    required this.produto,
    required this.colunas,
    this.mostrarFiscal = false,
    this.aoClicar,
  });

  final Produto produto;
  final _Colunas colunas;

  /// Mostra o aviso de dados fiscais faltando (só para quem cadastra).
  final bool mostrarFiscal;

  /// null: o Operador só consulta, a linha não abre o formulário.
  final VoidCallback? aoClicar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final p = produto;
    final numeros = const [FontFeature.tabularFigures()];
    final suave = TextStyle(color: cores.textoSuave, fontSize: 12.5);

    return InkWell(
      onTap: aoClicar,
      borderRadius: BorderRadius.circular(8),
      child: Opacity(
        opacity: p.ativo ? 1 : .55,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          child: Row(
            children: [
              SizedBox(
                width: 78,
                child: Text(
                  codigoInterno(p.codigo),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Paleta.destaque,
                    fontFeatures: numeros,
                  ),
                ),
              ),
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            p.nome,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (mostrarFiscal && p.fiscal.pendencias.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Tooltip(
                              message: p.fiscal.pendencias.join('\n'),
                              child: Icon(
                                Icons.receipt_long_outlined,
                                key: Key('semFiscal-${p.codigo}'),
                                size: 16,
                                color: tema.colorScheme.error,
                                semanticLabel: 'Faltam dados fiscais',
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (p.descricao != null)
                      Text(
                        p.descricao!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: suave,
                      ),
                  ],
                ),
              ),
              if (colunas.larga)
                SizedBox(
                  width: 130,
                  child: Text(
                    p.codigoBarras ?? '—',
                    style: suave.copyWith(fontFeatures: numeros),
                  ),
                ),
              SizedBox(width: 44, child: Text(p.unidade.api, style: suave)),
              if (colunas.larga)
                Expanded(
                  flex: 2,
                  child: Text(
                    p.categoriaNome ?? '—',
                    overflow: TextOverflow.ellipsis,
                    style: suave,
                  ),
                ),
              Expanded(
                flex: 3,
                child: Text(
                  p.fornecedorNome == null
                      ? '—'
                      : '#${p.fornecedorCodigo} · ${p.fornecedorNome}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: suave,
                ),
              ),
              if (colunas.comCusto)
                SizedBox(
                  width: 96,
                  child: Text(
                    dinheiro(p.precoCusto),
                    textAlign: TextAlign.right,
                    style: suave.copyWith(fontFeatures: numeros),
                  ),
                ),
              SizedBox(
                width: 96,
                child: Text(
                  dinheiro(p.precoVenda),
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontFeatures: numeros,
                  ),
                ),
              ),
              if (colunas.comCusto) ...[
              SizedBox(
                width: 84,
                child: Tooltip(
                  message: 'Margem bruta, sobre a venda'
                      '${p.markupPercentual == null ? '' : ' · markup ${numeroBr(p.markupPercentual!, casas: 1)}%'}',
                  child: Text(
                    p.precoCusto == 0
                        ? '—'
                        : '${numeroBr(p.margemPercentual, casas: 1)}%',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontFeatures: numeros,
                      fontWeight: FontWeight.w600,
                      color: p.margemPercentual < 0
                          ? tema.colorScheme.error
                          : null,
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 96,
                child: Text(
                  p.preco == null ? '—' : dinheiro(p.preco!.lucroLiquido),
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontFeatures: numeros,
                    fontWeight: FontWeight.w700,
                    color: (p.preco?.lucroLiquido ?? 0) < 0 ? tema.colorScheme.error : Paleta.destaque,
                  ),
                ),
              ),
              ],
              SizedBox(
                width: 82,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _Etiqueta(ativo: p.ativo),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta({required this.ativo});

  final bool ativo;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: ativo ? cores.etiquetaAtivo : cores.etiquetaInativo,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        ativo ? 'Ativo' : 'Inativo',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: ativo ? cores.etiquetaAtivoTexto : cores.etiquetaInativoTexto,
        ),
      ),
    );
  }
}

class _Contador extends StatelessWidget {
  const _Contador({required this.quantidade});

  final int quantidade;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(
        color: cores.controleFundo,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cores.controleBorda),
      ),
      child: Text(
        '$quantidade',
        style: TextStyle(color: cores.textoSuave, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({
    required this.icone,
    required this.titulo,
    required this.texto,
    this.acao,
  });

  final IconData icone;
  final String titulo;
  final String texto;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icone, size: 52, color: cores.textoSuave),
          const SizedBox(height: 12),
          Text(titulo, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            texto,
            textAlign: TextAlign.center,
            style: TextStyle(color: cores.textoSuave),
          ),
          if (acao != null) ...[const SizedBox(height: 16), acao!],
        ],
      ),
    );
  }
}
