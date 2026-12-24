import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/modelos/sessao.dart';
import 'package:gerentall_app/tema.dart';
import 'package:gerentall_app/telas/extrato_do_cliente.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

const _endereco = {
  'cep': '01001000', 'logradouro': 'Praça da Sé', 'numero': '100', 'complemento': null,
  'bairro': 'Sé', 'municipio': 'São Paulo', 'uf': 'SP',
};

Map<String, Object?> _maria({bool operador = false}) => {
      'id': 'c1', 'codigo': 'K7QM', 'nome': 'Maria da Silva',
      'cpf': operador ? '***.982.247-**' : '529.982.247-25', 'cidade': 'São Paulo/SP',
      'endereco': operador ? null : _endereco, 'bloqueado': true,
      'motivoBloqueio': operador ? null : 'Conta em aberto', 'descontoPercentual': 15, 'criadoEm': '2026-12-01T10:00:00Z',
    };

Map<String, Object?> _venda(int numero, String situacao, {double leiteDevolvido = 0}) => {
      'id': 'v$numero', 'numero': numero, 'situacao': situacao, 'data': '2026-12-08T15:30:00Z', 'total': 61.45,
      'podeDevolver': situacao == 'Finalizada',
      'itens': [
        {'produtoId': 'p3', 'produtoCodigo': 3, 'produtoNome': 'Leite integral 1L', 'unidade': 'UN',
         'vendido': 5, 'devolvido': leiteDevolvido, 'disponivel': 5 - leiteDevolvido, 'valor': 29.95,
         'loteId': 'l1', 'loteCodigo': 'L1', 'loteValidade': '2026-12-02'},
        {'produtoId': 'p5', 'produtoCodigo': 5, 'produtoNome': 'Queijo muçarela', 'unidade': 'KG',
         'vendido': 0.5, 'devolvido': 0, 'disponivel': 0.5, 'valor': 31.5,
         'loteId': null, 'loteCodigo': null, 'loteValidade': null},
      ],
    };

Map<String, Object?> _devolucaoFeita(int numero, double valor, String forma) => {
      'id': 'd$numero', 'numero': numero, 'vendaNumero': 1532, 'ressarcimento': forma, 'valor': valor,
      'motivo': 'Cliente desistiu', 'usuario': 'Villela', 'ocorridaEm': '2026-12-08T16:00:00Z',
      'itens': [
        {'produtoCodigo': 3, 'produtoNome': 'Leite integral 1L', 'unidade': 'UN', 'quantidade': 2, 'loteCodigo': 'L1'},
      ],
    };

class _ApiFalsa {
  _ApiFalsa({this.operador = false});

  final bool operador;
  final pedidos = <({String metodo, Uri url, Map<String, dynamic>? corpo})>[];
  final devolucoes = <Map<String, Object?>>[];
  http.Response? respostaDaDevolucao;
  http.Response? respostaDoCadastro;
  double leiteDevolvido = 0;
  bool releituraFalha = false;
  /// O que a venda 1532 ainda deve no fiado.
  double fiado = 0;
  /// Os caixas com turno aberto agora.
  List<String> caixasAbertos = ['Caixa 1'];

