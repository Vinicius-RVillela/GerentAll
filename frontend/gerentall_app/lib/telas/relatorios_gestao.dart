
import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../impressora.dart';
import '../modelos/fiscal.dart';
import '../modelos/gestao.dart';
import '../modelos/pdv.dart' show SegundaViaDoFechamento;
import '../modelos/produto.dart';
import '../modelos/relatorios.dart' show percentual;
import '../tema.dart';
import '../widgets/fundo.dart';
import 'painel_tela.dart';
import 'relatorios_tela.dart';

// As quatro abas de gestão financeira da 2.0 (Relatórios): resultado do mês,
// fluxo de caixa, operadores e fechamentos. Todas só para Gerente e Admin.

const _numeros = [FontFeature.tabularFigures()];

DateTime _hojeSemHora(DateTime? hoje) {
  final h = hoje ?? DateTime.now();
  return DateTime(h.year, h.month, h.day);
}

Widget _valorColorido(BuildContext context, double v, {bool forte = false}) => Text(
      dinheiro(v),
      textAlign: TextAlign.right,
      style: TextStyle(
        fontFeatures: _numeros,
        fontWeight: forte ? FontWeight.w800 : FontWeight.w600,
        color: v < 0 ? Theme.of(context).colorScheme.error : null,
      ),
    );

/// Uma linha "nome ........ valor" do resultado (recuo para as que entram na conta).
class _LinhaDeConta extends StatelessWidget {
  const _LinhaDeConta(this.nome, this.valor, {this.chave, this.forte = false, this.recuo = false, this.nota});

  final String nome;
  final double valor;
  final String? chave;
  final bool forte;
  final bool recuo;
  final String? nota;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    return Padding(
      key: chave == null ? null : Key(chave!),
      padding: EdgeInsets.fromLTRB(recuo ? 18 : 0, 5, 0, 5),
      child: Row(children: [
        Expanded(
          child: Text.rich(TextSpan(children: [
            TextSpan(text: nome, style: TextStyle(fontWeight: forte ? FontWeight.w800 : FontWeight.w500)),
            if (nota != null) TextSpan(text: '  $nota', style: TextStyle(color: cores.textoSuave, fontSize: 12)),
          ])),
        ),
        SizedBox(width: 140, child: _valorColorido(context, valor, forte: forte)),
      ]),
    );
  }
}

/// "Este mês", "Mês passado" ou um intervalo à escolha.
enum _PeriodoDoMes {
  esteMes('Este mês'),
  mesPassado('Mês passado'),
  outro('Outro período…');

  const _PeriodoDoMes(this.rotulo);
  final String rotulo;
}

DateTimeRange? _intervaloDoMes(_PeriodoDoMes p, DateTime hoje) => switch (p) {
      _PeriodoDoMes.esteMes => DateTimeRange(start: DateTime(hoje.year, hoje.month), end: hoje),
      _PeriodoDoMes.mesPassado =>
        DateTimeRange(start: DateTime(hoje.year, hoje.month - 1), end: DateTime(hoje.year, hoje.month, 0)),
      _PeriodoDoMes.outro => null,
    };

Future<DateTimeRange?> _escolherIntervalo(BuildContext context, DateTime hoje, DateTimeRange atual) =>
    showDateRangePicker(
      context: context,
      firstDate: DateTime(hoje.year - 3),
      lastDate: hoje,
      initialDateRange: atual,
      helpText: 'Período do relatório',
    );

// ------------------------------------------------------------------ resultado (DRE)

class AbaResultado extends StatefulWidget {
  const AbaResultado({super.key, required this.api, this.aoSessaoExpirar, this.hoje});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;
  final DateTime? hoje;

  @override
  State<AbaResultado> createState() => _AbaResultadoState();
}

