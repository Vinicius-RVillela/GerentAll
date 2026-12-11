import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/modelos/fiscal.dart';
import 'package:gerentall_app/modelos/produto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

Map<String, Object?> _produto(String id, int codigo, String nome, Map<String, Object?> fiscal) => {
  'id': id,
  'codigo': codigo,
  'nome': nome,
  'unidade': 'UN',
  'precoCusto': 5.0,
  'precoVenda': 9.99,
  'margemPercentual': 49.95,
  'estoqueMinimo': 0.0,
  'ativo': true,
  'fiscal': fiscal,
};

final _completo = _produto('p-1', 1, 'Refrigerante 2L', {
  'ncm': '22021000',
  'cest': '0300700',
  'origem': 'Nacional',
  'icms': 'SubstituicaoTributaria',
  'aliquotaIcms': null,
  'pisCofins': 'Monofasico',
  'cfop': '5405',
  'situacaoIcms': 'CSOSN 500',
  'situacaoPisCofins': '04',
  'pendencias': <String>[],
});

final _pendente = _produto('p-2', 2, 'Pão francês', {
  'ncm': null,
  'cest': null,
  'origem': 'Nacional',
  'icms': 'Tributado',
  'aliquotaIcms': null,
  'pisCofins': 'Normal',
  'cfop': '5102',
  'situacaoIcms': 'CSOSN 102',
  'situacaoPisCofins': '49',
  'pendencias': ['Falta o NCM.'],
});

class _ApiFalsa {
  _ApiFalsa({this.loja});

  Map<String, Object?>? loja;
  final pedidos = <({String metodo, String caminho, Map<String, dynamic>? corpo})>[];

  late final cliente = MockClient((req) async {
    final corpo = req.body.isEmpty ? null : jsonDecode(req.body) as Map<String, dynamic>;
    pedidos.add((metodo: req.method, caminho: req.url.path, corpo: corpo));
    switch ((req.method, req.url.path)) {
      case ('GET', '/api/loja'):
        return loja == null ? http.Response('', 204) : _json(loja);
      case ('PUT', '/api/loja'):
        // A API nunca devolve o CSC: só diz que está guardado.
        loja = {...corpo!, 'csc': null, 'cscConfigurado': corpo['csc'] != null, 'pendenciasNfce': <String>[]};
        return _json(loja);
      case ('GET', '/api/fornecedores'):
      case ('GET', '/api/categorias'):
        return _json([]);
      case ('GET', '/api/produtos'):
        return _json([_completo, _pendente]);
      case ('POST', '/api/produtos'):
        return _json(_completo, status: 201);
    }
    return http.Response('', 404);
  });

  Iterable<Map<String, dynamic>> corpos(String metodo, String caminho) =>
      pedidos.where((p) => p.metodo == metodo && p.caminho == caminho).map((p) => p.corpo!);
}

Future<_ApiFalsa> _abrir(WidgetTester tester, {Map<String, Object?>? loja, String tela = 'Produtos'}) async {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _ApiFalsa(loja: loja);
  await tester.pumpWidget(GerentAllApp(
    api: ApiCliente(cliente: api.cliente, baseUrl: 'https://api.teste'),
    relogioAoVivo: false,
    sessaoInicial: sessaoAdmin,
  ));
  await tester.pumpAndSettle();
  if (tela == 'Configurações') {
    await tester.tap(find.byKey(const Key('menuUsuario')));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text(tela).first);
  await tester.pumpAndSettle();
  return api;
}

const _lojaSimples = {'nome': 'Mercadinho', 'regime': 'SimplesNacional'};

