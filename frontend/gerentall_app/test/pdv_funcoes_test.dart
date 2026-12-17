import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/modelos/cupom.dart';
import 'package:gerentall_app/modelos/pdv.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

// Desconto no item (F7), sangria e suprimento (Ctrl+S / Ctrl+U), venda em
// espera (Ctrl+O), desconto na venda toda (Ctrl+D), conferência para o
// cliente (Ctrl+L) e a reimpressão do cupom (Ctrl+R).

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

http.Response _erro(String detalhe, int status) => _json({'title': 'Erro', 'detail': detalhe}, status: status);

const _leite = {
  'id': 'p1', 'codigo': 1, 'codigoBarras': '7891000100103', 'nome': 'Leite integral 1L',
  'unidade': 'UN', 'preco': 5.99, 'saldo': 24,
};
const _cafe = {
  'id': 'p3', 'codigo': 3, 'codigoBarras': null, 'nome': 'Café 500g', 'unidade': 'UN', 'preco': 20.0, 'saldo': 10,
};
const _cupom7 = {
  'numero': 7, 'finalizadaEm': '2026-12-16T15:00:00', 'operador': 'Ana Souza', 'cliente': null,
  'loja': 'Mercadinho Bom Preço', 'cnpj': '12.345.678/0001-95',
  'itens': [
    {'nome': 'Café 500g', 'quantidade': 2.0, 'unidade': 'UN', 'preco': 20.0, 'bruto': 40.0, 'desconto': 5.0},
  ],
  'subtotal': 40.0, 'desconto': 5.0, 'total': 35.0,
  'pagamentos': [{'forma': 'Dinheiro', 'valor': 50.0}], 'troco': 15.0,
};
const _maria = {
  'id': 'c1', 'codigo': 'K7QM', 'nome': 'Maria da Silva', 'cpf': null, 'bloqueado': false, 'descontoPercentual': 10,
};

class _ApiFalsa {
  final pedidos = <({String metodo, String caminho, Object? corpo})>[];
  double naGaveta = 100;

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
        return _json({
          'id': 's1', 'caixa': 'Caixa 1', 'abertaEm': '2026-12-16T11:00:00Z', 'valorAbertura': 100,
          'vendas': 0, 'totalVendido': 0, 'dinheiroDisponivel': naGaveta,
        });
      case ('GET', '/api/loja'):
        return _json({'nome': 'Mercadinho Bom Preço', 'cnpj': '12.345.678/0001-95'});
      case ('GET', '/api/pdv/produtos/1' || '/api/pdv/produtos/7891000100103'):
        return _json(_leite);
      case ('GET', '/api/pdv/produtos/3'):
        return _json(_cafe);
      case ('POST', '/api/pdv/cliente'):
        return _json(_maria);
      case ('POST', '/api/pdv/autorizacao-de-desconto'):
        final c = corpo as Map<String, dynamic>;
        return c['senha'] == 'senha-do-gerente'
            ? _json({'token': 'TOKEN-1', 'gerente': 'Gerente Paulo', 'expiraEm': '2099-01-01T00:00:00Z'})
            : _erro('Usuário ou senha do gerente inválidos.', 400);
      case ('POST', '/api/pdv/caixa/sangrias' || '/api/pdv/caixa/suprimentos'):
        final c = corpo as Map<String, dynamic>;
        return _json({
          'id': 'm1', 'valor': c['valor'], 'motivo': c['motivo'], 'usuario': 'Ana Souza',
          'ocorridaEm': '2026-12-16T12:00:00Z',
        });
      case ('POST', '/api/pdv/vendas'):
        return _json({
          'id': 'v1', 'numero': 7, 'subtotal': 40.0, 'desconto': 5.0, 'total': 35.0, 'troco': 15.0,
          'cliente': null, 'finalizadaEm': '2026-12-16T15:00:00Z',
        });
      case ('GET', '/api/pdv/vendas/7/cupom'):
        return _json(_cupom7);
      case ('GET', '/api/pdv/vendas/8/cupom'):
        return _json({..._cupom7, 'numero': 8});
      case ('GET', '/api/pdv/leitor'):
        return _erro('Fim do teste.', 409);
    }
    return _erro('Não encontrado', 404);
  });
}

