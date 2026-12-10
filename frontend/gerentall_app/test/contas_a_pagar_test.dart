import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/aparencia.dart';
import 'package:gerentall_app/modelos/contas.dart';
import 'package:gerentall_app/tema.dart';
import 'package:gerentall_app/telas/contas_a_pagar_tela.dart';
import 'package:gerentall_app/telas/devolucoes.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

Map<String, Object?> _conta({
  String id = 'c1',
  double valor = 300,
  double pago = 0,
  String situacao = 'Aberta',
  int dias = 5,
  List<Map<String, Object?>> pagamentos = const [],
}) => {
  'id': id,
  'descricao': 'NF-e 4321 – Distribuidora',
  'fornecedorId': 'f1',
  'fornecedorNome': 'Distribuidora',
  'notaEntradaId': 'n1',
  'notaNumero': 4321,
  'parcela': '001',
  'vencimento': '2026-12-10',
  'valor': valor,
  'totalPago': pago,
  'jurosPagos': 0,
  'saldo': valor - pago,
  'situacao': situacao,
  'diasParaVencer': dias,
  'forma': 'Boleto',
  'codigoPagamento': '34191790010104351004791020150008291070026000',
  'observacao': null,
  'criadaEm': '2026-12-05T12:00:00Z',
  'pagamentos': pagamentos,
};

Map<String, Object?> _devolucao({String status = 'AEmitir', int? numero}) => {
  'id': 'd1',
  'notaEntradaId': 'n1',
  'notaNumero': 4321,
  'notaSerie': 1,
  'notaChave': '31261111222333000181550010000043211000043218',
  'notaEmissao': '2026-11-25T10:30:00',
  'fornecedorId': 'f1',
  'fornecedor': 'Distribuidora',
  'fornecedorDocumento': '11.222.333/0001-81',
  'status': status,
  'motivo': 'Mercadoria da nota não entregue',
  'valorTotal': 41.0,
  'valorAbatido': 41.0,
  'creditoComFornecedor': 0,
  'numeroNota': numero,
  'chaveAcesso': null,
  'criadaEm': '2026-12-05T12:00:00Z',
  'emitidaEm': numero == null ? null : '2026-12-05T13:00:00Z',
  'itens': [
    {
      'numeroItem': 1,
      'codigoFornecedor': 'ARZ5',
      'descricao': 'ARROZ <script>alert(1)</script> FD',
      'gtin': '7891000100103',
      'unidadeComercial': 'FD',
      'quantidade': 0.3333,
      'quantidadeNaLoja': 2,
      'valorUnitario': 123.0,
      'valorTotal': 41.0,
    },
  ],
};

class _ApiFalsa {
  final pedidos = <({String metodo, Uri url, Map<String, dynamic>? corpo})>[];
  var conta = _conta();

