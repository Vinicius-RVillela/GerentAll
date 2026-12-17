import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/modelos/produto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

const _arroz = {
  'id': '0199a1b2-0000-7000-8000-0000000000a1',
  'codigo': 1,
  'nome': 'Arroz tipo 1 5kg',
  'descricao': null,
  'codigoBarras': '7891000100103',
  'unidade': 'UN',
  'categoriaId': 'cat-1',
  'categoriaNome': 'Mercearia',
  'fornecedorId': 'forn-1',
  'fornecedorCodigo': 1,
  'fornecedorNome': 'Distribuidora Exemplo',
  'precoCusto': 20.0,
  'precoVenda': 27.9,
  'margemPercentual': 28.32,
  'markupPercentual': 39.5,
  'perdaPercentual': 0.0,
  'estoqueMinimo': 10.0,
  'ativo': true,
  'preco': {
    'custoComPerda': 20.0, 'valorPerda': 0.0, 'lucroBruto': 7.9, 'margemBrutaPercentual': 28.32,
    'markupPercentual': 39.5, 'valorImposto': 0.0, 'valorTaxaCartao': 0.0, 'valorDespesasFixas': 0.0,
    'lucroLiquido': 7.9, 'margemLiquidaPercentual': 28.32, 'precoMinimo': 20.0, 'situacao': 'Lucro',
  },
};

final _queijo = {
  ..._arroz,
  'id': '0199a1b2-0000-7000-8000-0000000000a2',
  'codigo': 12,
  'nome': 'Queijo muçarela',
  'codigoBarras': null,
  'unidade': 'KG',
  'fornecedorId': null,
  'fornecedorCodigo': null,
  'fornecedorNome': null,
  'precoCusto': 32.0,
  'precoVenda': 49.9,
  'margemPercentual': 35.87,
  'markupPercentual': 55.94,
  'preco': {
    'custoComPerda': 32.0, 'valorPerda': 0.0, 'lucroBruto': 17.9, 'margemBrutaPercentual': 35.87,
    'markupPercentual': 55.94, 'valorImposto': 0.0, 'valorTaxaCartao': 0.0, 'valorDespesasFixas': 0.0,
    'lucroLiquido': 17.9, 'margemLiquidaPercentual': 35.87, 'precoMinimo': 32.0, 'situacao': 'Lucro',
  },
};

class _ApiFalsa {
  final pedidos = <({String metodo, Uri url, Map<String, dynamic>? corpo})>[];
  http.Response? respostaDoSalvar;

  /// O que a API devolve para a lista de produtos, as unidades e se o módulo Serviços está ligado.
  List<Map<String, Object?>> produtos = [_arroz, _queijo];
  List<Map<String, Object?>>? unidades;
  bool servicosLigado = false;

  late final cliente = MockClient((req) async {
    final corpo = req.body.isEmpty ? null : jsonDecode(req.body) as Map<String, dynamic>;
    pedidos.add((metodo: req.method, url: req.url, corpo: corpo));
    switch ((req.method, req.url.path)) {
      case ('GET', '/api/fornecedores'):
        return _json([
          {'id': 'forn-1', 'codigo': 1, 'documento': '11222333000181', 'documentoFormatado': '11.222.333/0001-81',
           'razaoSocial': 'Distribuidora Exemplo LTDA', 'nomeFantasia': 'Distribuidora Exemplo', 'ativo': true},
        ]);
      case ('GET', '/api/loja'):
        return _json({'nome': 'Mercadinho', 'impostoVendaPercentual': 6, 'taxaCartaoPercentual': 2, 'despesasFixasPercentual': 7});
      case ('GET', '/api/categorias'):
        return _json([{'id': 'cat-1', 'nome': 'Mercearia', 'ativo': true}]);
      case ('GET', '/api/produtos'):
        return _json(produtos);
      case ('GET', '/api/unidades'):
        return unidades == null ? http.Response('', 404) : _json(unidades);
      case ('GET', '/api/modulos'):
        return _json({
          'ramo': 'Mercado', 'nomeDoRamo': 'Mercado',
          'modulos': [
            {'codigo': 'Servicos', 'nome': 'Serviços', 'descricao': '', 'ativo': servicosLigado, 'ligadoNoRamo': false,
             'impedimento': null},
          ],
        });
      case ('POST', '/api/produtos'):
        return respostaDoSalvar ?? _json({..._arroz, 'codigo': 13}, status: 201);
      case ('PUT', _):
        return _json(_arroz);
      case ('GET', '/api/produtos/0199a1b2-0000-7000-8000-0000000000a1/historico'):
        return _json([
          {'campo': 'Preço de venda', 'de': r'R$ 27,90', 'para': r'R$ 29,90', 'usuario': 'Villela',
           'alteradoEm': '2026-11-28T18:30:00Z'},
          {'campo': 'Cadastro', 'de': null, 'para': r'Arroz tipo 1 5kg · venda R$ 27,90', 'usuario': null,
           'alteradoEm': '2026-11-20T12:00:00Z'},
        ]);
    }
    return http.Response('', 404);
  });

