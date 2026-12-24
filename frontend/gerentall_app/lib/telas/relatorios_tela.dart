import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/estoque.dart';
import '../modelos/fiscal.dart';
import '../modelos/produto.dart';
import '../modelos/relatorios.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import '../widgets/grafico_de_barras.dart';
import 'alerta_de_margem.dart';
import 'painel_tela.dart';
import 'relatorios_desperdicio_tela.dart';
import 'relatorios_gestao.dart';

/// Relatórios de gestão (Gerente e Admin): vendas com curva ABC, margem de
/// cada produto e o que comprar no mês. Cada aba exporta para planilha (CSV).
class RelatoriosTela extends StatelessWidget {
  const RelatoriosTela({super.key, required this.api, this.aoSessaoExpirar, this.hoje});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  /// Para os testes; normalmente é o dia de hoje.
  final DateTime? hoje;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final cores = CoresGerentAll.of(context);
    return DefaultTabController(
      length: 9,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Relatórios', style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text('Vendas, lucro e o que comprar', style: tema.textTheme.bodyMedium?.copyWith(color: cores.textoSuave)),
            const SizedBox(height: 10),
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              indicatorColor: Paleta.destaque,
              labelColor: Paleta.destaque,
              tabs: [
                Tab(key: Key('abaVendas'), text: 'Vendas e curva ABC'),
                Tab(key: Key('abaMargens'), text: 'Margens'),
                Tab(key: Key('abaCompras'), text: 'Compras do mês'),
                Tab(key: Key('abaValidade'), text: 'Validade e perdas'),
                Tab(key: Key('abaFornecedores'), text: 'Preço por fornecedor'),
                Tab(key: Key('abaResultado'), text: 'Resultado do mês'),
                Tab(key: Key('abaFluxo'), text: 'Fluxo de caixa'),
                Tab(key: Key('abaOperadores'), text: 'Operadores'),
                Tab(key: Key('abaFechamentos'), text: 'Fechamentos'),
              ],
            ),
            const SizedBox(height: 14),
            Expanded(
              child: TabBarView(children: [
                _AbaVendas(api: api, aoSessaoExpirar: aoSessaoExpirar, hoje: hoje ?? DateTime.now()),
                _AbaMargens(api: api, aoSessaoExpirar: aoSessaoExpirar),
                _AbaCompras(api: api, aoSessaoExpirar: aoSessaoExpirar),
                AbaValidadeEPerdas(api: api, aoSessaoExpirar: aoSessaoExpirar, hoje: hoje ?? DateTime.now()),
                AbaPrecoPorFornecedor(api: api, aoSessaoExpirar: aoSessaoExpirar),
                AbaResultado(api: api, aoSessaoExpirar: aoSessaoExpirar, hoje: hoje),
                AbaFluxoDeCaixa(api: api, aoSessaoExpirar: aoSessaoExpirar, hoje: hoje),
                AbaOperadores(api: api, aoSessaoExpirar: aoSessaoExpirar, hoje: hoje),
                AbaFechamentos(api: api, aoSessaoExpirar: aoSessaoExpirar, hoje: hoje),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ apoio

/// Carregamento, erro e "tentar de novo" iguais nas três abas.
mixin Carregavel<W extends StatefulWidget, T> on State<W> {
  T? dados;
  bool carregando = true;
  String? erro;

  Future<T> buscar();
  VoidCallback? get aoSessaoExpirar;

  /// O texto quando a leitura falha sem a API explicar (telas que não são relatório trocam).
  String get falhaGenerica => 'Não foi possível montar o relatório. A API está atualizada?';

  Future<void> carregar() async {
    setState(() {
      carregando = true;
      erro = null;
    });
    try {
      final d = await buscar();
      if (mounted) setState(() => dados = d);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.sessaoExpirada && aoSessaoExpirar != null) {
        aoSessaoExpirar!();
        return;
      }
      setState(() => erro = e.mensagem);
    } on Object {
      if (mounted) setState(() => erro = falhaGenerica);
    } finally {
      if (mounted) setState(() => carregando = false);
    }
  }

  Widget estado(Widget Function(T dados) pronto) {
    if (carregando && dados == null) {
      return Center(child: CircularProgressIndicator(color: Paleta.destaque));
    }
    if (erro != null || dados == null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(erro ?? 'Relatório indisponível.', textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 10),
          FilledButton(onPressed: carregar, child: const Text('Tentar de novo')),
        ]),
      );
    }
    return pronto(dados as T);
  }
}

