import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:gerentall_app/telas/pdv_dialogos.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/modelos/pdv.dart';
import 'package:gerentall_app/modelos/produto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

http.Response _erro(String detalhe, int status) => _json({'title': 'Erro', 'detail': detalhe}, status: status);

const _leite = {
  'id': 'p1', 'codigo': 1, 'codigoBarras': '7891000100103', 'nome': 'Leite integral 1L',
  'unidade': 'UN', 'preco': 5.99, 'saldo': 24,
};
const _queijo = {
  'id': 'p2', 'codigo': 12, 'codigoBarras': null, 'nome': 'Queijo minas', 'unidade': 'KG', 'preco': 49.90, 'saldo': 3,
};
const _maria = {
  'id': 'c1', 'codigo': 'K7QM', 'nome': 'Maria da Silva', 'cpf': '***.982.247-**', 'bloqueado': false,
  'descontoPercentual': 10,
};

Map<String, Object?> _sessao({int vendas = 0, double total = 0}) => {
      'id': 's1', 'caixa': 'Caixa 1', 'abertaEm': '2026-12-12T11:00:00Z', 'valorAbertura': 100,
      'vendas': vendas, 'totalVendido': total,
    };

class _ApiFalsa {
  _ApiFalsa({this.caixaAberto = false});

  bool caixaAberto;

  /// O que o "celular" leu: o PDV recebe na primeira pergunta depois de abrir.
  List<String> doCelular = [];
  final pedidos = <({String metodo, String caminho, Object? corpo})>[];

  late final cliente = MockClient((req) async {
    final corpo = req.body.isEmpty ? null : jsonDecode(req.body);
    final p = req.url.path;
    pedidos.add((metodo: req.method, caminho: p, corpo: corpo));
    switch ((req.method, p)) {
      case ('POST', '/api/autenticacao/pdv'):
        return (corpo as Map<String, dynamic>)['codigo'] == '1'
            ? _json({'token': 't', 'nome': 'Ana Souza', 'perfil': 'Operador', 'expiraEmUtc': '2030-01-01T00:00:00Z'})
            : _erro('Código de operador não encontrado ou desativado.', 401);
      case ('GET', '/api/pdv/caixa'):
        return caixaAberto ? _json(_sessao()) : http.Response('', 204);
      case ('POST', '/api/pdv/caixa/abrir'):
        caixaAberto = true;
        return _json(_sessao());
      case ('GET', '/api/pdv/produtos/7891000100103' || '/api/pdv/produtos/1'):
        return _json(_leite);
      case ('GET', '/api/pdv/produtos/12'):
        return _json(_queijo);
      case ('GET', '/api/pdv/produtos'):
        return _json([_leite]);
      case ('GET', _) when p.startsWith('/api/pdv/produtos/'):
        return _erro('Nenhum produto com o código ${p.split('/').last}.', 404);
      case ('POST', '/api/pdv/cliente'):
        final c = corpo as Map<String, dynamic>;
        return c['codigo'] == 'K7QM' || c['cpf'] == '52998224725' ? _json(_maria) : _erro('Nenhum cliente com este CPF.', 404);
      case ('POST', '/api/pdv/vendas'):
        return _json({
          'id': 'v1', 'numero': 1, 'subtotal': 29.69, 'desconto': 2.97, 'total': 26.72, 'troco': 43.28,
          'cliente': 'Maria da Silva', 'finalizadaEm': '2026-12-12T15:00:00Z',
        });
      case ('GET', '/api/pdv/leitor'):
        final depois = int.parse(req.url.queryParameters['depois']!);
        if (depois < 0) return _json({'ultima': 0, 'codigos': []});
        if (depois == 0 && doCelular.isNotEmpty) return _json({'ultima': doCelular.length, 'codigos': doCelular});
        // Sem mais nada: a API recusa e o PDV para de perguntar (nos testes não há espera).
        return _erro('Fim do teste.', 409);
      case ('GET', '/api/pdv/caixa/relatorio'):
        return _json({
          'caixa': 'Caixa 1', 'abertaEm': '2026-12-12T11:00:00Z', 'valorAbertura': 100, 'vendas': 1,
          'totalVendido': 26.72, 'totalDeDescontos': 2.97,
          'porForma': [{'forma': 'Dinheiro', 'valor': 6.72}, {'forma': 'Pix', 'valor': 20}],
          'dinheiroEsperado': 106.72,
          'lista': [
            {'numero': 1, 'finalizadaEm': '2026-12-12T15:00:00Z', 'cliente': 'Maria da Silva', 'produtos': 2,
             'subtotal': 29.69, 'desconto': 2.97, 'total': 26.72, 'formas': 'Dinheiro, Pix'},
          ],
        });
    }
    return _erro('Não encontrado', 404);
  });
}

