import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/servidores.dart';
import 'package:gerentall_app/versao.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

http.Response _json(Object corpo) => http.Response.bytes(
      utf8.encode(jsonEncode(corpo)),
      200,
      headers: {'content-type': 'application/json'},
    );

final _api = MockClient((req) async {
  switch (req.url.path) {
    case '/health/live':
      return http.Response('Healthy', 200);
    case '/api/sistema/versao':
      return _json({'versao': '1.0.0', 'ambiente': 'Production'});
    case '/api/fornecedores':
      return _json([]);
  }
  return http.Response('', 404);
});

Future<PreferenciasDeServidor> _abrirConfiguracoes(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final servidor = PreferenciasDeServidor(urlTeste: 'http://100.76.1.2:8090');
  await tester.pumpWidget(GerentAllApp(
    api: ApiCliente(cliente: _api, baseUrl: 'https://api.teste'),
    relogioAoVivo: false,
    sessaoInicial: sessaoAdmin,
    servidor: servidor,
  ));
  await tester.pumpAndSettle();

  await tester.tap(find.byKey(const Key('menuUsuario')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Configurações'));
  await tester.pumpAndSettle();
  return servidor;
}

void main() {
  test('a versão do app é a mesma do pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final versao = RegExp(r'^version:\s*([\d.]+)', multiLine: true).firstMatch(pubspec)!.group(1);
    expect(versaoDoApp, versao);
  });

  testWidgets('clicar no nome mostra o balão com Configurações', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GerentAllApp(
      api: ApiCliente(cliente: _api, baseUrl: 'https://api.teste'),
      relogioAoVivo: false,
      sessaoInicial: sessaoAdmin,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Villela'));
    await tester.pumpAndSettle();

    expect(find.text('Configurações'), findsOneWidget);
  });

  testWidgets('a tela mostra servidor, versões e usuário', (tester) async {
    await _abrirConfiguracoes(tester);

    expect(find.text('Servidor principal'), findsOneWidget);
    expect(find.text('https://api.teste'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Versão do programa'), findsOneWidget);
    expect(find.text(versaoDoApp), findsWidgets);
    expect(find.text('Production'), findsOneWidget);
    expect(find.text('Villela (Admin)'), findsOneWidget);
    expect(find.text('Sistema  /  '), findsNothing); // é um TextSpan
  });

  testWidgets('abre a política de privacidade e os termos', (tester) async {
    await _abrirConfiguracoes(tester);

    // O bloco de privacidade fica embaixo do de Banco de dados (só o Admin vê).
    await tester.ensureVisible(find.text('Política de privacidade'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Política de privacidade'));
    await tester.pumpAndSettle();
    expect(find.text('Quem cuida dos seus dados'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Seus direitos (art. 18 da LGPD)'),
      200,
      scrollable: find.descendant(of: find.byType(Dialog), matching: find.byType(Scrollable)).first,
    );
    expect(find.text('Seus direitos (art. 18 da LGPD)'), findsOneWidget);
    await tester.tap(find.byTooltip('Fechar'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Termos de uso'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Termos de uso'));
    await tester.pumpAndSettle();
    expect(find.text('Sua conta'), findsOneWidget);
  });

  testWidgets('trocar servidor salva a escolha e pede login de novo', (tester) async {
    final servidor = await _abrirConfiguracoes(tester);

    await tester.tap(find.text('Trocar servidor'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('urlTrocarServidor')), findsOneWidget); // já sugere o de teste
    await tester.tap(find.text('Trocar e entrar de novo'));
    await tester.pumpAndSettle();

    expect(find.text('Entre para continuar'), findsOneWidget);
    expect(servidor.usarTeste, isTrue);
    final interruptor = tester.widget<Switch>(find.byKey(const Key('usarServidorTeste')));
    expect(interruptor.value, isTrue);
  });

  testWidgets('fechar a troca de servidor não sai da conta', (tester) async {
    await _abrirConfiguracoes(tester);

    await tester.tap(find.text('Trocar servidor'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Fechar'));
    await tester.pumpAndSettle();

    expect(find.text('Boas-vindas, Administrador'), findsOneWidget);
  });
}