/// Planilha em CSV no padrão do Excel brasileiro: ";" entre colunas, vírgula
/// decimal e BOM para os acentos abrirem certo. Devolve false se a pessoa desistiu.
Future<bool> exportarCsv(BuildContext context, String nomeSugerido, List<List<Object?>> linhas) async {
  final local = await getSaveLocation(
    suggestedName: nomeSugerido,
    acceptedTypeGroups: [const XTypeGroup(label: 'Planilha (CSV)', extensions: ['csv'])],
  );
  if (local == null) return false;
  String celula(Object? v) {
    final t = switch (v) {
      null => '',
      double d => d.toStringAsFixed(2).replaceAll('.', ','),
      // Texto que começa com = + - @ viraria fórmula no Excel (nome de cliente,
      // de produto...): o apóstrofo faz a planilha mostrar como texto.
      String t when t.startsWith(RegExp('[=+\\-@\t\r]')) => "'$t",
      _ => '$v',
    };
    return t.contains(RegExp('[;"\n]')) ? '"${t.replaceAll('"', '""')}"' : t;
  }

  final texto = linhas.map((l) => l.map(celula).join(';')).join('\r\n');
  var caminho = local.path;
  if (!caminho.toLowerCase().endsWith('.csv')) caminho = '$caminho.csv';
  await File(caminho).writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(texto)]);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Planilha salva em $caminho')));
  }
  return true;
}

TextStyle cabecalhoDeRelatorio(BuildContext context) => TextStyle(
    color: CoresGerentAll.of(context).textoSuave, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .4);

Widget celulaDeRelatorio(String texto, double? largura, {bool direita = false, TextStyle? estilo}) {
  final t = Text(texto,
      maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: direita ? TextAlign.right : TextAlign.left, style: estilo);
  return largura == null ? Expanded(child: t) : SizedBox(width: largura, child: t);
}

Widget etiquetaDeRelatorio(String texto, Color cor) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: cor.withValues(alpha: .15), borderRadius: BorderRadius.circular(5)),
      child: Text(texto, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: cor)),
    );

/// Tabela num cartão: cabeçalho fixo e linhas rolando.
class TabelaDeRelatorio extends StatelessWidget {
  const TabelaDeRelatorio({super.key, required this.cabecalho, required this.linhas, required this.vazio});

  final List<Widget> cabecalho;
  final List<Widget> linhas;
  final String vazio;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Cartao(
      child: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(4, 2, 4, 10), child: Row(children: cabecalho)),
        const Divider(height: 1),
        if (linhas.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(vazio, style: TextStyle(color: cores.textoSuave)),
          )
        else
          for (var i = 0; i < linhas.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9), child: linhas[i]),
          ],
      ]),
    );
  }
}

const _numeros = [FontFeature.tabularFigures()];

// ------------------------------------------------------------------ vendas

enum _Periodo {
  esteMes('Este mês'),
  tresMeses('3 meses'),
  dozeMeses('12 meses'),
  outro('Outro período…');

  const _Periodo(this.rotulo);
  final String rotulo;
}

class _AbaVendas extends StatefulWidget {
  const _AbaVendas({required this.api, this.aoSessaoExpirar, required this.hoje});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;
  final DateTime hoje;

  @override
  State<_AbaVendas> createState() => _AbaVendasState();
}

