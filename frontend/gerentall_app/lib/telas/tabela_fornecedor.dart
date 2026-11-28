import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/fornecedor.dart';
import '../modelos/produto.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import 'produto_formulario.dart';

/// A tabela de produtos de um fornecedor. Dá para trazer um produto já
/// cadastrado só pelo código interno, cadastrar um novo já ligado a ele,
/// abrir a edição de cada um e tirar da tabela.
class TabelaDoFornecedor extends StatefulWidget {
  const TabelaDoFornecedor({super.key, required this.api, required this.fornecedor});

  final ApiCliente api;
  final Fornecedor fornecedor;

  static Future<void> abrir(BuildContext context, ApiCliente api, Fornecedor fornecedor) => showDialog<void>(
        context: context,
        builder: (_) => TabelaDoFornecedor(api: api, fornecedor: fornecedor),
      );

  @override
  State<TabelaDoFornecedor> createState() => _TabelaDoFornecedorState();
}

class _TabelaDoFornecedorState extends State<TabelaDoFornecedor> {
  final _codigo = TextEditingController();
  List<Produto> _produtos = [];
  bool _carregando = true;
  String? _erro;

  Produto? _encontrado;
  String? _mensagemBusca;
  bool _buscando = false;

  Fornecedor get _f => widget.fornecedor;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _codigo.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() => _carregando = true);
    try {
      final lista = await widget.api.listarProdutos(fornecedorId: _f.id, incluirInativos: true);
      if (mounted) {
        setState(() {
          _produtos = lista;
          _erro = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _buscar() async {
    final codigo = int.tryParse(_codigo.text.trim());
    if (codigo == null) {
      setState(() {
        _encontrado = null;
        _mensagemBusca = 'Digite o código interno (só números).';
      });
      return;
    }
    setState(() {
      _buscando = true;
      _mensagemBusca = null;
    });
    try {
      final p = await widget.api.buscarProdutoPorCodigo(codigo);
      if (mounted) setState(() => _encontrado = p);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _encontrado = null;
          _mensagemBusca = e.status == 404 ? 'Nenhum produto com o código ${codigoInterno(codigo)}.' : e.mensagem;
        });
      }
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  Future<void> _adicionar(Produto p) async {
    try {
      await widget.api.trocarFornecedorDoProduto(p.id, _f.id);
      if (!mounted) return;
      setState(() {
        _encontrado = null;
        _codigo.clear();
        _mensagemBusca = '${p.nome} entrou na tabela.';
      });
      _carregar();
    } on ApiException catch (e) {
      if (mounted) setState(() => _mensagemBusca = e.mensagem);
    }
  }

  Future<void> _tirar(Produto p) async {
    try {
      await widget.api.trocarFornecedorDoProduto(p.id, null);
      _carregar();
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    }
  }

  Future<void> _novo() async {
    if (await ProdutoFormulario.abrir(context, widget.api, fornecedorInicial: _f.id)) _carregar();
  }

  Future<void> _editar(Produto p) async {
    if (await ProdutoFormulario.abrir(context, widget.api, produto: p)) _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final tamanho = MediaQuery.sizeOf(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: SizedBox(
        width: tamanho.width < 1100 ? tamanho.width - 48 : 1040,
        height: tamanho.height < 808 ? tamanho.height - 48 : 760,
        child: Painel(
          padding: const EdgeInsets.fromLTRB(26, 16, 16, 18),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text('Tabela do fornecedor',
                        style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Paleta.laranja.withValues(alpha: .15),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text('#${_f.codigo} · ${_f.nomeExibicao}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Paleta.laranja, fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Fechar',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Text(
                  'Produtos que a loja compra deste fornecedor. Digite o código interno para trazer '
                  'um produto já cadastrado, ou cadastre um novo direto aqui.',
                  style: TextStyle(color: cores.textoSuave),
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 220,
                      child: TextField(
                        key: const Key('codigoParaAdicionar'),
                        controller: _codigo,
                        keyboardType: TextInputType.number,
                        onSubmitted: (_) => _buscar(),
                        decoration: const InputDecoration(
                          labelText: 'Código interno',
                          hintText: 'ex.: 12',
                          prefixIcon: Icon(Icons.pin_outlined, size: 20),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: OutlinedButton.icon(
                        key: const Key('buscarCodigo'),
                        onPressed: _buscando ? null : _buscar,
                        icon: const Icon(Icons.search, size: 18),
                        label: const Text('Buscar'),
                      ),
                    ),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: FilledButton.icon(
                        key: const Key('novoProdutoNaTabela'),
                        onPressed: _novo,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Cadastrar produto novo'),
                      ),
                    ),
                  ],
                ),
                if (_mensagemBusca != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_mensagemBusca!, key: const Key('mensagemBusca'), style: TextStyle(color: cores.textoSuave)),
                  ),
                if (_encontrado != null) ...[
                  const SizedBox(height: 10),
                  _Encontrado(produto: _encontrado!, fornecedor: _f, aoAdicionar: () => _adicionar(_encontrado!)),
                ],
                const SizedBox(height: 14),
                Expanded(child: _tabela()),
                const SizedBox(height: 8),
                Text('${_produtos.length} produto${_produtos.length == 1 ? '' : 's'} na tabela',
                    style: TextStyle(color: cores.textoSuave, fontSize: 12)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tabela() {
    final cores = CoresGerentAll.of(context);
    if (_carregando && _produtos.isEmpty) {
      return const Center(child: CircularProgressIndicator(color: Paleta.laranja));
    }
    if (_erro != null) {
      return Center(child: Text(_erro!, style: TextStyle(color: Theme.of(context).colorScheme.error)));
    }
    if (_produtos.isEmpty) {
      return Center(
        child: Text('Nenhum produto ainda. Traga pelo código interno ou cadastre um novo.',
            style: TextStyle(color: cores.textoSuave)),
      );
    }
    final estilo = TextStyle(color: cores.textoSuave, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .4);
    Widget cab(String t, double? largura, {bool direita = false}) {
      final texto = Text(t.toUpperCase(), style: estilo, textAlign: direita ? TextAlign.right : TextAlign.left);
      return largura == null ? Expanded(child: texto) : SizedBox(width: largura, child: texto);
    }

    return Cartao(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
            child: Row(children: [
              cab('Código', 70),
              cab('Produto', null),
              cab('Cód. de barras', 130),
              cab('Un.', 40),
              cab('Custo', 92, direita: true),
              cab('Venda', 92, direita: true),
              cab('Margem', 76, direita: true),
              cab('Lucro líq.', 96, direita: true),
              const SizedBox(width: 48),
            ]),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.separated(
              itemCount: _produtos.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) => _LinhaDaTabela(
                produto: _produtos[i],
                aoClicar: () => _editar(_produtos[i]),
                aoTirar: () => _tirar(_produtos[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// O produto achado pelo código, antes de entrar na tabela.
class _Encontrado extends StatelessWidget {
  const _Encontrado({required this.produto, required this.fornecedor, required this.aoAdicionar});

  final Produto produto;
  final Fornecedor fornecedor;
  final VoidCallback aoAdicionar;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final p = produto;
    final jaEsta = p.fornecedorId == fornecedor.id;
    final deOutro = p.fornecedorId != null && !jaEsta;

    return Container(
      key: const Key('produtoEncontrado'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cores.controleFundo,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Paleta.laranja.withValues(alpha: .5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${codigoInterno(p.codigo)} · ${p.nome}', style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(
                  [
                    p.unidade.rotulo,
                    if (p.codigoBarras != null) 'EAN ${p.codigoBarras}',
                    ?p.categoriaNome,
                    'custo ${dinheiro(p.precoCusto)}',
                    'venda ${dinheiro(p.precoVenda)}',
                    'margem ${numeroBr(p.margemPercentual, casas: 1)}%',
                  ].join(' · '),
                  style: TextStyle(color: cores.textoSuave, fontSize: 12.5),
                ),
                if (deOutro)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Hoje está na tabela de #${p.fornecedorCodigo} · ${p.fornecedorNome}. Ao adicionar, passa para esta.',
                      style: const TextStyle(color: Paleta.laranja, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (jaEsta)
            Text('Já está nesta tabela.', style: TextStyle(color: cores.textoSuave))
          else
            FilledButton.icon(
              key: const Key('adicionarNaTabela'),
              onPressed: aoAdicionar,
              icon: const Icon(Icons.playlist_add, size: 18),
              label: const Text('Adicionar à tabela'),
            ),
        ],
      ),
    );
  }
}

class _LinhaDaTabela extends StatelessWidget {
  const _LinhaDaTabela({required this.produto, required this.aoClicar, required this.aoTirar});

  final Produto produto;
  final VoidCallback aoClicar;
  final VoidCallback aoTirar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final p = produto;
    const numeros = [FontFeature.tabularFigures()];
    final suave = TextStyle(color: cores.textoSuave, fontSize: 12.5, fontFeatures: numeros);
    final lucro = p.preco?.lucroLiquido;

    Widget valor(String texto, double largura, {TextStyle? estilo}) => SizedBox(
          width: largura,
          child: Text(texto, textAlign: TextAlign.right, style: estilo ?? suave),
        );

    return InkWell(
      onTap: aoClicar,
      child: Opacity(
        opacity: p.ativo ? 1 : .55,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Row(
            children: [
              SizedBox(
                width: 70,
                child: Text(codigoInterno(p.codigo),
                    style: const TextStyle(color: Paleta.laranja, fontWeight: FontWeight.w700, fontFeatures: numeros)),
              ),
              Expanded(
                child: Text(p.ativo ? p.nome : '${p.nome} (inativo)',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              SizedBox(width: 130, child: Text(p.codigoBarras ?? '—', style: suave)),
              SizedBox(width: 40, child: Text(p.unidade.api, style: suave)),
              valor(dinheiro(p.precoCusto), 92),
              valor(dinheiro(p.precoVenda), 92,
                  estilo: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: numeros)),
              valor(p.precoCusto == 0 ? '—' : '${numeroBr(p.margemPercentual, casas: 1)}%', 76),
              valor(lucro == null ? '—' : dinheiro(lucro), 96,
                  estilo: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontFeatures: numeros,
                    color: (lucro ?? 0) < 0 ? tema.colorScheme.error : Paleta.laranja,
                  )),
              SizedBox(
                width: 48,
                child: IconButton(
                  key: Key('tirar-${p.codigo}'),
                  tooltip: 'Tirar da tabela',
                  onPressed: aoTirar,
                  icon: const Icon(Icons.remove_circle_outline, size: 18),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
