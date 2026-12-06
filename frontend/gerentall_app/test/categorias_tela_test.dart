import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

Map<String, Object?> _produto(int codigo, String? categoriaId) => {
      'id': 'p$codigo', 'codigo': codigo, 'nome': 'Produto $codigo', 'unidade': 'UN', 'categoriaId': categoriaId,
      'precoCusto': 1.0, 'precoVenda': 2.0, 'margemPercentual': 50.0, 'estoqueMinimo': 0.0, 'ativo': true,
    };

class _Api {
  final pedidos = <({String metodo, Uri url, Map<String, dynamic>? corpo})>[];
  http.Response? respostaDoSalvar;
  List<Map<String, Object?>> categorias = [
    {'id': 'c1', 'nome': 'Bebidas', 'ativo': true},
    {'id': 'c2', 'nome': 'Laticínios', 'ativo': true},
    {'id': 'c3', 'nome': 'Frios', 'ativo': true},
  ];

  late final cliente = MockClient((req) async {
    final corpo = req.body.isEmpty ? null : jsonDecode(req.body) as Map<String, dynamic>;
    pedidos.add((metodo: req.method, url: req.url, corpo: corpo));
    final p = req.url.path;
    if (req.method == 'GET' && p == '/api/categorias') {
      final inativas = req.url.queryParameters['incluirInativas'] == 'true';
      return _json([
        ...categorias,
        if (inativas) {'id': 'c9', 'nome': 'Sazonais', 'ativo': false},
      ]);
    }
    if (p == '/api/produtos') return _json([_produto(1, 'c1'), _produto(2, 'c1'), _produto(3, 'c3'), _produto(4, null)]);
    if (req.method == 'POST' && p == '/api/categorias') {
      return respostaDoSalvar ?? _json({'id': 'c4', 'nome': corpo!['nome'], 'ativo': true}, status: 201);
    }
    if (req.method == 'PUT') return _json({'id': 'c1', 'nome': corpo!['nome'], 'ativo': true});
    if (req.method == 'POST') return http.Response('', 204);
    return http.Response('', 404);
  });
}

Future<_Api> _abrir(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _Api();
  await tester.pumpWidget(GerentAllApp(
    api: ApiCliente(cliente: api.cliente, baseUrl: 'https://api.teste'),
    relogioAoVivo: false,
    sessaoInicial: sessaoAdmin,
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Categorias').first);
  await tester.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('mostra as categorias com quantos produtos cada uma tem', (tester) async {
    await _abrir(tester);

    expect(find.text('Bebidas'), findsOneWidget);
    expect(find.text('2 produtos'), findsOneWidget);
    expect(find.text('1 produto'), findsOneWidget);
    expect(find.text('0 produtos'), findsOneWidget);
  });

  testWidgets('busca ignora acento e mostrar inativas pede para a API', (tester) async {
    final api = await _abrir(tester);

    await tester.enterText(find.byKey(const Key('buscaCategoria')), 'laticinios');
    await tester.pump();
    expect(find.text('Laticínios'), findsOneWidget);
    expect(find.text('Bebidas'), findsNothing);

    await tester.enterText(find.byKey(const Key('buscaCategoria')), '');
    await tester.tap(find.text('Mostrar inativas'));
    await tester.pumpAndSettle();
    expect(api.pedidos.last.url.path, '/api/produtos');
    expect(find.text('0 produtos · inativa'), findsOneWidget);
  });

  testWidgets('nova categoria e nome repetido mostrando o erro da API', (tester) async {
    final api = await _abrir(tester);

    api.respostaDoSalvar = _json({'detail': 'Já existe uma categoria chamada "Bebidas".'}, status: 409);
    await tester.tap(find.byKey(const Key('novaCategoria')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('nomeCategoria')), 'bebidas');
    await tester.tap(find.byKey(const Key('salvarCategoria')));
    await tester.pumpAndSettle();
    expect(find.text('Já existe uma categoria chamada "Bebidas".'), findsOneWidget);

    api.respostaDoSalvar = null;
    await tester.enterText(find.byKey(const Key('nomeCategoria')), 'Hortifruti');
    await tester.tap(find.byKey(const Key('salvarCategoria')));
    await tester.pumpAndSettle();
    expect(api.pedidos.where((p) => p.metodo == 'POST' && p.url.path == '/api/categorias').last.corpo!['nome'], 'Hortifruti');
    expect(find.byKey(const Key('nomeCategoria')), findsNothing);   // fechou
  });

  testWidgets('editar renomeia e desativa', (tester) async {
    final api = await _abrir(tester);

    await tester.tap(find.text('Bebidas'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 produtos usam esta categoria'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('nomeCategoria')), 'Bebidas e sucos');
    await tester.tap(find.byKey(const Key('salvarCategoria')));
    await tester.pumpAndSettle();
    expect(api.pedidos.singleWhere((p) => p.metodo == 'PUT').corpo!['nome'], 'Bebidas e sucos');

    await tester.tap(find.text('Frios'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ativarOuDesativarCategoria')));
    await tester.pumpAndSettle();
    expect(api.pedidos.any((p) => p.url.path == '/api/categorias/c3/desativar'), isTrue);
  });
}