class _AbaVendasState extends State<_AbaVendas>
    with Carregavel<_AbaVendas, RelatorioDeVendas>, AutomaticKeepAliveClientMixin {
  _Periodo _periodo = _Periodo.tresMeses;
  late DateTimeRange _intervalo;

  @override
  bool get wantKeepAlive => true;

  @override
  VoidCallback? get aoSessaoExpirar => widget.aoSessaoExpirar;

  DateTime get _hoje => DateTime(widget.hoje.year, widget.hoje.month, widget.hoje.day);

  @override
  void initState() {
    super.initState();
    _intervalo = _intervaloDe(_Periodo.tresMeses)!;
    carregar();
  }

  DateTimeRange? _intervaloDe(_Periodo p) => switch (p) {
        _Periodo.esteMes => DateTimeRange(start: DateTime(_hoje.year, _hoje.month), end: _hoje),
        _Periodo.tresMeses => DateTimeRange(start: DateTime(_hoje.year, _hoje.month - 2), end: _hoje),
        _Periodo.dozeMeses => DateTimeRange(start: DateTime(_hoje.year, _hoje.month - 11), end: _hoje),
        _Periodo.outro => null,
      };

  @override
  Future<RelatorioDeVendas> buscar() => widget.api.relatorioDeVendas(de: _intervalo.start, ate: _intervalo.end);

  Future<void> _escolher(_Periodo p) async {
    var intervalo = _intervaloDe(p);
    if (intervalo == null) {
      intervalo = await showDateRangePicker(
        context: context,
        firstDate: DateTime(_hoje.year - 2, _hoje.month, _hoje.day + 1),
        lastDate: _hoje,
        initialDateRange: _intervalo,
        helpText: 'Período do relatório',
      );
      if (intervalo == null) return;
    }
    setState(() {
      _periodo = p;
      _intervalo = intervalo!;
    });
    carregar();
  }

  void _exportar(RelatorioDeVendas r) => exportarCsv(context, 'vendas-${_iso(r.de)}-a-${_iso(r.ate)}.csv', [
        ['Código', 'Produto', 'Unidade', 'Quantidade', 'Faturamento', 'Participação %', 'Acumulado %', 'Classe',
          'Lucro bruto estimado'],
        for (final p in r.produtos)
          [codigoInterno(p.codigo), p.nome, p.unidade.api, numeroBr(p.quantidade, casas: 3), p.faturamento,
            p.participacaoPercentual, p.acumuladoPercentual, p.classe.name.toUpperCase(), p.lucroBrutoEstimado],
      ]);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cores = CoresGerentAll.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<_Periodo>(
              key: const Key('periodoVendas'),
              showSelectedIcon: false,
              segments: [for (final p in _Periodo.values) ButtonSegment(value: p, label: Text(p.rotulo))],
              selected: {_periodo},
              onSelectionChanged: (s) => _escolher(s.first),
            ),
            Text('${dataBr(_intervalo.start)} a ${dataBr(_intervalo.end)}', style: TextStyle(color: cores.textoSuave)),
            if (dados != null)
              OutlinedButton.icon(
                key: const Key('exportarVendas'),
                onPressed: () => _exportar(dados!),
                icon: const Icon(Icons.download, size: 18),
                label: const Text('Exportar planilha'),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(child: estado(_conteudo)),
      ],
    );
  }

  Widget _conteudo(RelatorioDeVendas r) {
    final cores = CoresGerentAll.of(context);
    final erro = Theme.of(context).colorScheme.error;
    final cab = cabecalhoDeRelatorio(context);
    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: [
        Wrap(spacing: 12, runSpacing: 12, children: [
          Indicador(chave: 'relFaturamento', icone: Icons.payments_outlined, titulo: 'Faturamento',
              valor: dinheiro(r.faturamento)),
          Indicador(chave: 'relVendas', icone: Icons.receipt_outlined, titulo: 'Vendas no caixa',
              valor: '${r.vendas}', rodape: 'Ticket médio ${dinheiro(r.ticketMedio)}'),
          Indicador(chave: 'relLucro', icone: Icons.savings_outlined, titulo: 'Lucro bruto (estimado)',
              valor: dinheiro(r.lucroBrutoEstimado),
              rodape: r.faturamento == 0 ? null : '${percentual(r.lucroBrutoEstimado / r.faturamento * 100)} do faturamento',
              cor: r.lucroBrutoEstimado < 0 ? erro : null),
        ]),
        const SizedBox(height: 8),
        Text(
          [
            'Lucro bruto = faturamento − custo atual de cada produto (aproximado: o custo muda com o tempo).',
            if (r.temValorEstimado)
              '${r.vendasSemCupom} venda(s) lançada(s) à mão no estoque entram com o valor estimado pelo preço de venda atual.',
          ].join(' '),
          style: TextStyle(color: cores.textoSuave, fontSize: 12),
        ),
        if (r.porMes.length > 1) ...[
          const SizedBox(height: 14),
          Cartao(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Faturamento por mês', style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              GraficoDeBarras(
                altura: 130,
                espaco: 10,
                barras: [
                  for (final m in r.porMes)
                    Barra(
                      valor: m.faturamento,
                      rotulo: mesCurto(m.mes),
                      dica: '${mesCurto(m.mes)}: ${dinheiro(m.faturamento)} · ${m.vendas} vendas',
                    ),
                ],
              ),
            ]),
          ),
        ],
        const SizedBox(height: 14),
        TabelaDeRelatorio(
          vazio: 'Nenhuma venda neste período.',
          cabecalho: [
            celulaDeRelatorio('CÓDIGO', 64, estilo: cab),
            celulaDeRelatorio('PRODUTO', null, estilo: cab),
            celulaDeRelatorio('QTD.', 90, direita: true, estilo: cab),
            celulaDeRelatorio('FATURAMENTO', 120, direita: true, estilo: cab),
            celulaDeRelatorio('% DO TOTAL', 90, direita: true, estilo: cab),
            celulaDeRelatorio('ACUMULADO', 90, direita: true, estilo: cab),
            celulaDeRelatorio('LUCRO EST.', 110, direita: true, estilo: cab),
            celulaDeRelatorio('CLASSE', 70, direita: true, estilo: cab),
          ],
          linhas: [
            for (final p in r.produtos)
              Row(key: Key('curva${p.codigo}'), children: [
                celulaDeRelatorio(codigoInterno(p.codigo), 64,
                    estilo: TextStyle(color: Paleta.destaque, fontWeight: FontWeight.w700)),
                celulaDeRelatorio(p.nome, null, estilo: const TextStyle(fontWeight: FontWeight.w600)),
                celulaDeRelatorio('${quantidade(p.quantidade)} ${p.unidade.api}', 90, direita: true,
                    estilo: const TextStyle(fontFeatures: _numeros)),
                celulaDeRelatorio(dinheiro(p.faturamento), 120, direita: true,
                    estilo: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: _numeros)),
                celulaDeRelatorio(percentual(p.participacaoPercentual), 90, direita: true),
                celulaDeRelatorio(percentual(p.acumuladoPercentual), 90, direita: true),
                celulaDeRelatorio(dinheiro(p.lucroBrutoEstimado), 110, direita: true,
                    estilo: TextStyle(color: p.lucroBrutoEstimado < 0 ? erro : null, fontFeatures: _numeros)),
                SizedBox(
                  width: 70,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: etiquetaDeRelatorio(p.classe.name.toUpperCase(), switch (p.classe) {
                      ClasseAbc.a => Paleta.destaque,
                      ClasseAbc.b => Paleta.pessego,
                      ClasseAbc.c => cores.textoSuave,
                    }),
                  ),
                ),
              ]),
          ],
        ),
        const SizedBox(height: 8),
        Text('Classe A: os produtos que somam 80% do faturamento (nunca podem faltar). '
            'B: os próximos 15%. C: o resto.',
            style: TextStyle(color: cores.textoSuave, fontSize: 12)),
      ],
    );
  }
}

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

