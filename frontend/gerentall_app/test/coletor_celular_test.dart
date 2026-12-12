import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/modelos/sessao.dart';
import 'package:gerentall_app/widgets/leitor_de_codigo.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

final _gerente = Sessao(token: 'token-ger', nome: 'Gil Gerente', perfil: 'Gerente', expiraEm: DateTime.utc(2030));
final _operador = Sessao(token: 'token-op', nome: 'Ana Operadora', perfil: 'Operador', expiraEm: DateTime.utc(2030));

// Arroz vem em caixas de 12 (o código da nota é o da caixa); Leite, por unidade.
const _caixaArroz = '17891000000016';
const _eanArroz = '7891000000030';
const _eanLeite = '7891000000023';

Map<String, Object?> _nota({bool comItens = true}) => {
      'id': 'n1', 'chave': '3126' * 11, 'numero': 123, 'serie': 1, 'emissao': '2026-12-01T10:00:00',
      'valorTotal': 500.0, 'status': 'EmTransito', 'fornecedorCodigo': 7, 'fornecedorNome': 'Atacadão',
      'importadaEm': '2026-12-02T12:00:00Z', 'recebidaEm': null, 'quantidadeDeItens': 2,
      'itens': comItens
          ? [
              {'numeroItem': 1, 'descricao': 'ARROZ T1 5KG CX12', 'gtin': _caixaArroz, 'unidadeComercial': 'CX',
               'quantidade': 2, 'fator': 12, 'quantidadeNaLoja': 24, 'custoUnitarioLoja': 18.0, 'produtoId': 'p1',
               'produtoCodigo': 1, 'produtoNome': 'Arroz 5kg', 'produtoUnidade': 'UN', 'lote': null, 'validade': null},
              {'numeroItem': 2, 'descricao': 'LEITE INTEGRAL 1L', 'gtin': _eanLeite, 'unidadeComercial': 'UN',
               'quantidade': 6, 'fator': 1, 'quantidadeNaLoja': 6, 'custoUnitarioLoja': 4.5, 'produtoId': 'p2',
               'produtoCodigo': 2, 'produtoNome': 'Leite 1L', 'produtoUnidade': 'UN', 'lote': null, 'validade': null},
            ]
          : null,
    };

Map<String, Object?> _saldo(String id, int codigo, String nome, double saldo) => {
      'produtoId': id, 'codigo': codigo, 'nome': nome, 'unidade': 'UN', 'categoriaNome': 'Mercearia',
      'saldo': saldo, 'estoqueMinimo': 5, 'situacao': 'Ok', 'precoCusto': 18.0, 'valorEmEstoque': 360.0,
    };

class _ApiFalsa {
  _ApiFalsa({this.respostaDoReceber});

  /// Troca a resposta do POST de receber (ex.: a API recusando).
  final http.Response? respostaDoReceber;

  final pedidos = <http.Request>[];

  late final cliente = MockClient((req) async {
    pedidos.add(req);
    if (req.url.path == '/api/notas/n1/receber' && respostaDoReceber != null) return respostaDoReceber!;
    final busca = req.url.queryParameters['busca'];
    return switch (req.url.path) {
      '/api/painel' => _json({
          'hoje': '2026-12-03', 'vendas': null,
          'estoque': {'valorEmEstoque': 0, 'produtosAtivos': 2, 'abaixoDoMinimo': 0, 'zerados': 0,
                      'comLoteVencendo': 0, 'comLoteVencido': 0},
          'abaixoDoMinimo': [], 'vencendo': [],
        }),
      '/api/notas' => _json([_nota(comItens: false)]),
      '/api/notas/n1' => _json(_nota()),
      '/api/notas/n1/receber' => _json({..._nota(), 'status': 'Recebida'}),
      '/api/estoque' => _json(switch (busca) {
          _eanArroz => [_saldo('p1', 1, 'Arroz 5kg', 20)],
          null || '' => [_saldo('p1', 1, 'Arroz 5kg', 20), _saldo('p2', 2, 'Leite 1L', 6)],
          _ => [],
        }),
      '/api/estoque/p1/ajuste' => _json({'id': 5, 'tipo': 'Ajuste', 'quantidade': -2, 'saldoDepois': 18,
          'motivo': 'Inventário pelo celular', 'ocorridoEm': '2026-12-03T15:00:00Z'}),
      '/api/categorias' || '/api/fornecedores' => _json([]),
      '/api/pdv/leitor' when req.method == 'POST' => switch ((jsonDecode(req.body) as Map)['codigo']) {
          _eanArroz => _json({'caixa': 'Caixa 1', 'produto': 'Arroz 5kg', 'preco': 27.9}),
          final c => _json({'title': 'Erro', 'detail': 'Nenhum produto com o código $c.'}, status: 404),
        },
      _ => http.Response('', 404),
    };
  });

