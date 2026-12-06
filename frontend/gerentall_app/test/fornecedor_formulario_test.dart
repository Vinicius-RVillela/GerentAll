import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/telas/login_tela.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

http.Response _json(Object? corpo, {int status = 200}) => http.Response.bytes(
      utf8.encode(jsonEncode(corpo)),
      status,
      headers: {'content-type': 'application/json'},
    );

const _distribuidora = {
  'id': '0199a1b2-0000-7000-8000-000000000001',
  'codigo': 1,
  'tipo': 'Empresa',
  'documento': '11222333000181',
  'documentoFormatado': '11.222.333/0001-81',
  'razaoSocial': 'Distribuidora Exemplo LTDA',
  'nomeFantasia': 'Distribuidora Exemplo',
  'telefone': null,
  'email': null,
  'ativo': true,
  'situacao': 'Inapta',
  'situacaoConsultadaEm': '2026-11-20',
  'fiscal': {
    'regime': 'LucroPresumido',
    'contribuinteIcms': 'Contribuinte',
    'inscricaoEstadual': '0623079040081',
    'uf': 'MG',
    'municipio': 'Belo Horizonte',
    'codigoMunicipio': '3106200',
    'fornecimento': 'Mercadorias',
    'ibsCbsRegimeRegular': false,
    'retemIr': false,
    'retemCsrf': false,
    'retemInss': false,
  },
};

/// API falsa: guarda cada pedido (método, caminho e corpo).
class _ApiFalsa {
  http.Response? respostaDoApagar;
  final pedidos = <({String metodo, String caminho, Map<String, dynamic>? corpo})>[];
  http.Response? respostaDoSalvar;
  final tabela = <Map<String, dynamic>>[];

  static Map<String, dynamic> queijo({String? fornecedorId = 'outro'}) => {
        'id': 'prod-12', 'codigo': 12, 'nome': 'Queijo muçarela', 'codigoBarras': null, 'unidade': 'KG',
        'categoriaId': null, 'categoriaNome': null,
        'fornecedorId': fornecedorId,
        'fornecedorCodigo': fornecedorId == null ? null : 2,
        'fornecedorNome': fornecedorId == null ? null : 'Atacado Dois',
        'precoCusto': 32.0, 'precoVenda': 49.9, 'margemPercentual': 35.87, 'markupPercentual': 55.94,
        'perdaPercentual': 0.0, 'estoqueMinimo': 3.0, 'ativo': true,
      };

  Iterable<Map<String, dynamic>> corpos(String metodo, String caminho) => pedidos
      .where((p) => p.metodo == metodo && p.caminho == caminho)
      .map((p) => p.corpo!);

  late final cliente = MockClient((req) async {
    final corpo = req.body.isEmpty ? null : jsonDecode(req.body) as Map<String, dynamic>;
    pedidos.add((metodo: req.method, caminho: req.url.path, corpo: corpo));

    switch ((req.method, req.url.path)) {
      case ('GET', '/api/fornecedores'):
        return _json([_distribuidora]);
      case ('POST', '/api/fornecedores/resumo-fiscal'):
        final fiscal = corpo!['fiscal'] as Map<String, dynamic>;
        if (fiscal['contribuinteIcms'] == 'Contribuinte' && fiscal['inscricaoEstadual'] == null) {
          return _json({'detail': 'Contribuinte de ICMS precisa da inscrição estadual.'}, status: 400);
        }
        return _json([
          {'tema': 'ISS', 'titulo': 'Quem paga o ISS: a sua loja (tomador)', 'texto': 'Retém e recolhe.', 'nivel': 'Atencao'},
          {'tema': 'Cadastro', 'titulo': 'CNPJ ativo na Receita', 'texto': 'Conferido.', 'nivel': 'Info'},
        ]);
      case ('GET', '/api/fornecedores/consulta-cnpj/11222333000181'):
        return _json({
          'cnpj': '11222333000181',
          'razaoSocial': 'DISTRIBUIDORA EXEMPLO LTDA',
          'nomeFantasia': 'DISTRIBUIDORA',
          'tipo': 'Empresa',
          'situacao': 'Ativa',
          'regime': 'SimplesNacional',
          'uf': 'MG',
          'municipio': 'Belo Horizonte',
          'codigoMunicipio': '3106200',
          'telefone': '(31) 0000-0001',
          'atividadePrincipal': '4639701 - Comércio atacadista',
          'consultadoEm': '2026-11-28',
        });
      case ('POST', '/api/fornecedores'):
      case ('PUT', '/api/fornecedores/0199a1b2-0000-7000-8000-000000000001'):
        return respostaDoSalvar ?? _json(_distribuidora, status: req.method == 'POST' ? 201 : 200);
      case ('GET', '/api/loja'):
        return http.Response('', 204);
      case ('GET', '/api/produtos'):
        return _json(tabela);
      case ('GET', '/api/produtos/codigo/12'):
        return _json(queijo());
      case ('GET', '/api/produtos/codigo/999'):
        return _json({'detail': 'Nenhum produto com o código 999.'}, status: 404);
      case ('PUT', '/api/produtos/prod-12/fornecedor'):
        final novo = queijo(fornecedorId: corpo!['fornecedorId'] as String?);
        tabela
          ..clear()
          ..add(novo);
        return _json(novo);
      case ('PUT', '/api/loja'):
        return _json(corpo);
      case ('DELETE', '/api/fornecedores/0199a1b2-0000-7000-8000-000000000001'):
        return respostaDoApagar ?? http.Response('', 204);
    }
    return http.Response('', 404);
  });
}

