import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/estoque.dart';
import '../modelos/fiscal.dart';
import '../modelos/produto.dart';
import '../tema.dart';
import '../widgets/fundo.dart';

/// Estoque de um produto: saldo, lotes, extrato e os botões de entrada,
/// avaria e ajuste de inventário.
class EstoqueDoProduto extends StatefulWidget {
  const EstoqueDoProduto({super.key, required this.api, required this.saldo, required this.podeAjustar});

  final ApiCliente api;
  final SaldoDeEstoque saldo;
  /// Gerente e Admin lançam entrada, avaria e ajuste; o Operador só consulta.
  final bool podeAjustar;

  static Future<void> abrir(BuildContext context, ApiCliente api, SaldoDeEstoque saldo, {required bool podeAjustar}) =>
      showDialog<void>(
        context: context,
        builder: (_) => EstoqueDoProduto(api: api, saldo: saldo, podeAjustar: podeAjustar),
      );

  @override
  State<EstoqueDoProduto> createState() => _EstoqueDoProdutoState();
}

class _EstoqueDoProdutoState extends State<EstoqueDoProduto> {
  List<Movimentacao> _extrato = [];
  List<LoteDeEstoque> _lotes = [];
  bool _carregando = true;
  String? _erro;
  late double _saldo = widget.saldo.saldo;