Future<_ApiFalsa> _abrirPdv(WidgetTester tester, {bool caixaAberto = false, List<String> doCelular = const []}) async {
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _ApiFalsa(caixaAberto: caixaAberto)..doCelular = doCelular;
  await tester.pumpWidget(GerentAllApp(
    api: ApiCliente(cliente: api.cliente, baseUrl: 'https://api.teste'),
    relogioAoVivo: false,
  ));
  await tester.pumpAndSettle();
  // O Operador entra pelo botão PDV da tela de login, com o código.
  await tester.tap(find.byKey(const Key('entrarNoPdv')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('codigoDoOperador')), '1');
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
  return api;
}

Future<void> _digitar(WidgetTester tester, String chave, String texto) async {
  await tester.enterText(find.byKey(Key(chave)), texto);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

Future<void> _tecla(WidgetTester tester, LogicalKeyboardKey tecla) async {
  await tester.sendKeyEvent(tecla);
  await tester.pumpAndSettle();
}

String _texto(WidgetTester tester, String chave) => tester.widget<Text>(find.byKey(Key(chave))).data!;

void main() {
  group('contas do caixa', () {
    test('iguais às da API: linha arredondada, desconto do cliente e total', () {
      final carrinho = CarrinhoDoCaixa()
        ..cliente = ClienteDoPdv.fromJson(_maria)
        ..adicionar(ProdutoDoPdv.fromJson(_leite), 1000)
        ..adicionar(ProdutoDoPdv.fromJson(_queijo), 355)
        ..adicionar(ProdutoDoPdv.fromJson(_leite), 1000);

      expect(carrinho.itens, hasLength(2));                // o leite passado de novo soma na linha dele
      expect(carrinho.itens.first.quantidadeComUnidade, '2 UN');
      expect(carrinho.subtotalEmCentavos, 2969);           // 11,98 + 17,71 (17,7145)
      expect(carrinho.descontoEmCentavosDoCliente, 297);   // 10% de 29,69 = 2,969
      expect(carrinho.totalEmCentavos, 2672);
      expect(carrinho.volumes, 3);                         // 2 leites + 1 queijo pesado

      final venda = carrinho.paraApi({FormaDePagamento.pix: 2000, FormaDePagamento.dinheiro: 5000, FormaDePagamento.vale: 0});
      expect(venda['clienteId'], 'c1');
      expect(venda['itens'], [
        {'produtoId': 'p1', 'quantidade': 2.0},
        {'produtoId': 'p2', 'quantidade': 0.355},
      ]);
      expect(venda['pagamentos'], [
        {'forma': 'Pix', 'valor': 20.0},
        {'forma': 'Dinheiro', 'valor': 50.0},
      ]);
    });

    test('quantidade antes do código com asterisco', () {
      expect(lerEntradaDoCaixa('7891000100103'), (quantidade: 1.0, codigo: '7891000100103'));
      expect(lerEntradaDoCaixa('3*7891000100103'), (quantidade: 3.0, codigo: '7891000100103'));
      expect(lerEntradaDoCaixa('0,350*12'), (quantidade: 0.35, codigo: '12'));
      expect(lerEntradaDoCaixa('*12'), isNull);
      expect(lerEntradaDoCaixa('3*'), isNull);
      expect(lerEntradaDoCaixa('  '), isNull);
      expect(pareceCodigoDeBarras('7891000100103'), isTrue);
      expect(pareceCodigoDeBarras('1000000'), isFalse);     // R\$ 1 milhão ainda é valor
      expect(pareceCodigoDeBarras('26,72'), isFalse);
      expect(descontoEmCentavos(1000, 12.5), 125);
      expect(totalDaLinha(333, 1099), 366);   // 0,333 × 10,99 = 3,65967 → 3,66
      expect(Unidade.kg.api, 'KG');
    });
  });

  group('frente de caixa', () {
    testWidgets('abre o caixa, acha o cliente pelo código, passa os produtos e recebe com troco', (tester) async {
      final api = await _abrirPdv(tester);

      // Caixa fechado: pede o troco inicial.
      expect(find.text('Abrir o caixa'), findsWidgets);
      await _digitar(tester, 'trocoInicial', '100');
      expect(api.pedidos.where((p) => p.caminho == '/api/pdv/caixa/abrir').single.corpo, {'valorAbertura': 100.0});

      // "O cliente possui código?" Enter = sim.
      expect(find.text('O cliente possui código?'), findsOneWidget);
      await _tecla(tester, LogicalKeyboardKey.enter);
      await _digitar(tester, 'codigoDoCliente', 'k7qm');
      expect(_texto(tester, 'clienteDaVenda'), 'Maria da Silva');
      expect(find.textContaining('10% de desconto'), findsWidgets);

      // 2 leites pelo asterisco e o queijo pelo código, com o peso.
      await _digitar(tester, 'entradaDoCaixa', '2*7891000100103');
      await _digitar(tester, 'entradaDoCaixa', '12');
      expect(find.text('Peso de Queijo minas'), findsOneWidget);
      await _digitar(tester, 'quantidadeDoItem', '0,355');

      expect(find.text('7891000100103'), findsOneWidget);   // código de barras na linha
      expect(find.text('00012'), findsOneWidget);           // sem código de barras: o código interno
      expect(_texto(tester, 'volumes'), '3');
      expect(_texto(tester, 'subtotal'), r'R$ 29,69');
      expect(_texto(tester, 'desconto'), r'- R$ 2,97');
      expect(_texto(tester, 'totalDaVenda'), r'R$ 26,72');

      // F10: 20 no Pix (P) e 50 em dinheiro (D).
      await _tecla(tester, LogicalKeyboardKey.f10);
      expect(_texto(tester, 'totalDoPagamento'), r'R$ 26,72');
      await _tecla(tester, LogicalKeyboardKey.keyP);
      await _digitar(tester, 'valorDoPagamento', '20');
      expect(_texto(tester, 'faltaDoPagamento'), r'R$ 6,72');
      await _tecla(tester, LogicalKeyboardKey.keyD);
      await _digitar(tester, 'valorDoPagamento', '50');

      final venda = api.pedidos.where((p) => p.caminho == '/api/pdv/vendas').single.corpo as Map<String, dynamic>;
      expect(venda['clienteId'], 'c1');
      expect(venda['itens'], [
        {'produtoId': 'p1', 'quantidade': 2.0},
        {'produtoId': 'p2', 'quantidade': 0.355},
      ]);
      expect(venda['pagamentos'], [
        {'forma': 'Pix', 'valor': 20.0},
        {'forma': 'Dinheiro', 'valor': 50.0},
      ]);
      expect(find.text('Venda nº 1 concluída'), findsOneWidget);
      expect(find.text(r'R$ 43,28'), findsOneWidget);

      // Enter: próxima venda, que já pergunta o cliente de novo. Esc, Esc: sem cliente.
      await _tecla(tester, LogicalKeyboardKey.enter);
      expect(find.text('O cliente possui código?'), findsOneWidget);
      await _tecla(tester, LogicalKeyboardKey.escape);
      expect(find.text('CPF do cliente'), findsWidgets);
      await _tecla(tester, LogicalKeyboardKey.escape);
      expect(_texto(tester, 'clienteDaVenda'), 'Consumidor');
      expect(find.text('Caixa livre'), findsWidgets);
    });

    testWidgets('cliente pelo CPF, item cancelado com Enter, saldo conferido e produto que não existe', (tester) async {
      await _abrirPdv(tester, caixaAberto: true);
      await _tecla(tester, LogicalKeyboardKey.escape);   // não tem código: CPF
      await _digitar(tester, 'cpfDoCliente', '111');
      expect(find.text('Nenhum cliente com este CPF.'), findsOneWidget);
      await _digitar(tester, 'cpfDoCliente', '52998224725');
      expect(_texto(tester, 'clienteDaVenda'), 'Maria da Silva');

      await _digitar(tester, 'entradaDoCaixa', '999');
      expect(_texto(tester, 'avisoDoCaixa'), 'Nenhum produto com o código 999.');

      await _digitar(tester, 'entradaDoCaixa', '30*1');
      expect(_texto(tester, 'avisoDoCaixa'), startsWith('Leite integral 1L: só tem 24 UN no estoque.'));

      await _digitar(tester, 'entradaDoCaixa', '1');
      await _tecla(tester, LogicalKeyboardKey.f5);   // repetir: mais 1
      expect(find.text('2 UN'), findsOneWidget);

      // F6 pergunta; Esc é não, Enter é sim.
      await _tecla(tester, LogicalKeyboardKey.f6);
      expect(find.text('Cancelar o item?'), findsOneWidget);
      await _tecla(tester, LogicalKeyboardKey.escape);
      expect(find.text('2 UN'), findsOneWidget);
      await _tecla(tester, LogicalKeyboardKey.f6);
      await _tecla(tester, LogicalKeyboardKey.enter);
      expect(find.text('Caixa livre'), findsWidgets);
    });

    testWidgets('F1 mostra as teclas e a seta mostra o relatório de vendas antes de sair', (tester) async {
      final api = await _abrirPdv(tester, caixaAberto: true);
      await _tecla(tester, LogicalKeyboardKey.escape);
      await _tecla(tester, LogicalKeyboardKey.escape);   // sem cliente

      await _tecla(tester, LogicalKeyboardKey.f1);
      expect(find.text('Teclas do caixa'), findsOneWidget);
      expect(find.text('Fiado (precisa do cliente identificado)'), findsOneWidget);
      await _tecla(tester, LogicalKeyboardKey.escape);

      // Com venda em andamento a seta não sai.
      await _digitar(tester, 'entradaDoCaixa', '1');
      await tester.tap(find.byKey(const Key('sairDoCaixa')));
      await tester.pumpAndSettle();
      expect(_texto(tester, 'avisoDoCaixa'), startsWith('Finalize (F10) ou cancele a venda (F8)'));
      await _tecla(tester, LogicalKeyboardKey.f8);
      await _tecla(tester, LogicalKeyboardKey.enter);    // sim, cancelar a venda
      await _tecla(tester, LogicalKeyboardKey.escape);
      await _tecla(tester, LogicalKeyboardKey.escape);

      await tester.tap(find.byKey(const Key('sairDoCaixa')));
      await tester.pumpAndSettle();
      expect(api.pedidos.any((p) => p.caminho == '/api/pdv/caixa/relatorio'), isTrue);
      expect(find.text('Relatório de vendas do turno'), findsOneWidget);
      expect(_texto(tester, 'totalDoTurno'), r'R$ 26,72');
      expect(find.text('Dinheiro, Pix'), findsOneWidget);

      // Esc volta ao caixa; "Sair sem salvar" volta ao programa.
      await _tecla(tester, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key('entradaDoCaixa')), findsOneWidget);
      await tester.tap(find.byKey(const Key('sairDoCaixa')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sairSemSalvar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('entradaDoCaixa')), findsNothing);
      // Saiu do caixa: volta à tela de login (o Operador não entra no gerenciamento).
      expect(find.byKey(const Key('entrarNoPdv')), findsOneWidget);
    });

    testWidgets('o que o celular lê espera a janela do cliente fechar e entra na venda', (tester) async {
      final api = await _abrirPdv(tester, caixaAberto: true, doCelular: ['7891000100103', '7891000100103']);
      // A janela "O cliente possui código?" está aberta: as leituras esperam.
      expect(find.text('O cliente possui código?'), findsOneWidget);
      expect(api.pedidos.where((p) => p.caminho == '/api/pdv/produtos/7891000100103'), isEmpty);

      await _tecla(tester, LogicalKeyboardKey.escape);
      await _tecla(tester, LogicalKeyboardKey.escape);   // sem cliente
      expect(find.text('2 UN'), findsOneWidget);
      expect(_texto(tester, 'totalDaVenda'), r'R$ 11,98');
    });

    testWidgets('pesar o queijo não apaga o que o celular leu depois; quantidade acima do máximo', (tester) async {
      await _abrirPdv(tester, caixaAberto: true, doCelular: ['12', '7891000100103']);
      await _tecla(tester, LogicalKeyboardKey.escape);
      await _tecla(tester, LogicalKeyboardKey.escape);   // sem cliente: as leituras entram
      expect(find.text('Peso de Queijo minas'), findsOneWidget);
      await _digitar(tester, 'quantidadeDoItem', '0,5');
      expect(find.text('0,5 KG'), findsOneWidget);
      expect(find.text('1 UN'), findsOneWidget);          // o leite lido depois entrou

      await _digitar(tester, 'entradaDoCaixa', '10000*1');
      expect(_texto(tester, 'avisoDoCaixa'), 'Leite integral 1L: a quantidade passa do máximo (9999).');
    });

    testWidgets('pistola USB: foco fora do campo, Tab no fim e código lido no campo de valor', (tester) async {
      await _abrirPdv(tester, caixaAberto: true);
      await _tecla(tester, LogicalKeyboardKey.escape);
      await _tecla(tester, LogicalKeyboardKey.escape);

      // Alguém clicou fora: o foco saiu do campo. A pistola "digita" e aperta Enter.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await _tecla(tester, LogicalKeyboardKey.digit1);
      final campo = tester.widget<TextField>(find.byKey(const Key('entradaDoCaixa')));
      expect(campo.controller!.text, '1');
      expect(campo.focusNode!.hasFocus, isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.done);   // o Enter da pistola
      await tester.pumpAndSettle();
      expect(find.text('1 UN'), findsOneWidget);

      // Pistola que manda Tab no fim.
      await tester.enterText(find.byKey(const Key('entradaDoCaixa')), '1');
      await _tecla(tester, LogicalKeyboardKey.tab);
      expect(find.text('2 UN'), findsOneWidget);

      // Leu um produto com o pagamento aberto: não vira R$ 78 bilhões.
      await _tecla(tester, LogicalKeyboardKey.f10);
      await _digitar(tester, 'valorDoPagamento', '7891000100103');
      expect(find.textContaining('Isso é um código de barras'), findsOneWidget);
      expect(_texto(tester, 'faltaDoPagamento'), r'R$ 11,98');
    });

    testWidgets('F1 explica a pistola USB e o celular', (tester) async {
      await _abrirPdv(tester, caixaAberto: true);
      await _tecla(tester, LogicalKeyboardKey.escape);
      await _tecla(tester, LogicalKeyboardKey.escape);
      await _tecla(tester, LogicalKeyboardKey.f1);
      expect(_texto(tester, 'ajudaDosLeitores'), contains('Pistola USB'));
      expect(_texto(tester, 'ajudaDosLeitores'), contains('aba Caixa'));
    });
  });

  group('o mouse não pode deixar o caixa sem teclado (computador)', () {
    Future<void> comProdutoNaVenda(WidgetTester tester) async {
      await _abrirPdv(tester, caixaAberto: true);
      await _tecla(tester, LogicalKeyboardKey.escape);
      await _tecla(tester, LogicalKeyboardKey.escape);
      await _digitar(tester, 'entradaDoCaixa', '1');
    }

    Future<void> clicar(WidgetTester tester, Finder onde) async {
      await tester.tap(onde, kind: PointerDeviceKind.mouse, warnIfMissed: false);
      await tester.pumpAndSettle();
    }

    Future<void> abrirPagamento(WidgetTester tester) async {
      await _tecla(tester, LogicalKeyboardKey.f10);
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('clique fora na tela do caixa: as teclas de função continuam', (tester) async {
      await comProdutoNaVenda(tester);
      await clicar(tester, find.text('Caixa 1').first);
      await _tecla(tester, LogicalKeyboardKey.f2);
      expect(find.byType(BuscaDeProdutoDialogo), findsOneWidget);
      await _tecla(tester, LogicalKeyboardKey.escape);
      await tester.pump(const Duration(seconds: 1));
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('clique fora do campo no pagamento: letra, Enter e Esc continuam', (tester) async {
      await comProdutoNaVenda(tester);
      await abrirPagamento(tester);
      await clicar(tester, find.byKey(const Key('totalDoPagamento')));
      await _tecla(tester, LogicalKeyboardKey.keyP);
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('forma-Pix'))).selected, isTrue);
      await clicar(tester, find.byKey(const Key('totalDoPagamento')));
      await _tecla(tester, LogicalKeyboardKey.escape);
      expect(find.byType(PagamentoDialogo), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('pagamento com o mouse: Enter ainda fecha a janela "Venda concluída"', (tester) async {
      await comProdutoNaVenda(tester);
      await abrirPagamento(tester);
      await clicar(tester, find.byKey(const Key('forma-Pix')));
      await clicar(tester, find.byKey(const Key('forma-Dinheiro')));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await clicar(tester, find.byKey(const Key('trocoDaVenda')));
      expect(find.textContaining('concluída'), findsOneWidget);
      await _tecla(tester, LogicalKeyboardKey.enter);
      expect(find.byType(PagamentoDialogo), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });
}
