import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/estoque.dart';
import '../modelos/fiscal.dart';
import '../modelos/nota.dart';
import '../modelos/pedidos.dart';
import '../modelos/produto.dart';
import '../modelos/relatorios.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import 'alerta_de_margem.dart';

/// O que a pessoa decidiu para cada item da nota.
class _Decisao {
  _Decisao(this.item)
    : produto = item.produtoSugerido,
      fator = item.fatorSugerido;

  final ItemDaPrevia item;
  ProdutoSugerido? produto;
  ({String nome, Unidade unidade, double precoVenda, bool usarCodigoDeBarras})?
  novo;
  bool ignorar = false;
  double fator;

  bool get decidido => ignorar || produto != null || novo != null;
  double get quantidadeNaLoja => item.quantidadeComercial * fator;
  double? get custoNaLoja =>
      quantidadeNaLoja > 0 ? item.custoTotal / quantidadeNaLoja : null;
  Unidade? get unidade => produto?.unidade ?? novo?.unidade;

  Map<String, Object?> toJson(bool atualizarCusto) => {
    'numeroItem': item.numeroItem,
    'produtoId': ignorar ? null : produto?.produtoId,
    'novoProduto': ignorar || novo == null
        ? null
        : {
            'nome': novo!.nome,
            'unidade': novo!.unidade.api,
            'precoVenda': novo!.precoVenda,
            'usarCodigoDeBarras': novo!.usarCodigoDeBarras,
          },
    'fator': fator,
    'atualizarCusto': atualizarCusto,
    'ignorar': ignorar,
  };
}

/// Prévia da NF-e: confere fornecedor e avisos, liga cada item a um produto
/// (ou cadastra, ou ignora), acerta o fator de conversão e importa.
/// Devolve true se importou.
class ImportarNota extends StatefulWidget {
  const ImportarNota({
    super.key,
    required this.api,
    required this.xml,
    required this.previa,
  });

  final ApiCliente api;
  final String xml;
  final PreviaDaNota previa;

  static Future<bool> abrir(
    BuildContext context,
    ApiCliente api,
    String xml,
    PreviaDaNota previa,
  ) async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ImportarNota(api: api, xml: xml, previa: previa),
      ) ??
      false;

  @override
  State<ImportarNota> createState() => _ImportarNotaState();
}

class _ImportarNotaState extends State<ImportarNota> {
  late final _decisoes = [for (final i in widget.previa.itens) _Decisao(i)];
  bool _darEntrada = true;
  bool _atualizarCusto = true;
  bool _importando = false;
  String? _erro;

  /// O pedido de compra que esta nota atende (as contas dele passam para a nota).
  String? _pedidoId;

  PedidoAberto? get _pedido =>
      _p.pedidos.where((p) => p.id == _pedidoId).firstOrNull;
  DespesasDaVenda _despesas = const DespesasDaVenda();

  PreviaDaNota get _p => widget.previa;
  bool get _tudoDecidido => _decisoes.every((d) => d.decidido);
  bool get _podeImportar => _tudoDecidido && !_p.assinatura.bloqueia;

  @override
  void initState() {
    super.initState();
    widget.api.buscarLoja().then((l) {
      if (mounted) setState(() => _despesas = DespesasDaVenda.da(l));
    }, onError: (_) {});
  }

  Future<void> _ligarPorCodigo(_Decisao d) async {
    final produto = await showDialog<Produto>(
      context: context,
      builder: (_) => _BuscarPorCodigo(api: widget.api),
    );
    if (produto != null) {
      setState(() {
        d.produto = ProdutoSugerido.de(produto, 'Escolhido por você');
        d.novo = null;
        d.ignorar = false;
      });
    }
  }

  Future<void> _cadastrarNovo(_Decisao d) async {
    final novo =
        await showDialog<
          ({
            String nome,
            Unidade unidade,
            double precoVenda,
            bool usarCodigoDeBarras,
          })
        >(
          context: context,
          builder: (_) => _NovoProduto(decisao: d, despesas: _despesas),
        );
    if (novo != null) {
      setState(() {
        d.novo = novo;
        d.produto = null;
        d.ignorar = false;
      });
    }
  }

