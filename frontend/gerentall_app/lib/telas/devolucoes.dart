import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/contas.dart';
import '../modelos/estoque.dart';
import '../modelos/fiscal.dart';
import '../modelos/nota.dart';
import '../modelos/produto.dart';
import '../tema.dart';
import '../widgets/fundo.dart';

/// Algarismos da mesma largura: os valores ficam alinhados na coluna.
const _numeros = [FontFeature.tabularFigures()];

/// Grava o documento num arquivo escolhido pela pessoa. Devolve false se cancelou.
typedef SalvarDocumento = Future<bool> Function(String nomeSugerido, String html);

Future<bool> salvarNoComputador(String nomeSugerido, String html) async {
  final local = await getSaveLocation(
    suggestedName: nomeSugerido,
    acceptedTypeGroups: [
      const XTypeGroup(label: 'Página para imprimir (HTML)', extensions: ['html']),
    ],
  );
  if (local == null) return false;
  var caminho = local.path;
  if (!caminho.toLowerCase().endsWith('.html')) caminho = '$caminho.html';
  await File(caminho).writeAsString(html, flush: true);
  return true;
}

/// Quantidade digitada: "1.500" é mil e quinhentos (contagem, pedido), não 1,5.
/// Ponto seguido de grupos de 3 dígitos, sem vírgula, é separador de milhar.
double? lerContagem(String texto) {
  final t = texto.trim();
  if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(t)) return double.parse(t.replaceAll('.', ''));
  return lerNumeroBr(t);
}

/// O que mandar para quem emite a NF-e de devolução (o emissor da loja ou o
/// contador): a nota de compra, os itens e os valores. Abre no navegador e
/// imprime. Todo texto vem escapado: a descrição dos itens vem do XML do fornecedor.
String documentoDaDevolucao(Devolucao d) {
  const esc = HtmlEscape();
  String e(Object? v) => esc.convert('${v ?? ''}');
  final linhas = StringBuffer();
  for (final i in d.itens ?? const <ItemDaDevolucao>[]) {
    linhas.write(
      '<tr><td>${i.numeroItem}</td><td>${e(i.codigoFornecedor)}</td><td>${e(i.descricao)}</td>'
      '<td>${e(i.gtin ?? '')}</td><td class="n">${e(numeroBr(i.quantidade, casas: 4))} ${e(i.unidadeComercial ?? '')}</td>'
      '<td class="n">${e(quantidade(i.quantidadeNaLoja))}</td><td class="n">${e(dinheiro(i.valorUnitario))}</td>'
      '<td class="n">${e(dinheiro(i.valorTotal))}</td></tr>',
    );
  }
  return '''<!DOCTYPE html>
<html lang="pt-BR"><head><meta charset="utf-8">
<title>Devolução – NF-e ${e(d.notaNumero)}</title>
<style>
body{font-family:system-ui,sans-serif;margin:32px;color:#111}
h1{font-size:20px;margin:0 0 4px}
p{margin:2px 0}
table{border-collapse:collapse;width:100%;margin-top:18px;font-size:13px}
th,td{border:1px solid #bbb;padding:6px 8px;text-align:left;vertical-align:top}
th{background:#f2f2f2}
.n{text-align:right;white-space:nowrap}
.total{margin-top:14px;font-size:15px;font-weight:700}
.aviso{margin-top:22px;font-size:12px;color:#555}
</style></head><body>
<h1>Devolução de mercadoria ao fornecedor</h1>
<p><b>Fornecedor:</b> ${e(d.fornecedor)} – ${e(d.fornecedorDocumento)}</p>
<p><b>NF-e de compra:</b> nº ${e(d.notaNumero)}, série ${e(d.notaSerie)}, emitida em ${e(dataBr(d.notaEmissao))}</p>
<p><b>Chave de acesso (referenciar na devolução):</b> ${e(chaveFormatada(d.notaChave))}</p>
<p><b>Motivo:</b> ${e(d.motivo)}</p>
<p><b>Situação:</b> ${e(d.status.rotulo)}${d.numeroNota == null ? '' : ' – NF-e de devolução nº ${e(d.numeroNota)}'}</p>
<table><thead><tr><th>Item</th><th>Código</th><th>Descrição</th><th>GTIN</th><th class="n">Qtd. (fornecedor)</th>
<th class="n">Qtd. (loja)</th><th class="n">Valor unit.</th><th class="n">Total</th></tr></thead>
<tbody>$linhas</tbody></table>
<p class="total">Total da devolução: ${e(dinheiro(d.valorTotal))}</p>
<p>Abatido das contas da nota: ${e(dinheiro(d.valorAbatido))}${d.creditoComFornecedor > 0 ? ' · crédito a receber do fornecedor: ${e(dinheiro(d.creditoComFornecedor))}' : ''}</p>
<p class="aviso">Valores pelo custo da nota de compra (com impostos e frete rateados). A NF-e de devolução
(CFOP 5.202/6.202 ou 5.411/6.411 com ST) é emitida no emissor da loja ou pelo contador, referenciando a chave acima.
Gerado pelo GerentAll em ${e(dataHoraBr(DateTime.now()))}.</p>
</body></html>
''';
}

