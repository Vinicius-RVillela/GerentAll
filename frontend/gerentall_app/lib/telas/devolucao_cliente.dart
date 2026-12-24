import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_cliente.dart';
import '../modelos/caixa.dart';
import '../modelos/cliente.dart';
import '../modelos/estoque.dart';
import '../modelos/fiscal.dart';
import '../modelos/produto.dart';
import '../tema.dart';
import '../widgets/fundo.dart';

/// Devolução de cliente: acha a venda pelo número do cupom, mostra quanto de
/// cada produto ainda pode voltar, diz como o cliente foi ressarcido e
/// devolve tudo de uma vez ao estoque (no lote de onde saiu).
class DevolucaoDeCliente extends StatefulWidget {
  const DevolucaoDeCliente({super.key, required this.api});

  final ApiCliente api;

  /// Devolve true se registrou alguma devolução (o histórico precisa recarregar).
  static Future<bool> abrir(BuildContext context, ApiCliente api) async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => DevolucaoDeCliente(api: api),
      ) ??
      false;

  @override
  State<DevolucaoDeCliente> createState() => _DevolucaoDeClienteState();
}

class _DevolucaoDeClienteState extends State<DevolucaoDeCliente> {
  final _numero = TextEditingController();
  final _motivo = TextEditingController();
  final _quantidades = <String, TextEditingController>{};
  VendaParaDevolucao? _venda;
  FormaDeRessarcimento? _ressarcimento;
  // Só carregados quando o ressarcimento é em dinheiro. Null: ainda não se sabe.
  List<CaixaAberto>? _caixas;
  int? _caixaEscolhido;
  bool _buscando = false;
  bool _salvando = false;
  bool _registrou = false;
  String? _erro;
  String? _aviso;

