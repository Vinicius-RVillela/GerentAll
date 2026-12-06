import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/api/certificado_fixado.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/modelos/conexao_celular.dart';
import 'package:gerentall_app/modelos/sessao.dart';
import 'package:gerentall_app/servidores.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

final _cert = 'ab' * 32;

String _qr(List<String> enderecos, {String? certificado}) =>
    jsonEncode({'gerentall': 1, 'enderecos': enderecos, 'certificado': certificado ?? _cert});

http.Response _json(Object corpo) => http.Response.bytes(
      utf8.encode(jsonEncode(corpo)),
      200,
      headers: {'content-type': 'application/json'},
    );

/// API falsa: só responde nos [hostsNoAr]; anota cada host chamado.
class _ApiFalsa {
  _ApiFalsa({this.hostsNoAr = const {'192.168.0.10'}, this.conexao});

  final Set<String> hostsNoAr;
  final Map<String, Object?>? conexao;
  final hosts = <String>[];

  late final cliente = MockClient((req) async {
    hosts.add(req.url.host);
    if (req.url.host != 'localhost' && !hostsNoAr.contains(req.url.host)) {
      throw const SocketException('sem rota');
    }
    switch (req.url.path) {
      case '/health/live':
        return http.Response('Healthy', 200);
      case '/api/autenticacao/entrar':
        return _json({'token': 't', 'expiraEmUtc': '2030-01-01T00:00:00Z', 'nome': 'Villela', 'perfil': 'Gerente'});
      case '/api/sistema/versao':
        return _json({'versao': '1.0.0', 'ambiente': 'Production'});
      case '/api/sistema/celular':
        return _json(conexao ?? {'ativa': false, 'enderecos': [], 'certificado': null});
      case '/api/fornecedores':
      case '/api/produtos':
        return _json([]);
    }
    return http.Response('', 404);
  });
}