// ------------------------------------------------------------------ margens

class _AbaMargens extends StatefulWidget {
  const _AbaMargens({required this.api, this.aoSessaoExpirar});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  @override
  State<_AbaMargens> createState() => _AbaMargensState();
}

class _AbaMargensState extends State<_AbaMargens>
    with Carregavel<_AbaMargens, (List<MargemDoProduto>, List<AlertaDeMargem>)>, AutomaticKeepAliveClientMixin {
  bool _soProblemas = false;

  @override
  bool get wantKeepAlive => true;

  @override
  VoidCallback? get aoSessaoExpirar => widget.aoSessaoExpirar;

  @override
  void initState() {
    super.initState();
    carregar();
  }

  @override
  Future<(List<MargemDoProduto>, List<AlertaDeMargem>)> buscar() => (
        widget.api.relatorioDeMargens(),
        // O alerta é um extra: se falhar (API mais antiga, por exemplo), as margens aparecem igual.
        widget.api.alertasDeMargem().catchError((Object _) => <AlertaDeMargem>[]),
      ).wait;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return estado((dados) {
      final (lista, alertas) = dados;
      final cores = CoresGerentAll.of(context);
      final erro = Theme.of(context).colorScheme.error;
      final cab = cabecalhoDeRelatorio(context);
      final problemas = lista.where((m) => m.temPrejuizo).length;
      final visiveis = _soProblemas ? lista.where((m) => m.temPrejuizo).toList() : lista;

      return ListView(
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          if (alertas.isNotEmpty) ...[
            Row(children: [
              Icon(Icons.warning_amber_rounded, color: Paleta.destaque, size: 20),
              const SizedBox(width: 6),
              Text('Custo subiu e o preço não acompanhou (${alertas.length})',
                  key: const Key('tituloAlertasMargem'), style: const TextStyle(fontWeight: FontWeight.w800)),
            ]),
            const SizedBox(height: 8),
            for (final a in alertas)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: CartaoDeAlertaDeMargem(api: widget.api, alerta: a, aoReajustar: carregar),
              ),
            const SizedBox(height: 12),
          ],
          Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilterChip(
              key: const Key('soPrejuizo'),
              selected: _soProblemas,
              onSelected: (v) => setState(() => _soProblemas = v),
              label: Text('Só com prejuízo ($problemas)'),
            ),
            OutlinedButton.icon(
              key: const Key('exportarMargens'),
              onPressed: () => exportarCsv(context, 'margens.csv', [
                ['Código', 'Produto', 'Categoria', 'Custo', 'Venda', 'Lucro bruto', 'Margem bruta %', 'Lucro líquido',
                  'Margem líquida %', 'Preço mínimo', 'Situação'],
                for (final m in lista)
                  [codigoInterno(m.codigo), m.nome, m.categoria, m.precoCusto, m.precoVenda,
                    m.semCusto ? null : m.lucroBruto, m.semCusto ? null : m.margemBrutaPercentual,
                    m.semCusto ? null : m.lucroLiquido, m.semCusto ? null : m.margemLiquidaPercentual,
                    m.semCusto ? null : m.precoMinimo, m.semCusto ? 'Sem custo' : _rotuloDaSituacao(m.situacao)],
              ]),
              icon: const Icon(Icons.download, size: 18),
              label: const Text('Exportar planilha'),
            ),
          ]),
          const SizedBox(height: 8),
          Text(
            'Lucro líquido = venda − custo (com a perda do produto) − imposto, taxa de cartão e despesas fixas '
            'da loja (Configurações › Dados da loja). Preço mínimo é o que só empata.',
            style: TextStyle(color: cores.textoSuave, fontSize: 12),
          ),
          const SizedBox(height: 12),
          TabelaDeRelatorio(
            vazio: _soProblemas ? 'Nenhum produto com prejuízo.' : 'Nenhum produto ativo.',
            cabecalho: [
              celulaDeRelatorio('CÓDIGO', 64, estilo: cab),
              celulaDeRelatorio('PRODUTO', null, estilo: cab),
              celulaDeRelatorio('CUSTO', 90, direita: true, estilo: cab),
              celulaDeRelatorio('VENDA', 100, direita: true, estilo: cab),
              celulaDeRelatorio('MARGEM BRUTA', 130, direita: true, estilo: cab),
              celulaDeRelatorio('LUCRO LÍQ.', 100, direita: true, estilo: cab),
              celulaDeRelatorio('MARGEM LÍQ.', 100, direita: true, estilo: cab),
              celulaDeRelatorio('PREÇO MÍN.', 100, direita: true, estilo: cab),
              celulaDeRelatorio('', 150, estilo: cab),
            ],
            linhas: [
              for (final m in visiveis)
                Row(key: Key('margem${m.codigo}'), children: [
                  celulaDeRelatorio(codigoInterno(m.codigo), 64,
                      estilo: TextStyle(color: Paleta.destaque, fontWeight: FontWeight.w700)),
                  celulaDeRelatorio(m.nome, null, estilo: const TextStyle(fontWeight: FontWeight.w600)),
                  celulaDeRelatorio(dinheiro(m.precoCusto), 90, direita: true),
                  celulaDeRelatorio(dinheiro(m.precoVenda), 100, direita: true),
                  celulaDeRelatorio(m.semCusto ? '—' : percentual(m.margemBrutaPercentual), 130, direita: true),
                  celulaDeRelatorio(m.semCusto ? '—' : dinheiro(m.lucroLiquido), 100, direita: true,
                      estilo: TextStyle(fontWeight: FontWeight.w700, color: m.temPrejuizo ? erro : null)),
                  celulaDeRelatorio(m.semCusto ? '—' : percentual(m.margemLiquidaPercentual), 100, direita: true,
                      estilo: TextStyle(color: m.temPrejuizo ? erro : null)),
                  celulaDeRelatorio(m.semCusto || m.precoMinimo == null ? '—' : dinheiro(m.precoMinimo!), 100,
                      direita: true),
                  SizedBox(
                    width: 150,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: m.semCusto
                          ? etiquetaDeRelatorio('Sem custo', Paleta.destaque)
                          : etiquetaDeRelatorio(_rotuloDaSituacao(m.situacao), switch (m.situacao) {
                              'Lucro' => corDeAlta,
                              'Empate' => Paleta.destaque,
                              _ => erro,
                            }),
                    ),
                  ),
                ]),
            ],
          ),
        ],
      );
    });
  }
}

