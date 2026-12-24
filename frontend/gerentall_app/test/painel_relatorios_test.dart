import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/modelos/sessao.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

final _sessaoOperador = Sessao(token: 'token-op', nome: 'Ana Operadora', perfil: 'Operador', expiraEm: DateTime.utc(2030));

Map<String, Object?> _painel({bool comVendas = true}) => {
      'hoje': '2026-12-03',
      'vendas': comVendas
          ? {
              'faturamentoHoje': 60.0, 'vendasHoje': 1, 'faturamentoMes': 220.0, 'vendasMes': 2,
              'ticketMedioMes': 100.0, 'faturamentoMesAnteriorAteHoje': 150.0, 'variacaoPercentual': 46.7,
              'ultimosDias': [
                for (var d = 4; d <= 33; d++)
                  {'dia': d <= 30 ? '2026-11-${d.toString().padLeft(2, '0')}' : '2026-12-0${d - 30}',
                   'faturamento': d == 33 ? 60.0 : 0.0},
              ],
              'maisVendidosMes': [
                {'produtoId': 'p2', 'codigo': 2, 'nome': 'Café 500g', 'unidade': 'UN', 'quantidade': 8, 'faturamento': 160.0},
              ],
              'vendasSemCupomMes': 1, 'temValorEstimado': true,
            }
          : null,
      'estoque': {
        'valorEmEstoque': 76.0, 'produtosAtivos': 3, 'abaixoDoMinimo': 1, 'zerados': 1,
        'comLoteVencendo': 1, 'comLoteVencido': 1,
      },
      'abaixoDoMinimo': [
        {'produtoId': 'p9', 'codigo': 9, 'nome': 'Açúcar 1kg', 'unidade': 'UN', 'saldo': 0, 'estoqueMinimo': 5, 'zerado': true},
      ],
      'vencendo': [
        {'produtoId': 'p5', 'codigo': 5, 'nome': 'Queijo', 'validade': '2026-12-01', 'diasParaVencer': -2, 'lotes': 1},
      ],
    };

class _ApiFalsa {
  final pedidos = <Uri>[];

