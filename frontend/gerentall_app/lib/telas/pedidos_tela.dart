import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_cliente.dart';
import '../modelos/contas.dart';
import '../modelos/estoque.dart';
import '../modelos/fiscal.dart';
import '../modelos/fornecedor.dart';
import '../modelos/pedidos.dart';
import '../modelos/produto.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import 'contas_a_pagar_tela.dart';
import 'devolucoes.dart';

/// Algarismos da mesma largura: os valores ficam alinhados na coluna.
const _numeros = [FontFeature.tabularFigures()];

/// Arredonda em centavos como a API (meio para cima).
double _centavos(double v) => (v * 100 + 1e-9).roundToDouble() / 100;

enum _FiltroDePedidos {
  abertos('Em aberto'),
  recebidos('Recebidos'),
  cancelados('Cancelados'),
  todos('Todos');

  const _FiltroDePedidos(this.rotulo);
  final String rotulo;

  bool aceita(Pedido p) => switch (this) {
    abertos => p.status.aberto,
    recebidos => p.status == StatusDoPedido.recebido,
    cancelados => p.status == StatusDoPedido.cancelado,
    todos => true,
  };
}

/// Pedidos de compra ao fornecedor, montados pela tabela dele.
class PedidosTela extends StatefulWidget {
  const PedidosTela({super.key, required this.api, this.aoSessaoExpirar, this.salvar = salvarNoComputador});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;
  final SalvarDocumento salvar;

  @override
  State<PedidosTela> createState() => _PedidosTelaState();
}

