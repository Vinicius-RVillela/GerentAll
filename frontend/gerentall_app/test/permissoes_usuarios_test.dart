import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/modelos/sessao.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

Sessao _sessao(String perfil) => Sessao(token: 't-$perfil', nome: 'Ana', perfil: perfil, expiraEm: DateTime.utc(2030));

/// Como a API responde ao Operador: custo, margem e fiscal vêm null.
Map<String, Object?> _produto() => {
      'id': 'p1', 'codigo': 1, 'nome': 'Leite integral 1L', 'descricao': null, 'codigoBarras': null,
      'unidade': 'UN', 'categoriaId': null, 'categoriaNome': null, 'fornecedorId': null, 'fornecedorCodigo': null,
      'fornecedorNome': null, 'precoCusto': null, 'precoVenda': 5.99, 'margemPercentual': null,
      'markupPercentual': null, 'perdaPercentual': null, 'estoqueMinimo': 10, 'ativo': true, 'preco': null,
    };

Map<String, Object?> _fornecedor() => {
      'id': 'f1', 'codigo': 1, 'tipo': 'Empresa', 'documento': '11222333000181',
      'documentoFormatado': '11.222.333/0001-81', 'razaoSocial': 'DISTRIBUIDORA EXEMPLO LTDA',
      'nomeFantasia': 'Distribuidora', 'telefone': '1133334444', 'email': null, 'ativo': true,
      'situacao': 'Ativa', 'situacaoConsultadaEm': null, 'fiscal': null,
    };

String _texto(WidgetTester tester, String chave) => tester.widget<Text>(find.byKey(Key(chave))).data!;

Map<String, Object?> _usuario(String nome, String? email, String perfil, {bool ativo = true}) => {
      'id': 'u-${email ?? nome}', 'nome': nome, 'email': email, 'perfil': perfil, 'ativo': ativo,
      'criadoEm': '2026-11-01T12:00:00Z', 'ultimoAcessoEm': null, 'bloqueado': false,
    };

class _ApiFalsa {
  final pedidos = <({String metodo, String caminho, Map<String, dynamic>? corpo})>[];

  late final cliente = MockClient((req) async {
    final corpo = req.body.isEmpty ? null : jsonDecode(req.body) as Map<String, dynamic>;
    pedidos.add((metodo: req.method, caminho: req.url.path, corpo: corpo));
    final p = req.url.path;
    return switch ((req.method, p)) {
      ('GET', '/api/painel') => _json({
          'hoje': '2026-12-03', 'vendas': null, 'abaixoDoMinimo': [], 'vencendo': [],
          'estoque': {'valorEmEstoque': null, 'produtosAtivos': 1, 'abaixoDoMinimo': 0, 'zerados': 0,
                      'comLoteVencendo': 0, 'comLoteVencido': 0},
        }),
      ('GET', '/api/produtos') => _json([_produto()]),
      ('GET', '/api/fornecedores') => _json([_fornecedor()]),
      ('GET', '/api/categorias') => _json([{'id': 'c1', 'nome': 'Bebidas', 'ativo': true}]),
      ('GET', '/api/usuarios') => _json([
          _usuario('Villela', 'admin@loja.com', 'Admin'),
          _usuario('Ana Souza', 'ana@loja.com', 'Gerente'),
          {..._usuario('Caixa Bia', null, 'Operador'), 'codigoPdv': '0001'},
        ]),
      ('POST', '/api/usuarios') => _json({
          ..._usuario(corpo!['nome'] as String, corpo['email'] as String?, corpo['perfil'] as String),
          if (corpo['perfil'] == 'Operador') 'codigoPdv': '0002',
        }, status: 201),
      ('POST', _) when p.endsWith('/senha') => http.Response('', 204),
      _ => _json([]),
    };
  });
}

