import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/telas/contagem_de_estoque.dart';
import 'package:gerentall_app/tema.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

Map<String, Object?> _saldo(int codigo, String nome, double saldo, {String unidade = 'UN'}) => {
      'produtoId': 'p$codigo', 'codigo': codigo, 'nome': nome, 'unidade': unidade, 'categoriaNome': null,
      'fornecedorCodigo': 1, 'fornecedorNome': 'Distribuidora', 'saldo': saldo, 'estoqueMinimo': 0,
      'situacao': 'Ok', 'precoCusto': 4.1, 'valorEmEstoque': saldo * 4.1, 'lotesVencendo': 0, 'ativo': true,
    };

/// Guarda o inventário aberto e responde como a API.
class _ApiFalsa {
  final pedidos = <({String metodo, String caminho, Map<String, dynamic>? corpo})>[];
  final itens = <String, Map<String, Object?>>{};
  String situacao = 'Aberto';
  bool aberto = false;
  http.Response? respostaDoAplicar;

  Map<String, Object?> inventario() {
    final lista = itens.values.toList();
    final comDiferenca = lista.where((i) => (i['diferenca'] as double) != 0).toList();
    return {
      'id': 'i1', 'numero': 4, 'situacao': situacao, 'observacao': 'Contagem de dezembro',
      'abertoPor': 'Villela', 'abertoEm': '2026-12-19T12:00:00Z', 'encerradoPor': null, 'encerradoEm': null,
      'itensContados': lista.length, 'itensComDiferenca': comDiferenca.length,
      'valorDaDiferenca': comDiferenca.fold<double>(0, (s, i) => s + (i['valorDaDiferenca'] as double)),
      'itens': lista,
    };
  }

  late final cliente = MockClient((req) async {
    final corpo = req.body.isEmpty ? null : jsonDecode(req.body) as Map<String, dynamic>;
    pedidos.add((metodo: req.method, caminho: req.url.path, corpo: corpo));
    final p = req.url.path;
    if (p == '/api/estoque' && req.method == 'GET') {
      final busca = req.url.queryParameters['busca'];
      return _json([
        if (busca == null || busca == 'leite' || busca == 'l') _saldo(3, 'Leite integral 1L', 30),
        if (busca == 'queijo' || busca == 'l') _saldo(5, 'Queijo muçarela', 4.35, unidade: 'KG'),
      ]);
    }
    if (p == '/api/estoque/inventarios' && req.method == 'GET') return _json(aberto ? [inventario()] : []);
    if (p == '/api/estoque/inventarios' && req.method == 'POST') {
      aberto = true;
      return _json(inventario(), status: 201);
    }
    if (p == '/api/estoque/inventarios/i1/itens/p3' && req.method == 'PUT') {
      final contado = (corpo!['contado'] as num).toDouble();
      itens['p3'] = {
        'produtoId': 'p3', 'produtoCodigo': 3, 'produtoNome': 'Leite integral 1L', 'unidade': 'UN',
        'contado': contado, 'saldoNaContagem': 30.0, 'diferenca': contado - 30,
        'valorDaDiferenca': (contado - 30) * 4.1, 'contadoEm': '2026-12-19T12:05:00Z',
      };
      return _json(inventario());
    }
    if (p == '/api/estoque/inventarios/i1/itens/p3' && req.method == 'DELETE') {
      itens.remove('p3');
      return _json(inventario());
    }
    if (p == '/api/estoque/inventarios/i1/aplicar') {
      if (respostaDoAplicar != null) return respostaDoAplicar!;
      situacao = 'Aplicado';
      aberto = true;
      return _json(inventario());
    }
    if (p == '/api/estoque/inventarios/i1/cancelar') {
      situacao = 'Cancelado';
      return _json(inventario());
    }
    return http.Response('', 404);
  });
}