class _AbaResultadoState extends State<AbaResultado>
    with Carregavel<AbaResultado, ResultadoDoPeriodo>, AutomaticKeepAliveClientMixin {
  _PeriodoDoMes _periodo = _PeriodoDoMes.esteMes;
  late DateTimeRange _intervalo = _intervaloDoMes(_PeriodoDoMes.esteMes, _hoje)!;

  DateTime get _hoje => _hojeSemHora(widget.hoje);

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
  Future<ResultadoDoPeriodo> buscar() => widget.api.resultadoDoPeriodo(de: _intervalo.start, ate: _intervalo.end);

  Future<void> _escolher(_PeriodoDoMes p) async {
    var intervalo = _intervaloDoMes(p, _hoje);
    intervalo ??= await _escolherIntervalo(context, _hoje, _intervalo);
    if (intervalo == null) return;
    setState(() {
      _periodo = p;
      _intervalo = intervalo!;
    });
    carregar();
  }

  void _exportar(ResultadoDoPeriodo r) => exportarCsv(context, 'resultado-${dataIso(r.de)}-a-${dataIso(r.ate)}.csv', [
        ['Linha', 'Valor'],
        ['Receita bruta', r.receitaBruta],
        ['Descontos', -r.descontos],
        ['Devoluções', -r.devolucoes],
        ['Receita líquida', r.receitaLiquida],
        ['Custo das mercadorias vendidas', -r.custoDasMercadorias],
        ['Lucro bruto', r.lucroBruto],
        for (final d in r.despesas) ['Despesa: ${d.descricao}', -d.valor],
        for (final t in r.taxas) ['Taxa: ${t.forma}', -t.taxa],
        if (r.encargosDoFiado > 0) ['Multa e juros do fiado', r.encargosDoFiado],
        ['Resultado', r.resultado],
        if (r.vendidoNoFiado > 0 || r.recebidoDoFiado > 0) ...[
          ['Vendido no fiado (já está na receita)', r.vendidoNoFiado],
          ['Recebido do fiado (não soma de novo)', r.recebidoDoFiado],
        ],
      ]);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cores = CoresGerentAll.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SegmentedButton<_PeriodoDoMes>(
            key: const Key('periodoResultado'),
            showSelectedIcon: false,
            segments: [for (final p in _PeriodoDoMes.values) ButtonSegment(value: p, label: Text(p.rotulo))],
            selected: {_periodo},
            onSelectionChanged: (s) => _escolher(s.first),
          ),
          Text('${dataBr(_intervalo.start)} a ${dataBr(_intervalo.end)}', style: TextStyle(color: cores.textoSuave)),
          if (dados != null)
            OutlinedButton.icon(
              key: const Key('exportarResultado'),
              onPressed: () => _exportar(dados!),
              icon: const Icon(Icons.download, size: 18),
              label: const Text('Exportar planilha'),
            ),
        ]),
        const SizedBox(height: 14),
        Expanded(child: estado(_conteudo)),
      ],
    );
  }

  Widget _conteudo(ResultadoDoPeriodo r) {
    final cores = CoresGerentAll.of(context);
    final erro = Theme.of(context).colorScheme.error;
    return ListView(padding: const EdgeInsets.only(bottom: 20), children: [
      Wrap(spacing: 12, runSpacing: 12, children: [
        Indicador(
            chave: 'dreReceita',
            icone: Icons.payments_outlined,
            titulo: 'Receita líquida',
            valor: dinheiro(r.receitaLiquida),
            rodape: '${r.vendas} venda(s)'),
        Indicador(
            chave: 'dreLucro',
            icone: Icons.savings_outlined,
            titulo: 'Lucro bruto',
            valor: dinheiro(r.lucroBruto),
            rodape: r.margemBrutaPercentual == null ? null : 'Margem ${percentual(r.margemBrutaPercentual!)}',
            cor: r.lucroBruto < 0 ? erro : null),
        Indicador(
            chave: 'dreResultado',
            icone: Icons.account_balance_outlined,
            titulo: 'Resultado do período',
            valor: dinheiro(r.resultado),
            cor: r.resultado < 0 ? erro : null),
      ]),
      const SizedBox(height: 14),
      if (r.avisos.isNotEmpty || r.itensComCustoDoCadastro > 0) ...[
        Cartao(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final a in r.avisos)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.info_outline, size: 16, color: Paleta.destaque),
                  const SizedBox(width: 8),
                  Expanded(child: Text(a)),
                ]),
              ),
            if (r.itensComCustoDoCadastro > 0)
              Text(
                '${r.itensComCustoDoCadastro} item(ns) usaram o custo do cadastro do produto, '
                'porque o lote não tinha o custo de entrada.',
                key: const Key('avisoCustoDoCadastro'),
                style: TextStyle(color: cores.textoSuave, fontSize: 12),
              ),
          ]),
        ),
        const SizedBox(height: 14),
      ],
      Cartao(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _LinhaDeConta('Receita bruta', r.receitaBruta, chave: 'dreLinhaBruta', nota: 'soma dos itens, antes dos descontos'),
          _LinhaDeConta('(−) Descontos', -r.descontos, recuo: true),
          _LinhaDeConta('(−) Devoluções', -r.devolucoes, recuo: true),
          const Divider(height: 14),
          _LinhaDeConta('Receita líquida', r.receitaLiquida, forte: true),
          _LinhaDeConta('(−) Custo das mercadorias vendidas', -r.custoDasMercadorias, recuo: true),
          const Divider(height: 14),
          _LinhaDeConta('Lucro bruto', r.lucroBruto, forte: true),
          for (final d in r.despesas) _LinhaDeConta('(−) ${d.descricao}', -d.valor, recuo: true),
          if (r.despesas.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 0, 4),
              child: Text('Nenhuma despesa paga no período.', style: TextStyle(color: cores.textoSuave)),
            ),
          for (final t in r.taxas)
            _LinhaDeConta('(−) Taxa de ${t.forma}', -t.taxa,
                recuo: true, nota: '${percentual(t.taxaPercentual)} sobre ${dinheiro(t.recebido)}'),
          if (r.encargosDoFiado > 0)
            _LinhaDeConta('(+) Multa e juros do fiado', r.encargosDoFiado, chave: 'dreEncargosDoFiado', recuo: true),
          const Divider(height: 14),
          _LinhaDeConta('Resultado do período', r.resultado, chave: 'dreLinhaResultado', forte: true),
          if (r.vendidoNoFiado > 0 || r.recebidoDoFiado > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'Fiado no período: ${dinheiro(r.vendidoNoFiado)} vendidos (já na receita) e '
                '${dinheiro(r.recebidoDoFiado)} recebidos (não somam de novo).',
                key: const Key('dreFiado'),
                style: TextStyle(color: cores.textoSuave, fontSize: 12),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      Text(
        'Por competência: a venda conta no dia em que foi feita, e a despesa no dia em que foi paga.',
        style: TextStyle(color: cores.textoSuave, fontSize: 12),
      ),
    ]);
  }
}

