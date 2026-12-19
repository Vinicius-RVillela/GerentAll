import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/aparencia.dart';
import 'package:gerentall_app/modelos/fiscal.dart';
import 'package:gerentall_app/modelos/nota.dart';
import 'package:gerentall_app/modelos/pedidos.dart';
import 'package:gerentall_app/modelos/produto.dart';
import 'package:gerentall_app/tema.dart';
import 'package:gerentall_app/telas/contas_a_pagar_tela.dart';
import 'package:gerentall_app/telas/importar_nota.dart';
import 'package:gerentall_app/telas/pedidos_tela.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

Map<String, Object?> _fornecedor() => {
  'id': 'f1',
  'codigo': 1,
  'tipo': 'Empresa',
  'documento': '11222333000181',
  'documentoFormatado': '11.222.333/0001-81',
  'razaoSocial': 'DISTRIBUIDORA EXEMPLO LTDA',
  'nomeFantasia': 'Distribuidora',
  'telefone': '1133334444',
  'email': null,
  'ativo': true,
  'situacao': 'Ativa',
  'situacaoConsultadaEm': null,
  'fiscal': null,
};

List<Map<String, Object?>> _catalogo() => [
  {
    'produtoId': 'pr1',
    'produtoCodigo': 101,
    'produtoNome': 'Arroz 5kg',
    'unidadeDaLoja': 'UN',
    'descricao': 'ARROZ T1 FD',
    'codigoFornecedor': 'ARZ5',
    'unidade': 'FD',
    'fator': 6,
    'ultimoPreco': 41.7,
    'ultimaCompra': '2026-11-25',
    'precoReferencia': 41.7,
    'estoque': 3,
    'estoqueMinimo': 20,
    'sugestao': 3,
  },
  {
    'produtoId': 'pr2',
    'produtoCodigo': 102,
    'produtoNome': 'Feijão 1kg',
    'unidadeDaLoja': 'UN',
    'descricao': 'Feijão 1kg',
    'codigoFornecedor': null,
    'unidade': null,
    'fator': 1,
    'ultimoPreco': null,
    'ultimaCompra': null,
    'precoReferencia': 6.5,
    'estoque': 40,
    'estoqueMinimo': 10,
    'sugestao': null,
  },
];

Map<String, Object?> _conta() => {
  'id': 'c9',
  'descricao': 'Pedido nº 12 – Distribuidora',
  'fornecedorId': 'f1',
  'fornecedorNome': 'Distribuidora',
  'notaEntradaId': null,
  'notaNumero': null,
  'parcela': null,
  'vencimento': '2026-12-20',
  'valor': 83.4,
  'totalPago': 0,
  'jurosPagos': 0,
  'saldo': 83.4,
  'situacao': 'Aberta',
  'diasParaVencer': 15,
  'forma': 'Boleto',
  'codigoPagamento': null,
  'observacao': null,
  'criadaEm': '2026-12-05T12:00:00Z',
  'pedidoCompraId': 'p1',
  'pedidoNumero': 12,
  'criadaPelaNota': false,
};

Map<String, Object?> _pedido({String status = 'Rascunho', bool comConta = false}) => {
  'id': 'p1',
  'numero': 12,
  'fornecedorId': 'f1',
  'fornecedorNome': 'Distribuidora',
  'fornecedorDocumento': '11.222.333/0001-81',
  'fornecedorTelefone': '1133334444',
  'fornecedorEmail': null,
  'status': status,
  'previsaoEntrega': '2026-12-10',
  'observacao': 'Entregar de manhã',
  'notaEntradaId': null,
  'notaNumero': null,
  'criadoEm': '2026-12-05T12:00:00Z',
  'enviadoEm': status == 'Rascunho' ? null : '2026-12-05T13:00:00Z',
  'quantidadeDeItens': 1,
  'valorEstimado': 83.4,
  'itens': [
    {
      'id': 1,
      'produtoId': 'pr1',
      'produtoCodigo': 101,
      'produtoNome': 'Arroz 5kg',
      'descricao': 'ARROZ <script>alert(1)</script> FD',
      'codigoFornecedor': 'ARZ5',
      'unidade': 'FD',
      'unidadeDaLoja': 'UN',
      'fator': 6,
      'quantidade': 2,
      'quantidadeNaLoja': 12,
      'precoEstimado': 41.7,
      'valorEstimado': 83.4,
    },
  ],
  'contas': comConta ? [_conta()] : [],
};

