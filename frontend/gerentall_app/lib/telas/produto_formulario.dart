import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/fornecedor.dart';
import '../modelos/fiscal.dart' show Loja, dataHoraBr;
import '../modelos/produto.dart';
import '../tema.dart';
import '../widgets/fundo.dart';

/// Cadastro e edição de produto, com a conta do preço ao lado. O código
/// interno é dado pelo banco ao salvar. Devolve true se salvou (ou
/// ativou/desativou).
class ProdutoFormulario extends StatefulWidget {
  const ProdutoFormulario({super.key, required this.api, this.produto, this.fornecedorInicial});

  final ApiCliente api;
  final Produto? produto;

  /// Produto novo criado pela tabela de um fornecedor: já vem com ele escolhido.
  final String? fornecedorInicial;

  static Future<bool> abrir(BuildContext context, ApiCliente api,
          {Produto? produto, String? fornecedorInicial}) async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ProdutoFormulario(api: api, produto: produto, fornecedorInicial: fornecedorInicial),
      ) ??
      false;

  @override
  State<ProdutoFormulario> createState() => _ProdutoFormularioState();
}

class _ProdutoFormularioState extends State<ProdutoFormulario> {
  late final _nome = TextEditingController(text: widget.produto?.nome ?? '');
  late final _descricao = TextEditingController(text: widget.produto?.descricao ?? '');
  late final _ean = TextEditingController(text: widget.produto?.codigoBarras ?? '');
  late final _custo = TextEditingController(text: _valor(widget.produto?.precoCusto));
  late final _venda = TextEditingController(text: _valor(widget.produto?.precoVenda));
  late final _minimo = TextEditingController(text: _valor(widget.produto?.estoqueMinimo, casas: 3));
  late final _perda = TextEditingController(text: _valor(widget.produto?.perdaPercentual));
  final _margemDesejada = TextEditingController(text: '20');
  late Unidade _unidade = widget.produto?.unidade ?? Unidade.un;
  late TipoDeItem _tipo = widget.produto?.tipo ?? TipoDeItem.produto;

  /// As unidades de verdade, da API (as da empresa também). Enquanto não chegam,
  /// valem as do sistema; a do produto em edição sempre está na lista.
  List<Unidade> _unidades = List.of(Unidade.values);

  /// O módulo Serviços está ligado: só então o cadastro oferece "Serviço".
  bool _servicosLigado = false;
  late String? _categoriaId = widget.produto?.categoriaId;
  late String? _fornecedorId = widget.produto?.fornecedorId ?? widget.fornecedorInicial;
  late final _ncm = TextEditingController(
      text: widget.produto?.fiscal.ncm == null ? '' : ncmFormatado(widget.produto!.fiscal.ncm!));
  late final _cest = TextEditingController(
      text: widget.produto?.fiscal.cest == null ? '' : cestFormatado(widget.produto!.fiscal.cest!));
  late final _aliquotaIcms = TextEditingController(text: _valor(widget.produto?.fiscal.aliquotaIcms));
  late OrigemDaMercadoria _origem = widget.produto?.fiscal.origem ?? OrigemDaMercadoria.nacional;
  late TributacaoIcms _icms = widget.produto?.fiscal.icms ?? TributacaoIcms.tributado;
  late TributacaoPisCofins _pisCofins = widget.produto?.fiscal.pisCofins ?? TributacaoPisCofins.normal;
  Loja? _loja;

  List<Categoria> _categorias = [];
  List<Fornecedor> _fornecedores = [];
  DespesasDaVenda _despesas = const DespesasDaVenda();
  bool _salvando = false;
  String? _erro;

  bool get _editando => widget.produto != null;

  static String _valor(double? v, {int casas = 2}) => v == null || v == 0 ? '' : numeroBr(v, casas: casas);

  @override
  void initState() {
    super.initState();
    _carregarListas();
  }

