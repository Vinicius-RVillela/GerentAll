import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/aparencia.dart';
import 'package:gerentall_app/tema.dart';
import 'package:gerentall_app/telas/notas_tela.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

Map<String, Object?> _item(int n, String descricao, String unidade, double qtd, double custo, double fator,
        {Map<String, Object?>? sugerido, String? gtin, String? lote}) =>
    {
      'numeroItem': n, 'codigoFornecedor': 'C$n', 'descricao': descricao, 'gtin': gtin, 'ncm': null, 'cfop': '5102',
      'unidadeComercial': unidade, 'quantidadeComercial': qtd, 'valorUnitario': custo / qtd, 'custoTotal': custo,
      'fatorSugerido': fator, 'lote': lote, 'validade': lote == null ? null : '2026-12-15',
      'creditoIcms': 0, 'icmsSt': 0, 'produtoSugerido': sugerido,
    };

final _previa = {
  'chave': '31261111222333000181550010000043211000043218',
  'numero': 4321,
  'serie': 1,
  'emissao': '2026-11-25T10:30:00',
  'valorTotal': 438.15,
  'autorizada': true,
  'assinatura': {'situacao': 'Valida', 'cadeia': 'IcpBrasil', 'titular': 'DISTRIBUIDORA EXEMPLO LTDA:11222333000181',
                 'cnpjDoCertificado': '11222333000181', 'emissor': 'AC Exemplo RFB', 'validoAte': '2027-06-30T00:00:00',
                 'mensagem': 'Assinatura válida, com certificado ICP-Brasil do emitente.'},
  'fornecedor': {'id': null, 'codigo': null, 'documento': '11222333000181', 'nome': 'DISTRIBUIDORA EXEMPLO LTDA',
                 'nomeFantasia': 'DISTRIBUIDORA EXEMPLO', 'uf': 'MG', 'municipio': 'Belo Horizonte',
                 'regime': 'SimplesNacional', 'novo': true},
  'avisos': [{'titulo': 'Fornecedor novo', 'texto': 'Será cadastrado.', 'nivel': 'Info'}],
  'itens': [
    _item(1, 'ARROZ TIPO 1 5KG FARDO C/6', 'FD', 2, 246, 6, gtin: '7891000100103', sugerido: {
      'produtoId': 'p1', 'codigo': 1, 'nome': 'Arroz tipo 1 5kg', 'unidade': 'UN',
      'precoCusto': 20.0, 'precoVenda': 27.9, 'comoAchou': 'Código de barras'}),
    _item(2, 'BISCOITO MAIZENA 400G', 'UN', 30, 78.75, 1, gtin: '7896004000015'),
    _item(3, 'SACOLA PLASTICA', 'PCT', 1, 15, 1),
  ],
};

class _ApiFalsa {
  Map<String, Object?> previa = _previa;
  final pedidos = <({String metodo, String caminho, Map<String, dynamic>? corpo})>[];
  bool importou = false;

