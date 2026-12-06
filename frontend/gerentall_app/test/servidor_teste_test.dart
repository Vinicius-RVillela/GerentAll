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

    test('este computador e o Tailscale em IPv6 contam como protegidos', () {
      expect(semCriptografia('http://127.0.0.2:5280'), isFalse);
      expect(semCriptografia('http://[::1]:5280'), isFalse);
      expect(semCriptografia('http://[fd7a:115c:a1e0::1]:8090'), isFalse);
    });

    test('endereços parecidos com os protegidos continuam bloqueados', () {
      expect(semCriptografia('http://100.76.1.2.exemplo.com:8090'), isTrue);
      expect(semCriptografia('http://ts.net.exemplo.com'), isTrue);
      expect(semCriptografia('http://100.200.1.2:8090'), isTrue);   // fora de 100.64/10
      expect(semCriptografia('http://[fe80::1]:8090'), isTrue);
      expect(semCriptografia('http://localhost.exemplo.com'), isTrue);
    });
  });

  group('ApiCliente', () {
    test('não manda senha por http aberto na rede da loja', () async {
      final api = _ApiFalsa();
      final cliente = ApiCliente(cliente: api.cliente, baseUrl: 'http://192.168.0.50:8090');

      await expectLater(
        cliente.entrar('Villela', 'segredo123'),
        throwsA(isA<ApiException>().having((e) => e.mensagem, 'mensagem', mensagemSemCriptografia)),
      );
      expect(api.hosts, isEmpty);   // nada saiu do aparelho
    });

    test('manda pelo Tailscale e por https', () async {
      final api = _ApiFalsa();
      await ApiCliente(cliente: api.cliente, baseUrl: _urlTeste).entrar('Villela', 'x');
      await ApiCliente(cliente: api.cliente, baseUrl: 'https://192.168.0.50').entrar('Villela', 'x');
      expect(api.hosts, ['100.76.1.2:8090', '192.168.0.50:443']);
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

    expect(find.text(mensagemSemCriptografia), findsOneWidget);
  });

  testWidgets('endereço sem Tailscale e sem https não deixa entrar', (tester) async {
    final api = await _abrir(tester, PreferenciasDeServidor(usarTeste: true, urlTeste: 'http://192.168.0.50:8090'));

    await _entrar(tester);

    expect(api.hosts, isEmpty);
    expect(find.text('Servidor de teste'), findsNothing);
    // O aviso embaixo do endereço e o erro do login.
    expect(find.text(mensagemSemCriptografia), findsNWidgets(2));
  });
}