  @override
  void dispose() {
    for (final c in [_numero, _motivo, ..._quantidades.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _carregarCaixas() async {
    List<CaixaAberto>? abertos;
    try {
      abertos = await widget.api.caixasAbertosDaDevolucao();
    } on ApiException {
      // Sem a lista, o servidor ainda confere o caixa ao registrar.
      abertos = null;
    }
    if (!mounted) return;
    setState(() {
      _caixas = abertos;
      if (!(abertos ?? const []).any((c) => c.caixaId == _caixaEscolhido)) _caixaEscolhido = null;
    });
  }

  void _escolherRessarcimento(FormaDeRessarcimento forma) {
    setState(() => _ressarcimento = forma);
    if (forma == FormaDeRessarcimento.dinheiro) _carregarCaixas();
  }

  /// O que sai da gaveta agora: só o dinheiro que passa do que abate o fiado.
  bool get _saiDaGaveta =>
      _ressarcimento == FormaDeRessarcimento.dinheiro && _valorDigitado - _abatimentoDigitado > 0.004;

  /// Vai o caixa que a tela mostrou: se ele fechar e outro abrir no meio, o servidor recusa em vez de trocar de gaveta.
  int? get _caixaDaSaida {
    final abertos = _caixas;
    if (!_saiDaGaveta || abertos == null) return null;
    return abertos.length == 1 ? abertos.single.caixaId : _caixaEscolhido;
  }

  Future<void> _buscar() async {
    final numero = int.tryParse(_numero.text.trim());
    if (numero == null) {
      setState(() => _erro = 'Digite o número da venda (está no cupom).');
      return;
    }
    setState(() {
      _buscando = true;
      _erro = null;
      _aviso = null;
    });
    try {
      final venda = await widget.api.buscarVendaParaDevolucao(numero);
      if (mounted) _mostrar(venda);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _venda = null;
          _erro = e.mensagem;
        });
      }
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  /// Troca a venda na tela, com os campos de quantidade vazios.
  void _mostrar(VendaParaDevolucao venda) {
    // Os campos de agora ainda estão na tela até o próximo quadro: só depois dá para descartar.
    final antigos = _quantidades.values.toList();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in antigos) {
        c.dispose();
      }
    });
    _quantidades
      ..clear()
      ..addEntries([for (final i in venda.itens) MapEntry(i.produtoId, TextEditingController())]);
    setState(() => _venda = venda);
  }

  void _devolverTudo() {
    setState(() {
      for (final i in _venda!.itens) {
        _quantidades[i.produtoId]!.text = i.disponivel > 0 ? quantidade(i.disponivel) : '';
      }
    });
  }

  /// Quanto o cliente recebe de volta por esta quantidade: o preço que pagou
  /// por unidade (já com o desconto da venda) vezes o que voltou.
  static double _valorDe(ItemParaDevolucao item, double qtd) =>
      item.vendido <= 0 ? 0 : ((qtd * item.valor / item.vendido) * 100).round() / 100;

  /// Soma do que já está digitado e é válido (para mostrar enquanto a pessoa preenche).
  double get _valorDigitado {
    var total = 0.0;
    for (final i in _venda?.itens ?? const <ItemParaDevolucao>[]) {
      final qtd = lerNumeroBr(_quantidades[i.produtoId]?.text.trim() ?? '');
      final fracaoProibida = qtd != null && !aceitaFracao(i.unidade) && qtd != qtd.truncateToDouble();
      if (qtd != null && qtd > 0 && qtd <= i.disponivel && !fracaoProibida) total += _valorDe(i, qtd);
    }
    return total;
  }

  /// A devolução abate primeiro o que a venda ainda deve no fiado (o servidor faz a mesma conta).
  double get _abatimentoDigitado {
    final digitado = _valorDigitado;
    final fiado = _venda?.fiadoEmAberto ?? 0;
    return digitado < fiado ? digitado : fiado;
  }

  /// Confere o que foi digitado. Devolve os produtos com a quantidade ou, se algo estiver errado, a mensagem.
  ({List<(ItemParaDevolucao, double)> itens, String? erro}) _conferir() {
    final itens = <(ItemParaDevolucao, double)>[];
    for (final i in _venda!.itens) {
      final texto = _quantidades[i.produtoId]!.text.trim();
      if (texto.isEmpty) continue;
      final qtd = lerNumeroBr(texto);
      if (qtd == null || qtd < 0) return (itens: [], erro: 'Quantidade inválida em "${i.produtoNome}".');
      if (qtd == 0) continue;
      if (!aceitaFracao(i.unidade) && qtd != qtd.truncateToDouble()) {
        return (itens: [], erro: '"${i.produtoNome}" é vendido em ${i.unidade.api}: use número inteiro.');
      }
      if (qtd > i.disponivel) {
        return (
          itens: [],
          erro: '"${i.produtoNome}": só dá para devolver até ${quantidade(i.disponivel)} ${i.unidade.api}.',
        );
      }
      itens.add((i, qtd));
    }
    if (itens.isEmpty) return (itens: [], erro: 'Digite quanto voltou de pelo menos um produto.');
    if (_ressarcimento == null) return (itens: [], erro: 'Escolha como o cliente foi ressarcido.');
    if (_saiDaGaveta && (_caixas?.length ?? 0) > 1 && _caixaEscolhido == null) {
      return (itens: [], erro: 'Escolha de qual caixa sai o dinheiro.');
    }
    if (_motivo.text.trim().isEmpty) return (itens: [], erro: 'Escreva o motivo da devolução.');
    return (itens: itens, erro: null);
  }

  /// Manda tudo de uma vez: ou todos os produtos voltam ao estoque, ou nenhum.
  Future<void> _devolver() async {
    final venda = _venda!;
    final conferido = _conferir();
    if (conferido.erro != null) {
      setState(() => _erro = conferido.erro);
      return;
    }
    setState(() {
      _salvando = true;
      _erro = null;
      _aviso = null;
    });
    final DevolucaoFeita feita;
    try {
      feita = await widget.api.registrarDevolucao(
        vendaId: venda.id,
        ressarcimento: _ressarcimento!,
        motivo: _motivo.text.trim(),
        itens: [
          for (final (item, qtd) in conferido.itens) (produtoId: item.produtoId, quantidade: qtd, loteId: item.loteId),
        ],
        caixaId: _caixaDaSaida,
      );
    } on ApiException catch (e) {
      // Nada foi gravado: o que está digitado continua na tela para corrigir.
      if (mounted) {
        setState(() {
          _salvando = false;
          _erro = 'Nada foi devolvido: ${e.mensagem}';
        });
        // Um caixa pode ter fechado ou aberto enquanto se digitava.
        if (_ressarcimento == FormaDeRessarcimento.dinheiro) _carregarCaixas();
      }
      return;
    }
    _registrou = true;
    final produtos = [
      for (final (item, qtd) in conferido.itens) '${quantidade(qtd)} ${item.unidade.api} de ${item.produtoNome}',
    ].join('; ');
    final forma = feita.ressarcimento.rotulo.toLowerCase();
    final dinheiroDeVolta = feita.abatidoNoFiado <= 0
        ? '${dinheiro(feita.valor)} em $forma'
        : '${dinheiro(feita.abatidoNoFiado)} abatidos do fiado; '
              '${feita.reembolsado > 0 ? 'entregue ${dinheiro(feita.reembolsado)} em $forma' : 'nada a entregar ao cliente'}';
    final daGaveta = feita.saiuDoCaixa == null
        ? ''
        : ' O dinheiro saiu do ${feita.saiuDoCaixa} e já está no fechamento.';
    final aviso = 'Devolução nº ${feita.numero} registrada: $dinheiroDeVolta. Voltou para o estoque: $produtos.$daGaveta';

    // Relê a venda: o quanto ainda pode voltar de cada produto mudou.
    VendaParaDevolucao? atualizada;
    String? semReleitura;
    try {
      atualizada = await widget.api.buscarVendaParaDevolucao(venda.numero);
    } on ApiException catch (e) {
      semReleitura = e.mensagem;
    }
    if (!mounted) return;
    if (atualizada != null) {
      _mostrar(atualizada);
    } else {
      // Sem a venda atualizada, os números na tela estão velhos: mandar de
      // novo devolveria duas vezes. Tira a venda e pede outra busca.
      _venda = null;
    }
    _motivo.clear();
    setState(() {
      _salvando = false;
      _ressarcimento = null;
      _caixas = null;
      _caixaEscolhido = null;
      _aviso = aviso;
      _erro = semReleitura == null
          ? null
          : 'Não deu para atualizar a venda ($semReleitura). Busque de novo antes de continuar.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final venda = _venda;
    final altura = MediaQuery.sizeOf(context).height * .9;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 780, maxHeight: altura),
        child: Painel(
          padding: const EdgeInsets.fromLTRB(26, 16, 16, 20),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Nova devolução',
                        style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Fechar',
                      onPressed: _salvando ? null : () => Navigator.of(context).pop(_registrou),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Text(
                  'O produto volta para o estoque, ligado à venda de onde saiu.',
                  style: TextStyle(color: cores.textoSuave),
                ),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 220,
                        child: TextField(
                          key: const Key('numeroDaVenda'),
                          controller: _numero,
                          autofocus: true,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => _buscar(),
                          decoration: const InputDecoration(labelText: 'Nº da venda', hintText: 'Ex.: 1532'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.icon(
                        key: const Key('buscarVenda'),
                        onPressed: _buscando || _salvando ? null : _buscar,
                        icon: const Icon(Icons.search, size: 18),
                        label: Text(_buscando ? 'Buscando…' : 'Buscar'),
                      ),
                    ],
                  ),
                ),
                if (venda != null) ...[
                  const SizedBox(height: 16),
                  _Resumo(venda: venda),
                  const SizedBox(height: 8),
                  if (!venda.podeDevolver)
                    Text(
                      'Esta venda está ${venda.situacao.rotulo.toLowerCase()}: só venda finalizada tem devolução.',
                      key: const Key('avisoVendaSemDevolucao'),
                      style: TextStyle(color: tema.colorScheme.error, fontWeight: FontWeight.w700),
                    )
                  else
                    // O miolo rola; o erro e o botão de registrar ficam sempre à vista, mesmo em tela baixa.
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            key: const Key('devolverTudo'),
                            onPressed: _salvando ? null : _devolverTudo,
                            child: const Text('Devolver tudo o que pode voltar'),
                          ),
                        ),
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.only(right: 10),
                          itemCount: venda.itens.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, i) => _Linha(
                            item: venda.itens[i],
                            controller: _quantidades[venda.itens[i].produtoId]!,
                            habilitado: !_salvando,
                            aoMudar: () => setState(() {}),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: _Ressarcimento(
                            escolhida: _ressarcimento,
                            valor: ((_valorDigitado - _abatimentoDigitado) * 100).round() / 100,
                            fiadoEmAberto: venda.fiadoEmAberto,
                            abatimento: _abatimentoDigitado,
                            habilitado: !_salvando,
                            aoEscolher: _escolherRessarcimento,
                          ),
                        ),
                        if (_saiDaGaveta && _caixas != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8, right: 10),
                            child: Semantics(
                              liveRegion: true,
                              child: _DeQualCaixa(
                                caixas: _caixas!,
                                escolhido: _caixaEscolhido,
                                habilitado: !_salvando,
                                aoEscolher: (c) => setState(() => _caixaEscolhido = c),
                              ),
                            ),
                          ),
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: TextField(
                            key: const Key('motivoDevolucao'),
                            controller: _motivo,
                            enabled: !_salvando,
                            maxLength: 200,
                            decoration: const InputDecoration(
                              labelText: 'Motivo',
                              hintText: 'Ex.: produto com defeito, cliente desistiu',
                              helperText: 'Voltou estragado? Depois de devolver, lance uma avaria no produto.',
                            ),
                          ),
                        ),
                          ],
                        ),
                      ),
                    ),
                ],
                if (_erro != null || _aviso != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10, right: 10),
                    child: Semantics(
                      liveRegion: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_aviso != null)
                            Text(
                              _aviso!,
                              key: const Key('avisoDevolucao'),
                              style: TextStyle(color: Paleta.destaque, fontWeight: FontWeight.w700),
                            ),
                          if (_erro != null)
                            Text(
                              _erro!,
                              key: const Key('erroDevolucao'),
                              style: TextStyle(color: tema.colorScheme.error),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (venda != null && venda.podeDevolver) ...[
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        key: const Key('confirmarDevolucao'),
                        onPressed: _salvando || _buscando ? null : _devolver,
                        icon: const Icon(Icons.assignment_return_outlined, size: 18),
                        label: Text(_salvando ? 'Devolvendo…' : 'Registrar devolução'),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Número, data, total e situação da venda.
class _Resumo extends StatelessWidget {
  const _Resumo({required this.venda});

  final VendaParaDevolucao venda;

  @override
  Widget build(BuildContext context) => Text(
    [
      'Venda nº ${venda.numero}',
      dataHoraBr(venda.data),
      'total ${dinheiro(venda.total)}',
      venda.situacao.rotulo,
    ].join(' · '),
    key: const Key('resumoDaVenda'),
    style: const TextStyle(fontWeight: FontWeight.w800),
  );
}

/// Como o cliente recebeu de volta, e quanto.
class _Ressarcimento extends StatelessWidget {
  const _Ressarcimento({
    required this.escolhida,
    required this.valor,
    required this.fiadoEmAberto,
    required this.abatimento,
    required this.habilitado,
    required this.aoEscolher,
  });

  final FormaDeRessarcimento? escolhida;

  /// O que volta para o cliente, já descontado o que abate o fiado.
  final double valor;
  final double fiadoEmAberto;
  final double abatimento;
  final bool habilitado;
  final ValueChanged<FormaDeRessarcimento> aoEscolher;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (fiadoEmAberto > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Esta venda ainda deve ${dinheiro(fiadoEmAberto)} no fiado: '
              '${abatimento > 0 ? '${dinheiro(abatimento)} abatem a dívida e não voltam para o cliente.' : 'a devolução abate essa dívida primeiro.'}'
              '${abatimento > 0 && valor <= 0 ? ' Se ele for levar outro produto, registre uma venda nova.' : ''}',
              key: const Key('abatimentoNoFiado'),
              style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w700),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: Text('Como o cliente foi ressarcido', style: TextStyle(color: cores.textoSuave)),
            ),
            Text('Valor a devolver: ', style: TextStyle(color: cores.textoSuave)),
            Text(
              dinheiro(valor),
              key: const Key('valorDaDevolucao'),
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 16,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final f in FormaDeRessarcimento.values)
              ChoiceChip(
                key: Key('ressarcimento-${f.api}'),
                label: Text(f.rotulo),
                selected: escolhida == f,
                onSelected: habilitado ? (_) => aoEscolher(f) : null,
              ),
          ],
        ),
      ],
    );
  }
}