  List<String> get caminhos => [for (final p in pedidos) '${p.method} ${p.url.path}'];
}

/// A "câmera" dos testes: entrega os códigos na ordem e guarda os recados.
AbrirLeitor _leitor(List<String> codigos, List<String> recados) =>
    (context, {required aoLer, bool continuo = false}) async {
      for (final c in codigos) {
        recados.add(await aoLer(c));
      }
    };

Future<_ApiFalsa> _abrir(WidgetTester tester, {Sessao? sessao, AbrirLeitor? leitor}) async {
  // Tamanho de um celular comum, em pé.
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _ApiFalsa();
  await tester.pumpWidget(GerentAllApp(
    api: ApiCliente(cliente: api.cliente, baseUrl: 'https://api.teste'),
    relogioAoVivo: false,
    sessaoInicial: sessao ?? _gerente,
    celular: true,
    abrirLeitor: leitor ?? _leitor(const [], []),
  ));
  await tester.pumpAndSettle();
  return api;
}

Future<void> _aba(WidgetTester tester, String nome) async {
  await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(nome)));
  await tester.pumpAndSettle();
}

String _texto(WidgetTester tester, String chave) => (tester.widget(find.byKey(Key(chave))) as Text).data!;

void main() {
  group('Menu do celular', () {
    testWidgets('gerente vê Início, Estoque, Conferir e Inventário; nada das telas de computador', (tester) async {
      await _abrir(tester);

      final barra = find.byType(NavigationBar);
      for (final aba in ['Início', 'Estoque', 'Caixa', 'Conferir', 'Inventário']) {
        expect(find.descendant(of: barra, matching: find.text(aba)), findsOneWidget);
      }
      expect(find.text('Fornecedores'), findsNothing);
      expect(find.text('Relatórios'), findsNothing);
      expect(find.text('Notas de entrada'), findsNothing);
    });

    testWidgets('operador só consulta: Início e Estoque', (tester) async {
      await _abrir(tester, sessao: _operador);

      final barra = find.byType(NavigationBar);
      expect(find.descendant(of: barra, matching: find.text('Estoque')), findsOneWidget);
      expect(find.descendant(of: barra, matching: find.text('Caixa')), findsOneWidget);
      expect(find.descendant(of: barra, matching: find.text('Conferir')), findsNothing);
      expect(find.descendant(of: barra, matching: find.text('Inventário')), findsNothing);
    });

    testWidgets('a consulta de Estoque abre no celular', (tester) async {
      final api = await _abrir(tester);
      await _aba(tester, 'Estoque');

      expect(api.caminhos, contains('GET /api/estoque'));
      expect(find.text('Leite 1L'), findsWidgets);
    });

    testWidgets('trocar de aba no meio da conferência não perde a contagem', (tester) async {
      final recados = <String>[];
      await _abrir(tester, leitor: _leitor([_eanLeite], recados));
      await _aba(tester, 'Conferir');
      await tester.tap(find.byKey(const Key('nota-n1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('abrirCamera')));
      await tester.pumpAndSettle();

      await _aba(tester, 'Início');
      await _aba(tester, 'Conferir');

      expect(_texto(tester, 'contado-2'), 'Conferido: 1');
    });
  });

  group('Conferir recebimento', () {
    testWidgets('lê caixas e unidades, mostra o que falta e recebe a nota mesmo assim', (tester) async {
      final recados = <String>[];
      final api = await _abrir(tester, leitor: _leitor([
        _caixaArroz, // 1 caixa = 12 arroz
        _eanArroz, // 1 arroz avulso, achado pelo cadastro
        _eanLeite, _eanLeite, _eanLeite, _eanLeite, _eanLeite, _eanLeite, _eanLeite, // 7 leites: sobra 1
        '7890000000999', // não é desta nota
      ], recados));

      await _aba(tester, 'Conferir');
      final listar = api.pedidos.firstWhere((p) => p.url.path == '/api/notas');
      expect(listar.url.queryParameters['status'], 'EmTransito');
      expect(find.text('Nota 123'), findsOneWidget);
      expect(find.text('Atacadão'), findsOneWidget);

      await tester.tap(find.byKey(const Key('nota-n1')));
      await tester.pumpAndSettle();
      expect(_texto(tester, 'situacao-1'), 'Falta 24');
      expect(_texto(tester, 'itensConferidos'), '0 de 2');

      await tester.tap(find.byKey(const Key('abrirCamera')));
      await tester.pumpAndSettle();

      expect(recados.first, 'Arroz 5kg: +12 (1 CX) · 12 de 24 UN');
      expect(recados[1], 'Arroz 5kg: +1 · 13 de 24 UN');
      expect(recados.last, 'O código 7890000000999 não é de nenhum item desta nota.');
      expect(_texto(tester, 'contado-1'), 'Conferido: 13');
      expect(_texto(tester, 'situacao-1'), 'Falta 11');
      expect(_texto(tester, 'situacao-2'), 'Sobra 1');
      // O EAN do arroz foi achado pela busca do estoque, uma vez só.
      expect(api.pedidos.where((p) => p.url.queryParameters['busca'] == _eanArroz), hasLength(1));

      await tester.tap(find.byKey(const Key('receberNota')));
      await tester.pumpAndSettle();
      expect(find.text('A conferência não bateu'), findsOneWidget);
      expect(find.textContaining('Arroz 5kg: falta 11 UN'), findsOneWidget);
      expect(find.textContaining('Leite 1L: sobra 1 UN'), findsOneWidget);
      expect(api.caminhos, isNot(contains('POST /api/notas/n1/receber')));

      await tester.tap(find.text('Receber mesmo assim'));
      await tester.pumpAndSettle();

      expect(api.caminhos, contains('POST /api/notas/n1/receber'));
      expect(_texto(tester, 'mensagemConferencia'), 'Entrada da nota 123 feita no estoque.');
    });

    testWidgets('código digitado e quantidade corrigida à mão: tudo bate e recebe sem perguntar', (tester) async {
      final api = await _abrir(tester);
      await _aba(tester, 'Conferir');
      await tester.tap(find.byKey(const Key('nota-n1')));
      await tester.pumpAndSettle();

      // Leitor USB ou digitado: o código e Enter.
      await tester.enterText(find.byKey(const Key('campoCodigo')), _caixaArroz);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('campoCodigo')), _caixaArroz);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(_texto(tester, 'situacao-1'), 'OK');

      await tester.tap(find.byKey(const Key('item-2')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('quantidadeConferida')), '6');
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('OK')));
      await tester.pumpAndSettle();
      expect(_texto(tester, 'situacao-2'), 'OK');
      expect(_texto(tester, 'itensConferidos'), '2 de 2');

      await tester.tap(find.byKey(const Key('receberNota')));
      await tester.pumpAndSettle();

      expect(find.text('A conferência não bateu'), findsNothing);
      expect(api.caminhos, contains('POST /api/notas/n1/receber'));
    });

    testWidgets('a API recusa o receber: mostra o motivo e a conferência continua', (tester) async {
      final api = _ApiFalsa(
          respostaDoReceber: _json({'title': 'Proibido', 'detail': 'Seu perfil não pode receber notas.'}, status: 403));
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GerentAllApp(
        api: ApiCliente(cliente: api.cliente, baseUrl: 'https://api.teste'),
        relogioAoVivo: false,
        sessaoInicial: _gerente,
        celular: true,
      ));
      await tester.pumpAndSettle();
      await _aba(tester, 'Conferir');
      await tester.tap(find.byKey(const Key('nota-n1')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('receberNota')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Receber mesmo assim'));
      await tester.pumpAndSettle();

      expect(_texto(tester, 'recado'), 'Seu perfil não pode receber notas.');
      expect(find.byKey(const Key('receberNota')), findsOneWidget);
    });
  });

  group('Pistola do caixa', () {
    testWidgets('a câmera manda cada código ao caixa e mostra o produto ou o erro', (tester) async {
      final recados = <String>[];
      final api = await _abrir(tester, sessao: _operador, leitor: _leitor([_eanArroz, '999'], recados));
      await _aba(tester, 'Caixa');
      await tester.tap(find.byKey(const Key('lerParaOCaixa')));
      await tester.pumpAndSettle();

      expect(recados, [r'Arroz 5kg · R$ 27,90 → Caixa 1', 'Nenhum produto com o código 999.']);
      expect(find.text(r'Arroz 5kg · R$ 27,90 → Caixa 1'), findsOneWidget);
      final enviados = [for (final p in api.pedidos) if (p.url.path == '/api/pdv/leitor') jsonDecode(p.body)];
      expect(enviados, [{'codigo': _eanArroz}, {'codigo': '999'}]);

      // Sem câmera (ou no emulador): digita o código.
      await tester.enterText(find.byKey(const Key('codigoParaOCaixa')), ' $_eanArroz ');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      expect(find.text(r'Arroz 5kg · R$ 27,90 → Caixa 1'), findsNWidgets(2));
    });
  });

  group('Inventário', () {
    testWidgets('lê o código, mostra o saldo do sistema e grava a contagem', (tester) async {
      final api = await _abrir(tester, leitor: _leitor([_eanArroz], []));
      await _aba(tester, 'Inventário');

      await tester.tap(find.byKey(const Key('abrirCamera')));
      await tester.pumpAndSettle();

      final busca = api.pedidos.lastWhere((p) => p.url.path == '/api/estoque');
      expect(busca.url.queryParameters['busca'], _eanArroz);
      expect(_texto(tester, 'produtoLido'), 'Arroz 5kg');
      expect(_texto(tester, 'saldoDoSistema'), '20 UN');

      await tester.enterText(find.byKey(const Key('contagem')), '18');
      await tester.tap(find.byKey(const Key('gravarContagem')));
      await tester.pumpAndSettle();

      final ajuste = api.pedidos.singleWhere((p) => p.url.path == '/api/estoque/p1/ajuste');
      expect(ajuste.method, 'POST');
      expect(jsonDecode(ajuste.body), {'saldoContado': 18.0, 'motivo': 'Inventário pelo celular'});
      expect(_texto(tester, 'mensagemInventario'), 'Arroz 5kg: saldo ajustado de 20 para 18 (−2 UN).');
      expect(find.text('20 → 18 UN'), findsOneWidget);
      expect(find.byKey(const Key('produtoLido')), findsNothing);
    });

    testWidgets('contagem igual ao sistema não grava ajuste', (tester) async {
      final api = await _abrir(tester);
      await _aba(tester, 'Inventário');

      await tester.enterText(find.byKey(const Key('campoCodigo')), _eanArroz);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('contagem')), '20');
      await tester.tap(find.byKey(const Key('gravarContagem')));
      await tester.pumpAndSettle();

      expect(api.caminhos, isNot(contains('POST /api/estoque/p1/ajuste')));
      expect(_texto(tester, 'mensagemInventario'), 'Arroz 5kg: confere com o sistema, nada a ajustar.');
    });

    testWidgets('código que não existe e contagem inválida', (tester) async {
      final api = await _abrir(tester);
      await _aba(tester, 'Inventário');

      await tester.enterText(find.byKey(const Key('campoCodigo')), '7890000000999');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(_texto(tester, 'mensagemInventario'), 'Nenhum produto com o código 7890000000999.');

      await tester.enterText(find.byKey(const Key('campoCodigo')), _eanArroz);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('contagem')), '2,5');
      await tester.tap(find.byKey(const Key('gravarContagem')));
      await tester.pumpAndSettle();

      expect(_texto(tester, 'mensagemInventario'), 'Arroz 5kg é vendido por unidade: digite um número inteiro.');
      expect(api.caminhos, isNot(contains('POST /api/estoque/p1/ajuste')));
    });
  });
}