// ------------------------------------------------------------------ fluxo de caixa

class AbaFluxoDeCaixa extends StatefulWidget {
  const AbaFluxoDeCaixa({super.key, required this.api, this.aoSessaoExpirar, this.hoje});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;
  final DateTime? hoje;

  @override
  State<AbaFluxoDeCaixa> createState() => _AbaFluxoDeCaixaState();
}

class _AbaFluxoDeCaixaState extends State<AbaFluxoDeCaixa>
    with Carregavel<AbaFluxoDeCaixa, FluxoDeCaixa>, AutomaticKeepAliveClientMixin {
  int _horizonte = 30;
  final _saldo = TextEditingController();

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
  void dispose() {
    _saldo.dispose();
    super.dispose();
  }

  @override
  Future<FluxoDeCaixa> buscar() =>
      widget.api.fluxoDeCaixa(horizonte: _horizonte, saldoInicial: lerNumeroBr(_saldo.text));

  void _exportar(FluxoDeCaixa f) => exportarCsv(context, 'fluxo-de-caixa-${_horizonte}d.csv', [
        ['Dia', 'Entradas', 'Saídas', 'Saldo', 'Causa do saldo negativo'],
        for (final d in f.projetado.dias) [dataBr(d.dia), d.entradas, d.saidas, d.saldo, d.causa],
      ]);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SegmentedButton<int>(
            key: const Key('horizonteFluxo'),
            showSelectedIcon: false,
            segments: [for (final h in const [30, 60, 90]) ButtonSegment(value: h, label: Text('$h dias'))],
            selected: {_horizonte},
            onSelectionChanged: (s) {
              setState(() => _horizonte = s.first);
              carregar();
            },
          ),
          SizedBox(
            width: 230,
            child: TextField(
              key: const Key('saldoDoFluxo'),
              controller: _saldo,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onSubmitted: (_) => carregar(),
              decoration: const InputDecoration(
                labelText: 'Saldo que tenho hoje',
                prefixText: 'R\$ ',
                helperText: 'Caixa + banco. Enter calcula.',
                isDense: true,
              ),
            ),
          ),
          FilledButton(key: const Key('calcularFluxo'), onPressed: carregar, child: const Text('Calcular')),
          if (dados != null)
            OutlinedButton.icon(
              key: const Key('exportarFluxo'),
              onPressed: () => _exportar(dados!),
              icon: const Icon(Icons.download, size: 18),
              label: const Text('Exportar planilha'),
            ),
        ]),
        const SizedBox(height: 14),
        Expanded(child: estado(_conteudo)),
      ],
    );
  }

  Widget _conteudo(FluxoDeCaixa f) {
    final cores = CoresGerentAll.of(context);
    final erro = Theme.of(context).colorScheme.error;
    final cab = cabecalhoDeRelatorio(context);
    final real = f.realizado;
    final proj = f.projetado;
    // Dias sem movimento só alongam a tabela; ficam os que movimentaram ou estão no vermelho.
    final dias = [for (final d in proj.dias) if (d.entradas != 0 || d.saidas != 0 || d.negativo) d];
    return ListView(padding: const EdgeInsets.only(bottom: 20), children: [
      Text('Realizado: ${dataBr(real.de)} a ${dataBr(real.ate)}', style: const TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Wrap(spacing: 12, runSpacing: 12, children: [
        Indicador(chave: 'fluxoEntradas', icone: Icons.south_west, titulo: 'Entrou', valor: dinheiro(real.entradas)),
        Indicador(chave: 'fluxoSaidas', icone: Icons.north_east, titulo: 'Saiu', valor: dinheiro(real.saidas)),
        Indicador(
            chave: 'fluxoSaldoReal',
            icone: Icons.balance_outlined,
            titulo: 'Saldo do período',
            valor: dinheiro(real.saldo),
            cor: real.saldo < 0 ? erro : null),
      ]),
      const SizedBox(height: 18),
      Text('Projeção: ${dataBr(proj.de)} a ${dataBr(proj.ate)}', style: const TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Wrap(spacing: 12, runSpacing: 12, children: [
        Indicador(chave: 'projInicial', icone: Icons.flag_outlined, titulo: 'Saldo inicial', valor: dinheiro(proj.saldoInicial)),
        Indicador(
            chave: 'projFinal',
            icone: Icons.timeline,
            titulo: 'Saldo no fim',
            valor: dinheiro(proj.saldoFinal),
            cor: proj.saldoFinal < 0 ? erro : null),
      ]),
      if (proj.primeiroDiaNegativo != null) ...[
        const SizedBox(height: 10),
        Container(
          key: const Key('avisoDiaNegativo'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: erro.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: erro.withValues(alpha: .5)),
          ),
          child: Row(children: [
            Icon(Icons.warning_amber_rounded, color: erro),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'O saldo fica negativo a partir de ${dataBr(proj.primeiroDiaNegativo!)}. '
                'Veja a coluna "O que pesa" para saber qual conta abre o buraco.',
                style: TextStyle(color: erro, fontWeight: FontWeight.w700),
              ),
            ),
          ]),
        ),
      ],
      if (proj.atrasadas.isNotEmpty) ...[
        const SizedBox(height: 14),
        Cartao(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Contas atrasadas (entram no primeiro dia)', style: TextStyle(color: erro, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            for (final l in proj.atrasadas)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  SizedBox(width: 90, child: Text(dataBr(l.dia), style: TextStyle(color: cores.textoSuave))),
                  Expanded(child: Text(l.descricao, overflow: TextOverflow.ellipsis)),
                  SizedBox(width: 120, child: _valorColorido(context, l.valor)),
                ]),
              ),
          ]),
        ),
      ],
      const SizedBox(height: 14),
      TabelaDeRelatorio(
        vazio: 'Nada previsto nestes dias.',
        cabecalho: [
          celulaDeRelatorio('DIA', 90, estilo: cab),
          celulaDeRelatorio('ENTRADAS', 120, direita: true, estilo: cab),
          celulaDeRelatorio('SAÍDAS', 120, direita: true, estilo: cab),
          celulaDeRelatorio('SALDO', 130, direita: true, estilo: cab),
          const SizedBox(width: 16),
          celulaDeRelatorio('O QUE PESA', null, estilo: cab),
        ],
        linhas: [
          for (final d in dias)
            Row(key: Key('diaFluxo-${dataIso(d.dia)}'), children: [
              celulaDeRelatorio(dataBr(d.dia), 90),
              celulaDeRelatorio(dinheiro(d.entradas), 120, direita: true, estilo: const TextStyle(fontFeatures: _numeros)),
              celulaDeRelatorio(dinheiro(d.saidas), 120, direita: true, estilo: const TextStyle(fontFeatures: _numeros)),
              celulaDeRelatorio(dinheiro(d.saldo), 130,
                  direita: true,
                  estilo: TextStyle(
                      fontFeatures: _numeros, fontWeight: FontWeight.w800, color: d.negativo ? erro : null)),
              const SizedBox(width: 16),
              celulaDeRelatorio(d.causa ?? '', null, estilo: TextStyle(color: d.negativo ? erro : cores.textoSuave)),
            ]),
        ],
      ),
      const SizedBox(height: 8),
      Text('Dias sem entrada nem saída ficam de fora da tabela.', style: TextStyle(color: cores.textoSuave, fontSize: 12)),
    ]);
  }
}