Future<_ApiFalsa> _abrir(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final api = _ApiFalsa();
  await tester.pumpWidget(GerentAllApp(
    api: ApiCliente(cliente: api.cliente, baseUrl: 'https://api.teste'),
    relogioAoVivo: false,
    sessaoInicial: sessaoAdmin,
  ));
  await tester.pumpAndSettle();
  // O app abre no Início; os fornecedores ficam no menu.
  await tester.tap(find.text('Fornecedores').first);
  await tester.pumpAndSettle();
  return api;
}

/// Espera o resumo fiscal (que vem meio segundo depois da última mudança).
Future<void> _esperarResumo(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pumpAndSettle();
}

Future<void> _rolarAte(WidgetTester tester, Finder alvo) => tester.scrollUntilVisible(
      alvo,
      200,
      scrollable: find.descendant(of: find.byType(Dialog), matching: find.byType(Scrollable)).first,
    );

Finder _titulo(String texto) => find.descendant(of: find.byType(Dialog), matching: find.text(texto));

void main() {
  testWidgets('novo fornecedor: consulta na Receita preenche e salva', (tester) async {
    final api = await _abrir(tester);

    await tester.tap(find.byKey(const Key('novoFornecedor')));
    await tester.pumpAndSettle();
    expect(_titulo('Novo fornecedor'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('documento')), '11.222.333/0001-81');
    await tester.tap(find.byKey(const Key('consultarReceita')));
    await tester.pumpAndSettle();

    expect(find.text('DISTRIBUIDORA EXEMPLO LTDA'), findsOneWidget);
    expect(find.textContaining('Comércio atacadista'), findsOneWidget);
    await _rolarAte(tester, find.byKey(const Key('regime')));
    expect(find.text('Simples Nacional'), findsOneWidget);   // o regime veio da Receita

    await _esperarResumo(tester);
    expect(find.text('Quem paga o ISS: a sua loja (tomador)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('salvarFornecedor')));
    await tester.pumpAndSettle();

    final enviado = api.corpos('POST', '/api/fornecedores').single;
    expect(enviado['tipo'], 'Empresa');
    expect(enviado['documento'], '11.222.333/0001-81');
    expect(enviado['situacao'], 'Ativa');
    expect(enviado['situacaoConsultadaEm'], '2026-11-28');
    expect((enviado['fiscal'] as Map)['regime'], 'SimplesNacional');
    expect((enviado['fiscal'] as Map)['uf'], 'MG');
    expect(_titulo('Novo fornecedor'), findsNothing);   // fechou
  });

  testWidgets('serviço de fornecedor do Simples: IR e CSRF ficam bloqueados', (tester) async {
    final api = await _abrir(tester);
    await tester.tap(find.byKey(const Key('novoFornecedor')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('documento')), '11222333000181');
    await tester.tap(find.byKey(const Key('consultarReceita')));
    await tester.pumpAndSettle();
    await _rolarAte(tester, find.byKey(const Key('fornecimento')));
    await tester.tap(find.text('Serviços'));
    await tester.pumpAndSettle();

    await _rolarAte(tester, find.byKey(const Key('retemInss')));
    final ir = tester.widget<CheckboxListTile>(find.byKey(const Key('retemIr')));
    final inss = tester.widget<CheckboxListTile>(find.byKey(const Key('retemInss')));
    expect(ir.onChanged, isNull);
    expect(inss.onChanged, isNotNull);
    expect(find.text('Simples Nacional é dispensado (IN SRF 459/2004).'), findsNWidgets(2));

    await tester.enterText(find.byKey(const Key('codigoServico')), '7.10');
    await tester.enterText(find.byKey(const Key('aliquotaIss')), '2,5');
    await tester.tap(find.byKey(const Key('retemInss')));
    await _esperarResumo(tester);

    final fiscal = api.corpos('POST', '/api/fornecedores/resumo-fiscal').last['fiscal'] as Map;
    expect(fiscal['fornecimento'], 'Servicos');
    expect(fiscal['codigoServico'], '7.10');
    expect(fiscal['aliquotaIss'], 2.5);
    expect(fiscal['retemInss'], isTrue);
    expect(fiscal['retemIr'], isFalse);
  });

  testWidgets('MEI e pessoa física mudam o formulário', (tester) async {
    await _abrir(tester);
    await tester.tap(find.byKey(const Key('novoFornecedor')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('MEI'));
    await tester.pumpAndSettle();
    await _rolarAte(tester, find.byKey(const Key('regime')));
    final regime = tester.widget<DropdownButtonFormField>(find.descendant(
        of: find.byKey(const Key('regime')), matching: find.byWidgetPredicate((w) => w is DropdownButtonFormField)));
    expect(regime.onChanged, isNull);   // MEI é sempre MEI
    await _rolarAte(tester, find.byKey(const Key('tipoFornecedor')));

    await tester.tap(find.text('Pessoa física (CPF)'));
    await tester.pumpAndSettle();
    expect(find.text('CPF'), findsOneWidget);
    expect(find.text('Nome completo'), findsOneWidget);
    expect(find.byKey(const Key('consultarReceita')), findsNothing);
    expect(find.text('Situação na Receita'), findsNothing);
  });

  testWidgets('editar: abre com os dados, mostra o erro do resumo e salva com PUT', (tester) async {
    final api = await _abrir(tester);

    expect(find.text('CNPJ inapta'), findsOneWidget);   // etiqueta no cartão
    await tester.tap(find.text('Distribuidora Exemplo'));
    await tester.pumpAndSettle();
    expect(find.text('Editar fornecedor'), findsOneWidget);
    expect(find.text('Consultada em 20/11/2026.'), findsOneWidget);

    // Apagar a IE de um contribuinte: a API recusa e o resumo mostra o porquê.
    await _rolarAte(tester, find.byKey(const Key('ie')));
    await tester.enterText(find.byKey(const Key('ie')), '');
    await _esperarResumo(tester);
    expect(find.text('Corrija: Contribuinte de ICMS precisa da inscrição estadual.'), findsOneWidget);

    api.respostaDoSalvar = _json({'detail': 'Contribuinte de ICMS precisa da inscrição estadual.'}, status: 400);
    await tester.tap(find.byKey(const Key('salvarFornecedor')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('erroSalvar')), findsOneWidget);
    expect(find.text('Editar fornecedor'), findsOneWidget);   // continua aberto

    api.respostaDoSalvar = null;
    await tester.enterText(find.byKey(const Key('ie')), '0623079040081');
    await tester.tap(find.byKey(const Key('salvarFornecedor')));
    await tester.pumpAndSettle();
    expect(api.corpos('PUT', '/api/fornecedores/0199a1b2-0000-7000-8000-000000000001'), hasLength(2));
    expect(find.text('Editar fornecedor'), findsNothing);
  });

  testWidgets('apagar (só o Admin): confirma, e com nota importada mostra a recusa da API', (tester) async {
    final api = await _abrir(tester);
    await tester.tap(find.text('Distribuidora Exemplo'));
    await tester.pumpAndSettle();

    api.respostaDoApagar = _json({'detail': 'Este fornecedor tem notas fiscais importadas. Desative o cadastro em vez de apagar.'}, status: 409);
    await _rolarAte(tester, find.byKey(const Key('apagarFornecedor')));
    await tester.tap(find.byKey(const Key('apagarFornecedor')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmarApagar')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Desative o cadastro'), findsOneWidget);
    expect(find.text('Editar fornecedor'), findsOneWidget);

    api.respostaDoApagar = null;
    await tester.tap(find.byKey(const Key('apagarFornecedor')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmarApagar')));
    await tester.pumpAndSettle();
    expect(api.pedidos.where((p) => p.metodo == 'DELETE'), hasLength(2));
    expect(find.text('Editar fornecedor'), findsNothing);
  });

  testWidgets('sessão que cai no meio do formulário fecha o diálogo e volta ao login', (tester) async {
    final api = await _abrir(tester);
    await tester.tap(find.text('Distribuidora Exemplo'));
    await tester.pumpAndSettle();

    api.respostaDoSalvar = _json({'detail': 'Login expirado: entre de novo.'}, status: 401);
    await tester.tap(find.byKey(const Key('salvarFornecedor')));
    await tester.pumpAndSettle();

    expect(find.text('Editar fornecedor'), findsNothing);
    expect(find.textContaining('Entre de novo'), findsOneWidget);
    expect(find.byType(LoginTela), findsOneWidget);
  });

  testWidgets('dados da loja nas Configurações', (tester) async {
    final api = await _abrir(tester);
    await tester.tap(find.byKey(const Key('menuUsuario')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Configurações'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Ainda não cadastrados'), findsOneWidget);
    await tester.tap(find.byKey(const Key('editarLoja')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('nomeLoja')), 'Mercadinho Exemplo');
    await tester.enterText(find.byKey(const Key('municipioLoja')), 'Belo Horizonte');
    await tester.tap(find.byKey(const Key('ufLoja')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MG').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('salvarLoja')));
    await tester.pumpAndSettle();

    final salvo = api.corpos('PUT', '/api/loja').single;
    expect(salvo['uf'], 'MG');
    expect(find.text('Belo Horizonte / MG'), findsOneWidget);
  });

  testWidgets('tabela do fornecedor: traz o produto pelo código interno', (tester) async {
    final api = await _abrir(tester);
    await tester.tap(find.text('Distribuidora Exemplo'));
    await tester.pumpAndSettle();
    expect(find.text('Código #1'), findsOneWidget);

    await tester.tap(find.byKey(const Key('tabelaFornecedor')));
    await tester.pumpAndSettle();
    expect(find.text('Tabela do fornecedor'), findsOneWidget);
    expect(find.textContaining('Nenhum produto ainda'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('codigoParaAdicionar')), '999');
    await tester.tap(find.byKey(const Key('buscarCodigo')));
    await tester.pumpAndSettle();
    expect(find.text('Nenhum produto com o código 00999.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('codigoParaAdicionar')), '12');
    await tester.tap(find.byKey(const Key('buscarCodigo')));
    await tester.pumpAndSettle();
    expect(find.text('00012 · Queijo muçarela'), findsOneWidget);
    expect(find.textContaining('Hoje está na tabela de #2 · Atacado Dois'), findsOneWidget);

    await tester.tap(find.byKey(const Key('adicionarNaTabela')));
    await tester.pumpAndSettle();

    final put = api.pedidos.singleWhere((p) => p.caminho == '/api/produtos/prod-12/fornecedor');
    expect(put.corpo!['fornecedorId'], '0199a1b2-0000-7000-8000-000000000001');
    expect(find.text('Queijo muçarela'), findsOneWidget);   // agora na tabela
    expect(find.text('1 produto na tabela'), findsOneWidget);

    await tester.tap(find.byKey(const Key('tirar-12')));
    await tester.pumpAndSettle();
    expect(api.pedidos.last.caminho, '/api/produtos');   // recarregou depois de tirar
    expect(api.corpos('PUT', '/api/produtos/prod-12/fornecedor').last['fornecedorId'], isNull);
  });
}