Future<_ApiFalsa> _abrirPdv(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _ApiFalsa();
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
  // "O cliente possui código?" Esc, Esc: venda sem cliente.
  await _tecla(tester, LogicalKeyboardKey.escape);
  await _tecla(tester, LogicalKeyboardKey.escape);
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

Future<void> _ctrl(WidgetTester tester, LogicalKeyboardKey tecla) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(tecla);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

String _texto(WidgetTester tester, String chave) => tester.widget<Text>(find.byKey(Key(chave))).data!;

void main() {
  group('contas', () {
    test('desconto no item entra no subtotal antes do desconto do cliente e vai para a API com o token', () {
      final carrinho = CarrinhoDoCaixa()
        ..cliente = ClienteDoPdv.fromJson(_maria)
        ..adicionar(ProdutoDoPdv.fromJson(_cafe), 2000)
        ..adicionar(ProdutoDoPdv.fromJson(_leite), 1000);
      carrinho.itens.first.descontoEmCentavos = 500;
      carrinho.autorizacao = AutorizacaoDeDesconto(token: 'T', gerente: 'G', expiraEm: DateTime(2099));

      // 40,00 - 5,00 + 5,99 = 40,99; 10% = 4,10; total 36,89 (igual à API).
      expect(carrinho.itens.first.totalEmCentavos, 3500);
      expect(carrinho.subtotalEmCentavos, 4099);
      expect(carrinho.descontoEmCentavosDoCliente, 410);
      expect(carrinho.totalEmCentavos, 3689);

      final venda = carrinho.paraApi({FormaDePagamento.pix: 3689});
      expect(venda['itens'], [
        {'produtoId': 'p3', 'quantidade': 2.0, 'desconto': 5.0},
        {'produtoId': 'p1', 'quantidade': 1.0},
      ]);
      expect(venda['autorizacaoDeDesconto'], 'T');

      // Mudou a quantidade: o desconto sai (o gerente autorizou outro valor).
      carrinho.itens.first.milesimos = 3000;
      expect(carrinho.itens.first.descontoEmCentavos, 0);
      expect(carrinho.paraApi({}).containsKey('autorizacaoDeDesconto'), isFalse);
    });

    test('venda em espera leva itens, cliente e autorização e volta igual', () {
      final carrinho = CarrinhoDoCaixa()
        ..cliente = ClienteDoPdv.fromJson(_maria)
        ..adicionar(ProdutoDoPdv.fromJson(_cafe), 1000);
      final espera = carrinho.separar();

      expect(carrinho.vazio, isTrue);
      expect(carrinho.cliente, isNull);
      expect(espera.itens.single.produto.nome, 'Café 500g');
      expect(espera.cliente!.nome, 'Maria da Silva');

      carrinho.retomar(espera);
      expect(carrinho.itens.single.produto.nome, 'Café 500g');
      expect(carrinho.cliente!.nome, 'Maria da Silva');
    });

    test('desconto digitado em reais ou porcentagem, menor que o item', () {
      expect(lerDescontoEmCentavos('2,50', 4000), 250);
      expect(lerDescontoEmCentavos('R\$ 2,50', 4000), 250);
      expect(lerDescontoEmCentavos('10%', 4000), 400);
      expect(lerDescontoEmCentavos('12,5 %', 1000), 125);
      expect(lerDescontoEmCentavos('40', 4000), isNull);     // zeraria o item
      expect(lerDescontoEmCentavos('100%', 4000), isNull);
      expect(lerDescontoEmCentavos('abc', 4000), isNull);
      expect(lerDescontoEmCentavos('0', 4000), isNull);
    });

    test('cupom não fiscal em 40 colunas, sem acento, com desconto, pagamento e troco', () {
      final texto = CupomDaVenda.fromJson(_cupom7).texto();

      expect(texto.split('\n').where((l) => l.isNotEmpty).every((l) => l.length <= CupomDaVenda.largura), isTrue);
      expect(texto, contains('MERCADINHO BOM PRECO'));
      expect(texto, contains('CUPOM NAO FISCAL'));
      expect(texto, contains('001 Cafe 500g'));
      expect(texto, contains('desconto no item'));
      expect(texto, contains('-5,00'));
      expect(RegExp(r'TOTAL R\$ +35,00').hasMatch(texto), isTrue);
      expect(RegExp(r'Dinheiro +50,00').hasMatch(texto), isTrue);
      expect(RegExp(r'Troco +15,00').hasMatch(texto), isTrue);
      expect(texto, isNot(contains('ç')));
    });

    test('desconto na venda toda sai quando a compra muda', () {
      final carrinho = CarrinhoDoCaixa()..itens.add(ItemDoCaixa(ProdutoDoPdv.fromJson(_cafe), 2000));
      carrinho.darDescontoNaVenda(300);
      expect((carrinho.totalEmCentavos, carrinho.paraApi(const {})['descontoNaVenda']), (3700, 3.0));
      carrinho.itens.first.milesimos = 3000;
      expect(carrinho.descontoNaVendaSaiu, isTrue);
      expect((carrinho.totalEmCentavos, carrinho.paraApi(const {}).containsKey('descontoNaVenda')), (6000, false));
    });
  });

  group('caixa', () {
    testWidgets('F7 pede a senha do gerente, aplica o desconto e manda o token com a venda', (tester) async {
      final api = await _abrirPdv(tester);
      await _digitar(tester, 'entradaDoCaixa', '2*3');
      expect(_texto(tester, 'totalDaVenda'), r'R$ 40,00');

      await _tecla(tester, LogicalKeyboardKey.f7);
      expect(find.text('Desconto no item'), findsOneWidget);
      await _digitar(tester, 'descontoDoItem', '5');
      // Senha errada: avisa e continua pedindo.
      await tester.enterText(find.byKey(const Key('loginDoGerente')), 'paulo@teste.local');
      await _digitar(tester, 'senhaDoGerente', 'errada');
      expect(find.text('Usuário ou senha do gerente inválidos.'), findsOneWidget);
      await _digitar(tester, 'senhaDoGerente', 'senha-do-gerente');

      expect(_texto(tester, 'subtotal'), r'R$ 40,00');
      expect(_texto(tester, 'descontoNosItens'), r'- R$ 5,00');
      expect(_texto(tester, 'totalDaVenda'), r'R$ 35,00');
      expect(find.textContaining('autorizado por Gerente Paulo'), findsOneWidget);

      await _tecla(tester, LogicalKeyboardKey.f10);
      await _tecla(tester, LogicalKeyboardKey.keyD);
      await _digitar(tester, 'valorDoPagamento', '50');
      final venda = api.pedidos.where((p) => p.caminho == '/api/pdv/vendas').single.corpo as Map<String, dynamic>;
      expect(venda['itens'], [
        {'produtoId': 'p3', 'quantidade': 2.0, 'desconto': 5.0},
      ]);
      expect(venda['autorizacaoDeDesconto'], 'TOKEN-1');
      expect(find.text(r'R$ 15,00'), findsOneWidget);   // troco

      // Ctrl+R: o cupom da venda que acabou de fechar.
      await _tecla(tester, LogicalKeyboardKey.enter);   // próxima venda
      await _tecla(tester, LogicalKeyboardKey.escape);
      await _tecla(tester, LogicalKeyboardKey.escape);
      await _ctrl(tester, LogicalKeyboardKey.keyR);
      expect(find.text('Cupom da venda nº 7'), findsOneWidget);
      // Outro número: Enter busca; Enter de novo imprime.
      await _digitar(tester, 'numeroDaVenda', '8');
      expect(find.text('Cupom da venda nº 8'), findsOneWidget);
      await _digitar(tester, 'numeroDaVenda', '7');
      final cupom = tester.widget<SelectableText>(find.byKey(const Key('textoDoCupom'))).data!;
      expect(cupom, contains('MERCADINHO BOM PRECO'));
      expect(cupom, contains('Cafe 500g'));
      expect(RegExp(r'Dinheiro +50,00').hasMatch(cupom), isTrue);
      await _tecla(tester, LogicalKeyboardKey.escape);
      expect(find.text('Cupom da venda nº 7'), findsNothing);
    });

    testWidgets('Ctrl+D dá desconto na venda toda e Ctrl+L mostra a compra para o cliente', (tester) async {
      final api = await _abrirPdv(tester);
      await _digitar(tester, 'entradaDoCaixa', '2*3');
      await _digitar(tester, 'entradaDoCaixa', '1');

      // Ctrl+L: lista grande com nome e quantidade; o código continua passando.
      await _ctrl(tester, LogicalKeyboardKey.keyL);
      expect(find.byKey(const Key('conferenciaDoCliente')), findsOneWidget);
      expect(_texto(tester, 'conferencia-0'), 'Café 500g');
      expect(_texto(tester, 'conferenciaQtd-0'), contains('2'));
      await _digitar(tester, 'entradaDoCaixa', '1');
      expect(_texto(tester, 'conferenciaQtd-1'), contains('2'));
      expect(_texto(tester, 'totalDaConferencia'), r'R$ 51,98');
      await _ctrl(tester, LogicalKeyboardKey.keyL);
      expect(find.byKey(const Key('conferenciaDoCliente')), findsNothing);

      await _ctrl(tester, LogicalKeyboardKey.keyD);
      expect(find.text('Desconto na venda toda'), findsOneWidget);
      await _digitar(tester, 'descontoNaVenda', '1,98');
      await tester.enterText(find.byKey(const Key('loginDoGerente')), 'paulo@teste.local');
      await _digitar(tester, 'senhaDoGerente', 'senha-do-gerente');
      expect(_texto(tester, 'descontoDaVenda'), r'- R$ 1,98');
      expect(_texto(tester, 'totalDaVenda'), r'R$ 50,00');

      await _tecla(tester, LogicalKeyboardKey.f10);
      await _tecla(tester, LogicalKeyboardKey.keyD);
      await _digitar(tester, 'valorDoPagamento', '50');
      final venda = api.pedidos.where((p) => p.caminho == '/api/pdv/vendas').single.corpo as Map<String, dynamic>;
      expect((venda['descontoNaVenda'], venda['autorizacaoDeDesconto']), (1.98, 'TOKEN-1'));
    });

    testWidgets('Ctrl+S e Ctrl+U registram sangria e suprimento com valor e motivo', (tester) async {
      final api = await _abrirPdv(tester);

      await _ctrl(tester, LogicalKeyboardKey.keyS);
      expect(find.text('Sangria: tirar dinheiro da gaveta'), findsWidgets);
      expect(find.text(r'Na gaveta agora: R$ 100,00'), findsOneWidget);
      // Mais do que tem na gaveta: nem manda para a API.
      await _digitar(tester, 'valorDaSangria', '150');
      expect(find.text(r'Só há R$ 100,00 em dinheiro na gaveta.'), findsOneWidget);
      await _digitar(tester, 'valorDaSangria', '60');
      await _digitar(tester, 'motivoDaSangria', 'Depósito no banco');
      final sangria = api.pedidos.where((p) => p.caminho == '/api/pdv/caixa/sangrias').single.corpo as Map;
      expect(sangria, {'valor': 60.0, 'motivo': 'Depósito no banco', 'chaveDeIdempotencia': sangria['chaveDeIdempotencia']});
      expect(sangria['chaveDeIdempotencia'], matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      expect(_texto(tester, 'avisoDoCaixa'), r'Sangria de R$ 60,00 registrada: Depósito no banco.');

      await _ctrl(tester, LogicalKeyboardKey.keyU);
      expect(find.text('Suprimento: reforçar o troco'), findsWidgets);
      await _digitar(tester, 'valorDoSuprimento', '50');
      await _digitar(tester, 'motivoDoSuprimento', 'Reforço de troco');
      final suprimento = api.pedidos.where((p) => p.caminho == '/api/pdv/caixa/suprimentos').single.corpo as Map;
      expect(suprimento, {'valor': 50.0, 'motivo': 'Reforço de troco', 'chaveDeIdempotencia': suprimento['chaveDeIdempotencia']});
      expect(_texto(tester, 'avisoDoCaixa'), r'Suprimento de R$ 50,00 registrado: Reforço de troco.');
    });

    testWidgets('Ctrl+O põe a venda em espera, atende outra e retoma; não fecha o caixa com venda em espera',
        (tester) async {
      await _abrirPdv(tester);
      await _digitar(tester, 'entradaDoCaixa', '3');

      await _ctrl(tester, LogicalKeyboardKey.keyO);
      expect(find.text('O cliente possui código?'), findsOneWidget);   // libera o caixa para o próximo
      await _tecla(tester, LogicalKeyboardKey.escape);
      await _tecla(tester, LogicalKeyboardKey.escape);
      expect(find.text('Caixa livre'), findsWidgets);
      expect(find.textContaining('1 em espera'), findsOneWidget);

      // F12 com venda em espera: não deixa fechar.
      await _tecla(tester, LogicalKeyboardKey.f12);
      expect(_texto(tester, 'avisoDoCaixa'), contains('venda em espera'));

      // Outra venda em espera; depois, com o caixa livre, escolhe qual retomar.
      await _digitar(tester, 'entradaDoCaixa', '1');
      await _ctrl(tester, LogicalKeyboardKey.keyO);
      await _tecla(tester, LogicalKeyboardKey.escape);
      await _tecla(tester, LogicalKeyboardKey.escape);
      expect(find.textContaining('2 em espera'), findsOneWidget);

      await _ctrl(tester, LogicalKeyboardKey.keyO);
      expect(find.text('Vendas em espera'), findsOneWidget);
      await _tecla(tester, LogicalKeyboardKey.digit1);   // a primeira: o café
      expect(_texto(tester, 'itemEmDestaque'), 'Café 500g');
      expect(_texto(tester, 'totalDaVenda'), r'R$ 20,00');
      expect(find.textContaining('1 em espera'), findsOneWidget);
    });
  });
}