  Iterable<({String metodo, Uri url, Map<String, dynamic>? corpo})> de(String metodo, String caminho) =>
      pedidos.where((p) => p.metodo == metodo && p.url.path == caminho);
}

Future<_ApiFalsa> _abrirProdutos(WidgetTester tester, {void Function(_ApiFalsa)? preparar}) async {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _ApiFalsa();
  preparar?.call(api);
  await tester.pumpWidget(GerentAllApp(
    api: ApiCliente(cliente: api.cliente, baseUrl: 'https://api.teste'),
    relogioAoVivo: false,
    sessaoInicial: sessaoAdmin,
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Produtos').first);
  await tester.pumpAndSettle();
  return api;
}

Finder _noDialogo(Finder f) => find.descendant(of: find.byType(Dialog), matching: f);

void main() {
  test('dinheiro e números no formato brasileiro', () {
    expect(dinheiro(1234.5), r'R$ 1.234,50');
    expect(dinheiro(0), r'R$ 0,00');
    expect(lerNumeroBr('1.234,50'), 1234.5);
    expect(lerNumeroBr('27,9'), 27.9);
    expect(lerNumeroBr('abc'), isNull);
    expect(codigoInterno(7), '00007');
  });

  testWidgets('tabela mostra código interno, fornecedor, preços e margem', (tester) async {
    await _abrirProdutos(tester);

    expect(find.text('00001'), findsOneWidget);
    expect(find.text('Arroz tipo 1 5kg'), findsOneWidget);
    expect(find.text('#1 · Distribuidora Exemplo'), findsOneWidget);
    expect(find.text(r'R$ 27,90'), findsOneWidget);
    expect(find.text('28,3%'), findsOneWidget);   // margem sobre a venda
    expect(find.text(r'R$ 7,90'), findsOneWidget);  // lucro líquido
    expect(find.text('00012'), findsOneWidget);
  });

  testWidgets('clicar no cabeçalho ordena pela coluna', (tester) async {
    await _abrirProdutos(tester);
    double y(String texto) => tester.getTopLeft(find.text(texto)).dy;

    expect(y('00001'), lessThan(y('00012')));   // por nome: Arroz antes de Queijo
    await tester.tap(find.text('MARGEM'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MARGEM'));   // segunda vez: decrescente
    await tester.pumpAndSettle();
    expect(y('00012'), lessThan(y('00001')));
  });

  testWidgets('busca e filtro por fornecedor vão para a API', (tester) async {
    final api = await _abrirProdutos(tester);

    await tester.enterText(find.byKey(const Key('buscaProduto')), '12');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(api.de('GET', '/api/produtos').last.url.queryParameters['busca'], '12');

    await tester.tap(find.byKey(const Key('filtroFornecedor')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#1 · Distribuidora Exemplo').last);
    await tester.pumpAndSettle();
    expect(api.de('GET', '/api/produtos').last.url.queryParameters['fornecedorId'], 'forn-1');
  });

  testWidgets('novo produto: escolhe fornecedor, vê a margem e salva', (tester) async {
    final api = await _abrirProdutos(tester);

    await tester.tap(find.byKey(const Key('novoProduto')));
    await tester.pumpAndSettle();
    expect(_noDialogo(find.text('Novo produto')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('nomeProduto')), 'Açúcar cristal 1kg');
    await tester.enterText(find.byKey(const Key('ean')), '7891910000197');
    await tester.enterText(find.byKey(const Key('custo')), '3,20');
    await tester.enterText(find.byKey(const Key('venda')), '4,99');
    await tester.pump();
    expect(find.byKey(const Key('margemBruta')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('margemBruta'))).data, '35,9%');

    await tester.tap(find.byKey(const Key('fornecedor')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#1 · Distribuidora Exemplo').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('salvarProduto')));
    await tester.pumpAndSettle();

    final enviado = api.de('POST', '/api/produtos').single.corpo!;
    expect(enviado['nome'], 'Açúcar cristal 1kg');
    expect(enviado['precoCusto'], 3.2);
    expect(enviado['precoVenda'], 4.99);
    expect(enviado['unidade'], 'UN');
    expect(enviado['fornecedorId'], 'forn-1');
    expect(_noDialogo(find.text('Novo produto')), findsNothing);
  });

  testWidgets('venda abaixo do custo mostra prejuízo; erro da API aparece', (tester) async {
    final api = await _abrirProdutos(tester);
    await tester.tap(find.byKey(const Key('novoProduto')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('nomeProduto')), 'Teste');
    await tester.enterText(find.byKey(const Key('custo')), '10');
    await tester.enterText(find.byKey(const Key('venda')), '8');
    await tester.pump();
    expect(find.text('Prejuízo: vende abaixo do custo'), findsOneWidget);

    api.respostaDoSalvar = _json({'detail': 'Já existe um produto com o código de barras 7891000100103.'}, status: 409);
    await tester.tap(find.byKey(const Key('salvarProduto')));
    await tester.pumpAndSettle();
    expect(find.text('Já existe um produto com o código de barras 7891000100103.'), findsOneWidget);
  });

  testWidgets('editar: abre com o código interno e manda PUT', (tester) async {
    final api = await _abrirProdutos(tester);

    await tester.tap(find.text('Arroz tipo 1 5kg'));
    await tester.pumpAndSettle();
    expect(find.text('Código 00001'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('venda')), '29,90');
    await tester.tap(find.byKey(const Key('salvarProduto')));
    await tester.pumpAndSettle();

    final put = api.pedidos.singleWhere((p) => p.metodo == 'PUT');
    expect(put.url.path, '/api/produtos/0199a1b2-0000-7000-8000-0000000000a1');
    expect(put.corpo!['precoVenda'], 29.9);
    expect(put.corpo!['fornecedorId'], 'forn-1');
  });

  test('a conta do preço bate com a do C#', () {
    const despesas = DespesasDaVenda(imposto: 6, taxaCartao: 2, fixas: 7);
    final c = ContaDoPreco.calcular(custo: 10, venda: 15, perdaPercentual: 5, despesas: despesas);

    expect(c.custoComPerda, 10.53);
    expect(c.valorPerda, 0.53);
    expect(c.lucroBruto, 5);
    expect(c.margemBrutaPercentual, 33.33);
    expect(c.markupPercentual, 50);
    expect(c.valorImposto, 0.9);
    expect(c.valorTaxaCartao, 0.3);
    expect(c.valorDespesasFixas, 1.05);
    expect(c.lucroLiquido, 2.22);
    expect(c.margemLiquidaPercentual, 14.82);
    expect(c.precoMinimo, 12.38);
    expect(c.situacao, SituacaoDoPreco.lucro);
    expect(ContaDoPreco.precoSugerido(custo: 10, margemLiquidaPercentual: 20, perdaPercentual: 5, despesas: despesas), 16.19);
    expect(ContaDoPreco.precoSugerido(custo: 10, margemLiquidaPercentual: 85, despesas: despesas), isNull);
    expect(ContaDoPreco.calcular(custo: 10, venda: 12, perdaPercentual: 5, despesas: despesas).situacao,
        SituacaoDoPreco.prejuizoNasDespesas);
  });

  testWidgets('conta completa com as despesas da loja e preço sugerido', (tester) async {
    final api = await _abrirProdutos(tester);
    await tester.tap(find.byKey(const Key('novoProduto')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('nomeProduto')), 'Óleo a granel');
    await tester.tap(find.text('L'));
    await tester.enterText(find.byKey(const Key('custo')), '10');
    await tester.enterText(find.byKey(const Key('venda')), '15');
    await tester.enterText(find.byKey(const Key('perda')), '5');
    await tester.pumpAndSettle();

    String texto(String chave) => tester.widget<Text>(find.byKey(Key(chave))).data!;
    expect(texto('lucroLiquido'), r'R$ 2,22');
    expect(texto('markup'), '50%');
    expect(texto('precoMinimo'), r'R$ 12,38');

    expect(find.text('Usar R\$ 16,19'), findsOneWidget);       // margem líquida de 20%
    await tester.ensureVisible(find.byKey(const Key('usarSugerido')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('usarSugerido')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('salvarProduto')));
    await tester.pumpAndSettle();

    final enviado = api.de('POST', '/api/produtos').single.corpo!;
    expect(enviado['precoVenda'], 16.19);
    expect(enviado['perdaPercentual'], 5);
    expect(enviado['unidade'], 'L');
  });

  testWidgets('unidades: UN, KG, L, CX e FD', (tester) async {
    await _abrirProdutos(tester);
    await tester.tap(find.byKey(const Key('novoProduto')));
    await tester.pumpAndSettle();

    for (final u in ['UN', 'KG', 'L', 'CX', 'FD']) {
      expect(find.descendant(of: find.byKey(const Key('unidade')), matching: find.text(u)), findsOneWidget);
    }
  });

  testWidgets('unidade da empresa (ROLO) vem da API e o produto que a usa é salvo sem trocar para UN', (tester) async {
    final fita = {..._arroz, 'nome': 'Fita isolante', 'unidade': 'ROLO'};
    await _abrirProdutos(tester, preparar: (a) {
      a.produtos = [fita];
      a.unidades = [
        {'id': 1, 'sigla': 'UN', 'nome': 'Unidade', 'casasDecimais': 0, 'ativa': true, 'doSistema': true, 'produtosUsando': 0},
        {'id': 50, 'sigla': 'ROLO', 'nome': 'Rolo', 'casasDecimais': 0, 'ativa': true, 'doSistema': false, 'produtosUsando': 1},
        {'id': 51, 'sigla': 'VELHA', 'nome': 'Velha', 'casasDecimais': 0, 'ativa': false, 'doSistema': false, 'produtosUsando': 0},
      ];
    }).then((api) async {
      await tester.tap(find.text('Fita isolante'));
      await tester.pumpAndSettle();

      // A da empresa aparece; a desativada não (produto novo não deve usá-la).
      expect(find.byKey(const Key('unidade-ROLO')), findsOneWidget);
      expect(find.byKey(const Key('unidade-VELHA')), findsNothing);
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('unidade-ROLO'))).selected, isTrue);

      await tester.tap(find.byKey(const Key('salvarProduto')));
      await tester.pumpAndSettle();
      expect(api.pedidos.where((p) => p.metodo == 'PUT').single.corpo!['unidade'], 'ROLO');
    });
  });

  testWidgets('API de unidades fora do ar: o cadastro continua com as unidades do sistema', (tester) async {
    await _abrirProdutos(tester);
    await tester.tap(find.byKey(const Key('novoProduto')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('unidade-KG')), findsOneWidget);
    expect(find.byKey(const Key('tipoDoItem')), findsNothing); // módulo Serviços fora: só produto
  });

  testWidgets('Serviço: só aparece com o módulo ligado, não pede estoque mínimo e vai com tipo Servico', (tester) async {
    final api = await _abrirProdutos(tester, preparar: (a) => a.servicosLigado = true);
    await tester.tap(find.byKey(const Key('novoProduto')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('estoqueMinimo')), findsOneWidget);
    await tester.tap(find.text('Serviço'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('estoqueMinimo')), findsNothing);

    await tester.enterText(find.byKey(const Key('nomeProduto')), 'Instalação');
    await tester.enterText(find.byKey(const Key('venda')), '150');
    await tester.tap(find.byKey(const Key('salvarProduto')));
    await tester.pumpAndSettle();

    final enviado = api.de('POST', '/api/produtos').single.corpo!;
    expect(enviado['tipo'], 'Servico');
    expect(enviado['estoqueMinimo'], 0);
  });

  testWidgets('histórico do produto: o que mudou e quem mudou', (tester) async {
    await _abrirProdutos(tester);
    await tester.tap(find.text('Arroz tipo 1 5kg'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('historicoProduto')));
    await tester.pumpAndSettle();

    Finder noHistorico(Finder f) => find.descendant(of: find.byType(AlertDialog), matching: f);
    expect(noHistorico(find.text('Preço de venda')), findsOneWidget);
    expect(noHistorico(find.text('Villela')), findsOneWidget);
    expect(find.text('sem registro'), findsOneWidget);
    expect(find.textContaining('Arroz tipo 1 5kg · venda'), findsOneWidget);
  });
}