// ------------------------------------------------------------------ operadores

class AbaOperadores extends StatefulWidget {
  const AbaOperadores({super.key, required this.api, this.aoSessaoExpirar, this.hoje});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;
  final DateTime? hoje;

  @override
  State<AbaOperadores> createState() => _AbaOperadoresState();
}

class _AbaOperadoresState extends State<AbaOperadores>
    with Carregavel<AbaOperadores, RelatorioDosOperadores>, AutomaticKeepAliveClientMixin {
  PeriodoDoRelatorio _periodo = PeriodoDoRelatorio.dia;
  late DateTime _data = _hojeSemHora(widget.hoje);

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
  Future<RelatorioDosOperadores> buscar() => widget.api.relatorioDosOperadores(periodo: _periodo, data: _data);

  Future<void> _escolherData() async {
    final hoje = _hojeSemHora(widget.hoje);
    final d = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(hoje.year - 3),
      lastDate: hoje,
      helpText: 'Dia, ou um dia da semana ou do mês',
    );
    if (d == null) return;
    setState(() => _data = d);
    carregar();
  }

  void _exportar(RelatorioDosOperadores r) => exportarCsv(context, 'operadores-${dataIso(r.de)}-a-${dataIso(r.ate)}.csv', [
        ['Operador', 'Turnos', 'Vendas', 'Total', 'Ticket médio', 'Itens por venda', 'Descontos', 'Sangrias',
          'Suprimentos', 'Diferença (contado − esperado)', 'Turnos acima da tolerância'],
        for (final o in r.operadores)
          [o.operador, o.sessoes, o.vendas, o.total, o.ticketMedio, o.itensPorVenda, o.descontos, o.totalSangrias,
            o.totalSuprimentos, o.diferenca, o.sessoesAcimaDaTolerancia],
      ]);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cores = CoresGerentAll.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SegmentedButton<PeriodoDoRelatorio>(
            key: const Key('periodoOperadores'),
            showSelectedIcon: false,
            segments: [for (final p in PeriodoDoRelatorio.values) ButtonSegment(value: p, label: Text(p.rotulo))],
            selected: {_periodo},
            onSelectionChanged: (s) {
              setState(() => _periodo = s.first);
              carregar();
            },
          ),
          OutlinedButton.icon(
            key: const Key('dataOperadores'),
            onPressed: _escolherData,
            icon: const Icon(Icons.event, size: 18),
            label: Text(dataBr(_data)),
          ),
          if (dados != null)
            Text('${dataBr(dados!.de)} a ${dataBr(dados!.ate)} · tolerância de ${dinheiro(dados!.tolerancia)}',
                style: TextStyle(color: cores.textoSuave)),
          if (dados != null)
            OutlinedButton.icon(
              key: const Key('exportarOperadores'),
              onPressed: () => _exportar(dados!),
              icon: const Icon(Icons.download, size: 18),
              label: const Text('Exportar planilha'),
            ),
        ]),
        const SizedBox(height: 14),
        Expanded(child: estado(_conteudo)),
      ],
    );
  }

  Widget _conteudo(RelatorioDosOperadores r) {
    final cores = CoresGerentAll.of(context);
    if (r.operadores.isEmpty) {
      return Center(child: Text('Nenhum caixa aberto neste período.', style: TextStyle(color: cores.textoSuave)));
    }
    return ListView(padding: const EdgeInsets.only(bottom: 20), children: [
      for (final o in r.operadores) ...[_CartaoDoOperador(operador: o), const SizedBox(height: 12)],
    ]);
  }
}