  Future<void> _importar() async {
    setState(() {
      _importando = true;
      _erro = null;
    });
    try {
      final nota = await widget.api.importarNota({
        'xml': widget.xml,
        'darEntrada': _darEntrada,
        'itens': [for (final d in _decisoes) d.toJson(_atualizarCusto)],
        'pedidoCompraId': ?_pedidoId,
      });
      // A nota subiu o custo de algum produto e o preço não acompanhou? Avisa já.
      final ids = [for (final i in nota.itens ?? const <ItemDaNota>[]) ?i.produtoId];
      var alertas = <AlertaDeMargem>[];
      try {
        if (ids.isNotEmpty) alertas = await widget.api.alertasDeMargem(produtoIds: ids);
      } on Object {
        // O alerta é um extra: a nota já entrou, segue sem ele.
      }
      if (!mounted) return;
      if (alertas.isNotEmpty) await AlertasDeMargemDialogo.mostrar(context, widget.api, alertas);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _importando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final tamanho = MediaQuery.sizeOf(context);
    final f = _p.fornecedor;
    final faltam = _decisoes.where((d) => !d.decidido).length;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(20),
      child: SizedBox(
        width: tamanho.width < 1300 ? tamanho.width - 40 : 1260,
        height: tamanho.height < 880 ? tamanho.height - 40 : 840,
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
                        'Nota ${_p.numero} · série ${_p.serie}',
                        style: tema.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    _Selo(
                      texto: _p.autorizada
                          ? 'Autorizada'
                          : 'Sem autorização no XML',
                      cor: _p.autorizada
                          ? Paleta.laranja
                          : tema.colorScheme.error,
                    ),
                    IconButton(
                      tooltip: 'Fechar',
                      onPressed: () => Navigator.of(context).pop(false),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Text(
                  'Emitida em ${dataBr(_p.emissao)} · total ${dinheiro(_p.valorTotal)} · chave ${chaveFormatada(_p.chave)}',
                  style: TextStyle(color: cores.textoSuave, fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    _BlocoDaAssinatura(assinatura: _p.assinatura),
                    _Bloco(
                      icone: Icons.local_shipping_outlined,
                      titulo: f.novo
                          ? 'Fornecedor novo (será cadastrado)'
                          : 'Fornecedor #${f.codigo}',
                      texto: [
                        f.nomeFantasia ?? f.nome,
                        f.documento,
                        if (f.municipio != null) '${f.municipio}/${f.uf}',
                        ?f.regime?.rotulo,
                      ].join(' · '),
                    ),
                    if (_p.pedidos.isNotEmpty)
                      _BlocoDoPedido(
                        pedidos: _p.pedidos,
                        escolhido: _pedidoId,
                        aoEscolher: (id) => setState(() => _pedidoId = id),
                      ),
                    if (_pedido case final pedido?
                        when pedido.quantidadeDeContas > 0)
                      _Bloco(
                        chave: 'contasDoPedidoNaNota',
                        icone: Icons.payments_outlined,
                        titulo:
                            'As contas do pedido nº ${pedido.numero} passam para a nota',
                        texto: [
                          '${pedido.quantidadeDeContas} '
                              '${pedido.quantidadeDeContas == 1 ? 'conta' : 'contas'}'
                              ' · ${dinheiro(pedido.valorDasContas)}. '
                              'As parcelas do XML não viram conta.',
                          if ((pedido.valorDasContas - _p.valorTotal).abs() >=
                              0.005)
                            'Diferença de ${dinheiro((pedido.valorDasContas - _p.valorTotal).abs())} '
                                'para o total da nota (${dinheiro(_p.valorTotal)}): '
                                'confira e ajuste a conta depois.',
                        ].join('\n'),
                        cor: (pedido.valorDasContas - _p.valorTotal).abs() >=
                                0.005
                            ? Paleta.laranja
                            : null,
                      )
                    else if (_p.parcelas.isNotEmpty)
                      _Bloco(
                        chave: 'parcelasDaNota',
                        icone: Icons.payments_outlined,
                        titulo: _p.parcelas.length == 1
                            ? 'Vira 1 conta a pagar'
                            : 'Vira ${_p.parcelas.length} contas a pagar',
                        texto: [
                          _p.forma == null
                              ? 'Forma de pagamento não veio na nota'
                              : 'Pagamento: ${_p.forma!.rotulo}',
                          for (final p in _p.parcelas)
                            '${p.numero == null ? '' : '${p.numero}: '}'
                                '${dinheiro(p.valor)} em ${dataBr(p.vencimento)}',
                        ].join('\n'),
                      ),
                    for (final a in _p.avisos)
                      _Bloco(
                        icone: a.nivel == NivelDoAviso.alerta
                            ? Icons.report_outlined
                            : Icons.info_outline,
                        titulo: a.titulo,
                        texto: a.texto,
                        cor: switch (a.nivel) {
                          NivelDoAviso.alerta => tema.colorScheme.error,
                          NivelDoAviso.atencao => Paleta.laranja,
                          NivelDoAviso.info => null,
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: Cartao(
                    child: ListView.separated(
                      itemCount: _decisoes.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) => _LinhaDoItem(
                        decisao: _decisoes[i],
                        aoMudarFator: (v) =>
                            setState(() => _decisoes[i].fator = v),
                        aoLigar: () => _ligarPorCodigo(_decisoes[i]),
                        aoCadastrar: () => _cadastrarNovo(_decisoes[i]),
                        aoIgnorar: () => setState(
                          () => _decisoes[i].ignorar = !_decisoes[i].ignorar,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 16,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Switch(
                                key: const Key('darEntrada'),
                                value: _darEntrada,
                                onChanged: (v) =>
                                    setState(() => _darEntrada = v),
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                'A mercadoria já chegou: dar entrada no estoque agora',
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Checkbox(
                                key: const Key('atualizarCustoNota'),
                                value: _atualizarCusto,
                                onChanged: (v) => setState(
                                  () => _atualizarCusto = v ?? false,
                                ),
                              ),
                              const Text('Atualizar o custo dos produtos'),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (_erro != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      _erro!,
                      key: const Key('erroImportar'),
                      style: TextStyle(color: tema.colorScheme.error),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _p.assinatura.bloqueia
                            ? 'A assinatura digital foi recusada: esta nota não pode ser importada.'
                            : faltam == 0
                            ? 'Todos os itens decididos.'
                            : 'Falta decidir $faltam ${faltam == 1 ? 'item' : 'itens'}.',
                        key: const Key('situacaoImportacao'),
                        style: TextStyle(
                          color: _p.assinatura.bloqueia
                              ? tema.colorScheme.error
                              : faltam == 0
                              ? cores.textoSuave
                              : Paleta.laranja,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('Cancelar'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      key: const Key('confirmarImportacao'),
                      onPressed: _podeImportar && !_importando
                          ? _importar
                          : null,
                      icon: const Icon(Icons.download_done, size: 18),
                      label: Text(
                        _darEntrada
                            ? 'Importar e dar entrada'
                            : 'Importar nota',
                      ),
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
}

class _Selo extends StatelessWidget {
  const _Selo({required this.texto, required this.cor});
  final String texto;
  final Color cor;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: cor.withValues(alpha: .15),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      texto,
      style: TextStyle(color: cor, fontWeight: FontWeight.w800, fontSize: 12),
    ),
  );
}

class _Bloco extends StatelessWidget {
  const _Bloco({
    required this.icone,
    required this.titulo,
    required this.texto,
    this.cor,
    this.chave,
  });
  final String? chave;
  final IconData icone;
  final String titulo;
  final String texto;
  final Color? cor;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Container(
      key: chave == null ? null : Key(chave!),
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cores.controleFundo,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cor ?? cores.controleBorda),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icone, size: 18, color: cor ?? Paleta.laranja),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  style: TextStyle(fontWeight: FontWeight.w800, color: cor),
                ),
                Text(
                  texto,
                  style: TextStyle(color: cores.textoSuave, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Escolhe o pedido de compra que a nota atende.
class _BlocoDoPedido extends StatelessWidget {
  const _BlocoDoPedido({
    required this.pedidos,
    required this.escolhido,
    required this.aoEscolher,
  });
  final List<PedidoAberto> pedidos;
  final String? escolhido;
  final ValueChanged<String?> aoEscolher;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Container(
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
      decoration: BoxDecoration(
        color: cores.controleFundo,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cores.controleBorda),
      ),
      child: DropdownButtonFormField<String?>(
        key: const Key('pedidoDaNota'),
        initialValue: escolhido,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Esta nota é de um pedido de compra?',
          border: InputBorder.none,
        ),
        items: [
          const DropdownMenuItem(value: null, child: Text('Não é de pedido')),
          for (final p in pedidos)
            DropdownMenuItem(
              value: p.id,
              child: Text(
                [
                  'Pedido nº ${p.numero}',
                  dataBr(p.criadoEm),
                  'estimado ${dinheiro(p.valorEstimado)}',
                  if (p.quantidadeDeContas > 0)
                    '${p.quantidadeDeContas} '
                        '${p.quantidadeDeContas == 1 ? 'conta' : 'contas'}',
                ].join(' · '),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: aoEscolher,
      ),
    );
  }
}

/// Assinatura digital do XML: verde se confere com ICP-Brasil, laranja se
/// confere mas sem a cadeia conferida, vermelho se foi recusada ou falta.
class _BlocoDaAssinatura extends StatelessWidget {
  const _BlocoDaAssinatura({required this.assinatura});
  final AssinaturaDaNota assinatura;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final a = assinatura;
    final (titulo, icone, cor) = switch ((a.situacao, a.cadeia)) {
      (SituacaoDaAssinatura.valida, CadeiaDoCertificado.icpBrasil) => (
        'Assinatura digital válida (ICP-Brasil)',
        Icons.verified_user_outlined,
        const Color(0xFF4CAF7A),
      ),
      (SituacaoDaAssinatura.valida, CadeiaDoCertificado.naoConferida) => (
        'Assinatura confere',
        Icons.verified_outlined,
        Paleta.laranja,
      ),
      (SituacaoDaAssinatura.valida, _) => (
        'Certificado fora da ICP-Brasil',
        Icons.gpp_maybe_outlined,
        tema.colorScheme.error,
      ),
      (SituacaoDaAssinatura.semAssinatura, _) => (
        'XML sem assinatura digital',
        Icons.gpp_maybe_outlined,
        tema.colorScheme.error,
      ),
      _ => (
        'Assinatura digital recusada',
        Icons.gpp_bad_outlined,
        tema.colorScheme.error,
      ),
    };
    final detalhe = [
      ?a.titular,
      if (a.emissor != null) 'emitido por ${a.emissor}',
      if (a.validoAte != null) 'válido até ${dataBr(a.validoAte!)}',
    ].join(' · ');
    return _Bloco(
      chave: 'assinatura',
      icone: icone,
      titulo: titulo,
      texto: detalhe.isEmpty ? a.mensagem : '${a.mensagem}\n$detalhe',
      cor: cor,
    );
  }
}

class _LinhaDoItem extends StatelessWidget {
  const _LinhaDoItem({
    required this.decisao,
    required this.aoMudarFator,
    required this.aoLigar,
    required this.aoCadastrar,
    required this.aoIgnorar,
  });

  final _Decisao decisao;
  final ValueChanged<double> aoMudarFator;
  final VoidCallback aoLigar;
  final VoidCallback aoCadastrar;
  final VoidCallback aoIgnorar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final d = decisao;
    final i = d.item;
    final suave = TextStyle(color: cores.textoSuave, fontSize: 12);
    const numeros = [FontFeature.tabularFigures()];
    final custo = d.custoNaLoja;
    final custoAtual = d.produto?.precoCusto;
    final variacao = custo != null && custoAtual != null && custoAtual > 0
        ? (custo / custoAtual - 1) * 100
        : null;

    return Opacity(
      opacity: d.ignorar ? .5 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 28,
              child: Text(
                '${i.numeroItem}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            // O que veio na nota
            Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    i.descricao,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    [
                      'cód. ${i.codigoFornecedor}',
                      if (i.gtin != null) 'EAN ${i.gtin}',
                      if (i.lote != null) 'lote ${i.lote}',
                      if (i.validade != null) 'vence ${dataBr(i.validade!)}',
                    ].join(' · '),
                    style: suave,
                  ),
                  Text(
                    '${quantidade(i.quantidadeComercial)} ${i.unidadeComercial} × ${dinheiro(i.valorUnitario)} '
                    '· custo do item ${dinheiro(i.custoTotal)}',
                    style: suave,
                  ),
                ],
              ),
            ),
            // Conversão para a unidade da loja
            SizedBox(
              width: 210,
              child: Row(
                children: [
                  SizedBox(
                    width: 74,
                    child: TextFormField(
                      key: Key('fator-${i.numeroItem}'),
                      initialValue: numeroBr(d.fator, casas: 4),
                      enabled: !d.ignorar,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Fator',
                        isDense: true,
                      ),
                      onChanged: (t) {
                        final v = lerNumeroBr(t);
                        if (v != null && v > 0) aoMudarFator(v);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '= ${quantidade(d.quantidadeNaLoja)} ${d.unidade?.api ?? ''}',
                          key: Key('qtdLoja-${i.numeroItem}'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontFeatures: numeros,
                          ),
                        ),
                        if (custo != null)
                          Text(
                            '${dinheiro(custo)} cada',
                            style: suave.copyWith(fontFeatures: numeros),
                          ),
                        if (variacao != null && variacao.abs() >= 0.5)
                          Text(
                            '${variacao > 0 ? '+' : ''}${numeroBr(variacao, casas: 1)}% no custo',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: variacao > 0
                                  ? tema.colorScheme.error
                                  : Paleta.laranja,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // Produto da loja
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (d.ignorar)
                    Text(
                      'Ignorado (não entra no estoque)',
                      style: suave.copyWith(fontWeight: FontWeight.w700),
                    )
                  else if (d.produto != null) ...[
                    Text(
                      '${codigoInterno(d.produto!.codigo)} · ${d.produto!.nome}',
                      key: Key('produto-${i.numeroItem}'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Paleta.laranja,
                      ),
                    ),
                    Text('achado por: ${d.produto!.comoAchou}', style: suave),
                  ] else if (d.novo != null) ...[
                    Text(
                      'Novo: ${d.novo!.nome}',
                      key: Key('produto-${i.numeroItem}'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Paleta.laranja,
                      ),
                    ),
                    Text(
                      '${d.novo!.unidade.rotulo} · venda ${dinheiro(d.novo!.precoVenda)}',
                      style: suave,
                    ),
                  ] else
                    Text(
                      'Escolha o produto',
                      style: TextStyle(
                        color: tema.colorScheme.error,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton(
                        key: Key('ligar-${i.numeroItem}'),
                        onPressed: aoLigar,
                        child: const Text('Código interno'),
                      ),
                      TextButton(
                        key: Key('novo-${i.numeroItem}'),
                        onPressed: aoCadastrar,
                        child: const Text('Cadastrar novo'),
                      ),
                      TextButton(
                        key: Key('ignorar-${i.numeroItem}'),
                        onPressed: aoIgnorar,
                        child: Text(d.ignorar ? 'Não ignorar' : 'Ignorar'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Liga o item a um produto da loja pelo código interno.
class _BuscarPorCodigo extends StatefulWidget {
  const _BuscarPorCodigo({required this.api});
  final ApiCliente api;

  @override
  State<_BuscarPorCodigo> createState() => _BuscarPorCodigoState();
}

class _BuscarPorCodigoState extends State<_BuscarPorCodigo> {
  final _codigo = TextEditingController();
  Produto? _achado;
  String? _erro;

  @override
  void dispose() {
    _codigo.dispose();
    super.dispose();
  }

  Future<void> _buscar() async {
    final n = int.tryParse(_codigo.text.trim());
    if (n == null) {
      setState(() => _erro = 'Digite o código interno (só números).');
      return;
    }
    try {
      final p = await widget.api.buscarProdutoPorCodigo(n);
      if (mounted) {
        setState(() {
          _achado = p;
          _erro = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _achado = null;
          _erro = e.status == 404
              ? 'Nenhum produto com o código ${codigoInterno(n)}.'
              : e.mensagem;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return AlertDialog(
      title: const Text('Ligar ao produto'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('codigoLigar'),
              controller: _codigo,
              autofocus: true,
              keyboardType: TextInputType.number,
              onSubmitted: (_) => _buscar(),
              decoration: InputDecoration(
                labelText: 'Código interno',
                suffixIcon: IconButton(
                  key: const Key('buscarLigar'),
                  onPressed: _buscar,
                  icon: const Icon(Icons.search),
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (_achado != null)
              Text(
                '${codigoInterno(_achado!.codigo)} · ${_achado!.nome} · ${_achado!.unidade.rotulo}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            if (_erro != null)
              Text(_erro!, style: TextStyle(color: cores.textoSuave)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('confirmarLigar'),
          onPressed: _achado == null
              ? null
              : () => Navigator.of(context).pop(_achado),
          child: const Text('Usar este'),
        ),
      ],
    );
  }
}

/// Cadastra o item como produto novo: nome, unidade e preço de venda.
class _NovoProduto extends StatefulWidget {
  const _NovoProduto({required this.decisao, required this.despesas});
  final _Decisao decisao;
  final DespesasDaVenda despesas;

  @override
  State<_NovoProduto> createState() => _NovoProdutoState();
}

class _NovoProdutoState extends State<_NovoProduto> {
  late final _nome = TextEditingController(
    text: _nomeBonito(widget.decisao.item.descricao),
  );
  late Unidade _unidade = Unidade.un;
  late final _venda = TextEditingController(
    text: _sugerido == null ? '' : numeroBr(_sugerido!),
  );
  bool _usarEan = true;
  String? _erro;

  // 20% de margem líquida, com as despesas da loja.
  double? get _sugerido {
    final custo = widget.decisao.custoNaLoja;
    if (custo == null || custo <= 0) return null;
    return ContaDoPreco.precoSugerido(
      custo: custo,
      margemLiquidaPercentual: 20,
      despesas: widget.despesas,
    );
  }

  // "BISCOITO MAIZENA 400G" vira "Biscoito maizena 400g".
  static String _nomeBonito(String texto) {
    final t = texto.trim().toLowerCase();
    return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
  }

  @override
  void dispose() {
    _nome.dispose();
    _venda.dispose();
    super.dispose();
  }

  void _confirmar() {
    final venda = lerNumeroBr(_venda.text);
    if (_nome.text.trim().isEmpty || venda == null || venda <= 0) {
      setState(() => _erro = 'Informe o nome e o preço de venda.');
      return;
    }
    Navigator.of(context).pop((
      nome: _nome.text.trim(),
      unidade: _unidade,
      precoVenda: venda,
      usarCodigoDeBarras: _usarEan,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final custo = widget.decisao.custoNaLoja;
    return AlertDialog(
      title: const Text('Cadastrar produto novo'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('nomeNovo'),
              controller: _nome,
              decoration: const InputDecoration(labelText: 'Nome'),
            ),
            const SizedBox(height: 12),
            SegmentedButton<Unidade>(
              showSelectedIcon: false,
              segments: [
                for (final u in Unidade.values)
                  ButtonSegment(
                    value: u,
                    label: Text(u.api),
                    tooltip: u.rotulo,
                  ),
              ],
              selected: {_unidade},
              onSelectionChanged: (s) => setState(() => _unidade = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('vendaNovo'),
              controller: _venda,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Preço de venda',
                prefixText: 'R\$ ',
                helperText: custo == null
                    ? null
                    : 'Custo ${dinheiro(custo)}. Sugestão para 20% de margem líquida${widget.despesas.informadas ? ' com as despesas da loja' : ''}.',
                helperMaxLines: 2,
              ),
            ),
            if (widget.decisao.item.gtin != null)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _usarEan,
                onChanged: (v) => setState(() => _usarEan = v ?? false),
                title: Text(
                  'Usar o código de barras ${widget.decisao.item.gtin}',
                ),
              ),
            if (_erro != null)
              Text(_erro!, style: TextStyle(color: cores.textoSuave)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('confirmarNovo'),
          onPressed: _confirmar,
          child: const Text('Cadastrar'),
        ),
      ],
    );
  }
}
