import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/pdv/chaves.dart';
import 'package:gerentall_app/pdv/controlador_de_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _principal = 'http://localhost:5272';
const _reserva = 'http://localhost:5273';

/// Duas APIs de mentira: cada uma pode estar de pé ou caída, e tudo o que chega é anotado.
class _Redes {
  final recebidos = <({String host, String metodo, String caminho, Map<String, String> cabecalhos, Object? corpo})>[];
  final caidas = <int>{};

  late final cliente = MockClient((req) async {
    if (caidas.contains(req.url.port)) throw const SocketException('caiu');
    recebidos.add((
      host: '${req.url.host}:${req.url.port}',
      metodo: req.method,
      caminho: req.url.path,
      cabecalhos: req.headers,
      corpo: req.body.isEmpty ? null : jsonDecode(req.body),
    ));
    if (req.url.path == '/health/ready') return http.Response('Healthy', 200);
    if (req.url.path == '/api/pdv/vendas') {
      return http.Response(
        jsonEncode({
          'id': 'v1', 'numero': req.url.port == 5273 ? 900000 : 1, 'total': 20.0, 'troco': 0.0,
          'finalizadaEm': '2026-12-17T10:00:00Z', 'itens': <Object>[], 'pagamentos': <Object>[],
          'subtotal': 20.0, 'desconto': 0.0, 'descontoDoCliente': 0.0, 'descontoNaVenda': 0.0,
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response('', 204);
  });
}

void main() {
  group('chave de idempotência', () {
    test('é um UUID v4 e muda a cada uma', () {
      final formato = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
      final chaves = {for (var i = 0; i < 200; i++) novoUuid()};
      expect(chaves, hasLength(200));
      expect(chaves.every(formato.hasMatch), isTrue);
    });

    test('a mesma operação tentada de novo reusa a chave; mudou o conteúdo, muda; só o sucesso apaga', () {
      var n = 0;
      final chave = ChaveDeEnvio(gerar: () => 'k${++n}');

      expect(chave.para({'pagamentos': [10]}), 'k1');
      expect(chave.para({'pagamentos': [10]}), 'k1'); // reenvio (rede caiu)
      expect(chave.pendente, isTrue);
      expect(chave.para({'pagamentos': [10, 5]}), 'k2'); // tirou/pôs pagamento: outro conteúdo
      expect(chave.para({'pagamentos': [10, 5]}), 'k2');

      chave.concluir();
      expect(chave.pendente, isFalse);
      expect(chave.para({'pagamentos': [10, 5]}), 'k3'); // a próxima venda é outra
    });
  });

  group('cliente HTTP do PDV', () {
    test('o terminal e a versão vão só quando o PDV os tem; o programa de gestão não manda', () async {
      final redes = _Redes();
      final api = ApiCliente(cliente: redes.cliente, baseUrl: _principal)..token = 'jwt';

      await api.caixaAtual();
      api
        ..tokenDoTerminal = 'terminal-secreto'
        ..versaoDoPdv = '2.0.0';
      await api.caixaAtual();

      expect(redes.recebidos[0].cabecalhos.containsKey('X-Terminal'), isFalse);
      expect(redes.recebidos[0].cabecalhos.containsKey('X-Versao-Pdv'), isFalse);
      expect(redes.recebidos[1].cabecalhos['X-Terminal'], 'terminal-secreto');
      expect(redes.recebidos[1].cabecalhos['X-Versao-Pdv'], '2.0.0');
    });

    test('trocar o endereço não derruba o login do operador (usarServidor derrubaria)', () {
      final api = ApiCliente(cliente: _Redes().cliente, baseUrl: _principal)..token = 'jwt';

      api.trocarEndereco(_reserva);

      expect(api.baseUrl, '$_reserva/'.replaceAll(RegExp(r'/$'), ''));
      expect(api.token, 'jwt');
    });

    test('"a API caiu" (semResposta) é diferente de "a API disse não"', () async {
      final redes = _Redes()..caidas.add(5272);
      final api = ApiCliente(cliente: redes.cliente, baseUrl: _principal);
      final semResposta = await api.caixaAtual().then<ApiException?>((_) => null).catchError((Object e) => e as ApiException);
      expect(semResposta?.semResposta, isTrue);

      final disse = ApiCliente(
        cliente: MockClient((_) async => http.Response.bytes(utf8.encode('{"detail":"Não pode."}'), 409)),
        baseUrl: _principal,
      );
      final erro = await disse.caixaAtual().then<ApiException?>((_) => null).catchError((Object e) => e as ApiException);
      expect(erro?.semResposta, isFalse);
      expect(erro?.status, 409);
    });

    test('conferirGestor não mexe no token nem na sessão de quem está no caixa', () async {
      final api = ApiCliente(
        cliente: MockClient((req) async {
          expect(req.headers.containsKey('Authorization'), isFalse);
          return http.Response(
            jsonEncode({'token': 'do-gerente', 'nome': 'Ana', 'perfil': 'Gerente', 'expiraEmUtc': '2030-01-01T00:00:00Z'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
        baseUrl: _principal,
      )..token = 'do-operador';

      final gestor = await api.conferirGestor('ana', 'segredo');

      expect(gestor.perfil, 'Gerente');
      expect(api.token, 'do-operador');
    });

    test('um Operador não abre a configuração', () async {
      final api = ApiCliente(
        cliente: MockClient((_) async => http.Response(
              jsonEncode({'token': 't', 'nome': 'Bia', 'perfil': 'Operador', 'expiraEmUtc': '2030-01-01T00:00:00Z'}),
              200,
              headers: {'content-type': 'application/json'},
            )),
        baseUrl: _principal,
      );

      await expectLater(api.conferirGestor('bia', 'x'), throwsA(isA<ApiException>().having((e) => e.status, 'status', 403)));
    });
  });

  group('troca de API (RN-6.5, RN-6.6, RN-6.7, RN-6.9)', () {
    late _Redes redes;
    late ApiCliente api;
    late DateTime agora;
    late bool entreVendas;
    late ControladorDeApi controlador;

    setUp(() {
      redes = _Redes();
      agora = DateTime(2026, 12, 17, 10);
      entreVendas = true;
      api = ApiCliente(cliente: redes.cliente, baseUrl: _principal)..token = 'jwt';
      controlador = ControladorDeApi(
        api: api,
        urlPrincipal: _principal,
        urlReserva: _reserva,
        entreVendas: () => entreVendas,
        agora: () => agora,
        sondar: (url) async => !redes.caidas.contains(Uri.parse(url).port),
      );
      api.aoFalharSemResposta = controlador.aoFalharSemResposta;
    });

    test('uma falha não troca; duas seguidas trocam, e a reserva fica sabendo o motivo', () async {
      redes.caidas.add(5272);

      await controlador.verificar();
      expect(controlador.naReserva, isFalse);
      await controlador.verificar();

      expect(controlador.naReserva, isTrue);
      expect(api.baseUrl, _reserva);
      expect(api.token, 'jwt'); // continua logado
      final aviso = redes.recebidos.singleWhere((r) => r.caminho == '/api/pdv/troca-de-api');
      expect(aviso.host, 'localhost:5273'); // quem avisa é a API que passou a valer
      expect((aviso.corpo as Map)['de'], 'principal');
      expect((aviso.corpo as Map)['para'], 'reserva');
      expect((aviso.corpo as Map)['motivo'], contains('2 falhas'));
    });

    test('uma falha seguida de resposta zera a contagem', () async {
      redes.caidas.add(5272);
      await controlador.verificar();
      redes.caidas.clear();
      await controlador.verificar();
      redes.caidas.add(5272);
      await controlador.verificar();

      expect(controlador.naReserva, isFalse);
    });

    test('sem resposta da reserva também, fica na principal', () async {
      redes.caidas.addAll({5272, 5273});
      await controlador.verificar();
      await controlador.verificar();
      await controlador.verificar();

      expect(controlador.naReserva, isFalse);
    });

    test('volta à principal só depois de 60 s seguidos de resposta e só entre vendas', () async {
      redes.caidas.add(5272);
      await controlador.verificar();
      await controlador.verificar();
      expect(controlador.naReserva, isTrue);

      redes.caidas.remove(5272);
      await controlador.verificar(); // começa a contar
      agora = agora.add(const Duration(seconds: 59));
      await controlador.verificar();
      expect(controlador.naReserva, isTrue, reason: '59 s ainda não bastam');

      redes.caidas.add(5272); // a principal cai de novo: a contagem recomeça
      await controlador.verificar();
      redes.caidas.remove(5272);
      await controlador.verificar();
      agora = agora.add(const Duration(seconds: 61));
      entreVendas = false; // no meio de uma venda
      await controlador.verificar();
      expect(controlador.naReserva, isTrue, reason: 'nunca troca no meio de uma venda');

      entreVendas = true;
      await controlador.verificar();
      expect(controlador.naReserva, isFalse);
      expect(api.baseUrl, _principal);
    });

    test('a venda que não teve resposta é reenviada à reserva com a MESMA chave, e entra uma vez em cada API que a recebeu', () async {
      // A principal cai no meio do envio: nem a venda nem o /health/ready respondem.
      redes.caidas.add(5272);
      final chave = ChaveDeEnvio();
      final corpo = {
        'itens': [
          {'produtoId': 'p1', 'quantidade': 1}
        ],
        'pagamentos': [
          {'forma': 'Pix', 'valor': 20.0}
        ],
      };

      final venda = await api.finalizarVenda(corpo, chave: chave.para(corpo));
      chave.concluir();

      expect(venda.numero, 900000); // quem atendeu foi a reserva
      expect(controlador.naReserva, isTrue);
      final naReserva = redes.recebidos.where((r) => r.caminho == '/api/pdv/vendas').single;
      expect(naReserva.host, 'localhost:5273');
      expect((naReserva.corpo as Map)['chaveDeIdempotencia'], matches(RegExp(r'^[0-9a-f-]{36}$')));
    });

    test('erro de verdade (a API respondeu) não é reenviado a outra API', () async {
      var chamadas = 0;
      final cliente = MockClient((req) async {
        chamadas++;
        return http.Response('{"detail":"Estoque insuficiente."}', 409);
      });
      final outra = ApiCliente(cliente: cliente, baseUrl: _principal);
      final ctrl = ControladorDeApi(api: outra, urlPrincipal: _principal, urlReserva: _reserva, sondar: (_) async => true);
      outra.aoFalharSemResposta = ctrl.aoFalharSemResposta;

      await expectLater(outra.finalizarVenda({'itens': []}, chave: 'k'), throwsA(isA<ApiException>()));

      expect(chamadas, 1);
      expect(ctrl.naReserva, isFalse);
    });

    test('sem chave a venda não é reenviada (podia duplicar)', () async {
      redes.caidas.add(5272);

      await expectLater(api.finalizarVenda({'itens': []}), throwsA(isA<ApiException>()));
      expect(controlador.naReserva, isFalse);
    });
  });
}