class _CartaoDoOperador extends StatelessWidget {
  const _CartaoDoOperador({required this.operador});

  final RelatorioDoOperador operador;

  @override
  Widget build(BuildContext context) {
    final cores = CoresGerentAll.of(context);
    final erro = Theme.of(context).colorScheme.error;
    final o = operador;
    Widget dado(String t, String v, {Color? cor}) => SizedBox(
          width: 170,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t, style: TextStyle(color: cores.textoSuave, fontSize: 12)),
            Text(v, style: TextStyle(fontWeight: FontWeight.w800, color: cor, fontFeatures: _numeros)),
          ]),
        );
    return Cartao(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(o.operador, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
          if (o.sessoesAcimaDaTolerancia > 0)
            etiquetaDeRelatorio('${o.sessoesAcimaDaTolerancia} turno(s) acima da tolerância', erro),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 10, children: [
          dado('Vendas', '${o.vendas} em ${o.sessoes} turno(s)'),
          dado('Total vendido', dinheiro(o.total)),
          dado('Ticket médio', dinheiro(o.ticketMedio)),
          dado('Itens por venda', numeroBr(o.itensPorVenda, casas: 1)),
          dado('Descontos dados', dinheiro(o.descontos)),
          dado('Sangrias', '${o.sangrias} · ${dinheiro(o.totalSangrias)}'),
          dado('Suprimentos', '${o.suprimentos} · ${dinheiro(o.totalSuprimentos)}'),
          dado('Diferença no caixa', dinheiro(o.diferenca), cor: o.diferenca < 0 ? erro : null),
        ]),
        if (o.porForma.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            'Por forma de pagamento: ${[for (final e in o.porForma.entries) '${e.key} ${dinheiro(e.value)}'].join(' · ')}',
            style: TextStyle(color: cores.textoSuave, fontSize: 12),
          ),
        ],
        if (o.autorizacoes.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            'Autorizado por gerente: ${[for (final a in o.autorizacoes) '${a.gerente} (${a.quantidade} · ${dinheiro(a.valor)})'].join(' · ')}',
            style: TextStyle(color: cores.textoSuave, fontSize: 12),
          ),
        ],
        if (o.turnos.isNotEmpty) ...[
          const SizedBox(height: 10),
          const Divider(height: 1),
          for (final t in o.turnos)
            Padding(
              key: Key('turno-${t.id}'),
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 150, child: Text('${t.caixa} · ${dataHoraBr(t.abertaEm)}')),
                SizedBox(
                    width: 150,
                    child: Text(t.fechadaEm == null ? 'Aberto' : 'Fechou ${dataHoraBr(t.fechadaEm!)}',
                        style: TextStyle(color: cores.textoSuave))),
                SizedBox(
                  width: 150,
                  child: Text(t.diferenca == null ? '' : _faltouOuSobrou(t.diferenca!),
                      style: TextStyle(color: (t.diferenca ?? 0) < 0 ? erro : null, fontFeatures: _numeros)),
                ),
                if (t.acimaDaTolerancia) etiquetaDeRelatorio('Acima da tolerância', erro),
                if (t.justificativa != null)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text('“${t.justificativa}”', style: TextStyle(color: cores.textoSuave)),
                    ),
                  ),
              ]),
            ),
        ],
      ]),
    );
  }
}