String _rotuloDaSituacao(String s) => switch (s) {
      'Lucro' => 'Lucro',
      'Empate' => 'Empata',
      'PrejuizoNasDespesas' => 'Prejuízo nas despesas',
      'PrejuizoNaCompra' => 'Vende abaixo do custo',
      _ => s,
    };

// ------------------------------------------------------------------ compras

class _AbaCompras extends StatefulWidget {
  const _AbaCompras({required this.api, this.aoSessaoExpirar});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  @override
  State<_AbaCompras> createState() => _AbaComprasState();
}

class _AbaComprasState extends State<_AbaCompras>
    with Carregavel<_AbaCompras, List<ProjecaoDoProduto>>, AutomaticKeepAliveClientMixin {
  bool _soComprar = true;

  @override
  bool get wantKeepAlive => true;

  @override
  VoidCallback? get aoSessaoExpirar => widget.aoSessaoExpirar;

  @override
  void initState() {
    super.initState();
    carregar();
  }

  @override
  Future<List<ProjecaoDoProduto>> buscar() => widget.api.relatorioDeProjecao();

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return estado((lista) {
      final cores = CoresGerentAll.of(context);
      final cab = cabecalhoDeRelatorio(context);
      final comprar = lista.where((p) => p.sugestaoDeCompra > 0).toList();
      final visiveis = _soComprar ? comprar : lista;
      final mes = lista.isEmpty ? null : lista.first.mes;
      String m(int atras) => mes == null ? '' : mesCurto(DateTime(mes.year, mes.month - atras));

      return ListView(
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilterChip(
              key: const Key('soComprar'),
              selected: _soComprar,
              onSelected: (v) => setState(() => _soComprar = v),
              label: Text('Só o que comprar (${comprar.length})'),
            ),
            OutlinedButton.icon(
              key: const Key('exportarCompras'),
              onPressed: () => exportarCsv(context, 'compras-${mes == null ? '' : mesCurto(mes).replaceAll('/', '-')}.csv', [
                ['Código', 'Produto', 'Unidade', m(3), m(2), m(1), 'Projeção do mês', 'Saldo', 'Estoque mínimo',
                  'Comprar', 'Dias de cobertura'],
                for (final p in visiveis)
                  [codigoInterno(p.codigo), p.nome, p.unidade.api, numeroBr(p.quantidadeMes3, casas: 3),
                    numeroBr(p.quantidadeMes2, casas: 3), numeroBr(p.quantidadeMes1, casas: 3),
                    numeroBr(p.projecao, casas: 3), numeroBr(p.saldo, casas: 3), numeroBr(p.estoqueMinimo, casas: 3),
                    numeroBr(p.sugestaoDeCompra, casas: 3), p.diasDeCobertura],
              ]),
              icon: const Icon(Icons.download, size: 18),
              label: const Text('Exportar pedido'),
            ),
          ]),
          const SizedBox(height: 8),
          Text(
            'Projeção = média dos 3 meses anteriores, com mais peso no mais recente (3, 2, 1). '
            'Comprar = projeção + estoque mínimo − saldo de hoje. Cobertura = para quantos dias o saldo dá.',
            style: TextStyle(color: cores.textoSuave, fontSize: 12),
          ),
          const SizedBox(height: 12),
          TabelaDeRelatorio(
            vazio: _soComprar ? 'O estoque cobre a projeção do mês: nada a comprar.' : 'Nenhum produto ativo.',
            cabecalho: [
              celulaDeRelatorio('CÓDIGO', 64, estilo: cab),
              celulaDeRelatorio('PRODUTO', null, estilo: cab),
              celulaDeRelatorio(m(3).toUpperCase(), 72, direita: true, estilo: cab),
              celulaDeRelatorio(m(2).toUpperCase(), 72, direita: true, estilo: cab),
              celulaDeRelatorio(m(1).toUpperCase(), 72, direita: true, estilo: cab),
              celulaDeRelatorio('PROJEÇÃO', 90, direita: true, estilo: cab),
              celulaDeRelatorio('SALDO', 80, direita: true, estilo: cab),
              celulaDeRelatorio('COBERTURA', 90, direita: true, estilo: cab),
              celulaDeRelatorio('COMPRAR', 110, direita: true, estilo: cab),
            ],
            linhas: [
              for (final p in visiveis)
                Row(key: Key('compra${p.codigo}'), children: [
                  celulaDeRelatorio(codigoInterno(p.codigo), 64,
                      estilo: TextStyle(color: Paleta.destaque, fontWeight: FontWeight.w700)),
                  celulaDeRelatorio(p.nome, null, estilo: const TextStyle(fontWeight: FontWeight.w600)),
                  celulaDeRelatorio(quantidade(p.quantidadeMes3), 72, direita: true),
                  celulaDeRelatorio(quantidade(p.quantidadeMes2), 72, direita: true),
                  celulaDeRelatorio(quantidade(p.quantidadeMes1), 72, direita: true),
                  celulaDeRelatorio(quantidade(p.projecao), 90, direita: true, estilo: const TextStyle(fontWeight: FontWeight.w700)),
                  celulaDeRelatorio(quantidade(p.saldo), 80, direita: true),
                  celulaDeRelatorio(p.diasDeCobertura == null ? '—' : '${p.diasDeCobertura} dias', 90, direita: true,
                      estilo: TextStyle(
                          color: (p.diasDeCobertura ?? 99) < 7 ? Theme.of(context).colorScheme.error : null)),
                  celulaDeRelatorio(p.sugestaoDeCompra == 0 ? '—' : '${quantidade(p.sugestaoDeCompra)} ${p.unidade.api}', 110,
                      direita: true,
                      estilo: TextStyle(
                          fontWeight: FontWeight.w800, color: p.sugestaoDeCompra > 0 ? Paleta.destaque : null)),
                ]),
            ],
          ),
        ],
      );
    });
  }
}