Future<_ApiFalsa> _abrir(WidgetTester tester, Sessao sessao) async {
  tester.view.physicalSize = const Size(1600, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _ApiFalsa();
  await tester.pumpWidget(GerentAllApp(
    api: ApiCliente(cliente: api.cliente, baseUrl: 'https://api.teste'),
    relogioAoVivo: false,
    sessaoInicial: sessao,
  ));
  await tester.pumpAndSettle();
  return api;
}

Future<void> _irPara(WidgetTester tester, String tela) async {
  await tester.tap(find.text(tela).first);
  await tester.pumpAndSettle();
}

void main() {
  group('menu por perfil', () {
    testWidgets('operador não vê Notas, Relatórios nem Usuários', (tester) async {
      await _abrir(tester, _sessao('Operador'));

      for (final t in ['Notas de entrada', 'Relatórios', 'Usuários']) {
        expect(find.text(t), findsNothing, reason: t);
      }
      expect(find.text('Produtos'), findsOneWidget);
      expect(find.byKey(const Key('produtosAtivos')), findsOneWidget);   // sem o valor em R$
      expect(find.byKey(const Key('valorEmEstoque')), findsNothing);
    });

    testWidgets('gerente vê Notas e Relatórios, mas não Usuários', (tester) async {
      await _abrir(tester, _sessao('Gerente'));

      expect(find.text('Notas de entrada'), findsOneWidget);
      expect(find.text('Relatórios'), findsOneWidget);
      expect(find.text('Usuários'), findsNothing);
      // Da 2.0: a contingência é de Gestão (pendências); o resto do sistema é só do Admin.
      expect(find.text('Contingência'), findsOneWidget);
      for (final t in ['Ramo e módulos', 'Unidades', 'Terminais', 'Auditoria']) {
        expect(find.text(t), findsNothing, reason: t);
      }
    });

    testWidgets('operador não vê nenhuma tela de sistema da 2.0', (tester) async {
      await _abrir(tester, _sessao('Operador'));

      for (final t in ['Ramo e módulos', 'Unidades', 'Terminais', 'Auditoria', 'Contingência']) {
        expect(find.text(t), findsNothing, reason: t);
      }
    });

    testWidgets('admin vê Usuários e as telas de sistema', (tester) async {
      await _abrir(tester, sessaoAdmin);

      expect(find.text('Usuários'), findsOneWidget);
      for (final t in ['Ramo e módulos', 'Unidades', 'Terminais', 'Auditoria', 'Contingência']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
    });
  });

  group('operador só consulta', () {
    testWidgets('produtos: sem "Novo", sem custo e margem, e a linha não abre o cadastro', (tester) async {
      await _abrir(tester, _sessao('Operador'));
      await _irPara(tester, 'Produtos');

      expect(find.text('Leite integral 1L'), findsOneWidget);
      expect(find.text(r'R$ 5,99'), findsOneWidget);
      expect(find.byKey(const Key('novoProduto')), findsNothing);
      for (final coluna in ['CUSTO', 'MARGEM', 'LUCRO LÍQ.']) {
        expect(find.text(coluna), findsNothing, reason: coluna);
      }

      await tester.tap(find.text('Leite integral 1L'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('fornecedores e categorias: consulta sem botão de cadastro', (tester) async {
      await _abrir(tester, _sessao('Operador'));

      await _irPara(tester, 'Fornecedores');
      expect(find.text('Distribuidora'), findsOneWidget);
      expect(find.byKey(const Key('novoFornecedor')), findsNothing);
      await tester.tap(find.text('Distribuidora'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);

      await _irPara(tester, 'Categorias');
      expect(find.text('Bebidas'), findsWidgets);
      expect(find.byKey(const Key('novaCategoria')), findsNothing);
    });

    testWidgets('gerente continua com os botões de cadastro', (tester) async {
      await _abrir(tester, _sessao('Gerente'));

      await _irPara(tester, 'Produtos');
      expect(find.byKey(const Key('novoProduto')), findsOneWidget);
      await _irPara(tester, 'Fornecedores');
      expect(find.byKey(const Key('novoFornecedor')), findsOneWidget);
    });
  });

  group('Usuários (Admin)', () {
    testWidgets('lista os usuários com o perfil', (tester) async {
      await _abrir(tester, sessaoAdmin);
      await _irPara(tester, 'Usuários');

      expect(find.text('Ana Souza'), findsOneWidget);
      expect(find.text('ana@loja.com'), findsOneWidget);
      expect(find.text('PDV 0001'), findsOneWidget);
      expect(find.text('Nunca entrou'), findsNWidgets(3));
    });

    testWidgets('novo operador: só o nome, e o código do PDV aparece para passar à pessoa', (tester) async {
      final api = await _abrir(tester, sessaoAdmin);
      await _irPara(tester, 'Usuários');

      await tester.tap(find.byKey(const Key('novoUsuario')));
      await tester.pumpAndSettle();
      // Operador é o padrão: sem e-mail e sem senha.
      expect(find.byKey(const Key('emailUsuario')), findsNothing);
      expect(find.byKey(const Key('senhaUsuario')), findsNothing);
      await tester.enterText(find.byKey(const Key('nomeUsuario')), 'Caixa Carlos');
      await tester.tap(find.byKey(const Key('salvarUsuario')));
      await tester.pumpAndSettle();

      expect(_texto(tester, 'codigoCriado'), '0002');
      final criado = api.pedidos.singleWhere((p) => p.metodo == 'POST' && p.caminho == '/api/usuarios');
      expect(criado.corpo, {'nome': 'Caixa Carlos', 'email': null, 'perfil': 'Operador', 'senha': null});
      await tester.tap(find.text('Entendi'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);

      // O Operador não tem "Definir senha nova".
      await tester.tap(find.byKey(const Key('acoes-pdv-0001')));
      await tester.pumpAndSettle();
      expect(find.text('Definir senha nova'), findsNothing);
      expect(find.text('Editar o nome'), findsOneWidget);
    });

    testWidgets('novo usuário: confere a senha antes e manda o perfil escolhido', (tester) async {
      final api = await _abrir(tester, sessaoAdmin);
      await _irPara(tester, 'Usuários');

      await tester.tap(find.byKey(const Key('novoUsuario')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('perfilUsuario')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gerente').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('nomeUsuario')), 'Bruno Lima');
      await tester.enterText(find.byKey(const Key('emailUsuario')), 'bruno@loja.com');
      await tester.enterText(find.byKey(const Key('senhaUsuario')), 'senha-boa-123');
      await tester.enterText(find.byKey(const Key('confirmacaoUsuario')), 'outra-coisa');
      await tester.tap(find.byKey(const Key('salvarUsuario')));
      await tester.pumpAndSettle();

      expect(find.text('As duas senhas não são iguais.'), findsOneWidget);
      expect(api.pedidos.where((p) => p.metodo == 'POST'), isEmpty);

      await tester.enterText(find.byKey(const Key('confirmacaoUsuario')), 'senha-boa-123');
      await tester.tap(find.byKey(const Key('salvarUsuario')));
      await tester.pumpAndSettle();

      final criado = api.pedidos.singleWhere((p) => p.metodo == 'POST' && p.caminho == '/api/usuarios');
      expect(criado.corpo, {
        'nome': 'Bruno Lima', 'email': 'bruno@loja.com', 'perfil': 'Gerente', 'senha': 'senha-boa-123',
      });
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('definir senha nova pelo menu de ações', (tester) async {
      final api = await _abrir(tester, sessaoAdmin);
      await _irPara(tester, 'Usuários');

      await tester.tap(find.byKey(const Key('acoes-ana@loja.com')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Definir senha nova'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('novaSenhaUsuario')), 'nova-senha-456');
      await tester.enterText(find.byKey(const Key('confirmaSenhaUsuario')), 'nova-senha-456');
      await tester.tap(find.byKey(const Key('salvarSenha')));
      await tester.pumpAndSettle();

      final pedido = api.pedidos.singleWhere((p) => p.caminho.endsWith('/senha'));
      expect(pedido.caminho, '/api/usuarios/u-ana@loja.com/senha');
      expect(pedido.corpo, {'novaSenha': 'nova-senha-456'});
      expect(find.textContaining('Senha nova de Ana Souza definida'), findsOneWidget);
    });
  });
}
