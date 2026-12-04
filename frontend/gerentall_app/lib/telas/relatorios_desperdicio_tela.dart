import 'package:flutter/material.dart';

import '../api/api_cliente.dart';
import '../modelos/estoque.dart';
import '../modelos/fiscal.dart';
import '../modelos/produto.dart';
import '../modelos/relatorios.dart';
import '../tema.dart';
import '../widgets/fundo.dart';
import '../widgets/grafico_de_barras.dart';
import 'painel_tela.dart';
import 'relatorios_tela.dart';

const _numeros = [FontFeature.tabularFigures()];

// ---------------------------------------------------------- validade e perdas

/// Anti-desperdício: o que vai vencer (com a promoção que ainda paga o custo
/// e o botão de dar baixa no vencido) e quanto se perdeu por mês.
class AbaValidadeEPerdas extends StatefulWidget {
  const AbaValidadeEPerdas({
    super.key,
    required this.api,
    this.aoSessaoExpirar,
    required this.hoje,
  });

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;
  final DateTime hoje;

  @override
  State<AbaValidadeEPerdas> createState() => _AbaValidadeEPerdasState();
}

class _AbaValidadeEPerdasState extends State<AbaValidadeEPerdas>
    with
        Carregavel<
          AbaValidadeEPerdas,
          (RelatorioDeValidade, RelatorioDePerdas)
        >,
        AutomaticKeepAliveClientMixin {
  int _dias = 15;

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
  Future<(RelatorioDeValidade, RelatorioDePerdas)> buscar() {
    final hoje = DateTime(widget.hoje.year, widget.hoje.month, widget.hoje.day);
    return (
      widget.api.relatorioDeValidade(dias: _dias),
      widget.api.relatorioDePerdas(
        de: DateTime(hoje.year, hoje.month - 5),
        ate: hoje,
      ),
    ).wait;
  }

  /// O lote vencido sai do estoque como avaria com motivo "Vencido": entra nas perdas por vencimento.
  Future<void> _darBaixa(LoteParaPromocao l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          'Dar baixa em ${quantidade(l.saldo)} ${l.unidade.api} de ${l.nome}?',
        ),
        content: Text(
          'O lote ${l.lote ?? ''} venceu em ${dataBr(l.validade)}. Sai do estoque como perda por '
          'vencimento (${dinheiro(l.valorEmRisco)} pelo custo).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('confirmarBaixa'),
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Dar baixa'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.api.movimentarEstoque(l.produtoId, 'avaria', {
        'quantidade': l.saldo,
        'motivo': 'Vencido em ${dataBr(l.validade)}',
        'loteId': l.loteId,
      });
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Baixa de ${l.nome} feita.')));
      }
      carregar();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.mensagem)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return estado((dados) {
      final (validade, perdas) = dados;
      return ListView(
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          _validade(validade),
          const SizedBox(height: 22),
          _perdas(perdas),
        ],
      );
    });
  }

  Widget _validade(RelatorioDeValidade v) {
    final cores = CoresGerentAll.of(context);
    final erro = Theme.of(context).colorScheme.error;
    final cab = cabecalhoDeRelatorio(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'Vai vencer',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            SegmentedButton<int>(
              key: const Key('diasValidade'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 7, label: Text('7 dias')),
                ButtonSegment(value: 15, label: Text('15 dias')),
                ButtonSegment(value: 30, label: Text('30 dias')),
              ],
              selected: {_dias},
              onSelectionChanged: (s) {
                setState(() => _dias = s.first);
                carregar();
              },
            ),
            OutlinedButton.icon(
              key: const Key('exportarValidade'),
              onPressed: () =>
                  exportarCsv(context, 'validade-$_dias-dias.csv', [
                    [
                      'Código',
                      'Produto',
                      'Lote',
                      'Validade',
                      'Dias',
                      'Saldo',
                      'Custo',
                      'Em risco',
                      'Preço atual',
                      'Preço mínimo',
                      'Preço sugerido',
                      'Desconto %',
                      'O que fazer',
                    ],
                    for (final l in v.lotes)
                      [
                        codigoInterno(l.codigo),
                        l.nome,
                        l.lote,
                        dataBr(l.validade),
                        l.diasParaVencer,
                        numeroBr(l.saldo, casas: 3),
                        l.custoUnitario,
                        l.valorEmRisco,
                        l.precoVenda,
                        l.precoMinimo,
                        l.precoSugerido,
                        l.descontoPercentual,
                        l.acao.rotulo,
                      ],
                  ]),
              icon: const Icon(Icons.download, size: 18),
              label: const Text('Exportar planilha'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            Indicador(
              chave: 'valorEmRisco',
              icone: Icons.hourglass_bottom,
              titulo: 'Em risco (pelo custo)',
              valor: dinheiro(v.valorEmRisco),
              rodape: 'Vence em até $_dias dias: dá para salvar',
            ),
            Indicador(
              chave: 'valorVencido',
              icone: Icons.delete_outline,
              titulo: 'Já vencido no estoque',
              valor: dinheiro(v.valorVencido),
              rodape: 'É dar baixa',
              cor: v.valorVencido > 0 ? erro : null,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Preço mínimo = o que ainda paga o custo e o imposto e a taxa de cartão da venda. '
          'Até 2 dias: liquidar no mínimo; até 7: 30% de desconto; até 15: 15% (nunca abaixo do mínimo).',
          style: TextStyle(color: cores.textoSuave, fontSize: 12),
        ),
        const SizedBox(height: 12),
        TabelaDeRelatorio(
          vazio: 'Nenhum lote vencendo nos próximos $_dias dias.',
          cabecalho: [
            celulaDeRelatorio('CÓDIGO', 64, estilo: cab),
            celulaDeRelatorio('PRODUTO', null, estilo: cab),
            celulaDeRelatorio('VALIDADE', 120, estilo: cab),
            celulaDeRelatorio('SALDO', 80, direita: true, estilo: cab),
            celulaDeRelatorio('EM RISCO', 100, direita: true, estilo: cab),
            celulaDeRelatorio('PREÇO HOJE', 100, direita: true, estilo: cab),
            celulaDeRelatorio('MÍNIMO', 90, direita: true, estilo: cab),
            celulaDeRelatorio('SUGERIDO', 130, direita: true, estilo: cab),
            celulaDeRelatorio('', 160, estilo: cab),
          ],
          linhas: [
            for (final l in v.lotes)
              Row(
                key: Key('lote${l.lote}'),
                children: [
                  celulaDeRelatorio(
                    codigoInterno(l.codigo),
                    64,
                    estilo: const TextStyle(
                      color: Paleta.laranja,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  celulaDeRelatorio(
                    '${l.nome}${l.lote == null ? '' : ' · lote ${l.lote}'}',
                    null,
                    estilo: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  celulaDeRelatorio(
                    '${dataBr(l.validade)} ${l.diasParaVencer < 0
                        ? '(vencido)'
                        : l.diasParaVencer == 0
                        ? '(hoje)'
                        : '(${l.diasParaVencer}d)'}',
                    120,
                    estilo: TextStyle(
                      color: l.diasParaVencer <= 2 ? erro : null,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  celulaDeRelatorio(
                    '${quantidade(l.saldo)} ${l.unidade.api}',
                    80,
                    direita: true,
                  ),
                  celulaDeRelatorio(
                    dinheiro(l.valorEmRisco),
                    100,
                    direita: true,
                    estilo: const TextStyle(fontFeatures: _numeros),
                  ),
                  celulaDeRelatorio(dinheiro(l.precoVenda), 100, direita: true),
                  celulaDeRelatorio(dinheiro(l.precoMinimo), 90, direita: true),
                  celulaDeRelatorio(
                    l.precoSugerido == null
                        ? '—'
                        : '${dinheiro(l.precoSugerido!)} (−${percentual(l.descontoPercentual ?? 0)})',
                    130,
                    direita: true,
                    estilo: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Paleta.laranja,
                    ),
                  ),
                  SizedBox(
                    width: 160,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: l.acao == AcaoDeValidade.darBaixa
                          ? OutlinedButton.icon(
                              key: Key('darBaixa${l.lote}'),
                              onPressed: () => _darBaixa(l),
                              icon: const Icon(Icons.delete_outline, size: 16),
                              label: const Text('Dar baixa'),
                            )
                          : etiquetaDeRelatorio(l.acao.rotulo, switch (l.acao) {
                              AcaoDeValidade.liquidarNoMinimo => erro,
                              AcaoDeValidade.promocao => Paleta.laranja,
                              _ => cores.textoSuave,
                            }),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Widget _perdas(RelatorioDePerdas p) {
    final cores = CoresGerentAll.of(context);
    final erro = Theme.of(context).colorScheme.error;
    final cab = cabecalhoDeRelatorio(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Perdas dos últimos 6 meses (${dataBr(p.de)} a ${dataBr(p.ate)})',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            Indicador(
              chave: 'perdaTotal',
              icone: Icons.money_off,
              titulo: 'Perdido (pelo custo)',
              valor: dinheiro(p.total),
              rodape: p.percentualDoFaturamento == null
                  ? 'Sem vendas no período para comparar'
                  : '${percentual(p.percentualDoFaturamento!, casas: 2)} do faturamento',
              cor: p.total > 0 ? erro : null,
            ),
            Indicador(
              chave: 'perdaVencimento',
              icone: Icons.event_busy_outlined,
              titulo: 'Vencimento',
              valor: dinheiro(p.vencimento),
            ),
            Indicador(
              chave: 'perdaAvaria',
              icone: Icons.broken_image_outlined,
              titulo: 'Avaria e quebra',
              valor: dinheiro(p.avaria),
            ),
            Indicador(
              chave: 'perdaInventario',
              icone: Icons.fact_check_outlined,
              titulo: 'Diferença de inventário',
              valor: dinheiro(p.inventario),
            ),
          ],
        ),
        if (p.temValorEstimado) ...[
          const SizedBox(height: 6),
          Text(
            'Perdas sem custo gravado entram pelo custo atual do produto.',
            style: TextStyle(color: cores.textoSuave, fontSize: 12),
          ),
        ],
        const SizedBox(height: 12),
        Cartao(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Perdas por mês',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              GraficoDeBarras(
                altura: 110,
                espaco: 10,
                barras: [
                  for (final m in p.porMes)
                    Barra(
                      valor: m.total,
                      rotulo: mesCurto(m.mes),
                      dica:
                          '${mesCurto(m.mes)}: ${dinheiro(m.total)} (vencimento ${dinheiro(m.vencimento)}, '
                          'avaria ${dinheiro(m.avaria)}, inventário ${dinheiro(m.inventario)})',
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        TabelaDeRelatorio(
          vazio: 'Nenhuma perda registrada no período.',
          cabecalho: [
            celulaDeRelatorio('CÓDIGO', 64, estilo: cab),
            celulaDeRelatorio('PRODUTO QUE MAIS SE PERDE', null, estilo: cab),
            celulaDeRelatorio('VEZES', 70, direita: true, estilo: cab),
            celulaDeRelatorio('QUANTIDADE', 110, direita: true, estilo: cab),
            celulaDeRelatorio('VALOR', 110, direita: true, estilo: cab),
          ],
          linhas: [
            for (final x in p.produtos.take(15))
              Row(
                key: Key('perda${x.codigo}'),
                children: [
                  celulaDeRelatorio(
                    codigoInterno(x.codigo),
                    64,
                    estilo: const TextStyle(
                      color: Paleta.laranja,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  celulaDeRelatorio(
                    x.nome,
                    null,
                    estilo: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  celulaDeRelatorio('${x.ocorrencias}', 70, direita: true),
                  celulaDeRelatorio(
                    '${quantidade(x.quantidade)} ${x.unidade.api}',
                    110,
                    direita: true,
                  ),
                  celulaDeRelatorio(
                    dinheiro(x.valor),
                    110,
                    direita: true,
                    estilo: TextStyle(fontWeight: FontWeight.w700, color: erro),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------- preço por fornecedor

/// O mesmo produto em cada fornecedor, pelo histórico das notas: último
/// preço, menor, maior e médio, e quanto daria para economizar.
class AbaPrecoPorFornecedor extends StatefulWidget {
  const AbaPrecoPorFornecedor({
    super.key,
    required this.api,
    this.aoSessaoExpirar,
  });

  final ApiCliente api;
  final VoidCallback? aoSessaoExpirar;

  @override
  State<AbaPrecoPorFornecedor> createState() => _AbaPrecoPorFornecedorState();
}

class _AbaPrecoPorFornecedorState extends State<AbaPrecoPorFornecedor>
    with
        Carregavel<AbaPrecoPorFornecedor, List<ComparacaoDeFornecedores>>,
        AutomaticKeepAliveClientMixin {
  bool _todos = false;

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
  Future<List<ComparacaoDeFornecedores>> buscar() =>
      widget.api.compararFornecedores(todos: _todos);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cores = CoresGerentAll.of(context);
    return estado(
      (lista) => ListView(
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilterChip(
                key: const Key('soComparaveis'),
                selected: !_todos,
                onSelected: (v) {
                  setState(() => _todos = !v);
                  carregar();
                },
                label: const Text('Só produtos com mais de um fornecedor'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Custo na unidade da loja, tirado das notas de entrada dos últimos 2 anos. Economia = quanto a última '
            'compra sairia mais barata no fornecedor de menor preço.',
            style: TextStyle(color: cores.textoSuave, fontSize: 12),
          ),
          const SizedBox(height: 12),
          if (lista.isEmpty)
            Cartao(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _todos ? 'Nenhuma nota de entrada ligada a produtos ainda.' : 'Nenhum produto comprado de mais de um fornecedor ainda. Desmarque o filtro para ver todos.',
                  style: TextStyle(color: cores.textoSuave),
                ),
              ),
            ),
          for (final c in lista)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _CartaoDeComparacao(comparacao: c),
            ),
        ],
      ),
    );
  }
}

class _CartaoDeComparacao extends StatelessWidget {
  const _CartaoDeComparacao({required this.comparacao});

  final ComparacaoDeFornecedores comparacao;

  @override
  Widget build(BuildContext context) {
    final c = comparacao;
    final cores = CoresGerentAll.of(context);
    final cab = cabecalhoDeRelatorio(context);
    final economiza = c.economiaPercentual > 0;
    return Cartao(
      key: Key('comparacao${c.codigo}'),
      // Material transparente: o clique da linha aparece por cima do fundo do cartão.
      child: Material(
        type: MaterialType.transparency,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: Text(
              '${codigoInterno(c.codigo)} · ${c.nome}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              'Última compra: ${dinheiro(c.ultimoCusto)} (${c.fornecedorDaUltimaCompra})'
              '${c.fornecedores.length > 1 ? ' · menor preço: ${dinheiro(c.melhorCusto)} (${c.melhorFornecedor})' : ''}',
              style: TextStyle(color: cores.textoSuave, fontSize: 12.5),
            ),
            trailing: economiza
                ? etiquetaDeRelatorio(
                    'Economize ${percentual(c.economiaPercentual)}',
                    corDeAlta,
                  )
                : etiquetaDeRelatorio(
                    c.fornecedores.length > 1
                        ? 'Já no menor preço'
                        : '1 fornecedor',
                    cores.textoSuave,
                  ),
            children: [
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
                child: Row(
                  children: [
                    celulaDeRelatorio('FORNECEDOR', null, estilo: cab),
                    celulaDeRelatorio('ÚLTIMO', 90, direita: true, estilo: cab),
                    celulaDeRelatorio('EM', 90, direita: true, estilo: cab),
                    celulaDeRelatorio('MENOR', 90, direita: true, estilo: cab),
                    celulaDeRelatorio('MAIOR', 90, direita: true, estilo: cab),
                    celulaDeRelatorio('MÉDIO', 90, direita: true, estilo: cab),
                    celulaDeRelatorio(
                      'COMPRAS',
                      80,
                      direita: true,
                      estilo: cab,
                    ),
                  ],
                ),
              ),
              for (final (i, f) in c.fornecedores.indexed)
                Tooltip(
                  message: [
                    for (final h in f.historico)
                      '${dataBr(h.data)}: ${dinheiro(h.custo)}',
                  ].join('\n'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 6,
                    ),
                    child: Row(
                      key: Key('fornecedorDe${c.codigo}-$i'),
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              if (i == 0 && c.fornecedores.length > 1)
                                const Padding(
                                  padding: EdgeInsets.only(right: 6),
                                  child: Icon(
                                    Icons.emoji_events_outlined,
                                    size: 16,
                                    color: corDeAlta,
                                  ),
                                ),
                              Flexible(
                                child: Text(
                                  f.nome,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        celulaDeRelatorio(
                          dinheiro(f.ultimoCusto),
                          90,
                          direita: true,
                          estilo: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontFeatures: _numeros,
                          ),
                        ),
                        celulaDeRelatorio(
                          dataBr(f.ultimaCompra),
                          90,
                          direita: true,
                        ),
                        celulaDeRelatorio(
                          dinheiro(f.menorCusto),
                          90,
                          direita: true,
                        ),
                        celulaDeRelatorio(
                          dinheiro(f.maiorCusto),
                          90,
                          direita: true,
                        ),
                        celulaDeRelatorio(
                          dinheiro(f.custoMedio),
                          90,
                          direita: true,
                        ),
                        celulaDeRelatorio('${f.compras}', 80, direita: true),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