  SaldoDeEstoque get _s => widget.saldo;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    try {
      final (extrato, lotes) =
          await (widget.api.extratoDoEstoque(_s.produtoId), widget.api.lotesDoEstoque(_s.produtoId)).wait;
      if (!mounted) return;
      setState(() {
        _extrato = extrato;
        _lotes = lotes;
        _saldo = extrato.isEmpty ? 0 : extrato.first.saldoDepois;
        _erro = null;
      });
    } on Object {
      if (mounted) setState(() => _erro = 'Não deu para carregar o extrato.');
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _movimentar(String tipo) async {
    final feito = await showDialog<bool>(
      context: context,
      builder: (_) => _Movimentar(
        api: widget.api,
        tipo: tipo,
        saldo: _s,
        saldoAtual: _saldo,
        lotes: _lotes.where((l) => l.saldo > 0).toList(),
      ),
    );
    if (feito == true) _carregar();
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
        width: tamanho.width < 1060 ? tamanho.width - 48 : 1000,
        height: tamanho.height < 788 ? tamanho.height - 48 : 740,
        child: Painel(
          padding: const EdgeInsets.fromLTRB(26, 16, 16, 18),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(codigoInterno(_s.codigo),
                        style: TextStyle(color: Paleta.destaque, fontWeight: FontWeight.w800, fontSize: 18)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(_s.nome,
                          overflow: TextOverflow.ellipsis,
                          style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    ),
                    IconButton(
                      tooltip: 'Fechar',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('${quantidade(_saldo)} ${_s.unidade.api}',
                        key: const Key('saldoAtual'),
                        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                    const SizedBox(width: 10),
                    Text('em estoque · mínimo ${quantidade(_s.estoqueMinimo)}',
                        style: TextStyle(color: cores.textoSuave)),
                    // O Operador só consulta: os lançamentos são de Gerente e Admin.
                    if (widget.podeAjustar) ...[
                    const SizedBox(width: 24),
                    FilledButton.icon(
                      key: const Key('botaoEntrada'),
                      onPressed: () => _movimentar('entrada'),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Entrada'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      key: const Key('botaoAvaria'),
                      onPressed: _saldo > 0 ? () => _movimentar('avaria') : null,
                      icon: const Icon(Icons.broken_image_outlined, size: 18),
                      label: const Text('Avaria'),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'Contou a prateleira? Acerte o saldo.',
                      child: OutlinedButton.icon(
                        key: const Key('botaoAjuste'),
                        onPressed: () => _movimentar('ajuste'),
                        icon: const Icon(Icons.fact_check_outlined, size: 18),
                        label: const Text('Ajuste (inventário)'),
                      ),
                    ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: _carregando
                      ? Center(child: CircularProgressIndicator(color: Paleta.destaque))
                      : _erro != null
                          ? Center(child: Text(_erro!, style: TextStyle(color: tema.colorScheme.error)))
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(flex: 3, child: _Extrato(extrato: _extrato, unidade: _s.unidade)),
                                const SizedBox(width: 14),
                                Expanded(flex: 2, child: _Lotes(lotes: _lotes, unidade: _s.unidade)),
                              ],
                            ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto, this.icone);
  final String texto;
  final IconData icone;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          Icon(icone, size: 18, color: Paleta.destaque),
          const SizedBox(width: 6),
          Text(texto, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
        ]),
      );
}

class _Extrato extends StatelessWidget {
  const _Extrato({required this.extrato, required this.unidade});

  final List<Movimentacao> extrato;
  final Unidade unidade;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    const numeros = [FontFeature.tabularFigures()];
    final suave = TextStyle(color: cores.textoSuave, fontSize: 12);

    return Cartao(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Titulo('Extrato', Icons.receipt_long_outlined),
          if (extrato.isEmpty)
            Expanded(child: Center(child: Text('Nenhuma movimentação ainda.', style: suave)))
          else
            Expanded(
              child: ListView.separated(
                itemCount: extrato.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final m = extrato[i];
                  final entra = m.quantidade > 0;
                  final h = m.ocorridoEm;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(entra ? Icons.south_west : Icons.north_east,
                            size: 18, color: entra ? Paleta.destaque : tema.colorScheme.error),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(m.tipo.rotulo, style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(
                                [
                                  dataHoraBr(h),
                                  ?m.usuario,
                                  if (m.lote != null) 'lote ${m.lote}',
                                  if (m.custoUnitario != null) 'custo ${dinheiro(m.custoUnitario!)}',
                                ].join(' · '),
                                style: suave,
                              ),
                              if (m.motivo != null) Text(m.motivo!, style: suave.copyWith(fontStyle: FontStyle.italic)),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('${entra ? '+' : ''}${quantidade(m.quantidade)}',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: numeros,
                                    color: entra ? Paleta.destaque : tema.colorScheme.error)),
                            Text('saldo ${quantidade(m.saldoDepois)} ${unidade.api}',
                                style: suave.copyWith(fontFeatures: numeros)),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _Lotes extends StatelessWidget {
  const _Lotes({required this.lotes, required this.unidade});

  final List<LoteDeEstoque> lotes;
  final Unidade unidade;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final suave = TextStyle(color: cores.textoSuave, fontSize: 12);

    return Cartao(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Titulo('Lotes e validade', Icons.event_outlined),
          if (lotes.isEmpty)
            Expanded(child: Center(child: Text('Sem lotes. Informe na entrada se tiver validade.', style: suave)))
          else
            Expanded(
              child: ListView(
                children: [
                  for (final l in lotes)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(l.codigo == null ? 'Sem código' : 'Lote ${l.codigo}',
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text(
                                  l.validade == null
                                      ? 'Sem validade'
                                      : 'Vence ${dataBr(l.validade!)}'
                                          '${l.diasParaVencer! < 0 ? ' · vencido' : ' · em ${l.diasParaVencer} dias'}',
                                  style: suave.copyWith(
                                    color: (l.diasParaVencer ?? 999) <= 7 && l.saldo > 0 ? tema.colorScheme.error : null,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text('${quantidade(l.saldo)} ${unidade.api}',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800, color: l.saldo > 0 ? null : cores.textoSuave)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Formulário de entrada, avaria ou ajuste.
class _Movimentar extends StatefulWidget {
  const _Movimentar({
    required this.api,
    required this.tipo,
    required this.saldo,
    required this.saldoAtual,
    required this.lotes,
  });

  final ApiCliente api;
  final String tipo;
  final SaldoDeEstoque saldo;
  final double saldoAtual;
  final List<LoteDeEstoque> lotes;

  @override
  State<_Movimentar> createState() => _MovimentarState();
}

class _MovimentarState extends State<_Movimentar> {
  final _quantidade = TextEditingController();
  late final _custo = TextEditingController(
      text: widget.saldo.precoCusto > 0 ? numeroBr(widget.saldo.precoCusto, fixo: true) : '');
  final _lote = TextEditingController();
  final _motivo = TextEditingController();
  DateTime? _validade;
  String? _loteId;
  bool _atualizarCusto = true;
  bool _salvando = false;
  String? _erro;

  @override
  void dispose() {
    for (final c in [_quantidade, _custo, _lote, _motivo]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _titulo => switch (widget.tipo) {
        'entrada' => 'Entrada no estoque',
        'avaria' => 'Avaria (perda)',
        _ => 'Ajuste de inventário',
      };

  Future<void> _escolherValidade() async {
    final hoje = DateTime.now();
    final data = await showDatePicker(
      context: context,
      initialDate: _validade ?? hoje.add(const Duration(days: 30)),
      firstDate: hoje.subtract(const Duration(days: 365)),
      lastDate: hoje.add(const Duration(days: 365 * 5)),
    );
    if (data != null) setState(() => _validade = data);
  }

  Future<void> _salvar() async {
    final qtd = lerNumeroBr(_quantidade.text);
    if (qtd == null) {
      setState(() => _erro = 'Informe a quantidade.');
      return;
    }
    final dados = switch (widget.tipo) {
      'entrada' => {
          'quantidade': qtd,
          'custoUnitario': lerNumeroBr(_custo.text),
          'atualizarCusto': _atualizarCusto,
          'loteCodigo': _lote.text.trim().isEmpty ? null : _lote.text.trim(),
          'validade': _validade == null ? null : dataIso(_validade!),
          'motivo': _motivo.text.trim().isEmpty ? null : _motivo.text.trim(),
        },
      'avaria' => {'quantidade': qtd, 'motivo': _motivo.text.trim(), 'loteId': _loteId},
      _ => {'saldoContado': qtd, 'motivo': _motivo.text.trim()},
    };
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      await widget.api.movimentarEstoque(widget.saldo.produtoId, widget.tipo, dados);
      if (mounted) Navigator.of(context).pop(true);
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
    final un = widget.saldo.unidade.api;
    final contado = lerNumeroBr(_quantidade.text);

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: SizedBox(
        width: 480,
        child: Painel(
          padding: const EdgeInsets.fromLTRB(26, 16, 16, 20),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(_titulo, style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  ),
                  IconButton(
                    tooltip: 'Fechar',
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close),
                  ),
                ]),
                Text('${widget.saldo.nome} · saldo atual ${quantidade(widget.saldoAtual)} $un',
                    style: TextStyle(color: cores.textoSuave)),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        key: const Key('quantidadeMov'),
                        controller: _quantidade,
                        autofocus: true,
                        onChanged: (_) => setState(() {}),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: widget.tipo == 'ajuste' ? 'Quanto você contou na prateleira' : 'Quantidade',
                          suffixText: un,
                          helperText: widget.tipo == 'ajuste' && contado != null
                              ? 'Diferença: ${contado - widget.saldoAtual >= 0 ? '+' : ''}${quantidade(contado - widget.saldoAtual)} $un'
                              : null,
                        ),
                      ),
                      if (widget.tipo == 'entrada') ...[
                        const SizedBox(height: 12),
                        TextField(
                          key: const Key('custoMov'),
                          controller: _custo,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Custo de cada um', prefixText: 'R\$ '),
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: _atualizarCusto,
                          onChanged: (v) => setState(() => _atualizarCusto = v ?? false),
                          title: const Text('Atualizar o custo do produto com este valor'),
                        ),
                        Row(children: [
                          Expanded(
                            child: TextField(
                              controller: _lote,
                              decoration: const InputDecoration(labelText: 'Lote (opcional)'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const Key('validadeMov'),
                              onPressed: _escolherValidade,
                              icon: const Icon(Icons.event, size: 18),
                              label: Text(_validade == null ? 'Validade (opcional)' : 'Vence ${dataBr(_validade!)}'),
                            ),
                          ),
                        ]),
                      ],
                      if (widget.tipo == 'avaria' && widget.lotes.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          initialValue: _loteId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'De qual lote (opcional)'),
                          items: [
                            const DropdownMenuItem(value: null, child: Text('Sem lote')),
                            for (final l in widget.lotes)
                              DropdownMenuItem(value: l.id, child: Text('${l.descricao} · ${quantidade(l.saldo)} $un')),
                          ],
                          onChanged: (v) => setState(() => _loteId = v),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('motivoMov'),
                        controller: _motivo,
                        decoration: InputDecoration(
                          labelText: widget.tipo == 'entrada' ? 'Observação (opcional)' : 'Motivo',
                          hintText: switch (widget.tipo) {
                            'avaria' => 'ex.: venceu, embalagem estufada, quebrou',
                            'ajuste' => 'ex.: inventário do mês',
                            _ => 'ex.: compra no atacado sem nota',
                          },
                        ),
                      ),
                      if (_erro != null) ...[
                        const SizedBox(height: 10),
                        Text(_erro!, key: const Key('erroMov'), style: TextStyle(color: tema.colorScheme.error)),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        key: const Key('salvarMov'),
                        onPressed: _salvando ? null : _salvar,
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                        child: const Text('Confirmar'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