  late final cliente = MockClient((req) async {
    pedidos.add(req.url);
    final p = req.url.path;
    final operador = req.headers['Authorization'] == 'Bearer token-op';
    return switch (p) {
      '/api/painel' => _json(_painel(comVendas: !operador)),
      '/api/relatorios/vendas' => _json({
          'de': req.url.queryParameters['de'], 'ate': req.url.queryParameters['ate'],
          'faturamento': 430.0, 'vendas': 2, 'ticketMedio': 200.0, 'lucroBrutoEstimado': 125.0,
          'porMes': [
            {'mes': '2026-10-01', 'faturamento': 300.0, 'vendas': 1},
            {'mes': '2026-11-01', 'faturamento': 130.0, 'vendas': 1},
          ],
          'produtos': [
            {'produtoId': 'p1', 'codigo': 1, 'nome': 'Arroz 5kg', 'unidade': 'UN', 'quantidade': 10,
             'faturamento': 300.0, 'participacaoPercentual': 69.77, 'acumuladoPercentual': 69.77,
             'classe': 'A', 'lucroBrutoEstimado': 80.0},
            {'produtoId': 'p3', 'codigo': 3, 'nome': 'Sal 1kg', 'unidade': 'UN', 'quantidade': 10,
             'faturamento': 30.0, 'participacaoPercentual': 6.98, 'acumuladoPercentual': 100.0,
             'classe': 'C', 'lucroBrutoEstimado': 20.0},
          ],
          'vendasSemCupom': 1, 'temValorEstimado': true,
        }),
      '/api/relatorios/margens' => _json([
          {'produtoId': 'p4', 'codigo': 4, 'nome': 'Leite 1L', 'categoria': null, 'precoCusto': 4.5, 'precoVenda': 5.0,
           'lucroBruto': 0.5, 'margemBrutaPercentual': 10.0, 'lucroLiquido': -0.25, 'margemLiquidaPercentual': -5.0,
           'precoMinimo': 5.29, 'situacao': 'PrejuizoNasDespesas'},
          {'produtoId': 'p1', 'codigo': 1, 'nome': 'Arroz 5kg', 'categoria': 'Grãos', 'precoCusto': 20.0,
           'precoVenda': 30.0, 'lucroBruto': 10.0, 'margemBrutaPercentual': 33.33, 'lucroLiquido': 5.5,
           'margemLiquidaPercentual': 18.33, 'precoMinimo': 23.53, 'situacao': 'Lucro'},
          {'produtoId': 'p9', 'codigo': 9, 'nome': 'Sacola', 'categoria': null, 'precoCusto': 0.0, 'precoVenda': 0.5,
           'lucroBruto': 0.5, 'margemBrutaPercentual': 100.0, 'lucroLiquido': 0.5, 'margemLiquidaPercentual': 100.0,
           'precoMinimo': 0.0, 'situacao': 'Lucro', 'semCusto': true},
        ]),
      '/api/relatorios/alertas-de-margem' => _json([
          {'produtoId': 'p1', 'codigo': 1, 'nome': 'Arroz 5kg', 'custoAnterior': 20.0, 'custoAtual': 24.0,
           'variacaoPercentual': 20.0, 'precoVenda': 30.0, 'margemAntesPercentual': 18.33, 'margemAgoraPercentual': 5.0,
           'precoSugerido': 36.0, 'situacao': 'Lucro', 'custoMudouEmUtc': '2026-11-20T13:00:00Z'},
        ]),
      '/api/produtos/p1/preco-venda' => _json({
          'id': 'p1', 'codigo': 1, 'nome': 'Arroz 5kg', 'unidade': 'UN', 'precoCusto': 24.0, 'precoVenda': 36.0,
          'margemPercentual': 33.3, 'estoqueMinimo': 0, 'ativo': true,
        }),
      '/api/relatorios/validade' => _json({
          'dias': int.parse(req.url.queryParameters['dias'] ?? '15'), 'valorEmRisco': 57.4, 'valorVencido': 8.2,
          'lotes': [
            {'loteId': 'l-c', 'produtoId': 'p4', 'codigo': 4, 'nome': 'Leite 1L', 'unidade': 'UN', 'lote': 'C',
             'validade': '2026-12-01', 'diasParaVencer': -2, 'saldo': 2, 'custoUnitario': 4.1, 'valorEmRisco': 8.2,
             'precoVenda': 5.99, 'precoMinimo': 4.46, 'precoSugerido': null, 'descontoPercentual': null, 'acao': 'DarBaixa'},
            {'loteId': 'l-b', 'produtoId': 'p4', 'codigo': 4, 'nome': 'Leite 1L', 'unidade': 'UN', 'lote': 'B',
             'validade': '2026-12-13', 'diasParaVencer': 10, 'saldo': 4, 'custoUnitario': 4.1, 'valorEmRisco': 16.4,
             'precoVenda': 5.99, 'precoMinimo': 4.46, 'precoSugerido': 5.09, 'descontoPercentual': 15.0, 'acao': 'Promocao'},
          ],
        }),
      '/api/relatorios/perdas' => _json({
          'de': '2026-07-01', 'ate': '2026-12-03', 'total': 24.5, 'vencimento': 8.2, 'avaria': 4.0, 'inventario': 12.3,
          'percentualDoFaturamento': 2.45, 'temValorEstimado': true,
          'porMes': [{'mes': '2026-11-01', 'vencimento': 8.2, 'avaria': 4.0, 'inventario': 0, 'total': 12.2}],
          'produtos': [{'produtoId': 'p4', 'codigo': 4, 'nome': 'Leite 1L', 'unidade': 'UN', 'quantidade': 6,
                        'valor': 24.5, 'ocorrencias': 3}],
        }),
      '/api/relatorios/fornecedores' => _json([
          {'produtoId': 'p1', 'codigo': 1, 'nome': 'Arroz 5kg', 'unidade': 'UN', 'fornecedorDaUltimaCompra': 'Atacadão',
           'ultimoCusto': 23.0, 'melhorFornecedor': 'Distribuidora', 'melhorCusto': 21.5, 'economiaPercentual': 6.5,
           'fornecedores': [
             {'fornecedorId': 'f2', 'nome': 'Distribuidora', 'ultimoCusto': 21.5, 'ultimaCompra': '2026-09-01',
              'menorCusto': 21.5, 'maiorCusto': 21.5, 'custoMedio': 21.5, 'compras': 1,
              'historico': [{'data': '2026-09-01', 'custo': 21.5, 'quantidade': 10}]},
             {'fornecedorId': 'f1', 'nome': 'Atacadão', 'ultimoCusto': 23.0, 'ultimaCompra': '2026-11-01',
              'menorCusto': 22.0, 'maiorCusto': 23.0, 'custoMedio': 22.75, 'compras': 2,
              'historico': [{'data': '2026-10-01', 'custo': 22.0, 'quantidade': 10}]},
           ]},
        ]),
      '/api/estoque/p4/avaria' => _json({'id': 9, 'tipo': 'Avaria', 'quantidade': -2, 'saldoDepois': 4,
          'ocorridoEm': '2026-12-03T15:00:00Z'}),
      '/api/relatorios/projecao' => _json([
          {'produtoId': 'p1', 'codigo': 1, 'nome': 'Arroz 5kg', 'unidade': 'UN', 'mes': '2026-12-01',
           'quantidadeMes1': 60, 'quantidadeMes2': 30, 'quantidadeMes3': 30, 'projecao': 45, 'saldo': 20,
           'estoqueMinimo': 10, 'sugestaoDeCompra': 35, 'diasDeCobertura': 13},
          {'produtoId': 'p3', 'codigo': 3, 'nome': 'Sal 1kg', 'unidade': 'UN', 'mes': '2026-12-01',
           'quantidadeMes1': 0, 'quantidadeMes2': 0, 'quantidadeMes3': 0, 'projecao': 0, 'saldo': 50,
           'estoqueMinimo': 0, 'sugestaoDeCompra': 0, 'diasDeCobertura': null},
        ]),
      '/api/contas-a-pagar/resumo' => _json({
          'vencidas': {'quantidade': 1, 'valor': 100.0},
          'vencemHoje': {'quantidade': 1, 'valor': 50.0},
          'proximosSeteDias': {'quantidade': 2, 'valor': 330.5},
          'emAberto': {'quantidade': 6, 'valor': 1480.5},
          'proximas': [],
        }),
      '/api/estoque' || '/api/categorias' || '/api/fornecedores' || '/api/contas-a-pagar' => _json([]),
      _ => http.Response('', 404),
    };
  });
}