  late final cliente = MockClient((req) async {
    final corpo = req.body.isEmpty ? null : jsonDecode(req.body) as Map<String, dynamic>;
    pedidos.add((metodo: req.method, caminho: req.url.path, corpo: corpo));
    switch ((req.method, req.url.path)) {
      case ('GET', '/api/notas'):
        return _json(importou
            ? [{'id': 'n1', 'chave': _previa['chave'], 'numero': 4321, 'serie': 1, 'emissao': '2026-11-25T10:30:00',
                'valorTotal': 438.15, 'status': 'Importada', 'fornecedorCodigo': 2, 'fornecedorNome': 'Distribuidora',
                'importadaEm': '2026-11-28T15:00:00', 'recebidaEm': null, 'quantidadeDeItens': 3, 'itens': null}]
            : []);
      case ('POST', '/api/notas/previa'):
        return _json(previa);
      case ('POST', '/api/notas/importar'):
        importou = true;
        return _json({'id': 'n1', 'chave': _previa['chave'], 'numero': 4321, 'serie': 1,
          'emissao': '2026-11-25T10:30:00', 'valorTotal': 438.15, 'status': 'Importada', 'fornecedorCodigo': 2,
          'fornecedorNome': 'Distribuidora', 'importadaEm': '2026-11-28T15:00:00', 'recebidaEm': null,
          'quantidadeDeItens': 3, 'itens': []}, status: 201);
      case ('GET', '/api/notas/n1'):
        return _json({'id': 'n1', 'chave': _previa['chave'], 'numero': 4321, 'serie': 1,
          'emissao': '2026-11-25T10:30:00', 'valorTotal': 438.15, 'status': 'Importada', 'importadaEm': '2026-11-28T15:00:00',
          'recebidaEm': null, 'quantidadeDeItens': 3, 'devolucoes': [],
          'itens': [
            {'numeroItem': 1, 'descricao': 'ARROZ TIPO 1 5KG FARDO C/6', 'unidadeComercial': 'FD', 'quantidade': 2,
             'fator': 6, 'quantidadeNaLoja': 12, 'custoUnitarioLoja': 20.5, 'produtoId': 'p1', 'produtoCodigo': 1,
             'produtoNome': 'Arroz tipo 1 5kg', 'produtoUnidade': 'UN', 'lote': null, 'validade': null},
            {'numeroItem': 3, 'descricao': 'SACOLA PLASTICA', 'unidadeComercial': 'PCT', 'quantidade': 1, 'fator': 1,
             'quantidadeNaLoja': 1, 'custoUnitarioLoja': null, 'produtoId': null, 'lote': null, 'validade': null},
          ]});
      case ('POST', '/api/notas/n1/receber'):
        return _json({'id': 'n1', 'chave': _previa['chave'], 'numero': 4321, 'serie': 1,
          'emissao': '2026-11-25T10:30:00', 'valorTotal': 438.15, 'status': 'Recebida', 'importadaEm': '2026-11-28T15:00:00',
          'recebidaEm': '2026-11-28T16:00:00', 'quantidadeDeItens': 3, 'itens': [],
          'devolucoes': corpo == null
              ? []
              : [
                  {'id': 'd1', 'notaEntradaId': 'n1', 'notaNumero': 4321, 'notaSerie': 1, 'notaChave': _previa['chave'],
                   'notaEmissao': '2026-11-25T10:30:00', 'fornecedorId': 'f1', 'fornecedor': 'Distribuidora',
                   'fornecedorDocumento': '11.222.333/0001-81', 'status': 'AEmitir', 'motivo': 'Fardo rasgado',
                   'valorTotal': 41.0, 'valorAbatido': 41.0, 'creditoComFornecedor': 0, 'numeroNota': null,
                   'chaveAcesso': null, 'criadaEm': '2026-11-28T16:00:00Z', 'emitidaEm': null, 'itens': []},
                ]});
      case ('GET', '/api/loja'):
        return _json({'nome': 'Mercadinho', 'impostoVendaPercentual': 6, 'taxaCartaoPercentual': 2, 'despesasFixasPercentual': 7});
    }
    return http.Response('', 404);
  });
}

