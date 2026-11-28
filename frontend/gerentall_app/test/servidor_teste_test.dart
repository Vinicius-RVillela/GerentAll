import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/servidores.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _urlTeste = 'http://100.76.1.2:8090';

/// API falsa que responde em qualquer endereço e anota qual foi usado.
class _ApiFalsa {
  final hosts = <String>[];
  String healthDoTeste = 'Healthy';

  late final cliente = MockClient((req) async {
    hosts.add('${req.url.host}:${req.url.port}');
    switch (req.url.path) {
      case '/health/live':
        return http.Response(healthDoTeste, 200);
      case '/api/autenticacao/entrar':
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'token': 't',
            'expiraEmUtc': '2030-01-01T00:00:00Z',
            'nome': 'Villela',
            'perfil': 'Admin',
          })),
          200,
          headers: {'content-type': 'application/json'},
        );
      case '/api/fornecedores':
        return http.Response('[]', 200, headers: {'content-type': 'application/json'});
    }
    return http.Response('', 404);
  });
}

Future<_ApiFalsa> _abrir(WidgetTester tester, PreferenciasDeServidor servidor) async {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final api = _ApiFalsa();
  await tester.pumpWidget(GerentAllApp(
    api: ApiCliente(cliente: api.cliente),
    relogioAoVivo: false,
    servidor: servidor,
  ));
  await tester.pumpAndSettle();
  return api;
}

Future<void> _entrar(WidgetTester tester) async {
  await tester.enterText(find.byKey(const Key('login')), 'Villela');
  await tester.enterText(find.byKey(const Key('senha')), 'qualquer');
  await tester.tap(find.text('Entrar'));
  await tester.pumpAndSettle();
}

void main() {
  group('endereços', () {
    test('aceita http e https com host', () {
      expect(validarUrl('http://100.76.1.2:8090'), isNull);
      expect(validarUrl('https://zimaos.exemplo.ts.net'), isNull);
      expect(validarUrl('100.76.1.2:8090'), isNotNull);
      expect(validarUrl('ftp://servidor'), isNotNull);
      expect(validarUrl(''), isNotNull);
    });

    test('avisa quando a senha iria sem criptografia', () {
      expect(semCriptografia('http://100.76.1.2:8090'), isFalse); // Tailscale
      expect(semCriptografia('http://zimaos.exemplo.ts.net:8090'), isFalse);
      expect(semCriptografia('http://localhost:5272'), isFalse);
      expect(semCriptografia('https://192.168.0.10'), isFalse);
      expect(semCriptografia('http://192.168.0.50:8090'), isTrue);
    });
  });

  testWidgets('por padrão usa o servidor principal, sem selo de teste', (tester) async {
    final api = await _abrir(tester, PreferenciasDeServidor());

    await _entrar(tester);

    expect(api.hosts.first, 'localhost:5272');
    expect(find.text('Servidor de teste'), findsNothing);
  });

  testWidgets('com o servidor de teste ligado, entra por ele e mostra o selo', (tester) async {
    final servidor = PreferenciasDeServidor(urlTeste: _urlTeste);
    final api = await _abrir(tester, servidor);

    await tester.tap(find.byKey(const Key('usarServidorTeste')));
    await tester.pumpAndSettle();
    await _entrar(tester);

    expect(api.hosts, everyElement('100.76.1.2:8090'));
    expect(find.text('Servidor de teste'), findsOneWidget);
    expect(servidor.usarTeste, isTrue);
  });

  testWidgets('a escolha salva abre o login já no servidor de teste', (tester) async {
    await _abrir(tester, PreferenciasDeServidor(usarTeste: true, urlTeste: _urlTeste));

    expect(find.byKey(const Key('urlTeste')), findsOneWidget);
    expect(find.text(_urlTeste), findsOneWidget);
  });

  testWidgets('endereço inválido não deixa entrar', (tester) async {
    final api = await _abrir(tester, PreferenciasDeServidor(usarTeste: true, urlTeste: 'zimaos'));

    await _entrar(tester);

    expect(find.text('Use um endereço como http://100.x.y.z:8090'), findsOneWidget);
    expect(api.hosts, isEmpty);
  });

  testWidgets('testar conexão diferencia a API de outro serviço na mesma porta', (tester) async {
    final api = await _abrir(tester, PreferenciasDeServidor(usarTeste: true, urlTeste: _urlTeste));

    await tester.tap(find.text('Testar conexão'));
    await tester.pumpAndSettle();
    expect(find.text('A API respondeu.'), findsOneWidget);

    api.healthDoTeste = '<!DOCTYPE html><title>Login - Adminer</title>';
    await tester.tap(find.text('Testar conexão'));
    await tester.pumpAndSettle();
    expect(find.text('A API não respondeu nesse endereço.'), findsOneWidget);
  });

  testWidgets('endereço sem Tailscale e sem https mostra o aviso', (tester) async {
    await _abrir(tester, PreferenciasDeServidor(usarTeste: true, urlTeste: 'http://192.168.0.50:8090'));

    expect(find.textContaining('a senha iria aberta pela rede'), findsOneWidget);
  });
}
