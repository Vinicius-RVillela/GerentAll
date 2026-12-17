@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/pdv/chaves.dart';
import 'package:gerentall_app/pdv/controlador_de_api.dart';
import 'package:http/http.dart' as http;

// Aceite da fase 6, com APIs e bancos de verdade (não roda no `flutter test` normal):
// a principal cai depois de gravar a venda e antes de a resposta chegar; o PDV reenvia à reserva
// com a mesma chave; na volta, a conferência reconhece a venda e não duplica.
//
// Precisa de duas APIs (a reserva com Reserva:BancoProprio=true e o mesmo Jwt:Chave), um terminal
// pareado e um turno aberto. Variáveis:
//   E2E_PRINCIPAL, E2E_RESERVA            endereços das APIs
//   E2E_LOGIN, E2E_SENHA                  um Admin
//   E2E_TERMINAL                          o token do terminal pareado
//   E2E_PRODUTO                           id de um produto com estoque
//   E2E_PARAR_PRINCIPAL, E2E_SUBIR_PRINCIPAL   comandos de shell que derrubam e sobem a principal

String? _env(String nome) => Platform.environment[nome];

Future<void> _shell(String comando) async {
  final r = await Process.run('bash', ['-c', comando]);
  expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
}

Future<void> _esperarPronta(String url) async {
  for (var i = 0; i < 120; i++) {
    try {
      final r = await http.get(Uri.parse('$url/health/ready')).timeout(const Duration(seconds: 2));
      if (r.statusCode == 200) return;
    } on Exception {
      // ainda subindo
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  fail('A API em $url não ficou pronta.');
}

void main() {
  final principal = _env('E2E_PRINCIPAL');
  final reserva = _env('E2E_RESERVA');

  test('principal cai com a venda gravada e a resposta perdida: a reserva recebe a mesma chave e a conferência não duplica',
      () async {
    final terminal = _env('E2E_TERMINAL')!;
    final produto = _env('E2E_PRODUTO')!;
    final corpo = {
      'itens': [
        {'produtoId': produto, 'quantidade': 1.0},
      ],
      'pagamentos': [
        {'forma': 'Dinheiro', 'valor': 100.0},
      ],
    };

    final api = ApiCliente(baseUrl: principal!)
      ..tokenDoTerminal = terminal
      ..versaoDoPdv = '2.0.0';
    await api.entrar(_env('E2E_LOGIN')!, _env('E2E_SENHA')!);
    final controlador = ControladorDeApi(api: api, urlPrincipal: principal, urlReserva: reserva);
    api.aoFalharSemResposta = controlador.aoFalharSemResposta;

    // 1. A principal grava a venda, mas a resposta "se perde" (aqui: o teste ignora o que ela devolveu).
    final chave = ChaveDeEnvio()..para(corpo);
    final chaveDaVenda = novoUuid();
    final direto = ApiCliente(baseUrl: principal)
      ..tokenDoTerminal = terminal
      ..versaoDoPdv = '2.0.0'
      ..token = api.token;
    final naPrincipal = await direto.finalizarVenda(corpo, chave: chaveDaVenda);
    expect(naPrincipal.numero, lessThan(900000));

    // 2. A principal cai.
    await _shell(_env('E2E_PARAR_PRINCIPAL')!);
    addTearDown(() async {
      await _shell(_env('E2E_SUBIR_PRINCIPAL')!);
      await _esperarPronta(principal);
    });

    // 3. O PDV reenvia: a principal não responde, ele confere, troca para a reserva e reenvia com a MESMA chave.
    final naReserva = await api.finalizarVenda(corpo, chave: chaveDaVenda);
    chave.concluir();
    expect(controlador.naReserva, isTrue);
    expect(api.token, isNotNull, reason: 'a troca não pode deslogar o operador');
    expect(naReserva.numero, greaterThanOrEqualTo(900000));

    // 4. Reenvio à reserva com a mesma chave devolve a MESMA venda (não grava duas vezes lá também).
    final denovo = await api.finalizarVenda(corpo, chave: chaveDaVenda);
    expect(denovo.numero, naReserva.numero);

    // 5. A principal volta; a reserva exporta e a principal confere.
    await _shell(_env('E2E_SUBIR_PRINCIPAL')!);
    await _esperarPronta(principal);
    final cabecalho = {'Authorization': 'Bearer ${api.token}', 'X-Terminal': terminal};
    final pacote = await http.get(Uri.parse('$reserva/api/contingencia/exportacao'), headers: cabecalho);
    expect(pacote.statusCode, 200, reason: pacote.body);
    final vendasNoPacote = (jsonDecode(pacote.body) as Map)['vendas'] as List;
    expect(vendasNoPacote, hasLength(1));

    final conferencia = await http.post(
      Uri.parse('$principal/api/contingencia/conferir'),
      headers: {...cabecalho, 'Content-Type': 'application/json'},
      body: pacote.body,
    );
    expect(conferencia.statusCode, 200, reason: conferencia.body);
    final r = jsonDecode(conferencia.body) as Map<String, dynamic>;
    expect(r['vendasJaExistiam'], 1, reason: 'a venda já estava na principal, com a mesma chave');
    expect(r['vendasImportadas'], 0);
    expect(r['vendasRecusadas'], 0);
    expect(r['pendenciasCriticas'], 0);
  },
      skip: principal == null || reserva == null
          ? 'Precisa das duas APIs de verdade (veja as variáveis E2E_* no topo do arquivo).'
          : false,
      timeout: const Timeout(Duration(minutes: 3)));
}