Future<_ApiFalsa> _abrir(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1500, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _ApiFalsa();
  // Como no app: a aparência fica por cima do MaterialApp, para os diálogos enxergarem.
  await tester.pumpWidget(Aparencia(
    controller: AparenciaController(),
    child: MaterialApp(
      theme: temaEscuro(),
      home: Scaffold(
        body: NotasTela(
          api: ApiCliente(cliente: api.cliente, baseUrl: 'https://api.teste'),
          escolherXml: () async => '<nfeProc/>',
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('importa: confere a prévia, decide os itens e manda o pedido', (tester) async {
    final api = await _abrir(tester);
    expect(find.textContaining('Nenhuma nota ainda'), findsOneWidget);

    await tester.tap(find.byKey(const Key('importarXml')));
    await tester.pumpAndSettle();

    expect(find.text('Nota 4321 · série 1'), findsOneWidget);
    expect(find.text('Assinatura digital válida (ICP-Brasil)'), findsOneWidget);
    expect(find.text('Fornecedor novo (será cadastrado)'), findsOneWidget);
    expect(find.text('00001 · Arroz tipo 1 5kg'), findsOneWidget);
    expect(find.text('= 12 UN'), findsOneWidget);           // 2 FD × 6
    expect(find.text(r'R$ 20,50 cada'), findsOneWidget);    // 246 ÷ 12
    expect(find.text('+2,5% no custo'), findsOneWidget);    // era R$ 20,00
    expect(find.text('Falta decidir 2 itens.'), findsOneWidget);
    final botao = tester.widget<ButtonStyleButton>(find.byKey(const Key('confirmarImportacao')));
    expect(botao.onPressed, isNull);

    // Biscoito: produto novo, com o preço sugerido pela margem.
    await tester.ensureVisible(find.byKey(const Key('novo-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('novo-2')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('nomeNovo'))).controller!.text, 'Biscoito maizena 400g');
    expect(tester.widget<TextField>(find.byKey(const Key('vendaNovo'))).controller!.text, '4,04');   // 2,625 ÷ 0,65
    await tester.tap(find.byKey(const Key('confirmarNovo')));
    await tester.pumpAndSettle();

    // Sacola: uso da loja, não entra no estoque.
    await tester.ensureVisible(find.byKey(const Key('ignorar-3')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ignorar-3')));
    await tester.pumpAndSettle();
    expect(find.text('Todos os itens decididos.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('darEntrada')));   // ainda não chegou
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmarImportacao')));
    await tester.pumpAndSettle();

    final pedido = api.pedidos.singleWhere((p) => p.caminho == '/api/notas/importar').corpo!;
    expect(pedido['darEntrada'], isFalse);
    final itens = (pedido['itens'] as List).cast<Map<String, dynamic>>();
    expect(itens[0]['produtoId'], 'p1');
    expect(itens[0]['fator'], 6);
    expect(itens[1]['novoProduto']['nome'], 'Biscoito maizena 400g');
    expect(itens[1]['novoProduto']['precoVenda'], 4.04);
    expect(itens[2]['ignorar'], isTrue);
    expect(find.text('Nota 4321 importada.'), findsOneWidget);
    expect(find.byKey(const Key('receber-4321')), findsOneWidget);
  });

  testWidgets('mudar o fator recalcula quantidade e custo', (tester) async {
    await _abrir(tester);
    await tester.tap(find.byKey(const Key('importarXml')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('fator-1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('fator-1')), '3');
    await tester.pump();

    expect(find.text('= 6 UN'), findsOneWidget);
    expect(find.text(r'R$ 41,00 cada'), findsOneWidget);
  });

  testWidgets('dar entrada numa nota que aguardava a mercadoria', (tester) async {
    final api = await _abrir(tester);
    api.importou = true;
    await tester.tap(find.text('Aguardando mercadoria'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('receber-4321')));
    await tester.pumpAndSettle();

    // A conferência mostra só o item ligado a produto, com a quantidade da nota.
    expect(find.text('Dar entrada · NF-e 4321'), findsOneWidget);
    expect(find.text('Na nota: 12 UN (2 FD)'), findsOneWidget);
    expect(find.textContaining('SACOLA'), findsNothing);
    await tester.tap(find.byKey(const Key('confirmarRecebimento')));
    await tester.pumpAndSettle();

    // Chegou tudo: o recebimento de sempre, sem corpo.
    final pedido = api.pedidos.singleWhere((p) => p.caminho == '/api/notas/n1/receber');
    expect(pedido.corpo, isNull);
    expect(find.text('Entrada da nota 4321 feita no estoque.'), findsOneWidget);
  });

  testWidgets('faltou mercadoria: manda o que chegou e mostra a devolução', (tester) async {
    final api = await _abrir(tester);
    api.importou = true;
    await tester.tap(find.text('Aguardando mercadoria'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('receber-4321')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('contado-1')), '10');
    await tester.pumpAndSettle();
    expect(find.text('Faltou 2 UN'), findsOneWidget);
    expect(find.textContaining(r'cerca de R$ 41,00'), findsOneWidget);   // 2 × 20,50
    await tester.enterText(find.byKey(const Key('motivoDevolucao')), 'Fardo rasgado');
    expect(find.text('Dar entrada e gerar devolução'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirmarRecebimento')));
    await tester.pumpAndSettle();

    final pedido = api.pedidos.singleWhere((p) => p.caminho == '/api/notas/n1/receber');
    expect(pedido.corpo, {
      'itens': [
        {'numeroItem': 1, 'quantidadeNaLoja': 10.0},
      ],
      'motivoDaDevolucao': 'Fardo rasgado',
    });
    expect(find.textContaining(r'devolução de R$ 41,00'), findsOneWidget);
  });

  testWidgets('"1.500" na contagem é mil e quinhentos, não 1,5', (tester) async {
    final api = await _abrir(tester);
    api.importou = true;
    await tester.tap(find.text('Aguardando mercadoria'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('receber-4321')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('contado-1')), '1.500');   // a nota tem 12: não falta nada
    await tester.pumpAndSettle();

    expect(find.textContaining('Faltou'), findsNothing);
    expect(find.text('Dar entrada'), findsWidgets);
  });

  testWidgets('quantidade inválida não deixa dar entrada', (tester) async {
    final api = await _abrir(tester);
    api.importou = true;
    await tester.tap(find.text('Aguardando mercadoria'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('receber-4321')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('contado-1')), 'abc');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmarRecebimento')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('erroRecebimento')), findsOneWidget);
    expect(api.pedidos.where((p) => p.caminho == '/api/notas/n1/receber'), isEmpty);
  });

  testWidgets('a prévia mostra as contas que a nota vai criar', (tester) async {
    final api = await _abrir(tester);
    api.previa = {
      ..._previa,
      'forma': 'Boleto',
      'parcelas': [
        {'numero': '001', 'vencimento': '2026-12-10', 'valor': 219.07},
        {'numero': '002', 'vencimento': '2026-12-25', 'valor': 219.08},
      ],
    };

    await tester.tap(find.byKey(const Key('importarXml')));
    await tester.pumpAndSettle();

    expect(find.text('Vira 2 contas a pagar'), findsOneWidget);
    expect(find.textContaining('Pagamento: Boleto'), findsOneWidget);
    expect(find.textContaining(r'001: R$ 219,07 em 10/12/2026'), findsOneWidget);
  });

  testWidgets('xml alterado: a assinatura é recusada e não deixa importar', (tester) async {
    final api = await _abrir(tester);
    api.previa = {
      ..._previa,
      'assinatura': {'situacao': 'Alterada', 'cadeia': 'NaoConferida', 'bloqueia': true,
                     'mensagem': 'A assinatura não confere com o conteúdo: o XML foi alterado depois de assinado. Não importe.'},
    };

    await tester.tap(find.byKey(const Key('importarXml')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ignorar-3')));
    for (final n in [2, 3]) {
      await tester.tap(find.byKey(Key('ignorar-$n')));
      await tester.pumpAndSettle();
    }

    expect(find.text('Assinatura digital recusada'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('situacaoImportacao'))).data,
        'A assinatura digital foi recusada: esta nota não pode ser importada.');
    expect(tester.widget<ButtonStyleButton>(find.byKey(const Key('confirmarImportacao'))).onPressed, isNull);
  });
}