// ------------------------------------------------------------------ fechamentos

class AbaFechamentos extends StatefulWidget {
  const AbaFechamentos({super.key, required this.api, this.aoSessaoExpirar, this.hoje, this.imprimir = imprimirNaPadrao});

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;
  final DateTime? hoje;

  /// A impressora da segunda via (nos testes, uma que só guarda o texto).
  final Impressora imprimir;

  @override
  State<AbaFechamentos> createState() => _AbaFechamentosState();
}

class _AbaFechamentosState extends State<AbaFechamentos>
    with Carregavel<AbaFechamentos, List<FechamentoDaLista>>, AutomaticKeepAliveClientMixin {
  DateTimeRange? _intervalo; // null: os últimos 30 dias (o padrão da API)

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
  Future<List<FechamentoDaLista>> buscar() =>
      widget.api.listarFechamentos(de: _intervalo?.start, ate: _intervalo?.end);

  Future<void> _escolherPeriodo() async {
    final hoje = _hojeSemHora(widget.hoje);
    final i = await _escolherIntervalo(
        context, hoje, _intervalo ?? DateTimeRange(start: hoje.subtract(const Duration(days: 30)), end: hoje));
    if (i == null) return;
    setState(() => _intervalo = i);
    carregar();
  }

  void _voltarAos30Dias() {
    setState(() => _intervalo = null);
    carregar();
  }

  Future<void> _verSegundaVia(FechamentoDaLista f) async {
    try {
      final via = await widget.api.segundaViaDoFechamento(f.sessaoId);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => _SegundaViaDialogo(fechamento: f, via: via, imprimir: widget.imprimir),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.sessaoExpirada && widget.aoSessaoExpirar != null) {
        widget.aoSessaoExpirar!();
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensagem)));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cores = CoresGerentAll.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          FilterChip(
            key: const Key('fechamentos30dias'),
            label: const Text('Últimos 30 dias'),
            selected: _intervalo == null,
            onSelected: (_) => _voltarAos30Dias(),
          ),
          OutlinedButton.icon(
            key: const Key('periodoFechamentos'),
            onPressed: _escolherPeriodo,
            icon: const Icon(Icons.event, size: 18),
            label: Text(_intervalo == null ? 'Outro período…' : '${dataBr(_intervalo!.start)} a ${dataBr(_intervalo!.end)}'),
          ),
          Text('Pela hora da abertura do caixa', style: TextStyle(color: cores.textoSuave, fontSize: 12)),
        ]),
        const SizedBox(height: 14),
        Expanded(child: estado(_conteudo)),
      ],
    );
  }

  Widget _conteudo(List<FechamentoDaLista> lista) {
    final cores = CoresGerentAll.of(context);
    final erro = Theme.of(context).colorScheme.error;
    final cab = cabecalhoDeRelatorio(context);
    return ListView(padding: const EdgeInsets.only(bottom: 20), children: [
      TabelaDeRelatorio(
        vazio: 'Nenhum caixa fechado neste período.',
        cabecalho: [
          celulaDeRelatorio('CAIXA', 90, estilo: cab),
          celulaDeRelatorio('OPERADOR', null, estilo: cab),
          celulaDeRelatorio('ABERTURA', 130, estilo: cab),
          celulaDeRelatorio('FECHAMENTO', 130, estilo: cab),
          celulaDeRelatorio('DIFERENÇA', 150, direita: true, estilo: cab),
          const SizedBox(width: 150),
        ],
        linhas: [
          for (final f in lista)
            Row(key: Key('fechamento-${f.sessaoId}'), children: [
              celulaDeRelatorio(f.caixa, 90),
              celulaDeRelatorio(f.operador, null, estilo: const TextStyle(fontWeight: FontWeight.w600)),
              celulaDeRelatorio(dataHoraBr(f.abertaEm), 130),
              celulaDeRelatorio(dataHoraBr(f.fechadaEm), 130),
              celulaDeRelatorio(_faltouOuSobrou(f.diferenca), 150,
                  direita: true,
                  estilo: TextStyle(
                      fontFeatures: _numeros,
                      fontWeight: FontWeight.w700,
                      color: f.acimaDaTolerancia || f.diferenca < 0 ? erro : null)),
              SizedBox(
                width: 150,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Tooltip(
                    message: f.temFotografia ? '' : 'Fechado antes da 2.0: não há relatório guardado.',
                    child: TextButton(
                      key: Key('segundaVia-${f.sessaoId}'),
                      onPressed: f.temFotografia ? () => _verSegundaVia(f) : null,
                      child: const Text('Ver 2ª via'),
                    ),
                  ),
                ),
              ),
            ]),
        ],
      ),
      const SizedBox(height: 8),
      Text('Diferença = o que foi contado menos o que o sistema esperava na gaveta. Em vermelho: falta ou passou da tolerância.',
          style: TextStyle(color: cores.textoSuave, fontSize: 12)),
    ]);
  }
}