/// De qual gaveta sai o dinheiro. A devolução já fica registrada no caixa: não se lança sangria à parte.
class _DeQualCaixa extends StatelessWidget {
  const _DeQualCaixa({required this.caixas, required this.escolhido, required this.habilitado, required this.aoEscolher});

  final List<CaixaAberto> caixas;
  final int? escolhido;
  final bool habilitado;
  final ValueChanged<int?> aoEscolher;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    if (caixas.isEmpty) {
      return Text(
        'Nenhum caixa aberto. Abra o caixa no PDV para devolver em dinheiro, ou escolha Pix.',
        key: const Key('semCaixaParaDevolver'),
        style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w700),
      );
    }
    if (caixas.length == 1) {
      return Text(
        'O dinheiro sai do ${caixas.single.caixa} e entra no fechamento. Não lance sangria à parte.',
        key: const Key('caixaDaDevolucao'),
        style: TextStyle(color: cores.textoSuave),
      );
    }
    return SizedBox(
      width: 320,
      child: DropdownButtonFormField<int>(
        key: const Key('escolhaDoCaixaDaDevolucao'),
        initialValue: escolhido,
        decoration: const InputDecoration(
          labelText: 'De qual caixa sai o dinheiro',
          helperText: 'Não lance sangria à parte.',
        ),
        items: [for (final c in caixas) DropdownMenuItem(value: c.caixaId, child: Text(c.caixa))],
        onChanged: habilitado ? aoEscolher : null,
      ),
    );
  }
}