  late final cliente = MockClient((req) async {
    final corpo = req.body.isEmpty ? null : jsonDecode(req.body) as Map<String, dynamic>;
    pedidos.add((metodo: req.method, url: req.url, corpo: corpo));
    switch ((req.method, req.url.path)) {
      case ('GET', '/api/contas-a-pagar'):
        return _json([conta]);
      case ('GET', '/api/contas-a-pagar/resumo'):
        return _json({
          'vencidas': {'quantidade': 0, 'valor': 0},
          'vencemHoje': {'quantidade': 0, 'valor': 0},
          'proximosSeteDias': {'quantidade': 1, 'valor': conta['saldo']},
          'emAberto': {'quantidade': 1, 'valor': conta['saldo']},
          'proximas': [],
        });
      case ('GET', '/api/contas-a-pagar/c1'):
        return _json(conta);
      case ('GET', '/api/fornecedores'):
        return _json([]);
      case ('POST', '/api/contas-a-pagar'):
        return _json({..._conta(id: 'c2'), 'descricao': corpo!['descricao'], 'notaEntradaId': null}, status: 201);
      case ('POST', '/api/contas-a-pagar/c1/pagamentos'):
        final valor = (corpo!['valor'] as num).toDouble();
        conta = _conta(
          pago: valor,
          situacao: 'Parcial',
          pagamentos: [
            {
              'id': 7,
              'pagoEm': corpo['pagoEm'],
              'valor': valor,
              'juros': corpo['juros'],
              'forma': corpo['forma'],
              'devolucaoId': null,
              'observacao': null,
              'registradoEm': '2026-12-05T12:00:00Z',
            },
          ],
        );
        return _json(conta);
      case ('DELETE', '/api/contas-a-pagar/c1/pagamentos/7'):
        conta = _conta();
        return _json(conta);
      case ('GET', '/api/devolucoes'):
        return _json([_devolucao()]);
      case ('GET', '/api/devolucoes/d1'):
        return _json(_devolucao());
      case ('POST', '/api/devolucoes/d1/emissao'):
        return _json(_devolucao(status: 'Emitida', numero: (corpo!['numero'] as num).toInt()));
      case ('POST', '/api/devolucoes/d1/cancelar'):
        return _json({..._devolucao(status: 'Cancelada'), 'valorAbatido': 0});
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
      child: MaterialApp(
        theme: temaEscuro(),
        home: Scaffold(body: tela),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Contas a pagar', () {
    testWidgets('lista as contas com totais e filtra', (tester) async {
      final api = _ApiFalsa();
      await _montar(tester, ContasAPagarTela(api: api.api));

      expect(find.text('NF-e 4321 – Distribuidora'), findsOneWidget);
      expect(find.text('Distribuidora · NF-e 4321 · parcela 001'), findsOneWidget);
      expect(find.text('Vence em 5 dias'), findsOneWidget);
      expect((tester.widget(find.byKey(const Key('totalAberto'))) as Text).data, r'R$ 300,00');

      await tester.tap(find.text('Pagas'));
      await tester.pumpAndSettle();
      expect(api.pedidos.last.url.path, '/api/contas-a-pagar/resumo');
      expect(api.pedidos.where((p) => p.url.queryParameters['situacao'] == 'Pagas'), hasLength(1));
    });

    testWidgets('pagamento parcial com juros e forma, e desfazer', (tester) async {
      final api = _ApiFalsa();
      await _montar(tester, ContasAPagarTela(api: api.api));

      await tester.tap(find.byKey(const Key('pagar-c1')));
      await tester.pumpAndSettle();
      expect(find.text('34191790010104351004791020150008291070026000'), findsOneWidget); // linha digitável
      await tester.enterText(find.byKey(const Key('valorPagamento')), '100');
      await tester.pumpAndSettle();
      expect(find.text(r'Fica faltando R$ 200,00'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('jurosPagamento')), '2,50');
      await tester.tap(find.byKey(const Key('formaPagamento')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PIX').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmarPagamento')));
      await tester.pumpAndSettle();

      final pedido = api.pedidos.singleWhere((p) => p.metodo == 'POST');
      expect(pedido.corpo!['valor'], 100.0);
      expect(pedido.corpo!['juros'], 2.5);
      expect(pedido.corpo!['forma'], 'Pix');
      expect(find.textContaining(r'Falta R$ 200,00'), findsOneWidget);

      // Detalhe: o pagamento aparece e pode ser desfeito; excluir some com pagamento.
      await tester.tap(find.byKey(const Key('conta-c1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('excluirConta')), findsNothing);
      await tester.tap(find.byKey(const Key('desfazer-7')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmarAcaoConta')));
      await tester.pumpAndSettle();
      expect(api.pedidos.any((p) => p.metodo == 'DELETE'), isTrue);
      expect((tester.widget(find.byKey(const Key('saldoDetalhe'))) as Text).data, r'R$ 300,00');
    });

    testWidgets('não deixa pagar mais que o saldo', (tester) async {
      final api = _ApiFalsa();
      await _montar(tester, ContasAPagarTela(api: api.api));

      await tester.tap(find.byKey(const Key('pagar-c1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('valorPagamento')), '300,01');
      await tester.tap(find.byKey(const Key('confirmarPagamento')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('erroConta')), findsOneWidget);
      expect(api.pedidos.where((p) => p.metodo == 'POST'), isEmpty);
    });

    testWidgets('lança conta à mão com PIX copia e cola', (tester) async {
      final api = _ApiFalsa();
      await _montar(tester, ContasAPagarTela(api: api.api));

      await tester.tap(find.byKey(const Key('lancarConta')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('salvarConta')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('erroConta')), findsOneWidget); // sem descrição

      await tester.enterText(find.byKey(const Key('descricaoConta')), 'Aluguel de dezembro');
      await tester.enterText(find.byKey(const Key('valorConta')), '1.500,00');
      expect(find.byKey(const Key('codigoConta')), findsNothing);
      await tester.tap(find.byKey(const Key('formaConta')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PIX').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('codigoConta')), '00020126580014br.gov.bcb.pix');
      await tester.tap(find.byKey(const Key('salvarConta')));
      await tester.pumpAndSettle();

      final pedido = api.pedidos.singleWhere((p) => p.metodo == 'POST');
      expect(pedido.corpo!['descricao'], 'Aluguel de dezembro');
      expect(pedido.corpo!['valor'], 1500.0);
      expect(pedido.corpo!['forma'], 'Pix');
      expect(pedido.corpo!['codigoPagamento'], '00020126580014br.gov.bcb.pix');
      expect(find.text('Conta "Aluguel de dezembro" lançada.'), findsOneWidget);
    });

    testWidgets('alterar conta de fornecedor inativo mostra o nome guardado', (tester) async {
      final api = _ApiFalsa();   // /api/fornecedores volta vazio: o fornecedor da conta está inativo
      await _montar(tester, ContasAPagarTela(api: api.api));

      await tester.tap(find.byKey(const Key('conta-c1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('alterarConta')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Alterar conta'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('fornecedorConta')), matching: find.text('Distribuidora')),
          findsOneWidget);
    });

    test('rótulo do vencimento', () {
      ContaAPagar c(int dias, {String situacao = 'Aberta', double pago = 0}) =>
          ContaAPagar.fromJson(_conta(dias: dias, situacao: situacao, pago: pago));
      expect(rotuloDoVencimento(c(0)), 'Vence hoje');
      expect(rotuloDoVencimento(c(1)), 'Vence amanhã');
      expect(rotuloDoVencimento(c(-1, situacao: 'Vencida')), 'Venceu ontem');
      expect(rotuloDoVencimento(c(-4, situacao: 'Vencida', pago: 10)), 'Venceu há 4 dias · paga em parte');
      expect(rotuloDoVencimento(c(3, situacao: 'Paga', pago: 300)), 'Paga');
    });
  });

  group('Devoluções', () {
    testWidgets('abre, salva o documento, registra a NF-e emitida', (tester) async {
      final api = _ApiFalsa();
      final salvos = <String, String>{};
      await _montar(
        tester,
        Builder(
          builder: (context) {
            return TextButton(
              onPressed: () => DevolucoesDialogo.abrir(
                context,
                api.api,
                salvar: (nome, html) async {
                  salvos[nome] = html;
                  return true;
                },
              ),
              child: const Text('abrir'),
            );
          },
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(api.pedidos.first.url.queryParameters['status'], 'AEmitir');
      expect(find.text('NF-e 4321 · Distribuidora'), findsOneWidget);

      await tester.tap(find.byKey(const Key('devolucao-d1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('(2 na loja)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('salvarDocumento')));
      await tester.pumpAndSettle();
      final html = salvos['devolucao-nfe-4321.html']!;
      expect(html, contains('3126 1111 2223 3300 0181 5500 1000 0043 2110 0004 3218'));
      expect(html, contains('&lt;script&gt;')); // a descrição vem do XML: escapada
      expect(html, isNot(contains('<script>')));
      expect(find.byKey(const Key('avisoDevolucao')), findsOneWidget);

      await tester.tap(find.byKey(const Key('registrarEmissao')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('numeroDevolucao')), '77');
      await tester.enterText(find.byKey(const Key('chaveDevolucao')), '123');
      await tester.tap(find.byKey(const Key('confirmarEmissao')));
      await tester.pumpAndSettle();
      expect(find.textContaining('44 dígitos'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('chaveDevolucao')), '');
      await tester.tap(find.byKey(const Key('confirmarEmissao')));
      await tester.pumpAndSettle();

      final emissao = api.pedidos.singleWhere((p) => p.url.path.endsWith('/emissao'));
      expect(emissao.corpo, {'numero': 77});
      expect(
        (tester.widget(find.byKey(const Key('statusDevolucao'))) as Text).data,
        startsWith('NF-e de devolução 77'),
      );
      expect(find.byKey(const Key('cancelarDevolucao')), findsNothing);
    });

    testWidgets('cancelar pede confirmação', (tester) async {
      final api = _ApiFalsa();
      await _montar(
        tester,
        Builder(
          builder: (context) {
            return TextButton(
              onPressed: () => DetalheDaDevolucao.abrir(context, api.api, 'd1'),
              child: const Text('abrir'),
            );
          },
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('cancelarDevolucao')));
      await tester.pumpAndSettle();
      expect(find.textContaining('O abatimento de R\$ 41,00 sai'), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirmarCancelarDevolucao')));
      await tester.pumpAndSettle();

      expect(api.pedidos.any((p) => p.url.path == '/api/devolucoes/d1/cancelar'), isTrue);
      expect((tester.widget(find.byKey(const Key('statusDevolucao'))) as Text).data, 'Cancelada');
    });
  });
}