/// A segunda via do fechamento, do jeito que foi gravada ao fechar o caixa.
class _SegundaViaDialogo extends StatefulWidget {
  const _SegundaViaDialogo({required this.fechamento, required this.via, required this.imprimir});

  final FechamentoDaLista fechamento;
  final SegundaViaDoFechamento via;
  final Impressora imprimir;

  @override
  State<_SegundaViaDialogo> createState() => _SegundaViaDialogoState();
}

class _SegundaViaDialogoState extends State<_SegundaViaDialogo> {
  String? _aviso;
  bool _imprimindo = false;

  Future<void> _imprimir() async {
    setState(() {
      _imprimindo = true;
      _aviso = null;
    });
    final erro = await widget.imprimir(widget.via.texto);
    if (!mounted) return;
    setState(() {
      _imprimindo = false;
      _aviso = erro ?? 'Enviado para a impressora.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final erro = Theme.of(context).colorScheme.error;
    final via = widget.via;
    return AlertDialog(
      title: Text('2ª via · ${widget.fechamento.caixa} · ${widget.fechamento.operador}'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!via.integro)
            Container(
              key: const Key('viaAdulterada'),
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: erro.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: erro),
              ),
              child: Text(
                'ATENÇÃO: o conteúdo guardado deste fechamento não bate com o código de conferência dele. '
                'Alguém pode ter mexido no banco. Não confie nestes números e avise o responsável.',
                style: TextStyle(color: erro, fontWeight: FontWeight.w800),
              ),
            ),
          Flexible(
            child: SingleChildScrollView(
              child: SelectableText(via.texto,
                  key: const Key('textoDaVia'), style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5)),
            ),
          ),
          if (_aviso != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_aviso!)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar')),
        FilledButton.icon(
          key: const Key('imprimirVia'),
          onPressed: _imprimindo ? null : _imprimir,
          icon: const Icon(Icons.print_outlined, size: 18),
          label: const Text('Imprimir'),
        ),
      ],
    );
  }
}

/// "Faltou R$ 1,00" / "Sobrou R$ 1,00": a diferença do caixa com o sentido dela (contado − esperado).
String _faltouOuSobrou(double diferenca) {
  if (diferenca == 0) return 'Bateu certinho';
  return '${diferenca < 0 ? 'Faltou' : 'Sobrou'} ${dinheiro(diferenca.abs())}';
}
