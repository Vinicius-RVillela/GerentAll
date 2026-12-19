import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/modelos/importacao.dart';
import 'package:gerentall_app/modelos/sessao.dart';
import 'package:gerentall_app/tema.dart';
import 'package:gerentall_app/telas/clientes_tela.dart';
import 'package:gerentall_app/telas/importar_planilha.dart';
import 'package:gerentall_app/telas/produtos_tela.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

Map<String, Object?> _previaDeProdutos({
  int novas = 2,
  int jaExistem = 1,
  int comErro = 1,
  List<String> faltam = const [],
  Map<String, String?>? mapa,
}) =>
    {
      'colunas': ['Produto', 'Preço', 'EAN', 'Estoque'],
      'delimitador': ';',
      'mapeamento': mapa ??
          {
            'nome': 'Produto', 'codigoDeBarras': 'EAN', 'unidade': null, 'precoDeVenda': 'Preço',
            'precoDeCusto': null, 'estoque': 'Estoque', 'estoqueMinimo': null, 'categoria': null, 'ncm': null,
          },
      'camposQueFaltam': faltam,
      'totalDeLinhas': 4,
      'novas': novas,
      'jaExistem': jaExistem,
      'comErro': comErro,
      'comAviso': 1,
      'categoriasNovas': 0,
      'amostra': [
        {
          'linha': 2, 'situacao': 'Nova', 'nome': 'Arroz 5kg', 'codigoDeBarras': '7891000100103', 'unidade': 'UN',
          'precoDeVenda': 24.9, 'precoDeCusto': null, 'estoque': 12.0, 'categoria': null, 'problemas': [], 'avisos': [],
        },
        {
          'linha': 3, 'situacao': 'JaExiste', 'nome': 'Feijão', 'codigoDeBarras': '7891000053508', 'unidade': 'UN',
          'precoDeVenda': 8.99, 'precoDeCusto': null, 'estoque': null, 'categoria': null, 'problemas': [],
          'avisos': ['Já existe um produto com este código de barras: foi pulado.'],
        },
        {
          'linha': 4, 'situacao': 'Erro', 'nome': 'Sabão', 'codigoDeBarras': null, 'unidade': 'UN',
          'precoDeVenda': null, 'precoDeCusto': null, 'estoque': null, 'categoria': null,
          'problemas': ['Preço de venda inválido: "abc".'], 'avisos': [],
        },
      ],
      'erros': [
        {'linha': 4, 'mensagem': 'Preço de venda inválido: "abc".'},
      ],
    };

Map<String, Object?> _resultado({int criados = 2, bool interrompida = false}) => {
      'criados': criados,
      'jaExistiam': 1,
      'comErro': 1,
      'estoqueLancado': 2,
      'categoriasCriadas': 0,
      'interrompida': interrompida,
      'motivoDaInterrupcao': interrompida ? 'Linha 7: o banco recusou.' : null,
      'erros': [
        {'linha': 4, 'mensagem': 'Preço de venda inválido: "abc".'},
      ],
    };

class _Api {
  final pedidos = <({String metodo, String caminho, Map<String, dynamic>? corpo})>[];
  Map<String, Object?> Function(Map<String, dynamic> corpo) previa = (_) => _previaDeProdutos();
  http.Response? respostaDoImportar;

  late final api = ApiCliente(
    cliente: MockClient((req) async {
      final corpo = req.body.isEmpty ? null : jsonDecode(req.body) as Map<String, dynamic>;
      pedidos.add((metodo: req.method, caminho: req.url.path, corpo: corpo));
      switch ((req.method, req.url.path)) {
        case ('POST', '/api/importacao/produtos/previa' || '/api/importacao/clientes/previa'):
          return _json(previa(corpo!));
        case ('POST', '/api/importacao/produtos' || '/api/importacao/clientes'):
          return respostaDoImportar ?? _json(_resultado());
        case ('GET', '/api/loja'):
          return _json({'nome': 'Mercadinho', 'impostoVendaPercentual': 6, 'taxaCartaoPercentual': 2, 'despesasFixasPercentual': 7});
        case ('GET', '/api/modulos'):
          return _json({'ramo': 'Mercado', 'nomeDoRamo': 'Mercado', 'modulos': []});
        case ('GET', '/api/unidades'):
          return http.Response('', 404);
        case ('GET', _):
          return _json([]);
      }
      return _json({'detail': 'sem rota de teste'}, status: 404);
    }),
  )..sessao = sessaoAdmin;

  Iterable<({String metodo, String caminho, Map<String, dynamic>? corpo})> de(String metodo, String caminho) =>
      pedidos.where((p) => p.metodo == metodo && p.caminho == caminho);
}