void main() {
  group('convite do QR code', () {
    test('lê o que o computador gera', () {
      final convite = ConviteDaLoja(enderecos: ['https://192.168.0.10:5281'], certificado: 'cd' * 32);

      final lido = ConviteDaLoja.ler(convite.paraQr())!;

      expect(lido.enderecos, ['https://192.168.0.10:5281']);
      expect(lido.certificado, 'cd' * 32);
    });

    test('recusa QR que não é do GerentAll, http e certificado estranho', () {
      expect(ConviteDaLoja.ler('7891234567895'), isNull);
      expect(ConviteDaLoja.ler('https://site.com.br/promo'), isNull);
      expect(ConviteDaLoja.ler(_qr(['http://192.168.0.10:5281'])), isNull);
      expect(ConviteDaLoja.ler(_qr(['https://192.168.0.10:5281'], certificado: 'xyz')), isNull);
      expect(ConviteDaLoja.ler(_qr([])), isNull);
      expect(ConviteDaLoja.ler(jsonEncode({'gerentall': 2, 'enderecos': ['https://a'], 'certificado': _cert})),
          isNull);
    });

    test('a API desligada não gera convite', () {
      final desligada = ConexaoDoCelular.fromJson({'ativa': false, 'enderecos': [], 'certificado': null});
      final semRede = ConexaoDoCelular.fromJson({'ativa': true, 'enderecos': [], 'certificado': _cert});

      expect(desligada.convite, isNull);
      expect(semRede.convite, isNull);
    });
  });

  test('o certificado só confere com a mesma impressão digital', () {
    final der = utf8.encode('certificado de mentira');
    final impressao = sha256.convert(der).toString();

    expect(certificadoConfere(der, impressao), isTrue);
    expect(certificadoConfere(der, impressao.toUpperCase()), isTrue);
    expect(certificadoConfere(utf8.encode('outro'), impressao), isFalse);
  });

  group('celular na tela de login', () {
    Future<(_ApiFalsa, ApiCliente, PreferenciasDeServidor, List<String>)> abrir(
      WidgetTester tester, {
      required String? qr,
      Set<String> hostsNoAr = const {'192.168.0.10'},
      bool celular = true,
    }) async {
      final api = _ApiFalsa(hostsNoAr: hostsNoAr);
      final fixados = <String>[];
      final cliente = ApiCliente(
        cliente: api.cliente,
        clienteFixado: (c) {
          fixados.add(c);
          return api.cliente;
        },
      );
      final servidor = PreferenciasDeServidor();
      await tester.pumpWidget(GerentAllApp(
        api: cliente,
        relogioAoVivo: false,
        servidor: servidor,
        celular: celular,
        lerQr: (_) async => qr,
      ));
      await tester.pumpAndSettle();
      return (api, cliente, servidor, fixados);
    }

    testWidgets('lê o QR, acha o computador no Wi-Fi e entra por https com o certificado fixado',
        (tester) async {
      final (api, cliente, servidor, fixados) = await abrir(tester,
          qr: _qr(['https://10.0.0.5:5281', 'https://192.168.0.10:5281']));
      expect(find.text('Celular ainda não conectado à loja'), findsOneWidget);

      await tester.tap(find.byKey(const Key('conectarLoja')));
      await tester.pumpAndSettle();

      expect(find.text('Loja: 192.168.0.10'), findsOneWidget);
      expect(servidor.urlLoja, 'https://192.168.0.10:5281');
      expect(servidor.certificadoLoja, _cert);
      expect(cliente.certificadoFixado, _cert);
      expect(fixados, [_cert]);

      api.hosts.clear();
      await tester.enterText(find.byKey(const Key('login')), 'Villela');
      await tester.enterText(find.byKey(const Key('senha')), 'qualquer');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();

      expect(api.hosts.first, '192.168.0.10');
      expect(cliente.baseUrl, 'https://192.168.0.10:5281');
    });

    testWidgets('QR code de outra coisa avisa e não muda o servidor', (tester) async {
      final (_, cliente, servidor, _) = await abrir(tester, qr: '7891234567895');

      await tester.tap(find.byKey(const Key('conectarLoja')));
      await tester.pumpAndSettle();

      expect(find.textContaining('não é do GerentAll'), findsOneWidget);
      expect(servidor.conectadoALoja, isFalse);
      expect(cliente.certificadoFixado, isNull);
    });

    testWidgets('sem resposta em nenhum endereço, avisa e volta ao servidor de antes', (tester) async {
      final (_, cliente, servidor, _) =
          await abrir(tester, qr: _qr(['https://192.168.0.10:5281']), hostsNoAr: const {});

      await tester.tap(find.byKey(const Key('conectarLoja')));
      await tester.pumpAndSettle();

      expect(find.textContaining('não achou o computador da loja'), findsOneWidget);
      expect(servidor.conectadoALoja, isFalse);
      expect(cliente.baseUrl, urlPrincipal);
      expect(cliente.certificadoFixado, isNull);
    });

    testWidgets('voltar da câmera sem ler não faz nada', (tester) async {
      final (api, _, _, _) = await abrir(tester, qr: null);
      api.hosts.clear();

      await tester.tap(find.byKey(const Key('conectarLoja')));
      await tester.pumpAndSettle();

      expect(api.hosts, isEmpty);
      expect(find.text('Celular ainda não conectado à loja'), findsOneWidget);
    });

    testWidgets('no computador o botão do QR code não aparece', (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await abrir(tester, qr: null, celular: false);

      expect(find.byKey(const Key('conectarLoja')), findsNothing);
    });

    testWidgets('celular já conectado abre direto na loja, com o certificado fixado', (tester) async {
      final api = _ApiFalsa();
      final fixados = <String>[];
      final cliente = ApiCliente(cliente: api.cliente, clienteFixado: (c) {
        fixados.add(c);
        return api.cliente;
      });
      await tester.pumpWidget(GerentAllApp(
        api: cliente,
        relogioAoVivo: false,
        servidor: PreferenciasDeServidor(urlLoja: 'https://192.168.0.10:5281', certificadoLoja: _cert),
        celular: true,
        lerQr: (_) async => null,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Loja: 192.168.0.10'), findsOneWidget);
      expect(cliente.baseUrl, 'https://192.168.0.10:5281');
      expect(fixados, [_cert]);
    });
  });

  group('computador: Configurações → Conectar celular', () {
    Future<void> abrirConfiguracoes(WidgetTester tester, _ApiFalsa api, Sessao sessao) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GerentAllApp(
        api: ApiCliente(cliente: api.cliente, baseUrl: 'http://localhost:5280'),
        relogioAoVivo: false,
        sessaoInicial: sessao,
        servidor: PreferenciasDeServidor(),
        celular: false,
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('menuUsuario')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Configurações'));
      await tester.pumpAndSettle();
    }

    testWidgets('mostra o QR code com os endereços e o certificado', (tester) async {
      final api = _ApiFalsa(conexao: {
        'ativa': true,
        'enderecos': ['https://192.168.0.10:5281'],
        'certificado': _cert,
      });
      await abrirConfiguracoes(tester, api, sessaoAdmin);

      await tester.tap(find.byKey(const Key('conectarCelular')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('qrCelular')), findsOneWidget);
      expect(find.textContaining('https://192.168.0.10:5281'), findsOneWidget);
      expect(find.textContaining('abab abab'), findsOneWidget);
    });

    testWidgets('rede da loja desligada explica como ligar', (tester) async {
      await abrirConfiguracoes(tester, _ApiFalsa(), sessaoAdmin);

      await tester.tap(find.byKey(const Key('conectarCelular')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('qrCelular')), findsNothing);
      expect(find.textContaining('RedeDaLoja__Ativa'), findsOneWidget);
    });

    testWidgets('o Operador não vê o botão', (tester) async {
      final operador = Sessao(token: 't', nome: 'Ana', perfil: 'Operador', expiraEm: DateTime.utc(2030));
      await abrirConfiguracoes(tester, _ApiFalsa(), operador);

      expect(find.byKey(const Key('conectarCelular')), findsNothing);
    });
  });
}
