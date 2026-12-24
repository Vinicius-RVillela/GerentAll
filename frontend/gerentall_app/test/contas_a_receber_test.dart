import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  var caixasAbertos = <Map<String, Object?>>[];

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
      case ('GET', '/api/contas-a-receber/caixas-abertos'):
        return _json(caixasAbertos);
      case ('GET', '/api/contas-a-receber/cobranca'):
        return _json({
          'clientes': 1,
          'total': 205.0,
          'lista': [
            {
              'clienteId': 'k1',
              'codigo': 'K7QM',
              'cliente': 'Maria',
              'contas': 1,
              'maiorAtraso': 15,
              'saldo': 200.0,
              'encargos': 5.0,
              'total': 205.0,
              'mensagem': 'Olá, Maria! Aqui é da Loja do Zé.',
              'itens': [
                {'numero': 7, 'descricao': 'Venda nº 42', 'vencimento': '2026-12-01', 'diasDeAtraso': 15, 'saldo': 200.0, 'multa': 4.0, 'juros': 1.0},
              ],
            },
          ],
        });
      case ('GET', '/api/clientes/codigo/K7QM'):
        return _json({'id': 'k1', 'codigo': 'K7QM', 'nome': 'Maria'});
      case ('GET', '/api/contas-a-receber/credito/k1'):
        return _json({'limite': 500.0, 'emAberto': 450.0, 'disponivel': 50.0});
      case ('POST', '/api/contas-a-receber'):
        return _json(_conta());
      case ('POST', '/api/contas-a-receber/r1/recebimentos/b1/estorno'):
        return _json(_conta());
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

  testWidgets('com dois caixas abertos o dinheiro pergunta em qual gaveta entrou; pix não pergunta', (tester) async {
    final falsa = _ApiFalsa()
      ..caixasAbertos = [
        {'caixaId': 1, 'caixa': 'Caixa 1', 'sessaoId': 's1'},
        {'caixaId': 2, 'caixa': 'Balcão', 'sessaoId': 's2'},
      ];
    await _montar(tester, ContasAReceberTela(api: falsa.api));
    await tester.tap(find.byKey(const Key('contaAReceber-7')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('caixaDoDinheiro')), findsOneWidget);

    // Sem escolher, nada é enviado.
    await tester.tap(find.byKey(const Key('receberConta')));
    await tester.pumpAndSettle();
    expect(find.text('Escolha em qual caixa o dinheiro entrou.'), findsOneWidget);
    expect(falsa.pedidos.where((p) => p.metodo == 'POST'), isEmpty);

    await tester.tap(find.byKey(const Key('caixaDoDinheiro')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Balcão').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('receberConta')));
    await tester.pumpAndSettle();
    expect(falsa.pedidos.firstWhere((p) => p.metodo == 'POST').corpo,
        {'valor': 200.0, 'forma': 'Dinheiro', 'dispensarEncargos': false, 'caixaId': 2});
  });

  testWidgets('com um caixa aberto (ou pix) não pergunta e não manda o caixa', (tester) async {
    final falsa = _ApiFalsa()..caixasAbertos = [{'caixaId': 1, 'caixa': 'Caixa 1', 'sessaoId': 's1'}];
    await _montar(tester, ContasAReceberTela(api: falsa.api));
    await tester.tap(find.byKey(const Key('contaAReceber-7')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('caixaDoDinheiro')), findsNothing);

    await tester.tap(find.byKey(const Key('receberConta')));
    await tester.pumpAndSettle();
    expect(falsa.pedidos.firstWhere((p) => p.metodo == 'POST').corpo,
        {'valor': 200.0, 'forma': 'Dinheiro', 'dispensarEncargos': false});
  });

  testWidgets('pix com dois caixas abertos não pede a gaveta', (tester) async {
    final falsa = _ApiFalsa()
      ..caixasAbertos = [
        {'caixaId': 1, 'caixa': 'Caixa 1', 'sessaoId': 's1'},
        {'caixaId': 2, 'caixa': 'Balcão', 'sessaoId': 's2'},
      ];
    await _montar(tester, ContasAReceberTela(api: falsa.api));
    await tester.tap(find.byKey(const Key('contaAReceber-7')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pix'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('caixaDoDinheiro')), findsNothing);

    await tester.tap(find.byKey(const Key('receberConta')));
    await tester.pumpAndSettle();
    expect(falsa.pedidos.firstWhere((p) => p.metodo == 'POST').corpo,
        {'valor': 200.0, 'forma': 'Pix', 'dispensarEncargos': false});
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

  testWidgets('conta manual acima do limite avisa o excesso e só lança na segunda vez', (tester) async {
    final falsa = _ApiFalsa();
    await _montar(tester, ContasAReceberTela(api: falsa.api));

    await tester.tap(find.byKey(const Key('lancarContaAReceber')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('avisoForaDoResultado')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('codigoDoClienteConta')), 'K7QM');
    await tester.enterText(find.byKey(const Key('descricaoDaContaAReceber')), 'Entrega a prazo');
    await tester.enterText(find.byKey(const Key('valorDaContaAReceber')), '100');

    await tester.tap(find.byKey(const Key('lancarContaConfirmar')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('avisoDeLimiteDaConta')), findsOneWidget);
    expect(find.textContaining('passa o limite de Maria em R\$ 50,00'), findsOneWidget);
    expect(falsa.pedidos.where((p) => p.metodo == 'POST'), isEmpty);

    await tester.tap(find.byKey(const Key('lancarContaConfirmar')));
    await tester.pumpAndSettle();
    expect(falsa.pedidos.where((p) => p.metodo == 'POST' && p.url.path == '/api/contas-a-receber'), hasLength(1));
  });

  testWidgets('estorno sem motivo avisa dentro da janela do estorno e não envia nada', (tester) async {
    final falsa = _ApiFalsa()
      ..conta = _conta(pago: 100, recebimentos: [
        {
          'id': 'b1',
          'valorPrincipal': 100.0,
          'multa': 0.0,
          'juros': 0.0,
          'desconto': 0.0,
          'totalCobrado': 100.0,
          'forma': 'Pix',
          'recebidoEm': '2026-12-16T12:00:00Z',
          'estornado': false,
          'estornadoEm': null,
          'motivoDoEstorno': null,
        },
      ]);
    await _montar(tester, ContasAReceberTela(api: falsa.api));
    await tester.tap(find.byKey(const Key('contaAReceber-7')));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Estornar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Estornar'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('motivoDoEstorno')), findsOneWidget);
    expect(find.text('Diga o motivo do estorno.'), findsOneWidget);
    expect(falsa.pedidos.where((p) => p.url.path.endsWith('/estorno')), isEmpty);

    await tester.enterText(find.byKey(const Key('motivoDoEstorno')), 'Valor errado');
    await tester.tap(find.widgetWithText(FilledButton, 'Estornar'));
    await tester.pumpAndSettle();
    expect(falsa.pedidos.where((p) => p.url.path.endsWith('/estorno')), hasLength(1));
  });

  testWidgets('cobrança lista quem está vencido e copia a mensagem pronta', (tester) async {
    final falsa = _ApiFalsa();
    String? copiado;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copiado = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await _montar(tester, ContasAReceberTela(api: falsa.api));

    await tester.tap(find.byKey(const Key('cobrarFiado')));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 cliente(s) com fiado vencido'), findsOneWidget);
    expect(find.text('Maria'), findsOneWidget);

    await tester.tap(find.byKey(const Key('copiarCobranca-k1')));
    await tester.pumpAndSettle();
    expect(copiado, 'Olá, Maria! Aqui é da Loja do Zé.');
    expect(find.text('Copiada'), findsOneWidget);
  });
}
