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

Map<String, Object?> _saldo(int codigo, String nome, double saldo, double minimo, String situacao,
        {String? validade, int? dias, int vencendo = 0, String unidade = 'UN'}) =>
    {
      'produtoId': 'p$codigo', 'codigo': codigo, 'nome': nome, 'unidade': unidade,
      'categoriaNome': null, 'fornecedorCodigo': 1, 'fornecedorNome': 'Distribuidora',
      'saldo': saldo, 'estoqueMinimo': minimo, 'situacao': situacao, 'precoCusto': 4.1,
      'valorEmEstoque': saldo > 0 ? saldo * 4.1 : 0, 'proximaValidade': validade, 'diasParaVencer': dias,
      'lotesVencendo': vencendo, 'ativo': true,
    };

class _ApiFalsa {
  final pedidos = <({String metodo, Uri url, Map<String, dynamic>? corpo})>[];
  http.Response? respostaDaMovimentacao;

  late final cliente = MockClient((req) async {
    final corpo = req.body.isEmpty ? null : jsonDecode(req.body) as Map<String, dynamic>;
    pedidos.add((metodo: req.method, url: req.url, corpo: corpo));
    final p = req.url.path;
    if (p == '/api/estoque') {
      final s = req.url.queryParameters['situacao'];
      return _json([
        if (s == null || s == 'AbaixoDoMinimo' || s == 'Vencendo')
          _saldo(3, 'Leite integral 1L', 4, 24, 'AbaixoDoMinimo', validade: '2026-12-02', dias: 4, vencendo: 1),
        if (s == null || s == 'Zerado' || s == 'AbaixoDoMinimo') _saldo(9, 'Açúcar 1kg', 0, 5, 'Zerado'),
        if (s == null) _saldo(5, 'Queijo muçarela', 4.35, 3, 'Ok', unidade: 'KG'),
      ]);
    }
    if (p.endsWith('/movimentacoes')) {
      return _json([
        {'id': 2, 'tipo': 'Avaria', 'quantidade': -2, 'saldoDepois': 4, 'motivo': 'Embalagem estufada',
         'lote': 'L1', 'usuario': 'Villela', 'ocorridoEm': '2026-11-28T15:00:00'},
        {'id': 1, 'tipo': 'Entrada', 'quantidade': 6, 'saldoDepois': 6, 'custoUnitario': 4.1,
         'usuario': 'Villela', 'ocorridoEm': '2026-11-27T10:00:00'},
      ]);
    }
    if (p.endsWith('/lotes')) {
      return _json([{'id': 'l1', 'codigo': 'L1', 'validade': '2026-12-02', 'diasParaVencer': 4, 'saldo': 4}]);
    }
    if (req.method == 'POST' && p.startsWith('/api/estoque/')) {
      return respostaDaMovimentacao ??
          _json({'id': 3, 'tipo': 'Entrada', 'quantidade': 12, 'saldoDepois': 16, 'ocorridoEm': '2026-11-28T16:00:00'});
    }
    if (p == '/api/categorias' || p == '/api/fornecedores') return _json([]);
    return http.Response('', 404);
  });
}

Future<_ApiFalsa> _abrirEstoque(WidgetTester tester, {Sessao? sessao}) async {
  tester.view.physicalSize = const Size(1500, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _ApiFalsa();
  await tester.pumpWidget(GerentAllApp(
    api: ApiCliente(cliente: api.cliente, baseUrl: 'https://api.teste'),
    relogioAoVivo: false,
    sessaoInicial: sessao ?? sessaoAdmin,
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Estoque').last);
  await tester.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('tabela mostra saldo, situação, validade e os totais', (tester) async {
    await _abrirEstoque(tester);

    expect(find.text('4 UN'), findsOneWidget);
    expect(find.text('4,35 KG'), findsOneWidget);
    expect(find.text('Abaixo do mínimo'), findsWidgets);
    expect(find.text('02/12/2026 (4d)'), findsOneWidget);
    String total(String chave) => tester.widget<Text>(find.byKey(Key(chave))).data!;
    expect(total('totalAbaixo'), '1');
    expect(total('totalZerados'), '1');
    expect(total('totalVencendo'), '1');
  });

  testWidgets('clicar num total filtra pela situação', (tester) async {
    final api = await _abrirEstoque(tester);

    await tester.tap(find.byKey(const Key('totalZerados')));
    await tester.pumpAndSettle();

    final ultimo = api.pedidos.lastWhere((p) => p.url.path == '/api/estoque' && p.url.queryParameters.isNotEmpty);
    expect(ultimo.url.queryParameters['situacao'], 'Zerado');
    expect(find.text('Leite integral 1L'), findsNothing);
  });

  testWidgets('extrato, lotes e entrada com lote e validade', (tester) async {
    final api = await _abrirEstoque(tester);

    await tester.tap(find.text('Leite integral 1L'));
    await tester.pumpAndSettle();
    expect(find.text('Avaria'), findsWidgets);
    expect(find.text('Embalagem estufada'), findsOneWidget);
    expect(find.text('Lote L1'), findsOneWidget);

    await tester.tap(find.byKey(const Key('botaoEntrada')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('quantidadeMov')), '12');
    await tester.enterText(find.byKey(const Key('custoMov')), '4,25');
    await tester.tap(find.byKey(const Key('salvarMov')));
    await tester.pumpAndSettle();

    final post = api.pedidos.singleWhere((p) => p.metodo == 'POST');
    expect(post.url.path, '/api/estoque/p3/entrada');
    expect(post.corpo!['quantidade'], 12);
    expect(post.corpo!['custoUnitario'], 4.25);
    expect(post.corpo!['atualizarCusto'], isTrue);
  });

  testWidgets('ajuste mostra a diferença e o erro da API', (tester) async {
    final api = await _abrirEstoque(tester);
    await tester.tap(find.text('Leite integral 1L'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('botaoAjuste')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('quantidadeMov')), '7');
    await tester.pump();
    expect(find.text('Diferença: +3 UN'), findsOneWidget);

    api.respostaDaMovimentacao = _json({'detail': 'Informe o motivo.'}, status: 400);
    await tester.tap(find.byKey(const Key('salvarMov')));
    await tester.pumpAndSettle();
    expect(find.text('Informe o motivo.'), findsOneWidget);
  });

  testWidgets('operador só consulta: sem valor em R\$ e sem botões de lançamento', (tester) async {
    await _abrirEstoque(tester, sessao: Sessao(token: 't', nome: 'Ana', perfil: 'Operador', expiraEm: DateTime.utc(2030)));

    expect(find.byKey(const Key('totalValor')), findsNothing);
    expect(find.text('VALOR'), findsNothing);

    await tester.tap(find.text('Leite integral 1L'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('saldoAtual')), findsOneWidget);
    for (final botao in ['botaoEntrada', 'botaoAvaria', 'botaoAjuste']) {
      expect(find.byKey(Key(botao)), findsNothing);
    }
  });
}