class _PedidosTelaState extends State<PedidosTela> {
  _FiltroDePedidos _filtro = _FiltroDePedidos.abertos;
  List<Pedido> _pedidos = [];
  bool _carregando = true;
  String? _erro;
  String? _mensagem;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() => _carregando = true);
    try {
      final lista = await widget.api.listarPedidos();
      if (mounted) {
        setState(() {
          _pedidos = lista;
          _erro = null;
        });
      }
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

  Future<void> _novo() async {
    final fornecedor = await _EscolherFornecedor.abrir(context, widget.api);
    if (fornecedor == null || !mounted) return;
    final salvo = await EditorDePedido.abrir(
      context,
      widget.api,
      fornecedorId: fornecedor.id,
      fornecedorNome: fornecedor.nomeFantasia ?? fornecedor.razaoSocial,
    );
    if (salvo == null || !mounted) return;
    setState(() => _mensagem = 'Pedido nº ${salvo.numero} criado.');
    await _carregar();
    if (mounted) await _abrir(salvo);
  }

  Future<void> _abrir(Pedido p) async {
    final mudou = await DetalheDoPedido.abrir(context, widget.api, p.id, salvar: widget.salvar);
    if (mudou && mounted) _carregar();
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
              Text('Pedidos de compra', style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              const Spacer(),
              IconButton(
                tooltip: 'Atualizar',
                onPressed: _carregando ? null : _carregar,
                icon: const Icon(Icons.refresh),
              ),
              const SizedBox(width: 6),
              FilledButton.icon(
                key: const Key('novoPedido'),
                onPressed: _novo,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Novo pedido'),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'Peça pela tabela do fornecedor: o que já veio nas notas dele, com o último preço pago',
            style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              SegmentedButton<_FiltroDePedidos>(
                showSelectedIcon: false,
                segments: [for (final f in _FiltroDePedidos.values) ButtonSegment(value: f, label: Text(f.rotulo))],
                selected: {_filtro},
                onSelectionChanged: (s) => setState(() => _filtro = s.first),
              ),
              const SizedBox(width: 14),
              if (_mensagem != null)
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _mensagem!,
                      key: const Key('mensagemPedidos'),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Paleta.destaque, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(child: _tabela()),
        ],
      ),
    );
  }

  Widget _tabela() {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    if (_carregando && _pedidos.isEmpty) {
      return Center(child: CircularProgressIndicator(color: Paleta.destaque));
    }
    if (_erro != null) {
      return Center(
        child: Text(_erro!, style: TextStyle(color: tema.colorScheme.error)),
      );
    }
    final lista = _pedidos.where(_filtro.aceita).toList();
    if (lista.isEmpty) {
      return Center(
        child: Text(
          _filtro == _FiltroDePedidos.abertos ? 'Nenhum pedido em aberto.' : 'Nenhum pedido neste filtro.',
          style: TextStyle(color: cores.textoSuave),
        ),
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
              child: Row(
                children: [
                  cab('Nº', 70),
                  cab('Fornecedor', null),
                  cab('Criado em', 110),
                  cab('Itens', 70, direita: true),
                  cab('Estimado', 130, direita: true),
                  const SizedBox(width: 18),
                  cab('Situação', 160),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: Material(
                type: MaterialType.transparency,
                child: ListView.separated(
                  itemCount: lista.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) => _LinhaDoPedido(pedido: lista[i], aoAbrir: () => _abrir(lista[i])),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LinhaDoPedido extends StatelessWidget {
  const _LinhaDoPedido({required this.pedido, required this.aoAbrir});
  final Pedido pedido;
  final VoidCallback aoAbrir;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final p = pedido;
    return InkWell(
      key: Key('pedido-${p.numero}'),
      onTap: aoAbrir,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 70,
              child: Text(
                '${p.numero}',
                style: const TextStyle(fontWeight: FontWeight.w800, fontFeatures: _numeros),
              ),
            ),
            Expanded(
              child: Text(
                p.fornecedorNome,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            SizedBox(
              width: 110,
              child: Text(dataBr(p.criadoEm), style: const TextStyle(fontFeatures: _numeros)),
            ),
            SizedBox(
              width: 70,
              child: Text(
                '${p.quantidadeDeItens}',
                textAlign: TextAlign.right,
                style: const TextStyle(fontFeatures: _numeros),
              ),
            ),
            SizedBox(
              width: 130,
              child: Text(
                dinheiro(p.valorEstimado),
                textAlign: TextAlign.right,
                style: const TextStyle(fontWeight: FontWeight.w800, fontFeatures: _numeros),
              ),
            ),
            const SizedBox(width: 18),
            SizedBox(
              width: 160,
              child: Text(
                p.status == StatusDoPedido.recebido && p.notaNumero != null
                    ? 'Recebido (NF-e ${p.notaNumero})'
                    : p.status.rotulo,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: _corDoStatus(p.status, cores), fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Color _corDoStatus(StatusDoPedido s, CoresGerentAll cores) => switch (s) {
  StatusDoPedido.rascunho => cores.textoSuave,
  StatusDoPedido.enviado => Paleta.destaque,
  StatusDoPedido.recebido => const Color(0xFF3FB27F),
  StatusDoPedido.cancelado => cores.textoSuave,
};

/// O aviso de que o preço é o da última compra.
class AvisoDePreco extends StatelessWidget {
  const AvisoDePreco({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: Container(
      key: const Key('avisoDePreco'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Paleta.destaque.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Paleta.destaque.withValues(alpha: .5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: Paleta.destaque, size: 20),
          SizedBox(width: 10),
          Expanded(child: Text(avisoDePreco)),
        ],
      ),
    ),
  );
}

/// Escolhe o fornecedor do pedido novo.
class _EscolherFornecedor extends StatefulWidget {
  const _EscolherFornecedor({required this.fornecedores});
  final List<Fornecedor> fornecedores;

  static Future<Fornecedor?> abrir(BuildContext context, ApiCliente api) async {
    List<Fornecedor> fornecedores;
    try {
      fornecedores = await api.listarFornecedores();
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensagem)));
      }
      return null;
    }
    if (!context.mounted) return null;
    return showDialog<Fornecedor>(
      context: context,
      builder: (_) => _EscolherFornecedor(fornecedores: fornecedores.where((f) => f.ativo).toList()),
    );
  }

  @override
  State<_EscolherFornecedor> createState() => _EscolherFornecedorState();
}

class _EscolherFornecedorState extends State<_EscolherFornecedor> {
  Fornecedor? _escolhido;

  @override
  Widget build(BuildContext context) => MolduraDeDialogo(
    titulo: 'Novo pedido',
    subtitulo: 'De qual fornecedor?',
    largura: 460,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.fornecedores.isEmpty)
          const Text('Nenhum fornecedor ativo. Cadastre o fornecedor antes de fazer o pedido.')
        else
          DropdownButtonFormField<Fornecedor>(
            key: const Key('fornecedorPedido'),
            isExpanded: true,
            initialValue: _escolhido,
            decoration: const InputDecoration(labelText: 'Fornecedor'),
            items: [
              for (final f in widget.fornecedores)
                DropdownMenuItem(
                  value: f,
                  child: Text('#${f.codigo} · ${f.nomeFantasia ?? f.razaoSocial}', overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (f) => setState(() => _escolhido = f),
          ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            key: const Key('continuarPedido'),
            onPressed: _escolhido == null ? null : () => Navigator.of(context).pop(_escolhido),
            child: const Text('Montar pedido'),
          ),
        ),
      ],
    ),
  );
}

/// Monta ou altera o pedido pela tabela do fornecedor.
class EditorDePedido extends StatefulWidget {
  const EditorDePedido({
    super.key,
    required this.api,
    required this.fornecedorId,
    required this.fornecedorNome,
    required this.catalogo,
    this.pedido,
  });

  final ApiCliente api;
  final String fornecedorId;
  final String fornecedorNome;
  final List<ItemDoCatalogo> catalogo;
  final Pedido? pedido;

  /// Devolve o pedido salvo (ou null se cancelou).
  static Future<Pedido?> abrir(
    BuildContext context,
    ApiCliente api, {
    required String fornecedorId,
    required String fornecedorNome,
    Pedido? pedido,
  }) async {
    List<ItemDoCatalogo> catalogo;
    try {
      catalogo = await api.catalogoDoFornecedor(fornecedorId);
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensagem)));
      }
      return null;
    }
    if (!context.mounted) return null;
    return showDialog<Pedido>(
      context: context,
      barrierDismissible: false,
      builder: (_) => EditorDePedido(
        api: api,
        fornecedorId: fornecedorId,
        fornecedorNome: fornecedorNome,
        catalogo: catalogo,
        pedido: pedido,
      ),
    );
  }

  @override
  State<EditorDePedido> createState() => _EditorDePedidoState();
}

class _EditorDePedidoState extends State<EditorDePedido> {
  final _busca = TextEditingController();
  final _quantidades = <String, TextEditingController>{};
  final _precos = <String, TextEditingController>{};
  late final _observacao = TextEditingController(text: widget.pedido?.observacao ?? '');
  late DateTime? _previsao = widget.pedido?.previsaoEntrega;
  late final List<ItemDoCatalogo> _linhas;
  bool _salvando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    final noPedido = {for (final i in widget.pedido?.itens ?? const <ItemDoPedido>[]) i.produtoId: i};
    // O item do pedido guarda a unidade de quando entrou; o que saiu da tabela continua aparecendo.
    _linhas = [
      for (final c in widget.catalogo)
        if (noPedido[c.produtoId] case final i?)
          ItemDoCatalogo(
            produtoId: c.produtoId,
            produtoCodigo: c.produtoCodigo,
            produtoNome: c.produtoNome,
            unidadeDaLoja: c.unidadeDaLoja,
            descricao: i.descricao,
            codigoFornecedor: i.codigoFornecedor,
            unidade: i.unidade,
            fator: i.fator,
            ultimoPreco: c.ultimoPreco,
            ultimaCompra: c.ultimaCompra,
            precoReferencia: c.precoReferencia,
            estoque: c.estoque,
            estoqueMinimo: c.estoqueMinimo,
            sugestao: c.sugestao,
          )
        else
          c,
      for (final i in noPedido.values)
        if (!widget.catalogo.any((c) => c.produtoId == i.produtoId))
          ItemDoCatalogo(
            produtoId: i.produtoId,
            produtoCodigo: i.produtoCodigo ?? 0,
            produtoNome: i.produtoNome ?? i.descricao,
            unidadeDaLoja: i.unidadeDaLoja ?? Unidade.un,
            descricao: i.descricao,
            codigoFornecedor: i.codigoFornecedor,
            unidade: i.unidade,
            fator: i.fator,
            precoReferencia: i.precoEstimado,
          ),
    ];
    for (final l in _linhas) {
      final item = noPedido[l.produtoId];
      _quantidades[l.produtoId] = TextEditingController(text: item == null ? '' : numeroBr(item.quantidade, casas: 3));
      _precos[l.produtoId] = TextEditingController(text: numeroBr(item?.precoEstimado ?? l.precoReferencia, casas: 4, casasMinimas: 2));
    }
  }

  @override
  void dispose() {
    for (final c in [_busca, _observacao, ..._quantidades.values, ..._precos.values]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _quantidade(String produtoId) {
    final texto = _quantidades[produtoId]!.text.trim();
    return texto.isEmpty ? 0 : lerContagem(texto);
  }

  double? _preco(String produtoId) => lerNumeroBr(_precos[produtoId]!.text);

  double get _total => _linhas.fold(0, (soma, l) {
    final q = _quantidade(l.produtoId) ?? 0;
    final p = _preco(l.produtoId) ?? 0;
    return soma + (q > 0 ? _centavos(q * p) : 0);
  });

  int get _quantosItens => _linhas.where((l) => (_quantidade(l.produtoId) ?? 0) > 0).length;

  void _usarSugestoes() {
    setState(() {
      for (final l in _linhas) {
        final sugestao = l.sugestao;
        if (sugestao != null && (_quantidade(l.produtoId) ?? 0) == 0) {
          _quantidades[l.produtoId]!.text = numeroBr(sugestao, casas: 3);
        }
      }
    });
  }

  Future<void> _salvar() async {
    final itens = <Map<String, Object?>>[];
    for (final l in _linhas) {
      final q = _quantidade(l.produtoId);
      if (q == null || q < 0) {
        setState(() => _erro = 'Quantidade inválida em "${l.produtoNome}". Use números, como 2 ou 1,5.');
        return;
      }
      if (q == 0) continue;
      final p = _preco(l.produtoId);
      if (p == null || p < 0) {
        setState(() => _erro = 'Preço inválido em "${l.produtoNome}". Use números, como 41,70.');
        return;
      }
      itens.add({'produtoId': l.produtoId, 'quantidade': q, 'precoEstimado': p});
    }
    if (itens.isEmpty) {
      setState(() => _erro = 'Ponha a quantidade de pelo menos um produto.');
      return;
    }
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      final salvo = await widget.api.salvarPedido({
        'fornecedorId': widget.fornecedorId,
        'itens': itens,
        'previsaoEntrega': _previsao == null ? null : dataIso(_previsao!),
        'observacao': _observacao.text.trim().isEmpty ? null : _observacao.text.trim(),
      }, id: widget.pedido?.id);
      if (mounted) Navigator.of(context).pop(salvo);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final termo = _busca.text.trim().toLowerCase();
    final visiveis = termo.isEmpty
        ? _linhas
        : _linhas
              .where(
                (l) =>
                    l.produtoNome.toLowerCase().contains(termo) ||
                    l.descricao.toLowerCase().contains(termo) ||
                    (l.codigoFornecedor?.toLowerCase().contains(termo) ?? false),
              )
              .toList();
    final temSugestao = _linhas.any((l) => l.sugestao != null);
    final altura = math.min(MediaQuery.sizeOf(context).height * .88, 760.0);
    final estilo = TextStyle(color: cores.textoSuave, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .4);
    Widget cab(String t, double? w, {bool direita = false}) {
      final texto = Text(t.toUpperCase(), style: estilo, textAlign: direita ? TextAlign.right : TextAlign.left);
      return w == null ? Expanded(child: texto) : SizedBox(width: w, child: texto);
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: SizedBox(
        width: 1040,
        height: altura,
        child: Painel(
          padding: const EdgeInsets.fromLTRB(26, 16, 16, 18),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.pedido == null
                            ? 'Novo pedido · ${widget.fornecedorNome}'
                            : 'Pedido nº ${widget.pedido!.numero} · ${widget.fornecedorNome}',
                        overflow: TextOverflow.ellipsis,
                        style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Fechar sem salvar',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const AvisoDePreco(),
                const SizedBox(height: 12),
                Row(
                  children: [
                    SizedBox(
                      width: 320,
                      child: TextField(
                        key: const Key('buscaCatalogo'),
                        controller: _busca,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          isDense: true,
                          prefixIcon: Icon(Icons.search, size: 18),
                          hintText: 'Produto ou código do fornecedor',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (temSugestao)
                      OutlinedButton.icon(
                        key: const Key('usarSugestoes'),
                        onPressed: _usarSugestoes,
                        icon: const Icon(Icons.auto_fix_high, size: 18),
                        label: const Text('Pedir o que está abaixo do mínimo'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 14, 8),
                  child: Row(
                    children: [
                      cab('Produto', null),
                      cab('Unidade', 130),
                      cab('Estoque', 110, direita: true),
                      const SizedBox(width: 12),
                      cab('Última compra', 130, direita: true),
                      const SizedBox(width: 12),
                      cab('Qtd.', 90),
                      const SizedBox(width: 8),
                      cab('Preço', 110),
                      cab('Total', 100, direita: true),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: _linhas.isEmpty
                      ? Center(
                          child: Text(
                            'A tabela deste fornecedor está vazia: importe uma nota dele ou ponha-o como '
                            'fornecedor principal no cadastro dos produtos.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: cores.textoSuave),
                          ),
                        )
                      : ListView.separated(
                          itemCount: visiveis.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, i) => _linhaDoCatalogo(visiveis[i]),
                        ),
                ),
                const Divider(height: 1),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SizedBox(
                      width: 200,
                      child: _previsao == null
                          ? OutlinedButton.icon(
                              key: const Key('previsaoPedido'),
                              onPressed: () async {
                                final hoje = DateTime.now();
                                final d = await showDatePicker(
                                  context: context,
                                  initialDate: hoje,
                                  firstDate: hoje.subtract(const Duration(days: 30)),
                                  lastDate: hoje.add(const Duration(days: 365)),
                                );
                                if (d != null) setState(() => _previsao = d);
                              },
                              icon: const Icon(Icons.event, size: 18),
                              label: const Text('Previsão de entrega'),
                            )
                          : Row(
                              children: [
                                Expanded(
                                  child: CampoData(
                                    chave: 'previsaoPedido',
                                    rotulo: 'Previsão de entrega',
                                    data: _previsao!,
                                    primeira: DateTime.now().subtract(const Duration(days: 30)),
                                    ultima: DateTime.now().add(const Duration(days: 365)),
                                    aoMudar: (d) => setState(() => _previsao = d),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Tirar a previsão',
                                  onPressed: () => setState(() => _previsao = null),
                                  icon: const Icon(Icons.close, size: 18),
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: const Key('observacaoPedido'),
                        controller: _observacao,
                        maxLength: 500,
                        decoration: const InputDecoration(labelText: 'Observação (opcional)', counterText: ''),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '$_quantosItens ${_quantosItens == 1 ? 'item' : 'itens'} · estimado',
                          style: TextStyle(color: cores.textoSuave),
                        ),
                        Text(
                          dinheiro(_total),
                          key: const Key('totalDoPedido'),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, fontFeatures: _numeros),
                        ),
                      ],
                    ),
                    const SizedBox(width: 16),
                    FilledButton(
                      key: const Key('salvarPedido'),
                      onPressed: _salvando ? null : _salvar,
                      child: Text(_salvando ? 'Salvando…' : 'Salvar pedido'),
                    ),
                  ],
                ),
                if (_erro != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _erro!,
                        key: const Key('erroPedido'),
                        style: TextStyle(color: tema.colorScheme.error),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _linhaDoCatalogo(ItemDoCatalogo l) {
    final cores = CoresGerentAll.of(context);
    final suave = TextStyle(color: cores.textoSuave, fontSize: 12.5);
    final abaixo = l.estoqueMinimo > 0 && l.estoque < l.estoqueMinimo;
    final q = _quantidade(l.produtoId) ?? 0;
    final p = _preco(l.produtoId) ?? 0;
    return Padding(
      key: Key('linhaCatalogo-${l.produtoCodigo}'),
      padding: const EdgeInsets.fromLTRB(4, 8, 14, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.produtoNome,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  [
                    if (l.descricao != l.produtoNome) l.descricao,
                    if (l.codigoFornecedor != null) 'cód. ${l.codigoFornecedor}',
                  ].join(' · '),
                  overflow: TextOverflow.ellipsis,
                  style: suave,
                ),
              ],
            ),
          ),
          SizedBox(width: 130, child: Text(l.rotuloDaUnidade, overflow: TextOverflow.ellipsis)),
          SizedBox(
            width: 110,
            child: Text(
              l.estoqueMinimo > 0
                  ? '${quantidade(l.estoque)} / mín. ${quantidade(l.estoqueMinimo)}'
                  : quantidade(l.estoque),
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFeatures: _numeros,
                color: abaixo ? Theme.of(context).colorScheme.error : null,
                fontWeight: abaixo ? FontWeight.w700 : null,
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 130,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  l.ultimoPreco == null ? 'Nunca comprado' : dinheiro(l.ultimoPreco!),
                  style: TextStyle(fontFeatures: _numeros, color: l.ultimoPreco == null ? cores.textoSuave : null),
                ),
                if (l.ultimaCompra != null) Text(dataBr(l.ultimaCompra!), style: suave),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 90,
            child: TextField(
              key: Key('qtd-${l.produtoCodigo}'),
              controller: _quantidades[l.produtoId],
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                isDense: true,
                hintText: l.sugestao == null ? '0' : numeroBr(l.sugestao!, casas: 3),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 110,
            child: TextField(
              key: Key('preco-${l.produtoCodigo}'),
              controller: _precos[l.produtoId],
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(isDense: true, prefixText: r'R$ '),
            ),
          ),
          SizedBox(
            width: 100,
            child: Text(
              q > 0 ? dinheiro(_centavos(q * p)) : '—',
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: _numeros),
            ),
          ),
        ],
      ),
    );
  }
}

/// O pedido para mandar ao fornecedor: abre no navegador e imprime. Todo
/// texto vem escapado: a descrição dos itens vem do XML do fornecedor.
String documentoDoPedido(Pedido p, {Loja? loja}) {
  const esc = HtmlEscape();
  String e(Object? v) => esc.convert('${v ?? ''}');
  final linhas = StringBuffer();
  for (final i in p.itens ?? const <ItemDoPedido>[]) {
    linhas.write(
      '<tr><td>${e(i.codigoFornecedor ?? '')}</td><td>${e(i.descricao)}</td>'
      '<td class="n">${e(numeroBr(i.quantidade, casas: 3))}</td><td>${e(i.rotuloDaUnidade)}</td>'
      '<td class="n">${e(dinheiro(i.precoEstimado))}</td><td class="n">${e(dinheiro(i.valorEstimado))}</td></tr>',
    );
  }
  final comprador = loja == null
      ? ''
      : '<p><b>Comprador:</b> ${e(loja.nome)}${loja.cnpj == null ? '' : ' – CNPJ ${e(loja.cnpj)}'}</p>';
  return '''<!DOCTYPE html>
<html lang="pt-BR"><head><meta charset="utf-8">
<title>Pedido de compra nº ${e(p.numero)}</title>
<style>
body{font-family:system-ui,sans-serif;margin:32px;color:#111}
h1{font-size:20px;margin:0 0 4px}
p{margin:2px 0}
table{border-collapse:collapse;width:100%;margin-top:18px;font-size:13px}
th,td{border:1px solid #bbb;padding:6px 8px;text-align:left;vertical-align:top}
th{background:#f2f2f2}
.n{text-align:right;white-space:nowrap;font-variant-numeric:tabular-nums}
.total{margin-top:14px;font-size:15px;font-weight:700}
.aviso{margin-top:18px;padding:10px 12px;border:1px solid #e0a040;background:#fff6e8;font-size:13px}
</style></head><body>
<h1>Pedido de compra nº ${e(p.numero)}</h1>
$comprador
<p><b>Fornecedor:</b> ${e(p.fornecedorNome)}${p.fornecedorDocumento == null ? '' : ' – ${e(p.fornecedorDocumento)}'}</p>
<p><b>Data do pedido:</b> ${e(dataBr(p.criadoEm))}${p.previsaoEntrega == null ? '' : ' · <b>Entrega desejada:</b> ${e(dataBr(p.previsaoEntrega!))}'}</p>
${p.observacao == null ? '' : '<p><b>Observação:</b> ${e(p.observacao)}</p>'}
<table><thead><tr><th>Código</th><th>Descrição</th><th class="n">Qtd.</th><th>Unidade</th>
<th class="n">Preço de referência</th><th class="n">Total de referência</th></tr></thead>
<tbody>$linhas</tbody></table>
<p class="total">Total estimado: ${e(dinheiro(p.valorEstimado))}</p>
<p class="aviso">Os preços são os da nossa última compra, só de referência. Por favor, confirme os preços atuais
e o prazo de entrega antes de faturar.</p>
</body></html>''';
}

/// O pedido em texto, para colar no WhatsApp ou no e-mail.
String textoDoPedido(Pedido p, {Loja? loja}) {
  final b = StringBuffer('Pedido de compra nº ${p.numero}${loja == null ? '' : ' – ${loja.nome}'}\n');
  b.write('Data: ${dataBr(p.criadoEm)}');
  if (p.previsaoEntrega != null) b.write(' · Entrega desejada: ${dataBr(p.previsaoEntrega!)}');
  b.write('\n\n');
  for (final i in p.itens ?? const <ItemDoPedido>[]) {
    b.write('- ${numeroBr(i.quantidade, casas: 3)} ${i.unidade ?? i.unidadeDaLoja?.api ?? 'UN'} ${i.descricao}');
    if (i.codigoFornecedor != null) b.write(' (cód. ${i.codigoFornecedor})');
    b.write('\n');
  }
  if (p.observacao != null) b.write('\nObs.: ${p.observacao}\n');
  b.write('\nPor favor, confirme os preços atuais e o prazo de entrega.');
  return b.toString();
}

/// O pedido com os itens e as contas: enviar, mandar ao fornecedor, lançar conta, cancelar.
class DetalheDoPedido extends StatefulWidget {
  const DetalheDoPedido({super.key, required this.api, required this.pedido, this.loja, required this.salvar});

  final ApiCliente api;
  final Pedido pedido;
  final Loja? loja;
  final SalvarDocumento salvar;

  /// Devolve true se algo mudou.
  static Future<bool> abrir(BuildContext context, ApiCliente api, String id, {required SalvarDocumento salvar}) async {
    Pedido pedido;
    Loja? loja;
    try {
      pedido = await api.buscarPedido(id);
      loja = await api.buscarLoja();
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensagem)));
      }
      return false;
    }
    if (!context.mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (_) => DetalheDoPedido(api: api, pedido: pedido, loja: loja, salvar: salvar),
        ) ??
        false;
  }

  @override
  State<DetalheDoPedido> createState() => _DetalheDoPedidoState();
}

class _DetalheDoPedidoState extends State<DetalheDoPedido> {
  late Pedido _p = widget.pedido;
  bool _mudou = false;
  bool _ocupado = false;
  String? _erro;
  String? _aviso;

  Future<void> _rodar(Future<void> Function() acao) async {
    setState(() {
      _ocupado = true;
      _erro = null;
    });
    try {
      await acao();
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  void _atualizar(Pedido p, String aviso) {
    if (!mounted) return;
    setState(() {
      _p = p;
      _mudou = true;
      _aviso = aviso;
    });
  }

  Future<void> _recarregar(String aviso) async => _atualizar(await widget.api.buscarPedido(_p.id), aviso);

  Future<void> _editar() async {
    final salvo = await EditorDePedido.abrir(
      context,
      widget.api,
      fornecedorId: _p.fornecedorId,
      fornecedorNome: _p.fornecedorNome,
      pedido: _p,
    );
    if (salvo != null) _atualizar(salvo, 'Pedido salvo.');
  }

  Future<bool> _confirmar(String titulo, String texto, String acao) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(titulo),
          content: Text(texto),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Voltar')),
            FilledButton(
              key: const Key('confirmarAcaoPedido'),
              onPressed: () => Navigator.of(c).pop(true),
              child: Text(acao),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _cancelar() async {
    if (!await _confirmar(
      'Cancelar o pedido nº ${_p.numero}?',
      'O pedido fica guardado como cancelado e não recebe mais nota nem conta.',
      'Cancelar pedido',
    )) {
      return;
    }
    await _rodar(() async => _atualizar(await widget.api.cancelarPedido(_p.id), 'Pedido cancelado.'));
  }

  Future<void> _excluir() async {
    if (!await _confirmar('Excluir o pedido nº ${_p.numero}?', 'O rascunho é apagado de vez.', 'Excluir')) {
      return;
    }
    await _rodar(() async {
      await widget.api.excluirPedido(_p.id);
      if (mounted) Navigator.of(context).pop(true);
    });
  }

  Future<void> _lancarConta() async {
    final conta = await FormularioDeConta.abrir(context, widget.api, pedido: _p);
    if (conta != null) await _rodar(() => _recarregar('Conta "${conta.descricao}" lançada.'));
  }

  Future<void> _abrirConta(ContaAPagar c) async {
    if (await DetalheDaConta.abrir(context, widget.api, c.id)) {
      await _rodar(() => _recarregar('Conta atualizada.'));
    }
  }

  Future<void> _salvarDocumento() async {
    if (await widget.salvar('pedido-${_p.numero}.html', documentoDoPedido(_p, loja: widget.loja)) && mounted) {
      setState(() => _aviso = 'Documento salvo. Abra no navegador para imprimir ou mandar ao fornecedor.');
    }
  }

  Future<void> _copiarTexto() async {
    await Clipboard.setData(ClipboardData(text: textoDoPedido(_p, loja: widget.loja)));
    if (mounted) setState(() => _aviso = 'Texto copiado. Cole no WhatsApp ou no e-mail do fornecedor.');
  }

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final suave = TextStyle(color: cores.textoSuave, fontSize: 12.5);
    final itens = _p.itens ?? const <ItemDoPedido>[];
    final contas = _p.contas ?? const <ContaAPagar>[];
    final totalDasContas = contas.fold<double>(0, (s, c) => s + c.valor);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (saiu, _) {
        if (!saiu) Navigator.of(context).pop(_mudou);
      },
      child: MolduraDeDialogo(
        aoFechar: () => Navigator.of(context).pop(_mudou),
        titulo: 'Pedido nº ${_p.numero}',
        subtitulo: [_p.fornecedorNome, ?_p.fornecedorTelefone, ?_p.fornecedorEmail].join(' · '),
        largura: 760,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_p.status.aberto) ...[const AvisoDePreco(), const SizedBox(height: 12)],
            Wrap(
              spacing: 24,
              runSpacing: 8,
              children: [
                DadoRotulado(
                  'Situação',
                  _p.status == StatusDoPedido.recebido && _p.notaNumero != null
                      ? 'Recebido pela NF-e ${_p.notaNumero}'
                      : _p.status.rotulo,
                  chave: 'statusDoPedido',
                ),
                DadoRotulado('Criado em', dataBr(_p.criadoEm)),
                if (_p.enviadoEm != null) DadoRotulado('Enviado em', dataBr(_p.enviadoEm!)),
                if (_p.previsaoEntrega != null) DadoRotulado('Entrega desejada', dataBr(_p.previsaoEntrega!)),
                DadoRotulado('Estimado', dinheiro(_p.valorEstimado), chave: 'estimadoDoPedido'),
              ],
            ),
            if (_p.observacao != null) ...[const SizedBox(height: 8), Text('Observação: ${_p.observacao}')],
            const SizedBox(height: 14),
            Text(
              'Itens',
              style: TextStyle(color: cores.textoSuave, fontWeight: FontWeight.w800),
            ),
            for (final i in itens)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${numeroBr(i.quantidade, casas: 3)} × ${i.rotuloDaUnidade} · ${i.produtoNome ?? i.descricao}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            [
                              i.descricao,
                              if (i.codigoFornecedor != null) 'cód. ${i.codigoFornecedor}',
                              '${dinheiro(i.precoEstimado)} cada',
                            ].join(' · '),
                            overflow: TextOverflow.ellipsis,
                            style: suave,
                          ),
                        ],
                      ),
                    ),
                    Text(
                      dinheiro(i.valorEstimado),
                      style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: _numeros),
                    ),
                  ],
                ),
              ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    contas.isEmpty ? 'Nenhuma conta lançada' : 'Contas a pagar · ${dinheiro(totalDasContas)}',
                    style: TextStyle(color: cores.textoSuave, fontWeight: FontWeight.w800),
                  ),
                ),
                if (_p.status.aberto)
                  TextButton.icon(
                    key: const Key('lancarContaDoPedido'),
                    onPressed: _ocupado ? null : _lancarConta,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Lançar conta'),
                  ),
              ],
            ),
            for (final c in contas)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                onTap: () => _abrirConta(c),
                title: Text(c.descricao, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  [
                    'vence ${dataBr(c.vencimento)}',
                    if (c.notaNumero != null) 'NF-e ${c.notaNumero}',
                    c.situacao.rotulo,
                  ].join(' · '),
                ),
                trailing: Text(
                  dinheiro(c.valor),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: _numeros),
                ),
              ),
            if (_p.status.aberto && contas.isNotEmpty)
              Text(
                'Quando a nota deste pedido for importada, escolha o pedido na importação: '
                'estas contas passam para a nota e as parcelas da nota não são lançadas de novo.',
                style: suave,
              ),
            if (_aviso != null || _erro != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _erro ?? _aviso!,
                    key: const Key('avisoDoPedido'),
                    style: TextStyle(
                      color: _erro != null ? Theme.of(context).colorScheme.error : Paleta.destaque,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 16),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: 8,
              overflowSpacing: 8,
              children: [
                if (_p.status == StatusDoPedido.rascunho)
                  TextButton(
                    key: const Key('excluirPedido'),
                    onPressed: _ocupado ? null : _excluir,
                    child: const Text('Excluir'),
                  ),
                if (_p.status.aberto)
                  TextButton(
                    key: const Key('cancelarPedido'),
                    onPressed: _ocupado ? null : _cancelar,
                    child: const Text('Cancelar pedido'),
                  ),
                OutlinedButton.icon(
                  key: const Key('copiarTextoDoPedido'),
                  onPressed: _copiarTexto,
                  icon: const Icon(Icons.copy, size: 18),
                  label: const Text('Copiar texto'),
                ),
                OutlinedButton.icon(
                  key: const Key('salvarDocumentoDoPedido'),
                  onPressed: _salvarDocumento,
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: const Text('Salvar documento'),
                ),
                if (_p.status.aberto)
                  OutlinedButton(
                    key: const Key('editarPedido'),
                    onPressed: _ocupado ? null : _editar,
                    child: const Text('Editar itens'),
                  ),
                if (_p.status == StatusDoPedido.rascunho)
                  FilledButton(
                    key: const Key('enviarPedido'),
                    onPressed: _ocupado
                        ? null
                        : () => _rodar(
                            () async => _atualizar(
                              await widget.api.marcarPedidoComoEnviado(_p.id),
                              'Pedido marcado como enviado.',
                            ),
                          ),
                    child: const Text('Marcar como enviado'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