/// As devoluções ao fornecedor (o que faltou no recebimento das notas).
class DevolucoesDialogo extends StatefulWidget {
  const DevolucoesDialogo({super.key, required this.api, this.salvar = salvarNoComputador});
  final ApiCliente api;
  final SalvarDocumento salvar;

  static Future<void> abrir(BuildContext context, ApiCliente api, {SalvarDocumento salvar = salvarNoComputador}) =>
      showDialog<void>(
        context: context,
        builder: (_) => DevolucoesDialogo(api: api, salvar: salvar),
      );

  @override
  State<DevolucoesDialogo> createState() => _DevolucoesDialogoState();
}

class _DevolucoesDialogoState extends State<DevolucoesDialogo> {
  StatusDaDevolucao? _status = StatusDaDevolucao.aEmitir;
  List<Devolucao> _lista = [];
  bool _carregando = true;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() => _carregando = true);
    try {
      final lista = await widget.api.listarDevolucoes(status: _status);
      if (mounted) {
        setState(() {
          _lista = lista;
          _erro = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _abrir(Devolucao d) async {
    if (await DetalheDaDevolucao.abrir(context, widget.api, d.id, salvar: widget.salvar) && mounted) _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final tamanho = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: SizedBox(
        width: 860,
        height: tamanho.height < 720 ? tamanho.height - 40 : 680,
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
                        'Devoluções ao fornecedor',
                        style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Fechar',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Text(
                  'O que veio na nota e não chegou. Já abate as contas da nota; falta emitir a NF-e de devolução.',
                  style: TextStyle(color: cores.textoSuave),
                ),
                const SizedBox(height: 12),
                SegmentedButton<StatusDaDevolucao?>(
                  showSelectedIcon: false,
                  segments: [
                    for (final s in StatusDaDevolucao.values) ButtonSegment(value: s, label: Text(s.rotulo)),
                    const ButtonSegment(value: null, label: Text('Todas')),
                  ],
                  selected: {_status},
                  onSelectionChanged: (s) {
                    setState(() => _status = s.first);
                    _carregar();
                  },
                ),
                const SizedBox(height: 12),
                Expanded(child: _corpo(cores, tema)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _corpo(CoresGerentAll cores, ThemeData tema) {
    if (_carregando && _lista.isEmpty) return const Center(child: CircularProgressIndicator(color: Paleta.laranja));
    if (_erro != null) {
      return Center(
        child: Text(_erro!, style: TextStyle(color: tema.colorScheme.error)),
      );
    }
    if (_lista.isEmpty) {
      return Center(
        child: Text('Nenhuma devolução aqui.', style: TextStyle(color: cores.textoSuave)),
      );
    }
    return Cartao(
      // O ListTile pinta o toque no Material mais próximo: sem este, o fundo do cartão esconde.
      child: Material(
        type: MaterialType.transparency,
        child: ListView.separated(
          itemCount: _lista.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final d = _lista[i];
            return ListTile(
              key: Key('devolucao-${d.id}'),
              onTap: () => _abrir(d),
              leading: const Icon(Icons.assignment_return_outlined, color: Paleta.laranja),
              title: Text('NF-e ${d.notaNumero} · ${d.fornecedor}', overflow: TextOverflow.ellipsis),
              subtitle: Text('${dataBr(d.criadaEm)} · ${d.motivo}', overflow: TextOverflow.ellipsis),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    dinheiro(d.valorTotal),
                    style: const TextStyle(fontWeight: FontWeight.w800, fontFeatures: _numeros),
                  ),
                  Text(
                    d.status == StatusDaDevolucao.emitida ? 'NF-e ${d.numeroNota}' : d.status.rotulo,
                    style: TextStyle(
                      fontSize: 12,
                      color: d.status == StatusDaDevolucao.aEmitir ? Paleta.laranja : cores.textoSuave,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Uma devolução: itens, documento para imprimir, registrar a NF-e emitida, cancelar.
class DetalheDaDevolucao extends StatefulWidget {
  const DetalheDaDevolucao({super.key, required this.api, required this.devolucao, required this.salvar});
  final ApiCliente api;
  final Devolucao devolucao;
  final SalvarDocumento salvar;

  /// Devolve true se mudou (emitida ou cancelada).
  static Future<bool> abrir(
    BuildContext context,
    ApiCliente api,
    String id, {
    SalvarDocumento salvar = salvarNoComputador,
  }) async {
    final Devolucao d;
    try {
      d = await api.buscarDevolucao(id);
    } on ApiException catch (e) {
      if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(e.mensagem)));
      return false;
    }
    if (!context.mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (_) => DetalheDaDevolucao(api: api, devolucao: d, salvar: salvar),
        ) ??
        false;
  }

  @override
  State<DetalheDaDevolucao> createState() => _DetalheDaDevolucaoState();
}

class _DetalheDaDevolucaoState extends State<DetalheDaDevolucao> {
  late Devolucao _d = widget.devolucao;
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
    } on FileSystemException catch (e) {
      if (mounted) setState(() => _erro = 'Não foi possível gravar o arquivo: ${e.osError?.message ?? e.message}');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _salvarDocumento() => _rodar(() async {
    if (await widget.salvar('devolucao-nfe-${_d.notaNumero}.html', documentoDaDevolucao(_d)) && mounted) {
      setState(() => _aviso = 'Documento salvo. Abra no navegador para imprimir ou mandar ao contador.');
    }
  });

  Future<void> _registrar() async {
    final dados = await showDialog<({int numero, String? chave})>(
      context: context,
      builder: (_) => const _RegistrarEmissao(),
    );
    if (dados == null) return;
    await _rodar(() async {
      final d = await widget.api.registrarEmissaoDaDevolucao(_d.id, dados.numero, chave: dados.chave);
      if (mounted) {
        setState(() {
          _d = d;
          _mudou = true;
          _aviso = 'NF-e de devolução ${d.numeroNota} registrada.';
        });
      }
    });
  }

  Future<void> _cancelar() async {
    final sim =
        await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Cancelar a devolução?'),
            content: Text(
              'Use quando a mercadoria apareceu. O abatimento de ${dinheiro(_d.valorAbatido)} sai das '
              'contas da nota, que voltam a ter o valor cheio. O estoque não muda: dê entrada no que chegou.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Voltar')),
              FilledButton(
                key: const Key('confirmarCancelarDevolucao'),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Cancelar devolução'),
              ),
            ],
          ),
        ) ??
        false;
    if (!sim) return;
    await _rodar(() async {
      final d = await widget.api.cancelarDevolucao(_d.id);
      if (mounted) {
        setState(() {
          _d = d;
          _mudou = true;
          _aviso = 'Devolução cancelada.';
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final suave = TextStyle(color: cores.textoSuave, fontSize: 12.5);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (saiu, _) {
        if (!saiu) Navigator.of(context).pop(_mudou);
      },
      child: Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: SizedBox(
          width: 760,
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
                          'Devolução · NF-e ${_d.notaNumero}',
                          style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Fechar',
                        onPressed: () => Navigator.of(context).pop(_mudou),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  Text('${_d.fornecedor} · ${_d.fornecedorDocumento}', style: suave),
                  Text('Chave da nota de compra ${chaveFormatada(_d.notaChave)}', style: suave),
                  Text('Motivo: ${_d.motivo}', style: suave),
                  const SizedBox(height: 10),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final i in _d.itens ?? const <ItemDaDevolucao>[])
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${i.numeroItem}. ${i.descricao}'),
                            subtitle: Text(
                              '${numeroBr(i.quantidade, casas: 4)} ${i.unidadeComercial ?? ''} '
                              '(${quantidade(i.quantidadeNaLoja)} na loja) × ${dinheiro(i.valorUnitario)}',
                            ),
                            trailing: Text(
                              dinheiro(i.valorTotal),
                              style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: _numeros),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Divider(),
                  Wrap(
                    spacing: 24,
                    runSpacing: 6,
                    children: [
                      Text('Total ${dinheiro(_d.valorTotal)}', style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text('Abatido das contas ${dinheiro(_d.valorAbatido)}'),
                      if (_d.creditoComFornecedor > 0)
                        Text(
                          'Crédito a receber ${dinheiro(_d.creditoComFornecedor)}',
                          style: const TextStyle(color: Paleta.laranja, fontWeight: FontWeight.w700),
                        ),
                      Text(
                        _d.status == StatusDaDevolucao.emitida
                            ? 'NF-e de devolução ${_d.numeroNota}${_d.emitidaEm == null ? '' : ' · ${dataBr(_d.emitidaEm!)}'}'
                            : _d.status.rotulo,
                        key: const Key('statusDevolucao'),
                        style: TextStyle(
                          color: _d.status == StatusDaDevolucao.aEmitir ? Paleta.laranja : cores.textoSuave,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  if (_aviso != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          _aviso!,
                          key: const Key('avisoDevolucao'),
                          style: const TextStyle(color: Paleta.laranja),
                        ),
                      ),
                    ),
                  if (_erro != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          _erro!,
                          key: const Key('erroDevolucao'),
                          style: TextStyle(color: tema.colorScheme.error),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  // Quebra em linhas quando a janela é estreita.
                  OverflowBar(
                    alignment: MainAxisAlignment.end,
                    overflowAlignment: OverflowBarAlignment.end,
                    spacing: 10,
                    overflowSpacing: 8,
                    children: [
                      if (_d.status == StatusDaDevolucao.aEmitir)
                        TextButton(
                          key: const Key('cancelarDevolucao'),
                          onPressed: _ocupado ? null : _cancelar,
                          child: Text('Cancelar devolução', style: TextStyle(color: tema.colorScheme.error)),
                        ),
                      OutlinedButton.icon(
                        key: const Key('salvarDocumento'),
                        onPressed: _ocupado ? null : _salvarDocumento,
                        icon: const Icon(Icons.print_outlined, size: 18),
                        label: const Text('Documento para imprimir'),
                      ),
                      if (_d.status == StatusDaDevolucao.aEmitir)
                        FilledButton(
                          key: const Key('registrarEmissao'),
                          onPressed: _ocupado ? null : _registrar,
                          child: const Text('Registrar NF-e emitida'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Número (e chave, se tiver) da NF-e de devolução emitida fora do sistema.
class _RegistrarEmissao extends StatefulWidget {
  const _RegistrarEmissao();

  @override
  State<_RegistrarEmissao> createState() => _RegistrarEmissaoState();
}

class _RegistrarEmissaoState extends State<_RegistrarEmissao> {
  final _numero = TextEditingController();
  final _chave = TextEditingController();
  String? _erro;

  @override
  void dispose() {
    _numero.dispose();
    _chave.dispose();
    super.dispose();
  }

  void _ok() {
    final numero = int.tryParse(_numero.text.trim());
    final chave = _chave.text.replaceAll(RegExp(r'\D'), '');
    if (numero == null || numero <= 0) {
      setState(() => _erro = 'Informe o número da NF-e de devolução.');
      return;
    }
    if (chave.isNotEmpty && chave.length != 44) {
      setState(() => _erro = 'A chave de acesso tem 44 dígitos (ou deixe vazio).');
      return;
    }
    Navigator.of(context).pop((numero: numero, chave: chave.isEmpty ? null : chave));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('NF-e de devolução emitida'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('numeroDevolucao'),
            controller: _numero,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Número da nota'),
          ),
          TextField(
            key: const Key('chaveDevolucao'),
            controller: _chave,
            decoration: const InputDecoration(labelText: 'Chave de acesso (opcional)'),
          ),
          if (_erro != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(_erro!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Voltar')),
      FilledButton(key: const Key('confirmarEmissao'), onPressed: _ok, child: const Text('Registrar')),
    ],
  );
}

/// Recebimento da nota com o que foi contado. Começa com a quantidade da
/// nota em cada item; o que faltar dos itens ligados a produtos vira devolução.
class ReceberNotaDialogo extends StatefulWidget {
  const ReceberNotaDialogo({super.key, required this.api, required this.nota});
  final ApiCliente api;

  /// Com os itens (buscarNota).
  final Nota nota;

  /// Devolve a nota recebida (com a devolução, se faltou algo) ou null se cancelou.
  static Future<Nota?> abrir(BuildContext context, ApiCliente api, Nota nota) => showDialog<Nota>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ReceberNotaDialogo(api: api, nota: nota),
  );

  @override
  State<ReceberNotaDialogo> createState() => _ReceberNotaDialogoState();
}

class _ReceberNotaDialogoState extends State<ReceberNotaDialogo> {
  late final List<ItemDaNota> _itens = (widget.nota.itens ?? const <ItemDaNota>[])
      .where((i) => i.produtoId != null)
      .toList();
  late final Map<int, TextEditingController> _contados = {
    for (final i in _itens) i.numeroItem: TextEditingController(text: numeroBr(i.quantidadeNaLoja, casas: 3)),
  };
  final _motivo = TextEditingController();
  bool _enviando = false;
  String? _erro;

  @override
  void dispose() {
    for (final c in [..._contados.values, _motivo]) {
      c.dispose();
    }
    super.dispose();
  }

  /// O que falta de cada item (na unidade da loja); null se o número não é válido.
  double? _falta(ItemDaNota i) {
    final contado = lerContagem(_contados[i.numeroItem]!.text);
    if (contado == null || contado < 0) return null;
    final falta = i.quantidadeNaLoja - contado;
    return falta > 0.0005 ? falta : 0;
  }

  double get _valorDaFalta => _itens.fold(0, (soma, i) => soma + (_falta(i) ?? 0) * (i.custoUnitarioLoja ?? 0));

  bool get _faltouAlgo => _itens.any((i) => (_falta(i) ?? 0) > 0);

  Future<void> _confirmar() async {
    if (_itens.any((i) => _falta(i) == null)) {
      setState(() => _erro = 'Confira as quantidades: só números, zero ou mais.');
      return;
    }
    setState(() {
      _enviando = true;
      _erro = null;
    });
    try {
      final recebida = _faltouAlgo
          ? await widget.api.receberNotaContada(widget.nota.id, {
              for (final i in _itens) i.numeroItem: lerContagem(_contados[i.numeroItem]!.text)!,
            }, motivo: _motivo.text)
          // Chegou tudo: o recebimento de sempre.
          : await widget.api.receberNota(widget.nota.id);
      if (mounted) Navigator.of(context).pop(recebida);
    } on ApiException catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    final n = widget.nota;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: SizedBox(
        width: 760,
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
                        'Dar entrada · NF-e ${n.numero}',
                        style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Fechar',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Text(
                  'Confira o que chegou. Se faltou algo, corrija a quantidade: o que faltou volta ao fornecedor '
                  'numa devolução, que já abate a conta da nota.',
                  style: TextStyle(color: cores.textoSuave),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: Cartao(
                    child: _itens.isEmpty
                        ? Text('Nenhum item ligado a produto nesta nota.', style: TextStyle(color: cores.textoSuave))
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount: _itens.length,
                            separatorBuilder: (_, _) => const Divider(height: 1),
                            itemBuilder: (_, k) {
                              final i = _itens[k];
                              final un = i.produtoUnidade?.api ?? '';
                              final falta = _falta(i);
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${i.numeroItem}. ${i.produtoNome ?? i.descricao}',
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontWeight: FontWeight.w600),
                                          ),
                                          Text(
                                            'Na nota: ${quantidade(i.quantidadeNaLoja)} $un '
                                            '(${quantidade(i.quantidade)} ${i.unidadeComercial ?? ''})',
                                            style: TextStyle(color: cores.textoSuave, fontSize: 12),
                                          ),
                                        ],
                                      ),
                                    ),
                                    SizedBox(
                                      width: 150,
                                      child: TextField(
                                        key: Key('contado-${i.numeroItem}'),
                                        controller: _contados[i.numeroItem],
                                        onChanged: (_) => setState(() {}),
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        decoration: InputDecoration(isDense: true, labelText: 'Chegou', suffixText: un),
                                      ),
                                    ),
                                    SizedBox(
                                      width: 150,
                                      child: Text(
                                        falta == null
                                            ? 'Número inválido'
                                            : falta > 0
                                            ? 'Faltou ${quantidade(falta)} $un'
                                            : '',
                                        textAlign: TextAlign.right,
                                        style: TextStyle(
                                          color: falta == null ? tema.colorScheme.error : Paleta.laranja,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ),
                if (_faltouAlgo) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Vai para a devolução: cerca de ${dinheiro(_valorDaFalta)} (o valor exato sai do custo da nota).',
                    key: const Key('resumoDaFalta'),
                    style: const TextStyle(color: Paleta.laranja, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('motivoDevolucao'),
                    controller: _motivo,
                    maxLength: 200,
                    decoration: const InputDecoration(
                      labelText: 'Motivo da devolução (opcional)',
                      hintText: 'Mercadoria da nota não entregue',
                      counterText: '',
                    ),
                  ),
                ],
                if (_erro != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _erro!,
                        key: const Key('erroRecebimento'),
                        style: TextStyle(color: tema.colorScheme.error),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    key: const Key('confirmarRecebimento'),
                    onPressed: _enviando ? null : _confirmar,
                    child: Text(
                      _enviando
                          ? 'Dando entrada…'
                          : _faltouAlgo
                          ? 'Dar entrada e gerar devolução'
                          : 'Dar entrada',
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
}
