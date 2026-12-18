import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/aparencia.dart';
import 'package:gerentall_app/modelos/pdv.dart';
import 'package:gerentall_app/tema.dart';
import 'package:gerentall_app/telas/contas_a_receber_tela.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

Map<String, Object?> _conta({double pago = 0, List<Map<String, Object?>> recebimentos = const []}) => {
  'id': 'r1',
  'numero': 7,
  'clienteId': 'k1',
  'cliente': 'Maria',
  'origem': 'VendaFiado',
  'descricao': 'Venda nº 42 no fiado',
  'valor': 200.0,
  'abatido': pago,
  'saldo': 200.0 - pago,
  'vencimento': '2026-12-01',
  'situacao': pago == 0 ? 'Aberta' : (pago >= 200 ? 'Paga' : 'Parcial'),
  'vencida': true,
  'diasDeAtraso': 15,
  'limiteAutorizado': false,
  'criadaEm': '2026-11-01T12:00:00Z',
  'recebimentos': recebimentos,
};

class _ApiFalsa {
  final pedidos = <({String metodo, Uri url, Map<String, dynamic>? corpo})>[];
  var conta = _conta();

  late final cliente = MockClient((req) async {
    final corpo = req.body.isEmpty ? null : jsonDecode(req.body) as Map<String, dynamic>;
    pedidos.add((metodo: req.method, url: req.url, corpo: corpo));
    switch ((req.method, req.url.path)) {
      case ('GET', '/api/contas-a-receber'):
        return _json([conta]);
      case ('GET', '/api/contas-a-receber/resumo'):
        return _json({'emAberto': conta['saldo'], 'vencido': conta['saldo'], 'contasVencidas': 1, 'clientesComFiado': 1});
      case ('GET', '/api/contas-a-receber/r1'):
        return _json(conta);
      case ('GET', '/api/contas-a-receber/r1/simulacao'):
        return _json({'valorPrincipal': 200.0, 'diasDeAtraso': 15, 'multa': 4.0, 'juros': 1.0, 'total': 205.0});
      case ('POST', '/api/contas-a-receber/r1/recebimentos'):
        conta = _conta(pago: (corpo!['valor'] as num).toDouble(), recebimentos: [
          {
            'id': 'b1',
            'valorPrincipal': corpo['valor'],
            'multa': 4.0,
            'juros': 1.0,
            'desconto': 0.0,
            'totalCobrado': 205.0,
            'forma': corpo['forma'],
            'recebidoEm': '2026-12-16T12:00:00Z',
            'estornado': false,
            'estornadoEm': null,
            'motivoDoEstorno': null,
          },
        ]);
        return _json(conta);
    }
    return http.Response('', 404);
  });

  ApiCliente get api => ApiCliente(cliente: cliente, baseUrl: 'https://api.teste');
}

Future<void> _montar(WidgetTester tester, Widget tela) async {
  tester.view.physicalSize = const Size(1500, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Aparencia(
      controller: AparenciaController(),
      child: MaterialApp(theme: temaEscuro(), home: Scaffold(body: tela)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('lista o fiado vencido e recebe mostrando a multa e os juros do atraso', (tester) async {
    final falsa = _ApiFalsa();
    await _montar(tester, ContasAReceberTela(api: falsa.api));

    expect(find.textContaining('Maria · Venda nº 42 no fiado'), findsOneWidget);
    expect(find.textContaining('15 dias de atraso'), findsOneWidget);

    await tester.tap(find.byKey(const Key('contaAReceber-7')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('simulacaoDeEncargos')), findsOneWidget);
    expect(find.textContaining('multa R\$ 4,00 + juros R\$ 1,00'), findsOneWidget);

    await tester.tap(find.byKey(const Key('receberConta')));
    await tester.pumpAndSettle();
    final envio = falsa.pedidos.firstWhere((p) => p.metodo == 'POST');
    expect(envio.corpo, {'valor': 200.0, 'forma': 'Dinheiro', 'dispensarEncargos': false});
  });

  test('o fiado entra nas formas de pagamento do caixa', () {
    expect(FormaDePagamento.fiado.api, 'Fiado');
    expect(FormaDePagamento.values.map((f) => f.api), contains('Fiado'));
    final cliente = ClienteDoPdv.fromJson({
      'id': 'k1',
      'codigo': 'K7QM',
      'nome': 'Maria',
      'cpf': null,
      'bloqueado': false,
      'descontoPercentual': 0,
      'fiadoDisponivel': 300.0,
      'motivoSemFiado': null,
    });
    expect(cliente.fiadoDisponivel, 300.0);
    final sem = ClienteDoPdv.fromJson({
      'id': 'k2',
      'codigo': 'ABCD',
      'nome': 'José',
      'cpf': null,
      'bloqueado': false,
      'descontoPercentual': 0,
      'fiadoDisponivel': null,
      'motivoSemFiado': 'Este cliente não tem o fiado liberado.',
    });
    expect(sem.fiadoDisponivel, isNull);
    expect(sem.motivoSemFiado, contains('fiado liberado'));
  });
}