Future<_ApiFalsa> _abrir(WidgetTester tester, {Sessao? sessao}) async {
  tester.view.physicalSize = const Size(1600, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _ApiFalsa();
  await tester.pumpWidget(GerentAllApp(
    api: ApiCliente(cliente: api.cliente, baseUrl: 'https://api.teste'),
    relogioAoVivo: false,
    sessaoInicial: sessao ?? sessaoAdmin,
  ));
  await tester.pumpAndSettle();
  return api;
}

String _texto(WidgetTester tester, String chave) => (tester.widget(find.byKey(Key(chave))) as Text).data!;

void main() {
  group('Início', () {
    testWidgets('abre primeiro e mostra vendas, comparação, alertas e mais vendidos', (tester) async {
      final api = await _abrir(tester);

      expect(api.pedidos.first.path, '/api/painel');
      expect(find.text('Como está a loja hoje · 03/12/2026'), findsOneWidget);
      expect(_texto(tester, 'faturamentoHoje'), r'R$ 60,00');
      expect(_texto(tester, 'faturamentoMes'), r'R$ 220,00');
      expect(_texto(tester, 'ticketMedio'), r'R$ 100,00');
      expect(_texto(tester, 'variacaoMes'), '46,7% sobre o mês passado');
      expect(_texto(tester, 'total30Dias'), r'R$ 60,00');
      expect(find.textContaining('lançada(s) à mão'), findsOneWidget);
      expect(find.text('Açúcar 1kg'), findsOneWidget);
      expect(find.text('Zerado'), findsOneWidget);
      expect(find.text('Vencido'), findsOneWidget);
      expect(find.text('Café 500g'), findsOneWidget);
    });

    testWidgets('operador vê só os alertas, e não vê Relatórios no menu', (tester) async {
      await _abrir(tester, sessao: _sessaoOperador);

      expect(find.byKey(const Key('faturamentoHoje')), findsNothing);
      expect(find.byKey(const Key('listaMaisVendidos')), findsNothing);
      expect(find.byKey(const Key('valorEmEstoque')), findsOneWidget);
      expect(find.text('Açúcar 1kg'), findsOneWidget);
      expect(find.text('Relatórios'), findsNothing);
    });

    testWidgets('gestão vê as contas da semana e o indicador leva para Contas a pagar', (tester) async {
      final api = await _abrir(tester);

      expect(_texto(tester, 'contasSemana'), r'R$ 480,50');   // vencidas + hoje + 7 dias
      expect(find.text(r'1 vencida (R$ 100,00)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('indicadorContas')));
      await tester.pumpAndSettle();
      expect(api.pedidos.any((u) => u.path == '/api/contas-a-pagar' && u.queryParameters['situacao'] == 'EmAberto'),
          isTrue);
      expect(find.text('Nenhuma conta em aberto.'), findsOneWidget);
    });

    testWidgets('operador não pede as contas a pagar nem vê o menu', (tester) async {
      final api = await _abrir(tester, sessao: _sessaoOperador);

      expect(api.pedidos.any((u) => u.path.startsWith('/api/contas-a-pagar')), isFalse);
      expect(find.byKey(const Key('indicadorContas')), findsNothing);
      expect(find.text('Contas a pagar'), findsNothing);
    });

    testWidgets('"Ver no estoque" leva para a tela de Estoque', (tester) async {
      final api = await _abrir(tester);

      await tester.ensureVisible(find.text('Ver no estoque').first);
      await tester.tap(find.text('Ver no estoque').first);
      await tester.pumpAndSettle();

      expect(api.pedidos.last.path, '/api/estoque');
      expect(find.text('Saldo de cada produto, validade e movimentações'), findsOneWidget);
    });
  });

  group('Relatórios', () {
    Future<_ApiFalsa> abrirRelatorios(WidgetTester tester) async {
      final api = await _abrir(tester);
      await tester.tap(find.text('Relatórios').first);
      await tester.pumpAndSettle();
      return api;
    }

    testWidgets('vendas: pede os 3 últimos meses e mostra totais e a curva ABC', (tester) async {
      final api = await abrirRelatorios(tester);

      final pedido = api.pedidos.lastWhere((u) => u.path == '/api/relatorios/vendas');
      final hoje = DateTime.now();
      final inicio = DateTime(hoje.year, hoje.month - 2);
      expect(pedido.queryParameters['de'],
          '${inicio.year}-${inicio.month.toString().padLeft(2, '0')}-01');
      expect(_texto(tester, 'relFaturamento'), r'R$ 430,00');
      expect(_texto(tester, 'relLucro'), r'R$ 125,00');
      expect(find.text('Faturamento por mês'), findsOneWidget);
      expect(find.byKey(const Key('curva1')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('curva1')), matching: find.text('A')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('curva3')), matching: find.text('C')), findsOneWidget);
    });

    testWidgets('trocar para "Este mês" pede o relatório de novo', (tester) async {
      final api = await abrirRelatorios(tester);
      final antes = api.pedidos.where((u) => u.path == '/api/relatorios/vendas').length;

      await tester.tap(find.text('Este mês'));
      await tester.pumpAndSettle();

      final pedidos = api.pedidos.where((u) => u.path == '/api/relatorios/vendas').toList();
      expect(pedidos.length, antes + 1);
      expect(pedidos.last.queryParameters['de']!.endsWith('-01'), isTrue);
    });

    testWidgets('margens: prejuízo em destaque e filtro "só com prejuízo"', (tester) async {
      await abrirRelatorios(tester);
      await tester.tap(find.byKey(const Key('abaMargens')));
      await tester.pumpAndSettle();

      expect(find.text('Prejuízo nas despesas'), findsOneWidget);
      expect(find.byKey(const Key('margem1')), findsOneWidget);
      expect(find.text('Custo subiu e o preço não acompanhou (1)'), findsOneWidget);
      expect(find.textContaining('a margem caiu de 18,3% para 5%'), findsOneWidget);
      // Produto sem preço de custo não aparece com "100% de margem".
      expect(find.text('Sem custo'), findsOneWidget);
      expect(find.text('100%'), findsNothing);

      await tester.tap(find.byKey(const Key('soPrejuizo')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('margem4')), findsOneWidget);
      expect(find.byKey(const Key('margem1')), findsNothing);
    });

    testWidgets('compras: mostra só o que comprar, com a sugestão e a cobertura', (tester) async {
      await abrirRelatorios(tester);
      await tester.tap(find.byKey(const Key('abaCompras')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('compra1')), findsOneWidget);
      expect(find.byKey(const Key('compra3')), findsNothing);
      expect(find.text('35 UN'), findsOneWidget);
      expect(find.text('13 dias'), findsOneWidget);
      expect(find.text('Só o que comprar (1)'), findsOneWidget);
    });
    testWidgets('margens: "Reajustar" grava o preço sugerido', (tester) async {
      final api = await abrirRelatorios(tester);
      await tester.tap(find.byKey(const Key('abaMargens')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('reajustar1')));
      await tester.pumpAndSettle();

      expect(api.pedidos.where((u) => u.path == '/api/produtos/p1/preco-venda'), hasLength(1));
      expect(find.text(r'Agora R$ 36,00'), findsOneWidget);
    });

    testWidgets('validade: promoção sugerida, perdas do semestre e baixa do vencido', (tester) async {
      final api = await abrirRelatorios(tester);
      await tester.tap(find.byKey(const Key('abaValidade')));
      await tester.pumpAndSettle();

      expect(_texto(tester, 'valorEmRisco'), r'R$ 57,40');
      expect(_texto(tester, 'valorVencido'), r'R$ 8,20');
      expect(find.textContaining(r'R$ 5,09 (−15%)'), findsOneWidget);
      expect(_texto(tester, 'perdaTotal'), r'R$ 24,50');
      expect(find.text('2,45% do faturamento'), findsOneWidget);
      expect(find.byKey(const Key('perda4')), findsOneWidget);

      await tester.tap(find.byKey(const Key('darBaixaC')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmarBaixa')));
      await tester.pumpAndSettle();

      expect(api.pedidos.where((u) => u.path == '/api/estoque/p4/avaria'), hasLength(1));
    });

    testWidgets('preço por fornecedor: economia e o fornecedor mais barato primeiro', (tester) async {
      await abrirRelatorios(tester);
      await tester.tap(find.byKey(const Key('abaFornecedores')));
      await tester.pumpAndSettle();

      expect(find.text('Economize 6,5%'), findsOneWidget);
      await tester.tap(find.text('00001 · Arroz 5kg'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const Key('fornecedorDe1-0')), matching: find.text('Distribuidora')),
          findsOneWidget);
    });
  });
}