Future<_ApiFalsa> _abrir(WidgetTester tester, {bool jaAberto = false, bool comLeiteContado = false}) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final falsa = _ApiFalsa()..aberto = jaAberto;
  if (comLeiteContado) {
    falsa.itens['p3'] = {
      'produtoId': 'p3', 'produtoCodigo': 3, 'produtoNome': 'Leite integral 1L', 'unidade': 'UN', 'contado': 4.0,
      'saldoNaContagem': 30.0, 'diferenca': -26.0, 'valorDaDiferenca': -106.6, 'contadoEm': '2026-12-19T12:05:00Z',
    };
  }
  final api = ApiCliente(cliente: falsa.cliente, baseUrl: 'https://api.teste')..sessao = sessaoAdmin;
  await tester.pumpWidget(MaterialApp(
    theme: temaEscuro(),
    home: Scaffold(
      body: Builder(
        builder: (c) => TextButton(
          onPressed: () => showDialog<void>(context: c, builder: (_) => ContagemDeEstoqueDialogo(api: api)),
          child: const Text('abrir'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  return falsa;
}

void main() {
  testWidgets('sem contagem aberta: inicia com a observação e já fica contando', (tester) async {
    final api = await _abrir(tester);
    expect(find.byKey(const Key('inventarioVazio')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('observacaoInventario')), 'Contagem de dezembro');
    await tester.tap(find.byKey(const Key('iniciarInventario')));
    await tester.pumpAndSettle();

    expect(api.pedidos.last.corpo, {'observacao': 'Contagem de dezembro'});
    expect(find.text('Inventário nº 4: contando'), findsOneWidget);
    expect(find.byKey(const Key('contagemVazia')), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('aplicarInventario'))).onPressed, isNull);
  });

  testWidgets('busca o produto, registra a contagem e mostra a diferença; remover tira da lista', (tester) async {
    final api = await _abrir(tester, jaAberto: true);

    await tester.enterText(find.byKey(const Key('buscaContagem')), 'leite');
    await tester.tap(find.byKey(const Key('procurarContagem')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('quantidadeContada')), '25');
    await tester.tap(find.byKey(const Key('registrarContagem')));
    await tester.pumpAndSettle();

    expect(api.pedidos.lastWhere((p) => p.metodo == 'PUT').corpo, {'contado': 25.0});
    expect(find.byKey(const Key('itemContado-p3')), findsOneWidget);
    expect(find.text('Sistema 30'), findsOneWidget);
    expect(find.text('Contado 25'), findsOneWidget);
    expect(find.text('−5 UN'), findsOneWidget);
    expect(find.text('Leite integral 1L: 25 contado.'), findsOneWidget);
    expect(find.byKey(const Key('quantidadeContada')), findsNothing);

    await tester.tap(find.byKey(const Key('removerItem-p3')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('itemContado-p3')), findsNothing);
    expect(find.byKey(const Key('contagemVazia')), findsOneWidget);
  });

  testWidgets('mais de um resultado pede para escolher; quantidade inválida avisa', (tester) async {
    final api = await _abrir(tester, jaAberto: true);

    await tester.enterText(find.byKey(const Key('buscaContagem')), 'l');
    await tester.tap(find.byKey(const Key('procurarContagem')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('resultadoContagem-p3')), findsOneWidget);
    expect(find.byKey(const Key('resultadoContagem-p5')), findsOneWidget);

    await tester.tap(find.byKey(const Key('resultadoContagem-p3')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('quantidadeContada')), 'abc');
    await tester.tap(find.byKey(const Key('registrarContagem')));
    await tester.pumpAndSettle();
    expect(find.text('Digite quanto tem na prateleira (0 ou mais).'), findsOneWidget);
    expect(api.pedidos.where((p) => p.metodo == 'PUT'), isEmpty);
  });

  testWidgets('aplicar pede confirmação, avisa que não tem volta e manda o pedido', (tester) async {
    final api = await _abrir(tester, jaAberto: true);
    await tester.enterText(find.byKey(const Key('buscaContagem')), 'leite');
    await tester.tap(find.byKey(const Key('procurarContagem')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('quantidadeContada')), '25');
    await tester.tap(find.byKey(const Key('registrarContagem')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('aplicarInventario')));
    await tester.pumpAndSettle();
    expect(find.text('Aplicar o inventário nº 4?'), findsOneWidget);
    expect(find.textContaining('Isso não tem volta'), findsOneWidget);
    expect(api.pedidos.where((p) => p.caminho.endsWith('/aplicar')), isEmpty);

    await tester.tap(find.byKey(const Key('confirmarInventario')));
    await tester.pumpAndSettle();
    expect(api.pedidos.where((p) => p.caminho.endsWith('/aplicar')), hasLength(1));
    expect(find.text('Inventário nº 4 aplicado.'), findsOneWidget);
  });

  testWidgets('erro da API aparece e a contagem continua aberta', (tester) async {
    final api = await _abrir(tester, jaAberto: true, comLeiteContado: true);
    api.respostaDoAplicar = _json({'detail': 'Leite integral 1L: conte de novo este produto.'}, status: 409);

    await tester.tap(find.byKey(const Key('aplicarInventario')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmarInventario')));
    await tester.pumpAndSettle();

    expect(find.text('Leite integral 1L: conte de novo este produto.'), findsOneWidget);
    expect(find.text('Inventário nº 4: contando'), findsOneWidget);
  });
}