  late final cliente = MockClient((req) async {
    final corpo = req.body.isEmpty ? null : jsonDecode(req.body) as Map<String, dynamic>;
    pedidos.add((metodo: req.method, url: req.url, corpo: corpo));
    final p = req.url.path;
    if (p == '/api/clientes' && req.method == 'GET') {
      final filtro = req.url.queryParameters['filtro'];
      final busca = req.url.queryParameters['busca'];
      return _json([
        if (busca == null || busca == 'K7QM') _maria(operador: operador),
        if (filtro == null && busca == null)
          {'id': 'c2', 'codigo': 'S6KC', 'nome': 'João Souza', 'cpf': null, 'cidade': 'Santos/SP',
           'endereco': operador ? null : _endereco, 'bloqueado': false, 'descontoPercentual': 0,
           'criadoEm': '2026-12-01T10:00:00Z'},
      ]);
    }
    if (p == '/api/clientes' && req.method == 'POST') {
      return respostaDoCadastro ??
          _json({...corpo!, 'id': 'c9', 'codigo': 'Z4RT', 'cpf': '529.982.247-25', 'cidade': 'São Paulo/SP',
                 'criadoEm': '2026-12-09T10:00:00Z'}, status: 201);
    }
    if (p.startsWith('/api/clientes/') && req.method == 'PUT') return _json({..._maria(), ...corpo!});
    if (p.startsWith('/api/clientes/') && req.method == 'DELETE') return http.Response('', 204);
    if (p == '/api/clientes/c1/extrato') {
      return _json({
        'clienteId': 'c1', 'codigo': 'K7QM', 'cliente': 'Maria da Silva', 'de': '2025-12-10', 'ate': '2026-12-10',
        'saldoAnterior': 0.0, 'saldoDevedor': 120.0, 'vencido': 0.0, 'totalComprado': 120.0, 'totalRecebido': 30.0,
        'linhas': [
          {'quando': '2026-12-05T15:00:00Z', 'tipo': 'Compra', 'descricao': 'Venda nº 42 · Fiado R\$ 100,00',
           'valor': 120.0, 'variacaoDoFiado': 100.0, 'saldoDevedor': 100.0},
          {'quando': '2026-12-08T15:00:00Z', 'tipo': 'Recebimento', 'descricao': 'Recebido da conta nº 3 (Pix)',
           'valor': 30.0, 'variacaoDoFiado': -30.0, 'saldoDevedor': 70.0},
        ],
      });
    }
    if (p == '/api/estoque/devolucoes/caixas') {
      return _json([
        for (final (i, nome) in caixasAbertos.indexed) {'caixaId': i + 1, 'caixa': nome, 'sessaoId': 's${i + 1}'},
      ]);
    }
    if (p == '/api/estoque/devolucoes' && req.method == 'GET') return _json(devolucoes);
    if (p == '/api/estoque/devolucoes' && req.method == 'POST') {
      if (respostaDaDevolucao case final r?) return r;
      final itens = corpo!['itens'] as List<dynamic>;
      for (final i in itens) {
        if (i['produtoId'] == 'p3') leiteDevolvido += (i['quantidade'] as num).toDouble();
      }
      final abatido = fiado < 11.98 ? fiado : 11.98;
      fiado -= abatido;
      final emDinheiro = corpo['ressarcimento'] == 'Dinheiro' && abatido < 11.98;
      final feita = {
        ..._devolucaoFeita(devolucoes.length + 1, 11.98, corpo['ressarcimento'] as String),
        'abatidoNoFiado': abatido,
        if (emDinheiro) 'saiuDoCaixa': caixasAbertos[((corpo['caixaId'] as int?) ?? 1) - 1],
      };
      devolucoes.insert(0, feita);
      return _json(feita);
    }
    if (p.startsWith('/api/estoque/vendas/')) {
      if (releituraFalha && leiteDevolvido > 0) return _json({'detail': 'Servidor fora do ar.'}, status: 503);
      return switch (p.split('/').last) {
        '1540' => _json({..._venda(1540, 'Finalizada'), 'itens': [(_venda(1, 'x')['itens'] as List).last]}),
        '1532' => _json({..._venda(1532, 'Finalizada', leiteDevolvido: leiteDevolvido), 'fiadoEmAberto': fiado}),
        '1533' => _json(_venda(1533, 'Cancelada')),
        final n => _json({'detail': 'Venda nº $n não encontrada.'}, status: 404),
      };
    }
    if (p == '/api/estoque') return _json([]);
    return http.Response('', 404);
  });

  Iterable<({String metodo, Uri url, Map<String, dynamic>? corpo})> get posts =>
      pedidos.where((p) => p.metodo == 'POST');
}