/// Um produto da venda, com o campo de quanto voltou.
class _Linha extends StatelessWidget {
  const _Linha({required this.item, required this.controller, required this.habilitado, required this.aoMudar});

  final ItemParaDevolucao item;
  final TextEditingController controller;
  final bool habilitado;
  final VoidCallback aoMudar;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final un = item.unidade.api;
    final lote = item.descricaoDoLote;
    return Padding(
      key: Key('linhaDevolucao-${item.produtoCodigo}'),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${codigoInterno(item.produtoCodigo)} · ${item.produtoNome}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  [
                    'vendido ${quantidade(item.vendido)} $un',
                    if (item.devolvido > 0) 'já devolvido ${quantidade(item.devolvido)}',
                    'pago ${dinheiro(item.valor)}',
                    if (lote.isNotEmpty) lote,
                  ].join(' · '),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: cores.textoSuave, fontSize: 12.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 140,
            child: item.disponivel <= 0
                ? Text('Tudo devolvido', textAlign: TextAlign.right, style: TextStyle(color: cores.textoSuave))
                : TextField(
                    key: Key('qtdDevolucao-${item.produtoCodigo}'),
                    controller: controller,
                    enabled: habilitado,
                    onChanged: (_) => aoMudar(),
                    textAlign: TextAlign.right,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: 'Voltou',
                      hintText: '0',
                      suffixText: un,
                      helperText: 'até ${quantidade(item.disponivel)}',
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
