import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

const _distribuidora = {
  'id': '33e6bc52-e2dd-11f1-8ea1-d71e12fec3d8',
  'documento': '11222333000181',
  'documentoFormatado': '11.222.333/0001-81',
  'razaoSocial': 'Distribuidora Exemplo LTDA',
  'nomeFantasia': 'Distribuidora Exemplo',
  'telefone': '(31) 0000-0001',
  'email': null,
  'ativo': true,
};

const _atacado = {
  'id': '0199a1b2-0000-7000-8000-000000000002',
  'documento': '04252011000110',
  'documentoFormatado': '04.252.011/0001-10',
  'razaoSocial': 'Atacado Dois',
  'nomeFantasia': null,
  'telefone': null,
  'email': null,
  'ativo': false,
};

/// Monta o app com uma API falsa e guarda as URLs pedidas.
Future<List<Uri>> _abrirApp(
  WidgetTester tester,
  http.Response Function(Uri uri) responder,
) async {
  // Janela do tamanho de um notebook (o padrão dos testes é 800x600).
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final pedidas = <Uri>[];
  final falso = MockClient((req) async {
    pedidas.add(req.url);
    return responder(req.url);
  });
  await tester.pumpWidget(
    GerentAllApp(
      api: ApiCliente(cliente: falso, baseUrl: 'https://api.teste'),
      relogioAoVivo: false,
      sessaoInicial: sessaoAdmin,
    ),
  );
  await tester.pumpAndSettle();
  // O app abre no Início: daqui em diante só contam os pedidos da tela de fornecedores.
  pedidas.clear();
  await tester.tap(find.text('Fornecedores').first);
  await tester.pumpAndSettle();
  return pedidas;
}

http.Response _json(Object corpo, {int status = 200}) => http.Response.bytes(
      utf8.encode(jsonEncode(corpo)),
      status,
      headers: {'content-type': 'application/json'},
    );

void main() {
  testWidgets('mostra os fornecedores devolvidos pela API', (tester) async {
    await _abrirApp(tester, (_) => _json([_distribuidora]));

    expect(find.text('Distribuidora Exemplo'), findsOneWidget);
    expect(find.text('Distribuidora Exemplo LTDA'), findsOneWidget);
    expect(find.text('11.222.333/0001-81'), findsOneWidget);
    expect(find.text('Ativo'), findsOneWidget);
  });

  testWidgets('sem nome fantasia, mostra a razão social', (tester) async {
    await _abrirApp(tester, (_) => _json([_atacado]));

    expect(find.text('Atacado Dois'), findsOneWidget);
    expect(find.text('Inativo'), findsOneWidget);
  });

  testWidgets('lista vazia mostra o aviso', (tester) async {
    await _abrirApp(tester, (_) => _json([]));

    expect(find.text('Nenhum fornecedor encontrado'), findsOneWidget);
  });

  testWidgets('erro da API mostra a mensagem do ProblemDetails', (tester) async {
    await _abrirApp(
      tester,
      (_) => _json({'title': 'Erro', 'detail': 'Banco indisponível.'},
          status: 500),
    );

    expect(find.text('Banco indisponível.'), findsOneWidget);
    expect(find.text('Tentar de novo'), findsOneWidget);
  });

  testWidgets('a busca manda o termo para a API depois de parar de digitar',
      (tester) async {
    final pedidas = await _abrirApp(tester, (_) => _json([]));

    await tester.enterText(find.byType(TextField), 'atacado');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(pedidas.last.path, '/api/fornecedores');
    expect(pedidas.last.queryParameters['busca'], 'atacado');
  });

  testWidgets('o filtro pede os inativos para a API', (tester) async {
    final pedidas = await _abrirApp(tester, (_) => _json([]));

    await tester.tap(find.text('Mostrar inativos'));
    await tester.pumpAndSettle();

    expect(pedidas.last.queryParameters['incluirInativos'], 'true');
  });
}
