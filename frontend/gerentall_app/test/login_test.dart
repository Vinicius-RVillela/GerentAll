import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// API falsa: aceita "Villela"/"senha-certa" e "Ana"/"senha-da-ana".
/// Depois de uma troca de senha, só a senha nova vale.
class _ApiFalsa {
  final pedidos = <http.Request>[];
  final senhas = {'villela': 'senha-certa', 'ana': 'senha-da-ana'};
  final perfis = {'villela': ('Villela', 'Admin'), 'ana': ('Ana Souza', 'Operador')};

  late final cliente = MockClient((req) async {
    pedidos.add(req);
    final corpo = req.body.isEmpty ? <String, dynamic>{} : jsonDecode(req.body) as Map<String, dynamic>;
    final login = (corpo['login'] as String? ?? '').toLowerCase();

    switch (req.url.path) {
      case '/api/autenticacao/entrar':
        if (senhas[login] != corpo['senha']) {
          return _json({'detail': 'Usuário ou senha inválidos.'}, 401);
        }
        final (nome, perfil) = perfis[login]!;
        return _json({
          'token': 'token-$login',
          'expiraEmUtc': '2030-01-01T00:00:00Z',
          'nome': nome,
          'perfil': perfil,
        }, 200);
      case '/api/autenticacao/esqueci-senha':
        return _json({'mensagem': 'ok'}, 202);
      case '/api/autenticacao/redefinir-senha':
        if (corpo['codigo'] != '123456') {
          return _json({'detail': 'Código inválido ou expirado.'}, 400);
        }
        senhas[login] = corpo['novaSenha'] as String;
        return http.Response('', 204);
      case '/api/fornecedores':
        return req.headers['Authorization'] == null
            ? http.Response('', 401)
            : _json([], 200);
    }
    return http.Response('', 404);
  });

  static http.Response _json(Object corpo, int status) =>
      http.Response.bytes(utf8.encode(jsonEncode(corpo)), status,
          headers: {'content-type': 'application/json'});
}

Future<_ApiFalsa> _abrir(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final api = _ApiFalsa();
  await tester.pumpWidget(GerentAllApp(
    api: ApiCliente(cliente: api.cliente, baseUrl: 'https://api.teste'),
    relogioAoVivo: false,
  ));
  await tester.pumpAndSettle();
  return api;
}

Future<void> _entrar(WidgetTester tester, String login, String senha) async {
  await tester.enterText(find.byKey(const Key('login')), login);
  await tester.enterText(find.byKey(const Key('senha')), senha);
  await tester.tap(find.text('Entrar'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('o app abre na tela de login', (tester) async {
    await _abrir(tester);

    expect(find.text('Entre para continuar'), findsOneWidget);
    expect(find.text('Esqueci minha senha'), findsOneWidget);
  });

  testWidgets('o administrador entra e vê as boas-vindas de Administrador', (tester) async {
    final api = await _abrir(tester);

    await _entrar(tester, 'Villela', 'senha-certa');

    expect(find.text('Boas-vindas, Administrador'), findsOneWidget);
    expect(find.text('Fornecedores'), findsWidgets);
    // A primeira tela depois do login é o Início, que já pede o painel com o token
    // (o menu pede a lista de módulos logo depois, para saber se mostra a NFC-e).
    final pedidoDoPainel = api.pedidos.lastWhere((p) => p.url.path == '/api/painel');
    expect(pedidoDoPainel.headers['Authorization'], 'Bearer token-villela');
  });

  testWidgets('outro perfil vê o próprio nome, não "Administrador"', (tester) async {
    await _abrir(tester);

    await _entrar(tester, 'Ana', 'senha-da-ana');

    expect(find.text('Boas-vindas, Ana'), findsOneWidget);
    expect(find.textContaining('Administrador'), findsNothing);
  });

  testWidgets('senha errada mostra a mensagem da API', (tester) async {
    await _abrir(tester);

    await _entrar(tester, 'Villela', 'errada');

    expect(find.text('Usuário ou senha inválidos.'), findsOneWidget);
    expect(find.text('Entre para continuar'), findsOneWidget);
  });

  testWidgets('sair volta para o login', (tester) async {
    await _abrir(tester);
    await _entrar(tester, 'Villela', 'senha-certa');

    await tester.tap(find.byTooltip('Sair'));
    await tester.pumpAndSettle();

    expect(find.text('Entre para continuar'), findsOneWidget);
  });

  testWidgets('esqueci a senha: código do e-mail, senha nova e login com ela', (tester) async {
    final api = await _abrir(tester);
    await tester.enterText(find.byKey(const Key('login')), 'Villela');

    await tester.tap(find.text('Esqueci minha senha'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar código'));
    await tester.pumpAndSettle();
    expect(api.pedidos.last.url.path, '/api/autenticacao/esqueci-senha');

    await tester.enterText(find.byKey(const Key('codigo')), '123456');
    await tester.enterText(find.byKey(const Key('novaSenha')), 'senha-nova-1');
    await tester.enterText(find.byKey(const Key('confirmacao')), 'senha-nova-1');
    await tester.tap(find.text('Mudar senha').last);
    await tester.pumpAndSettle();

    expect(find.text('Senha alterada. Entre com a senha nova.'), findsOneWidget);
    expect(find.byKey(const Key('codigo')), findsNothing); // a janela fechou

    await _entrar(tester, 'Villela', 'senha-certa');
    expect(find.text('Usuário ou senha inválidos.'), findsOneWidget);

    await _entrar(tester, 'Villela', 'senha-nova-1');
    expect(find.text('Boas-vindas, Administrador'), findsOneWidget);
  });

  testWidgets('código errado mostra o erro e não fecha a janela', (tester) async {
    await _abrir(tester);
    await tester.tap(find.text('Esqueci minha senha'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('loginRedefinir')), 'Villela');
    await tester.tap(find.text('Enviar código'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('codigo')), '999999');
    await tester.enterText(find.byKey(const Key('novaSenha')), 'senha-nova-1');
    await tester.enterText(find.byKey(const Key('confirmacao')), 'senha-nova-1');
    await tester.tap(find.text('Mudar senha').last);
    await tester.pumpAndSettle();

    expect(find.text('Código inválido ou expirado.'), findsOneWidget);
    expect(find.byKey(const Key('codigo')), findsOneWidget);
  });

  testWidgets('senhas diferentes não chegam a ir para a API', (tester) async {
    final api = await _abrir(tester);
    await tester.tap(find.text('Esqueci minha senha'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('loginRedefinir')), 'Villela');
    await tester.tap(find.text('Enviar código'));
    await tester.pumpAndSettle();
    final antes = api.pedidos.length;

    await tester.enterText(find.byKey(const Key('codigo')), '123456');
    await tester.enterText(find.byKey(const Key('novaSenha')), 'senha-nova-1');
    await tester.enterText(find.byKey(const Key('confirmacao')), 'senha-nova-2');
    await tester.tap(find.text('Mudar senha').last);
    await tester.pumpAndSettle();

    expect(find.text('As duas senhas não são iguais.'), findsOneWidget);
    expect(api.pedidos.length, antes);
  });

  testWidgets('fechar a janela de troca não muda nada', (tester) async {
    await _abrir(tester);
    await tester.tap(find.text('Esqueci minha senha'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Fechar'));
    await tester.pumpAndSettle();

    expect(find.text('Entre para continuar'), findsOneWidget);
    expect(find.textContaining('Senha alterada'), findsNothing);
  });
}