void main() {
  group('modelo', () {
    test('lê e manda os dados fiscais do produto', () {
      final p = Produto.fromJson(_completo);
      expect(p.fiscal.ncm, '22021000');
      expect(p.fiscal.icms, TributacaoIcms.substituicaoTributaria);
      expect(p.fiscal.pisCofins, TributacaoPisCofins.monofasico);
      expect(p.fiscal.situacaoIcms, 'CSOSN 500');
      expect(p.fiscal.pendencias, isEmpty);
      expect(p.fiscal.toJson(), {
        'ncm': '22021000',
        'cest': '0300700',
        'origem': 'Nacional',
        'icms': 'SubstituicaoTributaria',
        'aliquotaIcms': null,
        'pisCofins': 'Monofasico',
      });

      // API antiga, sem o campo fiscal: o produto abre do mesmo jeito.
      expect(Produto.fromJson({..._completo}..remove('fiscal')).fiscal.ncm, isNull);
    });

    test('códigos da NFC-e iguais aos da API', () {
      expect(codigosDaNfce(TributacaoIcms.tributado, TributacaoPisCofins.normal, RegimeTributario.simplesNacional),
          (cfop: '5102', icms: 'CSOSN 102', pisCofins: '49'));
      expect(codigosDaNfce(TributacaoIcms.substituicaoTributaria, TributacaoPisCofins.normal, RegimeTributario.lucroReal),
          (cfop: '5405', icms: 'CST 60', pisCofins: '01'));
      expect(codigosDaNfce(TributacaoIcms.isento, TributacaoPisCofins.aliquotaZero, RegimeTributario.mei),
          (cfop: '5102', icms: 'CSOSN 400', pisCofins: '06'));
      expect(codigosDaNfce(TributacaoIcms.tributado, TributacaoPisCofins.normal, null), isNull);
    });

    test('NCM e CEST com pontos', () {
      expect(ncmFormatado('10063021'), '1006.30.21');
      expect(cestFormatado('0300700'), '03.007.00');
    });

    test('loja guarda o aviso de validade e não manda o CSC vazio', () {
      final loja = Loja.fromJson({'nome': 'M', 'diasAlertaValidade': 10, 'cscConfigurado': true, 'serieNfce': 2});
      expect(loja.diasAlertaValidade, 10);
      expect(loja.cscConfigurado, isTrue);
      expect(loja.toJson()['diasAlertaValidade'], 10);
      expect(loja.toJson()['csc'], isNull);
      expect(loja.toJson()['serieNfce'], 2);
    });
  });

  testWidgets('lista avisa os produtos sem dados fiscais e filtra só eles', (tester) async {
    await _abrir(tester, loja: _lojaSimples);

    expect(find.byKey(const Key('semFiscal-2')), findsOneWidget);
    expect(find.byKey(const Key('semFiscal-1')), findsNothing);
    expect(find.text('Sem dados fiscais (1)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pendenciaFiscal')));
    await tester.pumpAndSettle();
    expect(find.text('Pão francês'), findsOneWidget);
    expect(find.text('Refrigerante 2L'), findsNothing);
  });

  testWidgets('novo produto com ST: mostra CFOP e CSOSN e manda os dados fiscais', (tester) async {
    final api = await _abrir(tester, loja: _lojaSimples);
    await tester.tap(find.text('Novo produto'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('faltaFiscal')), findsOneWidget);   // sem NCM ainda
    await tester.enterText(find.byKey(const Key('nomeProduto')), 'Refrigerante 2L');
    await tester.enterText(find.byKey(const Key('venda')), '9,99');
    await tester.enterText(find.byKey(const Key('ncm')), '2202.10.00');

    await tester.ensureVisible(find.byKey(const Key('tributacaoIcms')));
    await tester.tap(find.byKey(const Key('tributacaoIcms')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Substituição tributária (ICMS já pago)').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('CFOP 5405 · CSOSN 500'), findsOneWidget);
    expect(find.textContaining('falta: CEST'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('cest')), '03.007.00');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('faltaFiscal')), findsNothing);
    // Loja do Simples: não pede alíquota de ICMS.
    expect(find.byKey(const Key('aliquotaIcms')), findsNothing);

    await tester.tap(find.byKey(const Key('salvarProduto')));
    await tester.pumpAndSettle();

    final fiscal = api.corpos('POST', '/api/produtos').single['fiscal'] as Map<String, dynamic>;
    expect(fiscal['ncm'], '2202.10.00');
    expect(fiscal['cest'], '03.007.00');
    expect(fiscal['icms'], 'SubstituicaoTributaria');
  });

  testWidgets('loja fora do Simples pede a alíquota de ICMS', (tester) async {
    final api = await _abrir(tester, loja: {'nome': 'Mercadinho', 'regime': 'LucroPresumido'});
    await tester.tap(find.text('Novo produto'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('aliquotaIcms')), findsOneWidget);
    expect(find.textContaining('CFOP 5102 · CST 00 · PIS/Cofins 01'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('nomeProduto')), 'Arroz 5kg');
    await tester.enterText(find.byKey(const Key('venda')), '27,90');
    await tester.enterText(find.byKey(const Key('ncm')), '10063021');
    await tester.enterText(find.byKey(const Key('aliquotaIcms')), '18');
    await tester.tap(find.byKey(const Key('salvarProduto')));
    await tester.pumpAndSettle();

    expect((api.corpos('POST', '/api/produtos').single['fiscal'] as Map)['aliquotaIcms'], 18);
  });

  testWidgets('sem o regime da loja, o formulário explica onde informar', (tester) async {
    await _abrir(tester);
    await tester.tap(find.text('Novo produto'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Informe o regime da loja'), findsOneWidget);
  });

  testWidgets('dados da loja: IE, endereço, NFC-e e CSC escondido', (tester) async {
    final api = await _abrir(tester, tela: 'Configurações', loja: {
      'nome': 'Mercadinho',
      'regime': 'SimplesNacional',
      'diasAlertaValidade': 10,
      'cscId': '000001',
      'cscConfigurado': true,
      'pendenciasNfce': ['Falta a inscrição estadual.', 'Falta o CNPJ.'],
    });

    expect(find.text('Faltam 2 dados'), findsOneWidget);
    expect(find.byKey(const Key('pendenciasNfce')), findsOneWidget);

    await tester.tap(find.byKey(const Key('editarLoja')));
    await tester.pumpAndSettle();
    expect(find.text('Já guardado. Deixe vazio para manter.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('ieLoja')), '062.307.904.0081');
    await tester.enterText(find.byKey(const Key('cepLoja')), '30130-010');
    await tester.enterText(find.byKey(const Key('logradouroLoja')), 'Rua da Bahia');
    await tester.enterText(find.byKey(const Key('numeroLoja')), '100');
    await tester.enterText(find.byKey(const Key('bairroLoja')), 'Centro');
    await tester.tap(find.byKey(const Key('salvarLoja')));
    await tester.pumpAndSettle();

    final salvo = api.corpos('PUT', '/api/loja').single;
    expect(salvo['inscricaoEstadual'], '062.307.904.0081');
    expect(salvo['cep'], '30130-010');
    expect(salvo['bairro'], 'Centro');
    expect(salvo['cscId'], '000001');
    expect(salvo['csc'], isNull);                 // vazio: mantém o guardado
    expect(salvo['diasAlertaValidade'], 10);      // não volta para 7 ao salvar
    expect(salvo['ambienteNfce'], 'Homologacao');
    expect(find.textContaining('Pronta'), findsOneWidget);
  });

  testWidgets('CSC novo vai escondido e a série errada não sai do app', (tester) async {
    final api = await _abrir(tester, tela: 'Configurações', loja: {'nome': 'Mercadinho'});
    await tester.tap(find.byKey(const Key('editarLoja')));
    await tester.pumpAndSettle();

    final csc = tester.widget<TextField>(find.byKey(const Key('cscLoja')));
    expect(csc.obscureText, isTrue);

    await tester.enterText(find.byKey(const Key('serieNfce')), 'um');
    await tester.tap(find.byKey(const Key('salvarLoja')));
    await tester.pumpAndSettle();
    expect(find.textContaining('série da NFC-e é um número'), findsOneWidget);
    expect(api.corpos('PUT', '/api/loja'), isEmpty);

    await tester.enterText(find.byKey(const Key('serieNfce')), '1');
    await tester.enterText(find.byKey(const Key('cscIdLoja')), '000001');
    await tester.enterText(find.byKey(const Key('cscLoja')), 'ABCDEF1234567890ABCDEF');
    await tester.tap(find.byKey(const Key('salvarLoja')));
    await tester.pumpAndSettle();
    expect(api.corpos('PUT', '/api/loja').single['csc'], 'ABCDEF1234567890ABCDEF');
  });
}