class _ApiFalsa {
  final pedidos = <({String metodo, Uri url, Map<String, dynamic>? corpo})>[];
  var pedido = _pedido();
  var listaDePedidos = <Map<String, Object?>>[];

  late final cliente = MockClient((req) async {
    final corpo = req.body.isEmpty ? null : jsonDecode(req.body) as Map<String, dynamic>;
    pedidos.add((metodo: req.method, url: req.url, corpo: corpo));
    switch ((req.method, req.url.path)) {
      case ('GET', '/api/pedidos-de-compra'):
        return _json(listaDePedidos);
      case ('GET', '/api/pedidos-de-compra/catalogo/f1'):
        return _json(_catalogo());
      case ('GET', '/api/pedidos-de-compra/p1'):
        return _json(pedido);
      case ('POST', '/api/pedidos-de-compra'):
        return _json(pedido, status: 201);
      case ('POST', '/api/pedidos-de-compra/p1/enviar'):
        pedido = _pedido(status: 'Enviado');
        return _json(pedido);
      case ('GET', '/api/fornecedores'):
        return _json([_fornecedor()]);
      case ('GET', '/api/loja'):
        return _json({'nome': 'Mercadinho Teste', 'cnpj': '99.888.777/0001-66'});
      case ('GET', '/api/notas'):
        return _json([
          {
            'id': 'n1',
            'chave': '31261111222333000181550010000043211000043218',
            'numero': 4321,
            'serie': 1,
            'emissao': '2026-11-25T10:30:00',
            'valorTotal': 500,
            'status': 'Recebida',
            'fornecedorCodigo': 1,
            'fornecedorNome': 'Distribuidora',
            'importadaEm': '2026-11-26T10:00:00Z',
            'recebidaEm': null,
            'quantidadeDeItens': 3,
          },
        ]);
      case ('POST', '/api/contas-a-pagar'):
        pedido = _pedido(comConta: true);
        return _json({..._conta(), 'notaEntradaId': corpo!['notaEntradaId']}, status: 201);
      case ('POST', '/api/notas/importar'):
        return _json({
          'id': 'n2',
          'chave': '31261111222333000181550010000099991000099990',
          'numero': 9999,
          'serie': 1,
          'emissao': '2026-12-05T10:00:00',
          'valorTotal': 90,
          'status': 'Importada',
          'importadaEm': '2026-12-05T12:00:00Z',
          'quantidadeDeItens': 0,
        }, status: 201);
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

/// Um botão que abre o diálogo, para o diálogo poder fechar com pop.
Widget _abridor(Future<void> Function(BuildContext) abrir) => Builder(
  builder: (c) => TextButton(key: const Key('abrir'), onPressed: () => abrir(c), child: const Text('Abrir')),
);

Future<void> _escolher(WidgetTester tester, Key campo, String texto) async {
  await tester.tap(find.byKey(campo));
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining(texto).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('monta o pedido pela tabela do fornecedor, com o aviso de preço', (tester) async {
    final api = _ApiFalsa();
    await _montar(tester, PedidosTela(api: api.api, salvar: (_, _) async => true));
    expect(find.text('Nenhum pedido em aberto.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('novoPedido')));
    await tester.pumpAndSettle();
    await _escolher(tester, const Key('fornecedorPedido'), '#1 · Distribuidora');
    await tester.tap(find.byKey(const Key('continuarPedido')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('avisoDePreco')), findsOneWidget);
    expect(find.textContaining('Consulte o fornecedor'), findsOneWidget);
    expect(find.byKey(const Key('linhaCatalogo-101')), findsOneWidget);
    expect(find.byKey(const Key('linhaCatalogo-102')), findsOneWidget);

    // Sem quantidade nenhuma, não salva.
    await tester.tap(find.byKey(const Key('salvarPedido')));
    await tester.pumpAndSettle();
    expect(find.text('Ponha a quantidade de pelo menos um produto.'), findsOneWidget);

    // A sugestão pede o que falta para o mínimo; o total segue o preço da última compra.
    await tester.tap(find.byKey(const Key('usarSugestoes')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('qtd-101'))).controller!.text, '3');
    await tester.enterText(find.byKey(const Key('qtd-101')), '2');
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('totalDoPedido'))).data, dinheiro(83.4));

    // A busca filtra pelo código do fornecedor.
    await tester.enterText(find.byKey(const Key('buscaCatalogo')), 'arz5');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('linhaCatalogo-102')), findsNothing);

    await tester.tap(find.byKey(const Key('salvarPedido')));
    await tester.pumpAndSettle();

    final post = api.pedidos.singleWhere((p) => p.metodo == 'POST' && p.url.path == '/api/pedidos-de-compra');
    expect(post.corpo!['fornecedorId'], 'f1');
    expect(post.corpo!['itens'], [
      {'produtoId': 'pr1', 'quantidade': 2, 'precoEstimado': 41.7},
    ]);
    // Salvo, abre o detalhe do pedido novo.
    expect(find.text('Pedido nº 12'), findsOneWidget);
    expect(find.byKey(const Key('statusDoPedido')), findsOneWidget);
  });