Future<_ApiFalsa> _abrirClientes(WidgetTester tester, {bool operador = false}) async {
  tester.view.physicalSize = const Size(1500, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _ApiFalsa(operador: operador);
  await tester.pumpWidget(GerentAllApp(
    api: ApiCliente(cliente: api.cliente, baseUrl: 'https://api.teste'),
    relogioAoVivo: false,
    sessaoInicial: operador
        ? Sessao(token: 't', nome: 'Ana', perfil: 'Operador', expiraEm: DateTime.utc(2030))
        : sessaoAdmin,
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Clientes').first);
  await tester.pumpAndSettle();
  return api;
}

String _texto(WidgetTester tester, String chave) => tester.widget<Text>(find.byKey(Key(chave))).data!;

void main() {
  group('cadastro de clientes', () {
    testWidgets('lista com código, situação e desconto; filtros vão para a API', (tester) async {
      final api = await _abrirClientes(tester);

      expect(find.text('K7QM'), findsOneWidget);
      expect(find.text('Bloqueado'), findsOneWidget);
      expect(find.text('Conta em aberto'), findsOneWidget);
      expect(find.text('15% de desconto'), findsOneWidget);
      expect(find.text('Liberado'), findsOneWidget);
      expect(find.text('2 clientes'), findsOneWidget);
      // A gestão recebe o CPF inteiro, mas a lista mostra mascarado (o editar mostra inteiro).
      expect(find.textContaining('CPF ***.982.247-**'), findsOneWidget);
      expect(find.textContaining('529.982.247-25'), findsNothing);

      await tester.tap(find.byKey(const Key('filtroCliente-Bloqueados')));
      await tester.pumpAndSettle();
      expect(api.pedidos.last.url.queryParameters['filtro'], 'Bloqueados');
      expect(find.text('João Souza'), findsNothing);

      await tester.enterText(find.byKey(const Key('buscaCliente')), 'K7QM');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(api.pedidos.last.url.queryParameters['busca'], 'K7QM');
    });

    testWidgets('novo cliente com desconto personalizado mostra o código sorteado', (tester) async {
      final api = await _abrirClientes(tester);
      await tester.tap(find.byKey(const Key('novoCliente')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('salvarCliente')));
      await tester.pumpAndSettle();
      expect(_texto(tester, 'erroCliente'),
          'Falta preencher: o nome, o CEP, a rua, o número (sem número, use S/N), o bairro, a cidade, a UF.');

      await tester.enterText(find.byKey(const Key('nomeCliente')), 'Ana Lima');
      await tester.enterText(find.byKey(const Key('cpfCliente')), '529.982.247-25');
      await tester.enterText(find.byKey(const Key('cepCliente')), '01001-000');
      await tester.enterText(find.byKey(const Key('logradouroCliente')), 'Praça da Sé');
      await tester.enterText(find.byKey(const Key('numeroCliente')), 's/n');
      await tester.enterText(find.byKey(const Key('bairroCliente')), 'Sé');
      await tester.enterText(find.byKey(const Key('municipioCliente')), 'São Paulo');
      await tester.tap(find.byKey(const Key('ufCliente')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('MG').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('bloqueadoCliente')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('salvarCliente')));
      await tester.pumpAndSettle();
      expect(_texto(tester, 'erroCliente'), 'Diga o motivo do bloqueio.');
      await tester.tap(find.byKey(const Key('bloqueadoCliente')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('desconto-outro')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('outroDesconto')), '100');
      await tester.tap(find.byKey(const Key('salvarCliente')));
      await tester.pumpAndSettle();
      expect(_texto(tester, 'erroCliente'), 'O desconto personalizado vai de 0,01% a 99,99%.');

      await tester.enterText(find.byKey(const Key('outroDesconto')), '12,5');
      await tester.tap(find.byKey(const Key('salvarCliente')));
      await tester.pumpAndSettle();

      final post = api.posts.single;
      expect(post.url.path, '/api/clientes');
      expect(post.corpo, {
        'nome': 'Ana Lima',
        'cpf': '529.982.247-25',
        'endereco': {
          'cep': '01001000', 'logradouro': 'Praça da Sé', 'numero': 's/n', 'complemento': null,
          'bairro': 'Sé', 'municipio': 'São Paulo', 'uf': 'MG',
        },
        'bloqueado': false,
        'motivoBloqueio': null,
        'descontoPercentual': 12.5,
      });
      expect(find.byKey(const Key('codigoCriado')), findsOneWidget);
      expect(find.text('Z4RT'), findsWidgets);

      await tester.tap(find.byKey(const Key('fecharCodigo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('codigoCriado')), findsNothing);
    });

    testWidgets('editar traz os dados, desconto pronto e erro da API', (tester) async {
      final api = await _abrirClientes(tester);
      await tester.tap(find.byKey(const Key('cartaoCliente-K7QM')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chipCodigo')), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const Key('motivoBloqueio'))).controller!.text, 'Conta em aberto');
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('desconto-15'))).selected, isTrue);

      await tester.tap(find.byKey(const Key('desconto-20')));
      await tester.tap(find.byKey(const Key('salvarCliente')));
      await tester.pumpAndSettle();
      final put = api.pedidos.singleWhere((p) => p.metodo == 'PUT');
      expect(put.url.path, '/api/clientes/c1');
      expect(put.corpo!['descontoPercentual'], 20);
      expect(put.corpo!['cpf'], '529.982.247-25');
    });

    testWidgets('apagar pede confirmação', (tester) async {
      final api = await _abrirClientes(tester);
      await tester.tap(find.byKey(const Key('cartaoCliente-K7QM')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('apagarCliente')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmarApagarCliente')));
      await tester.pumpAndSettle();

      expect(api.pedidos.where((p) => p.metodo == 'DELETE').single.url.path, '/api/clientes/c1');
      expect(find.byKey(const Key('salvarCliente')), findsNothing);
    });

    testWidgets('operador só consulta: sem cadastro, sem aba de devoluções', (tester) async {
      await _abrirClientes(tester, operador: true);

      expect(find.textContaining('CPF ***.982.247-**'), findsOneWidget);
      expect(find.text('Conta em aberto'), findsNothing);
      expect(find.byKey(const Key('novoCliente')), findsNothing);
      expect(find.byKey(const Key('abaDevolucoes')), findsNothing);

      await tester.tap(find.byKey(const Key('cartaoCliente-K7QM')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('salvarCliente')), findsNothing);
    });
  });

  group('devoluções', () {
    Future<_ApiFalsa> abrirDevolucao(WidgetTester tester) async {
      final api = await _abrirClientes(tester);
      await tester.tap(find.byKey(const Key('abaDevolucoes')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('novaDevolucao')));
      await tester.pumpAndSettle();
      return api;
    }

    Future<void> buscar(WidgetTester tester, String numero) async {
      await tester.enterText(find.byKey(const Key('numeroDaVenda')), numero);
      await tester.tap(find.byKey(const Key('buscarVenda')));
      await tester.pumpAndSettle();
    }

    testWidgets('histórico vazio e período vão para a API', (tester) async {
      final api = await _abrirClientes(tester);
      await tester.tap(find.byKey(const Key('abaDevolucoes')));
      await tester.pumpAndSettle();

      expect(find.text('Nenhuma devolução nos últimos 7 dias'), findsOneWidget);
      final hoje = DateTime.now();
      String dia(DateTime d) =>
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final pedido = api.pedidos.lastWhere((p) => p.url.path == '/api/estoque/devolucoes');
      expect(pedido.url.queryParameters, {'de': dia(hoje.subtract(const Duration(days: 6))), 'ate': dia(hoje)});

      await tester.tap(find.text('30 dias'));
      await tester.pumpAndSettle();
      expect(api.pedidos.last.url.queryParameters['de'], dia(hoje.subtract(const Duration(days: 29))));
    });

    testWidgets('devolve de uma vez, com ressarcimento e valor, e aparece no histórico', (tester) async {
      final api = await abrirDevolucao(tester);
      await buscar(tester, '1532');

      expect(_texto(tester, 'resumoDaVenda'), contains('Venda nº 1532'));
      expect(find.textContaining('Lote L1 · vence 02/12/2026'), findsOneWidget);
      expect(find.text('até 0,5'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('qtdDevolucao-3')), '2');
      await tester.pump();
      expect(_texto(tester, 'valorDaDevolucao'), 'R\$ 11,98');
      await tester.enterText(find.byKey(const Key('motivoDevolucao')), 'Cliente desistiu');

      await tester.tap(find.byKey(const Key('confirmarDevolucao')));
      await tester.pumpAndSettle();
      expect(_texto(tester, 'erroDevolucao'), 'Escolha como o cliente foi ressarcido.');

      await tester.tap(find.byKey(const Key('ressarcimento-Pix')));
      await tester.tap(find.byKey(const Key('confirmarDevolucao')));
      await tester.pumpAndSettle();

      final post = api.posts.single;
      expect(post.url.path, '/api/estoque/devolucoes');
      expect(post.corpo, {
        'vendaId': 'v1532',
        'ressarcimento': 'Pix',
        'motivo': 'Cliente desistiu',
        'itens': [
          {'produtoId': 'p3', 'quantidade': 2, 'loteId': 'l1'},
        ],
      });
      expect(_texto(tester, 'avisoDevolucao'),
          'Devolução nº 1 registrada: R\$ 11,98 em pix. Voltou para o estoque: 2 UN de Leite integral 1L.');
      // Releu a venda: agora só 3 podem voltar, e o campo ficou limpo.
      expect(find.text('até 3'), findsOneWidget);
      expect(find.textContaining('já devolvido 2'), findsOneWidget);

      await tester.tap(find.byTooltip('Fechar'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('devolucao-1')), findsOneWidget);
      expect(find.textContaining('Pix · por Villela'), findsOneWidget);
      expect(_texto(tester, 'totalDevolucoes'), '1 devolução · R\$ 11,98 devolvidos');
    });

    Future<void> preencher(WidgetTester tester) async {
      await buscar(tester, '1532');
      await tester.enterText(find.byKey(const Key('qtdDevolucao-3')), '2');
      await tester.enterText(find.byKey(const Key('motivoDevolucao')), 'Cliente desistiu');
      await tester.ensureVisible(find.byKey(const Key('ressarcimento-Dinheiro')));
      await tester.tap(find.byKey(const Key('ressarcimento-Dinheiro')));
      await tester.pumpAndSettle();
    }

    Future<void> registrar(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('confirmarDevolucao')));
      await tester.tap(find.byKey(const Key('confirmarDevolucao')));
      await tester.pumpAndSettle();
    }

    testWidgets('em dinheiro: diz de qual caixa sai e que já fica no fechamento', (tester) async {
      final api = await abrirDevolucao(tester);
      await preencher(tester);

      expect(_texto(tester, 'caixaDaDevolucao'), contains('O dinheiro sai do Caixa 1'));
      await registrar(tester);

      expect(api.posts.single.corpo!['caixaId'], 1);
      expect(_texto(tester, 'avisoDevolucao'), endsWith('O dinheiro saiu do Caixa 1 e já está no fechamento.'));
    });

    testWidgets('em dinheiro com dois caixas abertos: pede para escolher e manda o escolhido', (tester) async {
      final api = await abrirDevolucao(tester);
      api.caixasAbertos = ['Caixa 1', 'Caixa 2'];
      await preencher(tester);

      await registrar(tester);
      expect(_texto(tester, 'erroDevolucao'), 'Escolha de qual caixa sai o dinheiro.');
      expect(api.posts, isEmpty);

      await tester.ensureVisible(find.byKey(const Key('escolhaDoCaixaDaDevolucao')));
      await tester.tap(find.byKey(const Key('escolhaDoCaixaDaDevolucao')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Caixa 2').last);
      await tester.pumpAndSettle();
      await registrar(tester);

      expect(api.posts.single.corpo!['caixaId'], 2);
      expect(_texto(tester, 'avisoDevolucao'), contains('saiu do Caixa 2'));
    });

    testWidgets('em dinheiro sem caixa aberto: avisa antes de registrar', (tester) async {
      final api = await abrirDevolucao(tester);
      api.caixasAbertos = [];
      await preencher(tester);

      expect(_texto(tester, 'semCaixaParaDevolver'), contains('Abra o caixa no PDV'));
      await tester.tap(find.byKey(const Key('ressarcimento-Pix')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('semCaixaParaDevolver')), findsNothing);
    });

    testWidgets('o caixa mostrado fechou: recusa e mostra o que está aberto agora', (tester) async {
      final api = await abrirDevolucao(tester);
      await preencher(tester);
      api.respostaDaDevolucao = _json({'detail': 'O caixa escolhido não está aberto.'}, status: 409);
      api.caixasAbertos = ['Caixa 2'];

      await registrar(tester);

      expect(_texto(tester, 'erroDevolucao'), 'Nada foi devolvido: O caixa escolhido não está aberto.');
      expect(_texto(tester, 'caixaDaDevolucao'), contains('O dinheiro sai do Caixa 2'));
    });

    testWidgets('em tela baixa, com fiado, dois caixas e erro, o botão continua à vista', (tester) async {
      final api = await abrirDevolucao(tester);
      api.fiado = 8;
      api.caixasAbertos = ['Caixa 1', 'Caixa 2'];
      tester.view.physicalSize = const Size(1366, 700);
      tester.view.devicePixelRatio = 1;
      await tester.pumpAndSettle();
      await preencher(tester);
      await tester.tap(find.byKey(const Key('confirmarDevolucao')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('escolhaDoCaixaDaDevolucao')), findsOneWidget);
      expect(find.byKey(const Key('erroDevolucao')), findsOneWidget);
      expect(tester.getRect(find.byKey(const Key('confirmarDevolucao'))).bottom, lessThanOrEqualTo(700));
    });

    testWidgets('venda no fiado: mostra quanto abate a dívida e quanto entregar ao cliente', (tester) async {
      final api = await abrirDevolucao(tester);
      api.fiado = 8;
      await buscar(tester, '1532');
      expect(_texto(tester, 'abatimentoNoFiado'), endsWith('a devolução abate essa dívida primeiro.'));
      await tester.enterText(find.byKey(const Key('qtdDevolucao-3')), '2');
      await tester.pump();

      expect(_texto(tester, 'valorDaDevolucao'), 'R\$ 3,98');
      expect(_texto(tester, 'abatimentoNoFiado'), contains('R\$ 8,00 abatem a dívida'));

      await tester.enterText(find.byKey(const Key('motivoDevolucao')), 'Cliente desistiu');
      await tester.tap(find.byKey(const Key('ressarcimento-Dinheiro')));
      await tester.tap(find.byKey(const Key('confirmarDevolucao')));
      await tester.pumpAndSettle();
      expect(_texto(tester, 'avisoDevolucao'),
          startsWith('Devolução nº 1 registrada: R\$ 8,00 abatidos do fiado; entregue R\$ 3,98 em dinheiro.'));
      expect(find.byKey(const Key('abatimentoNoFiado')), findsNothing);   // a dívida acabou

      await tester.tap(find.byTooltip('Fechar'));
      await tester.pumpAndSettle();
      expect(_texto(tester, 'abatidoDaDevolucao-1'), 'R\$ 8,00 abatidos do fiado · R\$ 3,98 para o cliente');
    });

    testWidgets('dívida maior que a devolução: nada a entregar, e troca é venda nova', (tester) async {
      final api = await abrirDevolucao(tester);
      api.fiado = 50;
      await buscar(tester, '1532');
      await tester.enterText(find.byKey(const Key('qtdDevolucao-3')), '2');
      await tester.pump();

      expect(_texto(tester, 'valorDaDevolucao'), 'R\$ 0,00');
      expect(_texto(tester, 'abatimentoNoFiado'), contains('registre uma venda nova'));
    });

    testWidgets('devolver tudo manda os dois produtos num pedido só', (tester) async {
      final api = await abrirDevolucao(tester);
      await buscar(tester, '1532');

      await tester.tap(find.byKey(const Key('devolverTudo')));
      await tester.pump();
      expect(_texto(tester, 'valorDaDevolucao'), 'R\$ 61,45');
      await tester.tap(find.byKey(const Key('ressarcimento-Credito')));
      await tester.enterText(find.byKey(const Key('motivoDevolucao')), 'Compra em duplicidade');
      await tester.tap(find.byKey(const Key('confirmarDevolucao')));
      await tester.pumpAndSettle();

      final itens = api.posts.single.corpo!['itens'] as List<dynamic>;
      expect(itens, [
        {'produtoId': 'p3', 'quantidade': 5, 'loteId': 'l1'},
        {'produtoId': 'p5', 'quantidade': 0.5, 'loteId': null},
      ]);
    });

    testWidgets('confere a quantidade antes de mandar', (tester) async {
      final api = await abrirDevolucao(tester);
      await buscar(tester, '1532');

      await tester.tap(find.byKey(const Key('confirmarDevolucao')));
      await tester.pumpAndSettle();
      expect(_texto(tester, 'erroDevolucao'), 'Digite quanto voltou de pelo menos um produto.');

      await tester.enterText(find.byKey(const Key('qtdDevolucao-3')), '6');
      await tester.tap(find.byKey(const Key('confirmarDevolucao')));
      await tester.pumpAndSettle();
      expect(_texto(tester, 'erroDevolucao'), '"Leite integral 1L": só dá para devolver até 5 UN.');

      await tester.enterText(find.byKey(const Key('qtdDevolucao-3')), '1,5');
      await tester.tap(find.byKey(const Key('confirmarDevolucao')));
      await tester.pumpAndSettle();
      expect(_texto(tester, 'erroDevolucao'), '"Leite integral 1L" é vendido em UN: use número inteiro.');

      await tester.enterText(find.byKey(const Key('qtdDevolucao-3')), '1');
      await tester.tap(find.byKey(const Key('ressarcimento-Dinheiro')));
      await tester.tap(find.byKey(const Key('confirmarDevolucao')));
      await tester.pumpAndSettle();
      expect(_texto(tester, 'erroDevolucao'), 'Escreva o motivo da devolução.');

      expect(api.posts, isEmpty);
    });

    testWidgets('se a API recusa, nada é devolvido e o que foi digitado fica', (tester) async {
      final api = await abrirDevolucao(tester);
      api.respostaDaDevolucao = _json({'detail': 'Queijo muçarela não saiu deste lote nesta venda.'}, status: 400);
      await buscar(tester, '1532');

      await tester.enterText(find.byKey(const Key('qtdDevolucao-3')), '2');
      await tester.tap(find.byKey(const Key('ressarcimento-Troca')));
      await tester.enterText(find.byKey(const Key('motivoDevolucao')), 'Defeito');
      await tester.tap(find.byKey(const Key('confirmarDevolucao')));
      await tester.pumpAndSettle();

      expect(_texto(tester, 'erroDevolucao'), 'Nada foi devolvido: Queijo muçarela não saiu deste lote nesta venda.');
      expect(tester.widget<TextField>(find.byKey(const Key('qtdDevolucao-3'))).controller!.text, '2');
      expect(find.byKey(const Key('avisoDevolucao')), findsNothing);
    });

    testWidgets('se não der para reler a venda, tira da tela para não devolver duas vezes', (tester) async {
      final api = await abrirDevolucao(tester);
      api.releituraFalha = true;
      await buscar(tester, '1532');

      await tester.enterText(find.byKey(const Key('qtdDevolucao-3')), '2');
      await tester.tap(find.byKey(const Key('ressarcimento-Dinheiro')));
      await tester.enterText(find.byKey(const Key('motivoDevolucao')), 'Cliente desistiu');
      await tester.tap(find.byKey(const Key('confirmarDevolucao')));
      await tester.pumpAndSettle();

      expect(_texto(tester, 'avisoDevolucao'), startsWith('Devolução nº 1 registrada'));
      expect(_texto(tester, 'erroDevolucao'), contains('Busque de novo'));
      expect(find.byKey(const Key('confirmarDevolucao')), findsNothing);
    });

    testWidgets('trocar de venda troca os produtos; venda cancelada e número inexistente', (tester) async {
      await abrirDevolucao(tester);
      await buscar(tester, '1532');
      await tester.enterText(find.byKey(const Key('qtdDevolucao-3')), '1');

      await buscar(tester, '1540');
      expect(find.byKey(const Key('qtdDevolucao-3')), findsNothing);
      expect(find.byKey(const Key('qtdDevolucao-5')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await buscar(tester, '1533');
      expect(_texto(tester, 'avisoVendaSemDevolucao'), contains('cancelada'));
      expect(find.byKey(const Key('confirmarDevolucao')), findsNothing);

      await buscar(tester, '77');
      expect(_texto(tester, 'erroDevolucao'), 'Venda nº 77 não encontrada.');
      expect(find.byKey(const Key('resumoDaVenda')), findsNothing);
    });
  });

  group('extrato do cliente', () {
    testWidgets('a gestão abre o extrato, troca o período e copia o texto', (tester) async {
      String? copiado;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copiado = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final api = await _abrirClientes(tester);

      await tester.tap(find.byKey(const Key('extratoCliente-K7QM')));
      await tester.pumpAndSettle();
      expect(find.text('Extrato de Maria da Silva'), findsOneWidget);
      expect(find.textContaining('Venda nº 42'), findsOneWidget);
      expect(find.textContaining('Recebido da conta nº 3'), findsOneWidget);
      final primeira = api.pedidos.lastWhere((p) => p.url.path == '/api/clientes/c1/extrato');
      expect(primeira.url.queryParameters.keys, containsAll(['de', 'ate']));

      await tester.tap(find.byKey(const Key('periodoExtrato-30')));
      await tester.pumpAndSettle();
      expect(api.pedidos.where((p) => p.url.path == '/api/clientes/c1/extrato').length, 2);

      await tester.tap(find.byKey(const Key('copiarExtrato')));
      await tester.pumpAndSettle();
      expect(copiado, contains('EXTRATO DE MARIA DA SILVA (K7QM)'));
      expect(copiado, contains('Saldo devedor: R\$ 70,00'));
      expect(copiado, contains('Deve agora: R\$ 120,00'));
      expect(find.text('Extrato copiado.'), findsOneWidget);
    });

    testWidgets('o operador não vê o botão do extrato', (tester) async {
      await _abrirClientes(tester, operador: true);
      expect(find.byKey(const Key('extratoCliente-K7QM')), findsNothing);
    });

    testWidgets('imprimir manda o texto do extrato para a impressora', (tester) async {
      final api = _ApiFalsa();
      String? impresso;
      await tester.pumpWidget(MaterialApp(
        theme: temaEscuro(),
        home: Scaffold(
          body: ExtratoDoClienteDialogo(
            api: ApiCliente(cliente: api.cliente, baseUrl: 'https://api.teste')..sessao = sessaoAdmin,
            clienteId: 'c1',
            nome: 'Maria da Silva',
            imprimir: (t) async {
              impresso = t;
              return null;
            },
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('imprimirExtrato')));
      await tester.pumpAndSettle();
      expect(impresso, contains('Comprado no período: R\$ 120,00'));
      expect(find.text('Extrato enviado para a impressora.'), findsOneWidget);
    });
  });
}
