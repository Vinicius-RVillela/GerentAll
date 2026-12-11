import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/conferencia.dart';
import '../modelos/estoque.dart';
import '../modelos/fiscal.dart';
import '../modelos/nota.dart';
import '../modelos/produto.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import '../widgets/leitor_de_codigo.dart';

/// Celular como coletor: escolher a nota que chegou, ler o código de cada
/// caixa, ver o que falta ou sobrou e dar entrada no estoque.
/// Só Gestão (a API recusa o Operador no receber).
class ConferirRecebimentoTela extends StatefulWidget {
  const ConferirRecebimentoTela({super.key, required this.api, this.abrirLeitor = abrirCamera});

  final ApiCliente api;

  /// Nos testes, entra uma lista de códigos no lugar da câmera.
  final AbrirLeitor abrirLeitor;

  @override
  State<ConferirRecebimentoTela> createState() => _ConferirRecebimentoTelaState();
}

class _ConferirRecebimentoTelaState extends State<ConferirRecebimentoTela> {
  List<Nota> _notas = [];
  bool _carregando = true;
  bool _recebendo = false;
  String? _erro;
  String? _mensagem;

  ConferenciaDaNota? _conferencia;
  int? _ultimoItem;
  String? _recado;

  // EAN da unidade → produto, para não perguntar à API a cada bipe.
  final _produtoDoEan = <String, String?>{};

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final notas = await widget.api.listarNotas(status: StatusDaNota.emTransito);
      if (mounted) setState(() => _notas = notas);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _abrirNota(Nota n) async {
    setState(() {
      _carregando = true;
      _mensagem = null;
    });
    try {
      // A lista não traz os itens: busca a nota completa.
      final completa = await widget.api.buscarNota(n.id);
      if (mounted) {
        setState(() {
          _conferencia = ConferenciaDaNota(completa);
          _ultimoItem = null;
          _recado = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _mensagem = e.mensagem);
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _voltar() async {
    final c = _conferencia;
    if (c != null && c.comecou) {
      final sair = await _confirmar(
        'Sair sem receber?',
        'A contagem desta nota se perde. A nota continua "a chegar".',
        'Sair',
      );
      if (!sair) return;
    }
    setState(() => _conferencia = null);
  }

  /// Soma a leitura no item certo e devolve o recado para mostrar.
  Future<String> _registrar(String codigo) async {
    final c = _conferencia;
    if (c == null) return '';
    var item = c.pelaCaixa(codigo);
    var soma = item?.fator ?? 1;
    if (item == null) {
      // Não é o código da nota: pode ser o EAN da unidade, do cadastro.
      final produtoId = await _produtoPeloEan(codigo);
      if (produtoId != null) item = c.peloProduto(produtoId);
      soma = 1;
    }

    final String recado;
    if (item == null) {
      recado = 'O código $codigo não é de nenhum item desta nota.';
    } else {
      c.somar(item, soma);
      final caixa = soma == 1 ? '' : ' (1 ${item.unidadeComercial ?? 'caixa'})';
      recado = '${_nome(item)}: +${quantidade(soma)}$caixa · ${quantidade(c.contado(item))} de '
          '${quantidade(item.quantidadeNaLoja)} ${_unidade(item)}';
    }
    if (mounted) {
      setState(() {
        _recado = recado;
        _ultimoItem = item?.numeroItem;
      });
    }
    return recado;
  }

  Future<String?> _produtoPeloEan(String codigo) async {
    if (_produtoDoEan.containsKey(codigo)) return _produtoDoEan[codigo];
    try {
      final achados = await widget.api.listarEstoque(busca: codigo);
      // Mais de um: a busca caiu no nome (código digitado errado), não no EAN.
      return _produtoDoEan[codigo] = achados.length == 1 ? achados.first.produtoId : null;
    } on ApiException {
      return null;
    }
  }

  Future<void> _corrigir(ItemDaNota item) async {
    final c = _conferencia!;
    final valor = await showDialog<double>(
      context: context,
      builder: (_) => _DialogoDeQuantidade(
        titulo: _nome(item),
        rotulo: 'Quantidade conferida (${_unidade(item)})',
        inicial: quantidade(c.contado(item)),
      ),
    );
    if (valor != null && mounted) setState(() => c.definir(item, valor));
  }

  Future<void> _receber() async {
    final c = _conferencia!;
    final divergentes = c.divergentes;
    if (divergentes.isNotEmpty) {
      final lista = divergentes.map((i) => '• ${_nome(i)}: ${_situacao(c, i)}').join('\n');
      final ok = await _confirmar(
        'A conferência não bateu',
        '$lista\n\nA entrada no estoque é a quantidade da nota. Combine a diferença com o fornecedor e, '
            'se faltou mercadoria, corrija o saldo pelo Inventário.',
        'Receber mesmo assim',
      );
      if (!ok) return;
    }
    setState(() => _recebendo = true);
    try {
      await widget.api.receberNota(c.nota.id);
      if (!mounted) return;
      setState(() {
        _conferencia = null;
        _mensagem = 'Entrada da nota ${c.nota.numero} feita no estoque.';
      });
      _carregar();
    } on ApiException catch (e) {
      if (mounted) setState(() => _recado = e.mensagem);
    } finally {
      if (mounted) setState(() => _recebendo = false);
    }
  }

  Future<bool> _confirmar(String titulo, String texto, String acao) async =>
      await showDialog<bool>(
        context: context,
        builder: (contexto) => AlertDialog(
          title: Text(titulo),
          content: SingleChildScrollView(child: Text(texto)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(contexto, false), child: const Text('Voltar')),
            FilledButton(onPressed: () => Navigator.pop(contexto, true), child: Text(acao)),
          ],
        ),
      ) ??
      false;

  static String _nome(ItemDaNota i) => i.produtoNome ?? i.descricao;
  static String _unidade(ItemDaNota i) => i.produtoUnidade?.api ?? 'UN';

  static String _situacao(ConferenciaDaNota c, ItemDaNota i) {
    final d = c.diferenca(i);
    if (c.bateu(i)) return 'OK';
    return d < 0 ? 'falta ${quantidade(-d)} ${_unidade(i)}' : 'sobra ${quantidade(d)} ${_unidade(i)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = _conferencia;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: c == null ? _listaDeNotas(context) : _conferindo(context, c),
    );
  }

  Widget _listaDeNotas(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Conferir recebimento', style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text('Escolha a nota que chegou e leia o código de cada caixa',
            style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave)),
        if (_mensagem != null) ...[
          const SizedBox(height: 12),
          Text(_mensagem!, key: const Key('mensagemConferencia'), style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
        const SizedBox(height: 12),
        Expanded(
          child: _carregando
              ? const Center(child: CircularProgressIndicator())
              : _erro != null
                  ? Center(child: Text(_erro!, textAlign: TextAlign.center))
                  : _notas.isEmpty
                      ? const Center(child: Text('Nenhuma nota a chegar.', textAlign: TextAlign.center))
                      : RefreshIndicator(
                          onRefresh: _carregar,
                          child: ListView.separated(
                            itemCount: _notas.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final n = _notas[i];
                              return InkWell(
                                key: Key('nota-${n.id}'),
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _abrirNota(n),
                                child: Cartao(
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text('Nota ${n.numero}',
                                                style: tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                                            Text(n.fornecedorNome ?? 'Fornecedor não informado',
                                                overflow: TextOverflow.ellipsis),
                                            Text('Emitida em ${dataBr(n.emissao)} · ${n.quantidadeDeItens} item(ns)',
                                                style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave)),
                                          ],
                                        ),
                                      ),
                                      const Icon(Icons.chevron_right),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
        ),
      ],
    );
  }

  Widget _conferindo(BuildContext context, ConferenciaDaNota c) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(tooltip: 'Voltar às notas', onPressed: _voltar, icon: const Icon(Icons.arrow_back)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Nota ${c.nota.numero}', style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  Text(c.nota.fornecedorNome ?? '', overflow: TextOverflow.ellipsis,
                      style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave)),
                ],
              ),
            ),
            Text('${c.itensQueBateram} de ${c.itens.length}',
                key: const Key('itensConferidos'), style: const TextStyle(fontWeight: FontWeight.w800)),
          ],
        ),
        const SizedBox(height: 10),
        CampoDeCodigo(
          habilitado: !_recebendo,
          aoInformar: _registrar,
          aoAbrirCamera: () => widget.abrirLeitor(context, aoLer: _registrar, continuo: true),
        ),
        if (_recado != null) ...[
          const SizedBox(height: 8),
          Text(_recado!, key: const Key('recado'), style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
        const SizedBox(height: 8),
        Text('Toque num item para corrigir a quantidade.',
            style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave)),
        const SizedBox(height: 6),
        Expanded(
          child: ListView.separated(
            itemCount: c.itens.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (_, i) => _item(context, c, c.itens[i]),
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          key: const Key('receberNota'),
          onPressed: _recebendo ? null : _receber,
          icon: _recebendo
              ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.inventory),
          label: const Text('Receber a nota'),
        ),
      ],
    );
  }

  Widget _item(BuildContext context, ConferenciaDaNota c, ItemDaNota item) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final d = c.diferenca(item);
    final (cor, rotulo) = c.bateu(item)
        ? (Colors.green.shade600, 'OK')
        : d < 0
            ? (Paleta.destaque, 'Falta ${quantidade(-d)}')
            : (Colors.red.shade600, 'Sobra ${quantidade(d)}');
    final caixa = item.fator == 1
        ? ''
        : ' (${quantidade(item.quantidade)} ${item.unidadeComercial ?? 'cx'} × ${quantidade(item.fator)})';
    return InkWell(
      key: Key('item-${item.numeroItem}'),
      borderRadius: BorderRadius.circular(12),
      onTap: () => _corrigir(item),
      child: Container(
        decoration: item.numeroItem == _ultimoItem
            ? BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: Paleta.destaque, width: 2))
            : null,
        child: Cartao(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_nome(item), style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('Nota: ${quantidade(item.quantidadeNaLoja)} ${_unidade(item)}$caixa',
                        style: tema.textTheme.bodySmall?.copyWith(color: cores.textoSuave)),
                    Text('Conferido: ${quantidade(c.contado(item))}', key: Key('contado-${item.numeroItem}')),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: cor.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20)),
                child: Text(rotulo,
                    key: Key('situacao-${item.numeroItem}'),
                    style: TextStyle(color: cor, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pede a quantidade conferida de um item. O campo vive no estado do diálogo
/// e é descartado junto com ele, depois da animação de fechar: descartar logo
/// depois do showDialog quebrava a animação de saída.
class _DialogoDeQuantidade extends StatefulWidget {
  const _DialogoDeQuantidade({required this.titulo, required this.rotulo, required this.inicial});

  final String titulo;
  final String rotulo;
  final String inicial;

  @override
  State<_DialogoDeQuantidade> createState() => _DialogoDeQuantidadeState();
}

class _DialogoDeQuantidadeState extends State<_DialogoDeQuantidade> {
  late final _campo = TextEditingController(text: widget.inicial);

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.titulo),
        content: TextField(
          key: const Key('quantidadeConferida'),
          controller: _campo,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: widget.rotulo),
          onSubmitted: (t) => Navigator.pop(context, lerNumeroBr(t)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, lerNumeroBr(_campo.text)), child: const Text('OK')),
        ],
      );
}