  testWidgets('o detalhe marca como enviado, copia o texto e salva o documento', (tester) async {
    final api = _ApiFalsa()..listaDePedidos = [_pedido()];
    String? copiado;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (chamada) async {
      if (chamada.method == 'Clipboard.setData') copiado = (chamada.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final salvos = <String, String>{};
    await _montar(
      tester,
      PedidosTela(
        api: api.api,
        salvar: (nome, html) async {
          salvos[nome] = html;
          return true;
        },
      ),
    );

    await tester.tap(find.byKey(const Key('pedido-12')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('avisoDePreco')), findsOneWidget);
    expect(find.byKey(const Key('excluirPedido')), findsOneWidget);

    await tester.tap(find.byKey(const Key('copiarTextoDoPedido')));
    await tester.pumpAndSettle();
    expect(copiado, contains('Pedido de compra nº 12 – Mercadinho Teste'));
    expect(copiado, contains('- 2 FD ARROZ <script>alert(1)</script> FD (cód. ARZ5)'));
    expect(copiado, contains('confirme os preços atuais'));

    await tester.tap(find.byKey(const Key('salvarDocumentoDoPedido')));
    await tester.pumpAndSettle();
    final html = salvos['pedido-12.html']!;
    expect(html, contains('Mercadinho Teste – CNPJ 99.888.777&#47;0001-66'));
    expect(html, contains('ARROZ &lt;script&gt;alert(1)&lt;&#47;script&gt; FD'));
    expect(html, isNot(contains('<script>')));
    expect(html, contains('confirme os preços atuais'));
    expect(find.textContaining('Documento salvo'), findsOneWidget);

    await tester.tap(find.byKey(const Key('enviarPedido')));
    await tester.pumpAndSettle();
    expect(api.pedidos.any((p) => p.metodo == 'POST' && p.url.path == '/api/pedidos-de-compra/p1/enviar'), isTrue);
    expect(find.text('Pedido marcado como enviado.'), findsOneWidget);
    expect(find.byKey(const Key('enviarPedido')), findsNothing);
    expect(find.byKey(const Key('excluirPedido')), findsNothing);
  });

  testWidgets('lança a conta do pedido já com o pedido e o valor estimado', (tester) async {
    final api = _ApiFalsa()..listaDePedidos = [_pedido()];
    await _montar(tester, PedidosTela(api: api.api, salvar: (_, _) async => true));
    await tester.tap(find.byKey(const Key('pedido-12')));
    await tester.pumpAndSettle();
    expect(find.text('Nenhuma conta lançada'), findsOneWidget);

    await tester.tap(find.byKey(const Key('lancarContaDoPedido')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byKey(const Key('descricaoConta'))).controller!.text,
      'Pedido nº 12 – Distribuidora',
    );
    expect(tester.widget<TextField>(find.byKey(const Key('valorConta'))).controller!.text, '83,40');
    // Conta de pedido não escolhe nota: ela vem na importação.
    expect(find.byWidgetPredicate((w) => '${w.key}'.contains('notaConta-')), findsNothing);

    await tester.tap(find.byKey(const Key('salvarConta')));
    await tester.pumpAndSettle();
    final post = api.pedidos.singleWhere((p) => p.metodo == 'POST' && p.url.path == '/api/contas-a-pagar');
    expect(post.corpo!['pedidoCompraId'], 'p1');
    expect(post.corpo!['fornecedorId'], 'f1');
    expect(post.corpo!['notaEntradaId'], isNull);
    expect(find.textContaining('Contas a pagar · '), findsOneWidget);
  });

  testWidgets('a conta avulsa pode ser ligada a uma nota já importada do fornecedor', (tester) async {
    final api = _ApiFalsa();
    await _montar(tester, _abridor((c) => FormularioDeConta.abrir(c, api.api)));
    await tester.tap(find.byKey(const Key('abrir')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('descricaoConta')), 'Frete da entrega');
    await tester.enterText(find.byKey(const Key('valorConta')), '35');
    await _escolher(tester, const Key('fornecedorConta'), '#1 · Distribuidora');
    expect(api.pedidos.last.url.queryParameters['fornecedorId'], 'f1');

    await _escolher(tester, const ValueKey('notaConta-f1-1'), 'NF-e 4321');
    await tester.tap(find.byKey(const Key('salvarConta')));
    await tester.pumpAndSettle();

    final post = api.pedidos.singleWhere((p) => p.metodo == 'POST' && p.url.path == '/api/contas-a-pagar');
    expect(post.corpo!['notaEntradaId'], 'n1');
    expect(post.corpo!['pedidoCompraId'], isNull);
  });

  testWidgets('na importação, escolher o pedido leva as contas dele para a nota', (tester) async {
    final api = _ApiFalsa();
    final previa = PreviaDaNota.fromJson({
      'chave': '31261111222333000181550010000099991000099990',
      'numero': 9999,
      'serie': 1,
      'emissao': '2026-12-05T10:00:00',
      'valorTotal': 90,
      'autorizada': true,
      'assinatura': {'situacao': 'Valida', 'cadeia': 'IcpBrasil', 'mensagem': 'Assinatura confere.'},
      'fornecedor': {'id': 'f1', 'codigo': 1, 'documento': '11.222.333/0001-81', 'nome': 'DISTRIBUIDORA'},
      'avisos': [],
      'itens': [],
      'parcelas': [
        {'numero': '001', 'vencimento': '2026-12-20', 'valor': 90},
      ],
      'pedidos': [
        {
          'id': 'p1',
          'numero': 12,
          'status': 'Enviado',
          'criadoEm': '2026-12-05T12:00:00Z',
          'valorEstimado': 83.4,
          'quantidadeDeContas': 1,
          'valorDasContas': 83.4,
        },
      ],
    });
    await _montar(tester, _abridor((c) => ImportarNota.abrir(c, api.api, '<xml/>', previa)));
    await tester.tap(find.byKey(const Key('abrir')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('parcelasDaNota')), findsOneWidget);
    expect(find.byKey(const Key('contasDoPedidoNaNota')), findsNothing);

    await _escolher(tester, const Key('pedidoDaNota'), 'Pedido nº 12');
    expect(find.byKey(const Key('parcelasDaNota')), findsNothing);
    expect(find.byKey(const Key('contasDoPedidoNaNota')), findsOneWidget);
    expect(find.textContaining('Diferença de ${dinheiro(6.6)}'), findsOneWidget);

    await tester.tap(find.byKey(const Key('confirmarImportacao')));
    await tester.pumpAndSettle();
    final post = api.pedidos.singleWhere((p) => p.url.path == '/api/notas/importar');
    expect(post.corpo!['pedidoCompraId'], 'p1');
  });

  test('o texto e o documento saem sem a loja quando ela não está cadastrada', () {
    final p = Pedido.fromJson(_pedido());
    expect(textoDoPedido(p).split('\n').first, 'Pedido de compra nº 12');
    expect(documentoDoPedido(p), isNot(contains('Comprador')));
    expect(documentoDoPedido(p, loja: const Loja(nome: 'A & B')), contains('<b>Comprador:</b> A &amp; B</p>'));
  });
}
