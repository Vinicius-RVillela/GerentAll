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
import 'devolucoes.dart';
import 'importar_nota.dart';

/// Abre o seletor de arquivos e devolve o texto do XML (ou null se cancelou).
typedef EscolherXml = Future<String?> Function();

Future<String?> _escolherXmlNoComputador() async {
  final arquivo = await openFile(acceptedTypeGroups: [
    const XTypeGroup(label: 'NF-e (XML)', extensions: ['xml', 'XML']),
  ]);
  return arquivo?.readAsString();
}

/// Notas fiscais de compra: importar o XML, ver as importadas e dar
/// entrada nas que ainda aguardam a mercadoria.
class NotasTela extends StatefulWidget {
  const NotasTela({super.key, required this.api, this.aoSessaoExpirar, this.escolherXml = _escolherXmlNoComputador});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  /// Nos testes, entra um XML pronto no lugar do seletor de arquivos.
  final EscolherXml escolherXml;

  @override
  State<NotasTela> createState() => _NotasTelaState();
}

class _NotasTelaState extends State<NotasTela> {
  StatusDaNota? _status;
  List<Nota> _notas = [];
  bool _carregando = true;
  bool _lendoXml = false;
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
      final lista = await widget.api.listarNotas(status: _status);
      if (mounted) {
        setState(() {
          _notas = lista;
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

  Future<void> _importar() async {
    setState(() {
      _mensagem = null;
      _lendoXml = true;
    });
    String? xml;
    PreviaDaNota? previa;
    try {
      xml = await widget.escolherXml();
      if (xml != null) previa = await widget.api.previaDaNota(xml);
    } on ApiException catch (e) {
      if (mounted) setState(() => _mensagem = e.mensagem);
    } finally {
      // O indicador para antes de abrir a prévia, que pode ficar aberta um tempo.
      if (mounted) setState(() => _lendoXml = false);
    }
    if (xml == null || previa == null || !mounted) return;
    if (await ImportarNota.abrir(context, widget.api, xml, previa)) {
      setState(() => _mensagem = 'Nota ${previa!.numero} importada.');
      _carregar();
    }
  }

  /// Abre a conferência: o que chegou entra no estoque; o que faltou vira devolução.
  Future<void> _receber(Nota n) async {
    final Nota completa;
    try {
      completa = await widget.api.buscarNota(n.id);
    } on ApiException catch (e) {
      if (mounted) setState(() => _mensagem = e.mensagem);
      return;
    }
    if (!mounted) return;
    final recebida = await ReceberNotaDialogo.abrir(context, widget.api, completa);
    if (recebida == null || !mounted) return;
    final devolucao = recebida.devolucoes.firstOrNull;
    setState(() => _mensagem = devolucao == null
        ? 'Entrada da nota ${n.numero} feita no estoque.'
        : 'Entrada da nota ${n.numero} feita. Faltou mercadoria: devolução de ${dinheiro(devolucao.valorTotal)} '
            '(${dinheiro(devolucao.valorAbatido)} abatidos da conta).');
    _carregar();
  }

  Future<void> _devolucoes() => DevolucoesDialogo.abrir(context, widget.api);

  Future<void> _detalhe(Nota n) async {
    final completa = await widget.api.buscarNota(n.id);
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (_) => _DetalheDaNota(nota: completa));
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
              Text('Notas de entrada', style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              const Spacer(),
              OutlinedButton.icon(
                key: const Key('abrirDevolucoes'),
                onPressed: _devolucoes,
                icon: const Icon(Icons.assignment_return_outlined, size: 18),
                label: const Text('Devoluções'),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                key: const Key('importarXml'),
                onPressed: _lendoXml ? null : _importar,
                icon: _lendoXml
                    ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.upload_file, size: 18),
                label: const Text('Importar XML da NF-e'),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text('Compras: o XML cadastra o fornecedor, liga os produtos e dá entrada no estoque',
              style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave)),
          const SizedBox(height: 16),
          Row(
            children: [
              SegmentedButton<StatusDaNota?>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: null, label: Text('Todas')),
                  ButtonSegment(value: StatusDaNota.importada, label: Text('Aguardando mercadoria')),
                  ButtonSegment(value: StatusDaNota.recebida, label: Text('Recebidas')),
                ],
                selected: {_status},
                onSelectionChanged: (s) {
                  setState(() => _status = s.first);
                  _carregar();
                },
              ),
              const SizedBox(width: 16),
              if (_mensagem != null)
                Expanded(
                  child: Text(_mensagem!,
                      key: const Key('mensagemNotas'),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Paleta.laranja, fontWeight: FontWeight.w700)),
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
    if (_carregando && _notas.isEmpty) {
      return const Center(child: CircularProgressIndicator(color: Paleta.laranja));
    }
    if (_erro != null) return Center(child: Text(_erro!, style: TextStyle(color: tema.colorScheme.error)));
    if (_notas.isEmpty) {
      return Center(
        child: Text('Nenhuma nota ainda. Clique em "Importar XML da NF-e".', style: TextStyle(color: cores.textoSuave)),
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
                cab('Número', 90),
                cab('Fornecedor', null),
                cab('Emissão', 100),
                cab('Itens', 60, direita: true),
                cab('Valor', 120, direita: true),
                const SizedBox(width: 24),
                cab('Situação', 260),
              ]),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                itemCount: _notas.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final n = _notas[i];
                  final aguardando = n.status == StatusDaNota.importada || n.status == StatusDaNota.emTransito;
                  return InkWell(
                    onTap: () => _detalhe(n),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 90,
                            child: Text('${n.numero}',
                                style: const TextStyle(color: Paleta.laranja, fontWeight: FontWeight.w800)),
                          ),
                          Expanded(
                            child: Text(
                              n.fornecedorNome == null ? '—' : '#${n.fornecedorCodigo} · ${n.fornecedorNome}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          SizedBox(width: 100, child: Text(dataBr(n.emissao), style: TextStyle(color: cores.textoSuave))),
                          SizedBox(width: 60, child: Text('${n.quantidadeDeItens}', textAlign: TextAlign.right)),
                          SizedBox(
                            width: 120,
                            child: Text(dinheiro(n.valorTotal),
                                textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          const SizedBox(width: 24),
                          SizedBox(
                            width: 260,
                            child: aguardando
                                ? Row(children: [
                                    Flexible(
                                      child: Text('Aguardando',
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(color: Paleta.laranja.withValues(alpha: .9))),
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton(
                                      key: Key('receber-${n.numero}'),
                                      onPressed: () => _receber(n),
                                      child: const Text('Dar entrada'),
                                    ),
                                  ])
                                : Text(
                                    n.recebidaEm == null ? n.status.rotulo : 'Recebida em ${dataBr(n.recebidaEm!.toLocal())}',
                                    style: TextStyle(color: cores.textoSuave),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetalheDaNota extends StatelessWidget {
  const _DetalheDaNota({required this.nota});
  final Nota nota;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final suave = TextStyle(color: cores.textoSuave, fontSize: 12);
    return AlertDialog(
      title: Text('Nota ${nota.numero} · ${nota.fornecedorNome ?? ''}'),
      content: SizedBox(
        width: 760,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Chave ${chaveFormatada(nota.chave)}', style: suave),
            Text('Emitida em ${dataBr(nota.emissao)} · ${dinheiro(nota.valorTotal)} · ${nota.status.rotulo}', style: suave),
            for (final d in nota.devolucoes)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Devolução de ${dinheiro(d.valorTotal)} (${d.itens?.length ?? 0} itens) · ${d.status.rotulo}'
                  '${d.numeroNota == null ? '' : ' · NF-e ${d.numeroNota}'}'
                  '${d.creditoComFornecedor > 0 ? ' · crédito a receber ${dinheiro(d.creditoComFornecedor)}' : ''}',
                  key: Key('devolucaoDaNota-${d.id}'),
                  style: TextStyle(
                    color: d.status == StatusDaDevolucao.aEmitir ? Paleta.laranja : cores.textoSuave,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final i in nota.itens ?? <ItemDaNota>[])
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${i.numeroItem}. ${i.descricao}'),
                      subtitle: Text(
                        i.produtoId == null
                            ? 'Ignorado'
                            : '${quantidade(i.quantidade)} ${i.unidadeComercial ?? ''} × ${numeroBr(i.fator, casas: 4)} '
                                '= ${quantidade(i.quantidadeNaLoja)} ${i.produtoUnidade?.api ?? ''} · '
                                '${codigoInterno(i.produtoCodigo ?? 0)} ${i.produtoNome ?? ''}'
                                '${i.custoUnitarioLoja == null ? '' : ' · ${dinheiro(i.custoUnitarioLoja!)} cada'}',
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Fechar'))],
    );
  }
}