  @override
  void dispose() {
    for (final c in [_nome, _descricao, _ean, _custo, _venda, _minimo, _perda, _margemDesejada, _ncm, _cest, _aliquotaIcms]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _carregarListas() async {
    // A loja vem junto com as listas. A conta funciona sem ela; só não
    // desconta imposto, cartão e despesas.
    final loja = widget.api.buscarLoja().then<Loja?>((l) => l, onError: (Object _) => null);
    try {
      final (categorias, fornecedores) =
          await (widget.api.listarCategorias(), widget.api.listarFornecedores()).wait;
      if (mounted) {
        setState(() {
          _categorias = categorias;
          _fornecedores = fornecedores;
        });
      }
    } on Object {
      if (mounted) {
        setState(() => _erro = 'Não deu para carregar categorias e fornecedores.');
      }
    }
    await _carregarUnidadesEModulos();
    final daLoja = await loja;
    if (daLoja != null && mounted) {
      setState(() {
        _loja = daLoja;
        _despesas = DespesasDaVenda.da(daLoja);
      });
    }
  }

  /// Unidades ativas (mais a do produto, se foi desativada depois) e se o
  /// módulo Serviços está ligado. Se a API não respondeu, ficam as do sistema.
  Future<void> _carregarUnidadesEModulos() async {
    try {
      final cadastradas = await widget.api.listarUnidadesCadastradas();
      final doProduto = widget.produto?.unidade;
      final lista = [
        for (final u in cadastradas)
          if (u.ativa || u.sigla == doProduto?.api) Unidade(u.sigla, u.nome),
      ];
      if (lista.isNotEmpty && mounted) setState(() => _unidades = lista);
    } on Object {
      // fica a lista do sistema
    }
    try {
      final modulos = await widget.api.listarModulos();
      if (mounted) setState(() => _servicosLigado = modulos.ligado('Servicos'));
    } on Object {
      // sem resposta: o cadastro continua só com produto
    }
  }

  /// Serviço não controla estoque. Mostra "Serviço" se o módulo está ligado
  /// ou se este cadastro já é um serviço (não dá para esconder o que ele é).
  bool get _oferecerTipo => _servicosLigado || _tipo == TipoDeItem.servico;

  double? get _custoLido => lerNumeroBr(_custo.text);
  double? get _vendaLida => lerNumeroBr(_venda.text);
  double get _perdaLida => lerNumeroBr(_perda.text) ?? 0;

  Map<String, Object?> get _pedido => {
        'nome': _nome.text.trim(),
        'descricao': _descricao.text.trim().isEmpty ? null : _descricao.text.trim(),
        'codigoBarras': _ean.text.trim().isEmpty ? null : _ean.text.trim(),
        'unidade': _unidade.api,
        'tipo': _tipo.api,
        'categoriaId': _categoriaId,
        'fornecedorId': _fornecedorId,
        'precoCusto': _custoLido ?? 0,
        'precoVenda': _vendaLida ?? 0,
        'estoqueMinimo': _tipo == TipoDeItem.servico ? 0 : (lerNumeroBr(_minimo.text) ?? 0),
        'perdaPercentual': _perdaLida,
        'fiscal': FiscalDoProduto(
          ncm: _ncm.text.trim().isEmpty ? null : _ncm.text.trim(),
          cest: _cest.text.trim().isEmpty ? null : _cest.text.trim(),
          origem: _origem,
          icms: _icms,
          aliquotaIcms: _icms == TributacaoIcms.tributado ? lerNumeroBr(_aliquotaIcms.text) : null,
          pisCofins: _pisCofins,
        ).toJson(),
      };

  /// A loja fora do Simples precisa da alíquota de ICMS no produto tributado.
  bool get _pedeAliquota => _loja?.regime != null && !_loja!.doSimples && _icms == TributacaoIcms.tributado;

  void _usarPrecoSugerido(double preco) => setState(() => _venda.text = numeroBr(preco));

  Future<void> _salvar() async {
    if (_nome.text.trim().isEmpty) {
      setState(() => _erro = 'Informe o nome do produto.');
      return;
    }
    if ((_vendaLida ?? 0) <= 0) {
      setState(() => _erro = 'Informe o preço de venda.');
      return;
    }
    if (_perdaLida < 0 || _perdaLida >= 100) {
      setState(() => _erro = 'A perda fica entre 0% e 99,99%.');
      return;
    }
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      if (_editando) {
        await widget.api.atualizarProduto(widget.produto!.id, _pedido);
      } else {
        await widget.api.criarProduto(_pedido);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Future<void> _ativarOuDesativar() async {
    final p = widget.produto!;
    try {
      if (p.ativo) {
        await widget.api.desativarProduto(p.id);
      } else {
        await widget.api.ativarProduto(p.id);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final tamanho = MediaQuery.sizeOf(context);
    final p = widget.produto;

    // Categoria ou fornecedor desativados não vêm na lista, mas o produto
    // pode já estar ligado a eles: entram como opção para não sumir.
    final opcoesCategoria = <String?, String>{
      null: 'Sem categoria',
      for (final c in _categorias) c.id: c.nome,
      if (p?.categoriaId != null && !_categorias.any((c) => c.id == p!.categoriaId))
        p!.categoriaId: '${p.categoriaNome} (desativada)',
    };
    final opcoesFornecedor = <String?, String>{
      null: 'Sem fornecedor',
      for (final f in _fornecedores) f.id: '#${f.codigo} · ${f.nomeExibicao}',
      if (p?.fornecedorId != null && !_fornecedores.any((f) => f.id == p!.fornecedorId))
        p!.fornecedorId: '#${p.fornecedorCodigo} · ${p.fornecedorNome}',
    };

    final campos = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('nomeProduto'),
          controller: _nome,
          decoration: const InputDecoration(labelText: 'Nome', hintText: 'ex.: Arroz tipo 1 5kg'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _descricao,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Descrição (opcional)'),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('ean'),
          controller: _ean,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Código de barras (EAN-13)',
            helperText: 'Vazio para produto pesado ou medido na hora.',
            prefixIcon: Icon(Icons.qr_code_2, size: 20),
          ),
        ),
        const SizedBox(height: 12),
        if (_oferecerTipo) ...[
          SegmentedButton<TipoDeItem>(
            key: const Key('tipoDoItem'),
            showSelectedIcon: false,
            segments: [
              for (final t in TipoDeItem.values) ButtonSegment(value: t, label: Text(t.rotulo)),
            ],
            selected: {_tipo},
            // Quem já tem venda e estoque não vira serviço aqui: a API recusa e diz o motivo.
            onSelectionChanged: (s) => setState(() => _tipo = s.first),
          ),
          const SizedBox(height: 12),
        ],
        Wrap(
          key: const Key('unidade'),
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final u in _unidades.contains(_unidade) ? _unidades : [..._unidades, _unidade])
              ChoiceChip(
                key: Key('unidade-${u.api}'),
                label: Text(u.api),
                tooltip: u.rotulo,
                selected: u == _unidade,
                onSelected: (_) => setState(() => _unidade = u),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(_unidade.rotulo, style: TextStyle(color: cores.textoSuave, fontSize: 12)),
        const SizedBox(height: 12),
        _Lista(
          chave: 'categoria',
          rotulo: 'Categoria',
          valor: _categoriaId,
          opcoes: opcoesCategoria,
          mudar: (v) => setState(() => _categoriaId = v),
        ),
        const SizedBox(height: 12),
        _Lista(
          chave: 'fornecedor',
          rotulo: 'Fornecedor (de quem é o produto)',
          valor: _fornecedorId,
          opcoes: opcoesFornecedor,
          mudar: (v) => setState(() => _fornecedorId = v),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _campoNumero(_custo, 'Preço de custo', 'custo', prefixo: 'R\$ ')),
            const SizedBox(width: 12),
            Expanded(child: _campoNumero(_venda, 'Preço de venda', 'venda', prefixo: 'R\$ ')),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _campoNumero(_perda, 'Perda', 'perda',
                  sufixo: '%', ajuda: 'O que estraga, vence ou quebra.'),
            ),
            const SizedBox(width: 12),
            if (_tipo == TipoDeItem.produto)
              Expanded(
                child: _campoNumero(_minimo, 'Estoque mínimo', 'estoqueMinimo',
                    sufixo: _unidade.api, ajuda: 'Abaixo disso, entra no alerta.'),
              ),
          ],
        ),
        const SizedBox(height: 20),
        _dadosFiscais(cores, tema),
      ],
    );

    final conta = _ContaDoPreco(
      custo: _custoLido,
      venda: _vendaLida,
      perda: _perdaLida,
      despesas: _despesas,
      margemDesejada: _margemDesejada,
      aoMudarMargem: () => setState(() {}),
      aoUsarSugerido: _usarPrecoSugerido,
    );

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: SizedBox(
        width: tamanho.width < 1060 ? tamanho.width - 48 : 1000,
        height: tamanho.height < 828 ? tamanho.height - 48 : 780,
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
                      child: Text(_editando ? 'Editar produto' : 'Novo produto',
                          style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    ),
                    if (_editando) ...[
                      TextButton.icon(
                        key: const Key('historicoProduto'),
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => HistoricoDoProduto(api: widget.api, produto: p!),
                        ),
                        icon: const Icon(Icons.history, size: 18),
                        label: const Text('Histórico'),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (_editando)
                      Container(
                        key: const Key('codigoInterno'),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Paleta.destaque.withValues(alpha: .15),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text('Código ${codigoInterno(p!.codigo)}',
                            style: TextStyle(color: Paleta.destaque, fontWeight: FontWeight.w800)),
                      ),
                    IconButton(
                      tooltip: 'Fechar',
                      onPressed: () => Navigator.of(context).pop(false),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                if (!_editando)
                  Text('O código interno é criado ao salvar: 1, 2, 3…',
                      style: TextStyle(color: cores.textoSuave, fontSize: 12)),
                const SizedBox(height: 12),
                Expanded(
                  child: LayoutBuilder(builder: (_, c) {
                    if (c.maxWidth < 820) {
                      return ListView(
                        padding: const EdgeInsets.only(right: 10),
                        children: [campos, const SizedBox(height: 16), conta],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.only(right: 16, top: 6),
                            child: campos,
                          ),
                        ),
                        SizedBox(width: 400, child: SingleChildScrollView(child: conta)),
                      ],
                    );
                  }),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (_editando)
                      TextButton.icon(
                        onPressed: _ativarOuDesativar,
                        icon: Icon(p!.ativo ? Icons.block : Icons.check_circle_outline, size: 18),
                        label: Text(p.ativo ? 'Desativar' : 'Reativar'),
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _erro == null
                          ? const SizedBox()
                          : Text(_erro!,
                              key: const Key('erroProduto'), style: TextStyle(color: tema.colorScheme.error)),
                    ),
                    TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      key: const Key('salvarProduto'),
                      onPressed: _salvando ? null : _salvar,
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text('Salvar'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dadosFiscais(CoresGerentAll cores, ThemeData tema) {
    final codigos = codigosDaNfce(_icms, _pisCofins, _loja?.regime);
    final faltando = [
      if (_ncm.text.trim().isEmpty) 'NCM',
      if (_icms == TributacaoIcms.substituicaoTributaria && _cest.text.trim().isEmpty) 'CEST',
      if (_pedeAliquota && lerNumeroBr(_aliquotaIcms.text) == null) 'alíquota de ICMS',
    ];
    return Column(
      key: const Key('dadosFiscais'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Dados fiscais (NFC-e)', style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(
          'Vêm sozinhos da nota de compra quando o produto ainda não tem NCM. '
          'Na dúvida, confira com o contador.',
          style: TextStyle(color: cores.textoSuave, fontSize: 12, height: 1.35),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const Key('ncm'),
                controller: _ncm,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'NCM', hintText: '1006.30.21', helperText: '8 números.'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                key: const Key('cest'),
                controller: _cest,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                    labelText: 'CEST', hintText: '03.007.00', helperText: 'Só com substituição tributária.'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<TributacaoIcms>(
          key: const Key('tributacaoIcms'),
          initialValue: _icms,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'ICMS'),
          items: [for (final t in TributacaoIcms.values) DropdownMenuItem(value: t, child: Text(t.rotulo))],
          onChanged: (v) => setState(() => _icms = v ?? _icms),
        ),
        if (_pedeAliquota) ...[
          const SizedBox(height: 12),
          _campoNumero(_aliquotaIcms, 'Alíquota de ICMS', 'aliquotaIcms',
              sufixo: '%', ajuda: 'A loja não é do Simples: a nota leva a alíquota.'),
        ],
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DropdownButtonFormField<TributacaoPisCofins>(
                key: const Key('tributacaoPisCofins'),
                initialValue: _pisCofins,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'PIS/Cofins'),
                items: [
                  for (final t in TributacaoPisCofins.values)
                    DropdownMenuItem(value: t, child: Text(t.rotulo, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _pisCofins = v ?? _pisCofins),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<OrigemDaMercadoria>(
                key: const Key('origem'),
                initialValue: _origem,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Origem'),
                items: [
                  for (final o in OrigemDaMercadoria.values)
                    DropdownMenuItem(value: o, child: Text(o.rotulo, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _origem = v ?? _origem),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          key: const Key('codigosNfce'),
          codigos == null
              ? 'Informe o regime da loja em Configurações para ver o CFOP e o CSOSN.'
              : 'Na NFC-e: CFOP ${codigos.cfop} · ${codigos.icms} · PIS/Cofins ${codigos.pisCofins}',
          style: TextStyle(color: cores.textoSuave, fontSize: 12),
        ),
        if (faltando.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            key: const Key('faltaFiscal'),
            'Para vender com NFC-e, falta: ${faltando.join(', ')}.',
            style: TextStyle(color: tema.colorScheme.error, fontSize: 12),
          ),
        ],
      ],
    );
  }

  Widget _campoNumero(TextEditingController c, String rotulo, String chave,
          {String? prefixo, String? sufixo, String? ajuda}) =>
      TextField(
        key: Key(chave),
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => setState(() {}), // a conta acompanha
        decoration: InputDecoration(
          labelText: rotulo,
          prefixText: prefixo,
          suffixText: sufixo,
          helperText: ajuda,
          hintText: '0,00',
        ),
      );
}

class _Lista extends StatelessWidget {
  const _Lista({required this.chave, required this.rotulo, required this.valor, required this.opcoes, required this.mudar});

  final String chave;
  final String rotulo;
  final String? valor;
  final Map<String?, String> opcoes;
  final ValueChanged<String?> mudar;

  @override
  Widget build(BuildContext context) => KeyedSubtree(
        key: Key(chave),
        // A chave muda quando as opções chegam da API, para mostrar o valor certo.
        child: DropdownButtonFormField<String>(
          key: ValueKey('${opcoes.length}-$valor'),
          initialValue: opcoes.containsKey(valor) ? valor : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: rotulo),
          items: [
            for (final o in opcoes.entries)
              DropdownMenuItem(value: o.key, child: Text(o.value, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: mudar,
        ),
      );
}

/// A conta completa do preço, recalculada a cada tecla.
class _ContaDoPreco extends StatelessWidget {
  const _ContaDoPreco({
    required this.custo,
    required this.venda,
    required this.perda,
    required this.despesas,
    required this.margemDesejada,
    required this.aoMudarMargem,
    required this.aoUsarSugerido,
  });

  final double? custo;
  final double? venda;
  final double perda;
  final DespesasDaVenda despesas;
  final TextEditingController margemDesejada;
  final VoidCallback aoMudarMargem;
  final ValueChanged<double> aoUsarSugerido;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final erro = tema.colorScheme.error;
    final suave = TextStyle(color: cores.textoSuave, fontSize: 12.5);

    final perdaValida = perda >= 0 && perda < 100;
    final temCusto = custo != null && custo! >= 0 && perdaValida;
    final c = temCusto && venda != null && venda! > 0
        ? ContaDoPreco.calcular(custo: custo!, venda: venda!, perdaPercentual: perda, despesas: despesas)
        : null;
    final margem = lerNumeroBr(margemDesejada.text);
    final sugerido = temCusto && custo! > 0 && margem != null
        ? ContaDoPreco.precoSugerido(
            custo: custo!, margemLiquidaPercentual: margem, perdaPercentual: perda, despesas: despesas)
        : null;
    final minimo = temCusto && custo! > 0 && despesas.total < 100
        ? custo! / (1 - perda / 100) / (1 - despesas.total / 100)
        : null;

    Widget linha(String rotulo, String valor, {bool forte = false, Color? cor, String? chave, bool menos = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(child: Text(rotulo, style: forte ? const TextStyle(fontWeight: FontWeight.w700) : suave)),
              Text(
                menos ? '− $valor' : valor,
                key: chave == null ? null : Key(chave),
                style: TextStyle(
                  fontWeight: forte ? FontWeight.w800 : FontWeight.w600,
                  color: cor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );

    final (titulo, corSituacao, icone) = switch (c?.situacao) {
      SituacaoDoPreco.lucro => ('Lucro', Paleta.destaque, Icons.trending_up),
      SituacaoDoPreco.empate => ('Empate: não sobra nada', cores.textoSuave, Icons.trending_flat),
      SituacaoDoPreco.prejuizoNasDespesas => ('Prejuízo depois das despesas', erro, Icons.trending_down),
      SituacaoDoPreco.prejuizoNaCompra => ('Prejuízo: vende abaixo do custo', erro, Icons.trending_down),
      null => ('Informe custo e venda', cores.textoSuave, Icons.calculate_outlined),
    };

    return Cartao(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.calculate_outlined, size: 20, color: Paleta.destaque),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Conta do preço',
                    overflow: TextOverflow.ellipsis,
                    style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              ),
              Flexible(child: Text('por unidade vendida', overflow: TextOverflow.ellipsis, style: suave)),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            key: const Key('situacaoPreco'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: corSituacao.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: corSituacao.withValues(alpha: .5)),
            ),
            child: Row(
              children: [
                Icon(icone, size: 20, color: corSituacao),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(titulo, style: TextStyle(fontWeight: FontWeight.w800, color: corSituacao)),
                ),
                if (c != null)
                  Text(dinheiro(c.lucroLiquido),
                      style: TextStyle(fontWeight: FontWeight.w800, color: corSituacao)),
              ],
            ),
          ),
          if (!perdaValida)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('A perda fica entre 0% e 99,99%.', style: TextStyle(color: erro)),
            ),
          if (c != null) ...[
            const SizedBox(height: 10),
            linha('Preço de venda', dinheiro(venda!), forte: true),
            linha('Custo de compra', dinheiro(custo!), menos: true),
            if (perda > 0) linha('Perda (${numeroBr(perda)}%)', dinheiro(c.valorPerda), menos: true),
            const Divider(height: 14),
            linha('Lucro bruto', dinheiro(c.lucroBruto), forte: true, cor: c.lucroBruto < 0 ? erro : null),
            linha('Margem bruta (sobre a venda)', '${numeroBr(c.margemBrutaPercentual, casas: 1)}%',
                chave: 'margemBruta'),
            linha('Markup (sobre o custo)',
                c.markupPercentual == null ? '—' : '${numeroBr(c.markupPercentual!, casas: 1)}%',
                chave: 'markup'),
            const Divider(height: 14),
            linha('Imposto sobre a venda (${numeroBr(despesas.imposto)}%)', dinheiro(c.valorImposto), menos: true),
            linha('Taxa de cartão (${numeroBr(despesas.taxaCartao)}%)', dinheiro(c.valorTaxaCartao), menos: true),
            linha('Despesas fixas (${numeroBr(despesas.fixas)}%)', dinheiro(c.valorDespesasFixas), menos: true),
            const Divider(height: 14),
            linha('Lucro líquido', dinheiro(c.lucroLiquido),
                forte: true, cor: c.lucroLiquido < 0 ? erro : Paleta.destaque, chave: 'lucroLiquido'),
            linha('Margem líquida', '${numeroBr(c.margemLiquidaPercentual, casas: 1)}%',
                cor: c.lucroLiquido < 0 ? erro : null),
          ],
          if (minimo != null) ...[
            const SizedBox(height: 6),
            linha('Preço mínimo sem prejuízo', dinheiro(minimo), forte: true, chave: 'precoMinimo'),
          ],
          if (!despesas.informadas)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Imposto, taxa de cartão e despesas fixas estão em 0%. Preencha em '
                'Configurações > Dados da loja para o lucro líquido ficar certo.',
                style: TextStyle(color: Paleta.destaque, fontSize: 12, height: 1.35),
              ),
            ),
          const Divider(height: 22),
          Text('Preço sugerido', style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(
                width: 150,
                child: TextField(
                  key: const Key('margemDesejada'),
                  controller: margemDesejada,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => aoMudarMargem(),
                  decoration: const InputDecoration(labelText: 'Margem líquida', suffixText: '%'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: sugerido == null
                    ? Text(
                        temCusto && custo! > 0
                            ? 'Com essas despesas, nenhum preço chega nessa margem.'
                            : 'Informe o custo.',
                        style: suave,
                      )
                    : FilledButton.tonal(
                        key: const Key('usarSugerido'),
                        onPressed: () => aoUsarSugerido(sugerido),
                        child: Text('Usar ${dinheiro(sugerido)}'),
                      ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Preço = custo com perda ÷ (1 − imposto − cartão − despesas − margem).',
            style: TextStyle(color: cores.textoSuave, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

/// O que mudou no produto, quem mudou e quando (o banco grava sozinho).
class HistoricoDoProduto extends StatefulWidget {
  const HistoricoDoProduto({super.key, required this.api, required this.produto});

  final ApiCliente api;
  final Produto produto;

  @override
  State<HistoricoDoProduto> createState() => _HistoricoDoProdutoState();
}

class _HistoricoDoProdutoState extends State<HistoricoDoProduto> {
  List<AlteracaoDoProduto>? _alteracoes;
  String? _erro;

  @override
  void initState() {
    super.initState();
    widget.api.historicoDoProduto(widget.produto.id).then(
      (lista) => mounted ? setState(() => _alteracoes = lista) : null,
      onError: (Object e) => mounted ? setState(() => _erro = e is ApiException ? e.mensagem : '$e') : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final suave = TextStyle(color: cores.textoSuave, fontSize: 12.5);
    final lista = _alteracoes;

    return AlertDialog(
      title: Text('Histórico · ${codigoInterno(widget.produto.codigo)} ${widget.produto.nome}'),
      content: SizedBox(
        width: 620,
        height: 460,
        child: _erro != null
            ? Center(child: Text(_erro!, style: TextStyle(color: tema.colorScheme.error)))
            : lista == null
                ? Center(child: CircularProgressIndicator(color: Paleta.destaque))
                : lista.isEmpty
                    ? Center(child: Text('Nenhuma mudança registrada.', style: suave))
                    : ListView.separated(
                        itemCount: lista.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final a = lista[i];
                          final quando = dataHoraBr(a.alteradoEm);
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(a.campo == 'Cadastro' ? Icons.add_circle_outline : Icons.edit_outlined,
                                    size: 18, color: Paleta.destaque),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(a.campo, style: const TextStyle(fontWeight: FontWeight.w700)),
                                      const SizedBox(height: 2),
                                      Text.rich(TextSpan(children: [
                                        if (a.de != null) ...[
                                          TextSpan(
                                            text: a.de,
                                            style: suave.copyWith(decoration: TextDecoration.lineThrough),
                                          ),
                                          WidgetSpan(
                                            alignment: PlaceholderAlignment.middle,
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: 6),
                                              child: Icon(Icons.arrow_forward, size: 14, color: cores.textoSuave),
                                            ),
                                          ),
                                        ],
                                        TextSpan(text: a.para ?? '(vazio)', style: const TextStyle(fontWeight: FontWeight.w600)),
                                      ])),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(quando, style: suave),
                                    Text(a.usuario ?? 'sem registro', style: suave.copyWith(fontWeight: FontWeight.w700)),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Fechar'))],
    );
  }
}