Future<void> _montar(WidgetTester tester, Widget tela) async {
  tester.view.physicalSize = const Size(1500, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: temaEscuro(), home: Scaffold(body: tela)));
  await tester.pumpAndSettle();
}

Future<({String nome, String texto})?> _arquivo() async =>
    (nome: 'produtos.csv', texto: 'Produto;Preço;EAN;Estoque\nArroz 5kg;24,90;7891000100103;12');

Future<void> _toque(WidgetTester tester, Key chave) async {
  await tester.ensureVisible(find.byKey(chave));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(chave));
  await tester.pumpAndSettle();
}

void main() {
  test('planilha em UTF-8 ou em Windows-1252 (a do Excel em português) é lida com os acentos certos', () {
    expect(decodificarPlanilha(utf8.encode('Feijão;Preço')), 'Feijão;Preço');
    // "Feijão;Preço" em Latin-1: ã = 0xE3, ç = 0xE7 (UTF-8 inválido).
    expect(decodificarPlanilha([0x46, 0x65, 0x69, 0x6A, 0xE3, 0x6F, 0x3B, 0x50, 0x72, 0x65, 0xE7, 0x6F]), 'Feijão;Preço');
  });

  test('aspas curvas, travessão e euro do Windows-1252 não viram caractere de controle', () {
    // "Café ’especial’ – 1kg €" com 0x92, 0x96 e 0x80 (e o é = 0xE9).
    final bytes = [0x43, 0x61, 0x66, 0xE9, 0x20, 0x92, 0x65, 0x92, 0x20, 0x96, 0x20, 0x31, 0x6B, 0x67, 0x20, 0x80];
    expect(decodificarPlanilha(bytes), 'Café \u2019e\u2019 \u2013 1kg \u20AC');
    expect(decodificarPlanilha([0x41, 0x81, 0x42]), 'A\uFFFDB');   // byte sem caractere no Windows-1252
  });

  test('"Texto Unicode" do Excel (UTF-16 com marca no começo) é lido nas duas ordens de byte', () {
    final pequeno = [0xFF, 0xFE, for (final c in 'Preço;2'.codeUnits) ...[c & 0xFF, c >> 8]];
    final grande = [0xFE, 0xFF, for (final c in 'Preço;2'.codeUnits) ...[c >> 8, c & 0xFF]];
    expect(decodificarPlanilha(pequeno), 'Preço;2');
    expect(decodificarPlanilha(grande), 'Preço;2');
  });

  test('a prévia lê os números, a situação e as listas', () {
    final p = PreviaDaPlanilha.fromJson(_previaDeProdutos());

    expect(p.novas, 2);
    expect(p.mapeamento['nome'], 'Produto');
    expect(p.mapeamento['unidade'], isNull);
    expect(p.amostra[0].detalhe, contains('R\$ 24,90'));
    expect(p.amostra[0].detalhe, contains('7891000100103'));
    expect(p.amostra[0].detalhe, contains('estoque 12'));
    expect(p.amostra[1].jaExiste, isTrue);
    expect(p.amostra[2].comErro, isTrue);
    expect(p.erros.single.linha, 4);
  });

  group('Importar planilha de produtos', () {
    testWidgets('o botão só existe para a gestão e abre a conferência com o que foi entendido', (tester) async {
      final f = _Api();
      await _montar(tester, ProdutosTela(api: f.api, escolherPlanilha: _arquivo));
      await _toque(tester, const Key('importarPlanilhaProdutos'));

      expect(find.byKey(const Key('importacaoDialogo')), findsOneWidget);
      expect(find.text('Arquivo: produtos.csv'), findsOneWidget);
      expect(find.byKey(const Key('contagemNovas')), findsOneWidget);
      expect(find.text('2 vão entrar'), findsOneWidget);
      expect(find.text('1 já existem (pulados)'), findsOneWidget);
      expect(find.text('1 com problema (não entram)'), findsOneWidget);
      expect(find.byKey(const Key('linhaDaPlanilha-2')), findsOneWidget);
      expect(find.text('Arroz 5kg'), findsOneWidget);
      expect(find.text('Linha 4: Preço de venda inválido: "abc".'), findsOneWidget);
      expect(find.text('Importar 2 produtos'), findsOneWidget);

      final enviado = f.de('POST', '/api/importacao/produtos/previa').single.corpo!;
      expect(enviado['conteudo'], contains('Arroz 5kg'));
      expect(enviado['mapeamento'], isNull);   // a primeira conferência deixa o sistema descobrir
      expect(enviado['criarCategorias'], true);
    });

    testWidgets('operador não vê o botão de importar', (tester) async {
      final f = _Api();
      f.api.sessao = Sessao(token: 't', nome: 'Caixa', perfil: 'Operador', expiraEm: DateTime.utc(2030));
      await _montar(tester, ProdutosTela(api: f.api, escolherPlanilha: _arquivo));

      expect(find.byKey(const Key('importarPlanilhaProdutos')), findsNothing);
    });

    testWidgets('importar grava, mostra o resultado e recarrega a lista', (tester) async {
      final f = _Api();
      await _montar(tester, ProdutosTela(api: f.api, escolherPlanilha: _arquivo));
      await _toque(tester, const Key('importarPlanilhaProdutos'));
      final leiturasAntes = f.de('GET', '/api/produtos').length;

      await _toque(tester, const Key('confirmarImportacao'));

      expect(find.byKey(const Key('resultadoDaImportacao')), findsOneWidget);
      expect(find.text('2 produtos importados.'), findsOneWidget);
      expect(find.text('Linha 4: Preço de venda inválido: "abc".'), findsOneWidget);
      final enviado = f.de('POST', '/api/importacao/produtos').single.corpo!;
      expect(enviado['lancarEstoque'], true);
      // A conferência devolveu o mapa que o sistema entendeu e é ele que vai na importação.
      expect((enviado['mapeamento'] as Map)['nome'], 'Produto');

      await _toque(tester, const Key('fecharImportacao'));
      expect(find.byKey(const Key('importacaoDialogo')), findsNothing);
      expect(f.de('GET', '/api/produtos').length, greaterThan(leiturasAntes));
    });

    testWidgets('trocar a coluna confere de novo com o mapa novo', (tester) async {
      final f = _Api();
      await _montar(tester, ProdutosTela(api: f.api, escolherPlanilha: _arquivo));
      await _toque(tester, const Key('importarPlanilhaProdutos'));

      await _toque(tester, const Key('mapa-unidade'));
      await tester.tap(find.text('Preço').last);
      await tester.pumpAndSettle();

      final previas = f.de('POST', '/api/importacao/produtos/previa').toList();
      expect(previas.length, 2);
      expect((previas.last.corpo!['mapeamento'] as Map)['unidade'], 'Preço');
      expect((previas.last.corpo!['mapeamento'] as Map)['nome'], 'Produto');
    });

    testWidgets('sem coluna de nome ou de preço, diz o que falta e não deixa importar', (tester) async {
      final f = _Api()
        ..previa = (_) => _previaDeProdutos(novas: 0, jaExistem: 0, comErro: 0, faltam: ['nome', 'precoDeVenda']);
      await _montar(tester, ProdutosTela(api: f.api, escolherPlanilha: _arquivo));
      await _toque(tester, const Key('importarPlanilhaProdutos'));

      expect(find.text('Falta escolher a coluna de: Nome do produto, Preço de venda.'), findsOneWidget);
      final botao = tester.widget<FilledButton>(find.byKey(const Key('confirmarImportacao')));
      expect(botao.onPressed, isNull);
      expect(find.text('Nada para importar'), findsOneWidget);
    });

    testWidgets('desmarcar criar categorias confere de novo e o estoque pode ficar de fora', (tester) async {
      final f = _Api();
      await _montar(tester, ProdutosTela(api: f.api, escolherPlanilha: _arquivo));
      await _toque(tester, const Key('importarPlanilhaProdutos'));

      await _toque(tester, const Key('opcaoCriarCategorias'));
      expect(f.de('POST', '/api/importacao/produtos/previa').last.corpo!['criarCategorias'], false);

      await _toque(tester, const Key('opcaoLancarEstoque'));
      await _toque(tester, const Key('confirmarImportacao'));
      expect(f.de('POST', '/api/importacao/produtos').single.corpo!['lancarEstoque'], false);
      expect(f.de('POST', '/api/importacao/produtos').single.corpo!['criarCategorias'], false);
    });

    testWidgets('importação interrompida avisa que o que entrou ficou', (tester) async {
      final f = _Api()..respostaDoImportar = _json(_resultado(criados: 1, interrompida: true));
      await _montar(tester, ProdutosTela(api: f.api, escolherPlanilha: _arquivo));
      await _toque(tester, const Key('importarPlanilhaProdutos'));
      await _toque(tester, const Key('confirmarImportacao'));

      expect(find.byKey(const Key('importacaoInterrompida')), findsOneWidget);
      expect(find.textContaining('Linha 7: o banco recusou.'), findsOneWidget);
      expect(find.text('1 produto importado.'), findsOneWidget);
    });

    testWidgets('erro da API na conferência aparece na tela e cancelar fecha sem importar', (tester) async {
      var importou = false;
      final api = ApiCliente(
        cliente: MockClient((req) async {
          if (req.url.path.endsWith('/previa')) return _json({'detail': 'O arquivo está vazio.'}, status: 400);
          if (req.method == 'POST') importou = true;
          return _json([]);
        }),
      )..sessao = sessaoAdmin;
      await _montar(tester, ProdutosTela(api: api, escolherPlanilha: _arquivo));
      await _toque(tester, const Key('importarPlanilhaProdutos'));

      expect(find.byKey(const Key('erroDaImportacao')), findsOneWidget);
      expect(find.text('O arquivo está vazio.'), findsOneWidget);
      await _toque(tester, const Key('cancelarImportacao'));
      expect(find.byKey(const Key('importacaoDialogo')), findsNothing);
      expect(importou, isFalse);
    });

    testWidgets('cancelar a escolha do arquivo não abre nada', (tester) async {
      final f = _Api();
      await _montar(tester, ProdutosTela(api: f.api, escolherPlanilha: () async => null));
      await _toque(tester, const Key('importarPlanilhaProdutos'));

      expect(find.byKey(const Key('importacaoDialogo')), findsNothing);
      expect(f.de('POST', '/api/importacao/produtos/previa'), isEmpty);
    });
  });

  group('Importar planilha de clientes', () {
    Map<String, Object?> previaDeClientes() => {
          'colunas': ['Nome', 'CPF'],
          'delimitador': ';',
          'mapeamento': {'nome': 'Nome', 'cpf': 'CPF'},
          'camposQueFaltam': <String>[],
          'totalDeLinhas': 2,
          'novas': 1,
          'jaExistem': 0,
          'comErro': 1,
          'comAviso': 0,
          'amostra': [
            {
              'linha': 2, 'situacao': 'Nova', 'nome': 'Maria Souza', 'cpf': '***.982.247-**', 'limiteDeCredito': 500.0,
              'usaEnderecoPadrao': true, 'problemas': [], 'avisos': ['Sem endereço na planilha: usa o endereço padrão.'],
            },
          ],
          'erros': [
            {'linha': 3, 'mensagem': 'Falta o endereço (e nenhum endereço padrão foi informado).'},
          ],
        };

    testWidgets('mostra o CPF mascarado e manda o endereço padrão só depois de conferir de novo', (tester) async {
      final f = _Api()..previa = (_) => previaDeClientes();
      await _montar(
        tester,
        ClientesTela(api: f.api, escolherPlanilha: () async => (nome: 'clientes.csv', texto: 'Nome;CPF\nMaria;529.982.247-25')),
      );
      // Sem ensureVisible: dentro do TabBarView ele rolaria a página para a outra aba.
      await tester.tap(find.byKey(const Key('importarPlanilhaClientes')));
      await tester.pumpAndSettle();

      expect(find.text('CPF ***.982.247-** · fiado até R\$ 500,00 · endereço padrão'), findsOneWidget);
      expect(find.text('Linha 3: Falta o endereço (e nenhum endereço padrão foi informado).'), findsOneWidget);
      expect(f.de('POST', '/api/importacao/clientes/previa').single.corpo!.containsKey('enderecoPadrao'), isFalse);

      await tester.enterText(find.byKey(const Key('padraoCep')), '01001-000');
      await tester.enterText(find.byKey(const Key('padraoRua')), 'Praça da Sé');
      await tester.enterText(find.byKey(const Key('padraoBairro')), 'Sé');
      await tester.enterText(find.byKey(const Key('padraoCidade')), 'São Paulo');
      await tester.enterText(find.byKey(const Key('padraoUf')), 'SP');
      await tester.pumpAndSettle();

      // Mexeu no endereço: a conferência ficou velha e importar espera a nova.
      expect(find.byKey(const Key('previaDesatualizada')), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('confirmarImportacao'))).onPressed, isNull);

      await _toque(tester, const Key('conferirDeNovo'));
      final padrao = f.de('POST', '/api/importacao/clientes/previa').last.corpo!['enderecoPadrao'] as Map;
      expect(padrao['cep'], '01001-000');
      expect(padrao['numero'], 'S/N');
      expect(padrao['municipio'], 'São Paulo');
      expect(find.byKey(const Key('previaDesatualizada')), findsNothing);

      await _toque(tester, const Key('confirmarImportacao'));
      expect(f.de('POST', '/api/importacao/clientes').single.corpo!['enderecoPadrao'], isA<Map>());
      expect(find.byKey(const Key('resultadoDaImportacao')), findsOneWidget);
    });
  });
}
