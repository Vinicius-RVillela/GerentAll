import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/aparencia.dart';
import 'package:gerentall_app/modelos/cupom.dart';
import 'package:gerentall_app/modelos/sessao.dart';
import 'package:gerentall_app/servidores.dart';
import 'package:gerentall_app/tema.dart';
import 'package:gerentall_app/telas/nfce_tela.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

const _explicacao = 'A transmissão da NFC-e para a SEFAZ ainda não está disponível nesta versão. '
    'A nota fica na fila e a venda vale só como comprovante, sem valor fiscal.';

Map<String, Object?> _situacao({
  List<String> pendenciasDaLoja = const [],
  int produtosSemNcm = 0,
  bool certificado = false,
  bool transmissor = false,
}) =>
    {
      'ambiente': 'Homologacao',
      'serie': 1,
      'cscConfigurado': pendenciasDaLoja.isEmpty,
      'pendenciasDaLoja': pendenciasDaLoja,
      'produtosSemNcm': produtosSemNcm,
      'certificado': {'configurado': certificado, 'validoAte': certificado ? '2027-12-20T00:00:00Z' : null, 'problema': null},
      'transmissor': {
        'nome': transmissor ? 'SEFAZ de teste' : 'Não configurado',
        'configurado': transmissor,
        'motivo': transmissor ? null : _explicacao,
      },
      'prontaParaEmitir': transmissor && certificado && pendenciasDaLoja.isEmpty,
      'documentos': {'pendentes': 2, 'autorizadas': 0, 'rejeitadas': 1, 'canceladas': 0, 'emContingencia': 0},
    };

Map<String, Object?> _nota(String id, int venda, {String situacao = 'Pendente', String? cpf, int? numero, String? mensagem}) => {
      'id': id,
      'numeroDaVenda': venda,
      'situacao': situacao,
      'ambiente': numero == null ? null : 'Homologacao',
      'serie': numero == null ? null : 1,
      'numero': numero,
      'chave': null,
      'protocolo': null,
      'mensagem': mensagem,
      'cpf': cpf,
      'tentativas': 0,
      'criadoEm': '2026-12-19T15:00:00Z',
      'autorizadoEm': null,
    };

Map<String, Object?> _pagina(List<Map<String, Object?>> itens) =>
    {'pagina': 1, 'tamanho': 30, 'total': itens.length, 'itens': itens};

typedef _Pedido = ({String metodo, Uri url});

class _Api {
  _Api(this.resposta);

  final http.Response? Function(String metodo, Uri url) resposta;
  final pedidos = <_Pedido>[];

  late final api = ApiCliente(
    cliente: MockClient((req) async {
      pedidos.add((metodo: req.method, url: req.url));
      return resposta(req.method, req.url) ?? _json({'detail': 'sem rota de teste'}, status: 404);
    }),
  )..sessao = sessaoAdmin;

  Iterable<_Pedido> de(String metodo, String caminho) => pedidos.where((p) => p.metodo == metodo && p.url.path == caminho);
}

Future<void> _montar(WidgetTester tester, Widget tela) async {
  tester.view.physicalSize = const Size(1500, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Aparencia(
      controller: AparenciaController(),
      child: MaterialApp(theme: temaEscuro(), home: Scaffold(body: tela)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _toque(WidgetTester tester, Key chave) async {
  await tester.ensureVisible(find.byKey(chave));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(chave));
  await tester.pumpAndSettle();
}

void main() {
  group('Tela da NFC-e', () {
    testWidgets('diz que a transmissão não existe, mostra o que falta e a fila com o CPF mascarado', (tester) async {
      final f = _Api((m, u) => switch ((m, u.path)) {
            ('GET', '/api/nfce/situacao') => _json(_situacao(pendenciasDaLoja: ['Falta o CNPJ.', 'Falta a inscrição estadual.'], produtosSemNcm: 3)),
            ('GET', '/api/nfce/documentos') => _json(_pagina([
                _nota('n2', 12, cpf: '***.982.247-**'),
                _nota('n1', 11, situacao: 'Rejeitada', numero: 4, mensagem: 'Rejeição 999.'),
              ])),
            _ => null,
          });
      await _montar(tester, NfceTela(api: f.api));

      expect(find.descendant(of: find.byKey(const Key('faixaDaNfce')), matching: find.text(_explicacao)), findsOneWidget);
      expect(find.text('Falta o CNPJ. Falta a inscrição estadual.'), findsOneWidget);
      expect(find.text('3 produto(s) ativo(s) sem NCM.'), findsOneWidget);
      expect(find.text('Não configurado no servidor.'), findsOneWidget);
      expect(find.text('Não disponível nesta versão.'), findsOneWidget);

      expect(find.byKey(const Key('nfce-n2')), findsOneWidget);
      expect(find.text('nº 12'), findsOneWidget);
      expect(find.text('***.982.247-**'), findsOneWidget);
      expect(find.text('1/4'), findsOneWidget);          // série/número da nota que já foi numerada
      expect(find.text('Rejeição 999.'), findsOneWidget);
    });

    testWidgets('com tudo pronto a faixa deixa de avisar e o painel marca o que está certo', (tester) async {
      final f = _Api((m, u) => switch ((m, u.path)) {
            ('GET', '/api/nfce/situacao') => _json(_situacao(certificado: true, transmissor: true)),
            ('GET', '/api/nfce/documentos') => _json(_pagina([])),
            _ => null,
          });
      await _montar(tester, NfceTela(api: f.api));

      expect(find.textContaining('Tudo pronto para emitir'), findsOneWidget);
      expect(find.text('Completos.'), findsOneWidget);
      expect(find.text('Nenhum.'), findsOneWidget);
      expect(find.textContaining('Vale até'), findsOneWidget);
      expect(find.text('Nenhuma venda na fila. Com o módulo ligado, cada venda nova do caixa entra aqui.'), findsOneWidget);
    });

    testWidgets('o filtro pede só aquela situação à API', (tester) async {
      final f = _Api((m, u) => switch ((m, u.path)) {
            ('GET', '/api/nfce/situacao') => _json(_situacao()),
            ('GET', '/api/nfce/documentos') => _json(_pagina([_nota('n1', 11)])),
            _ => null,
          });
      await _montar(tester, NfceTela(api: f.api));
      expect(f.de('GET', '/api/nfce/documentos').single.url.queryParameters.containsKey('situacao'), isFalse);

      await tester.tap(find.byKey(const Key('filtroDaNfce')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rejeitada (1)').last);
      await tester.pumpAndSettle();

      expect(f.de('GET', '/api/nfce/documentos').last.url.queryParameters['situacao'], 'Rejeitada');
    });

    testWidgets('Emitir mostra o motivo da API num quadro e não finge que emitiu', (tester) async {
      final f = _Api((m, u) => switch ((m, u.path)) {
            ('GET', '/api/nfce/situacao') => _json(_situacao()),
            ('GET', '/api/nfce/documentos') => _json(_pagina([_nota('n1', 11)])),
            ('POST', '/api/nfce/documentos/n1/emitir') => _json({'detail': _explicacao}, status: 409),
            _ => null,
          });
      await _montar(tester, NfceTela(api: f.api));

      await _toque(tester, const Key('emitirNfce-n1'));

      expect(f.de('POST', '/api/nfce/documentos/n1/emitir'), hasLength(1));
      expect(find.byKey(const Key('erroDaEmissao')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('erroDaEmissao')), matching: find.text(_explicacao)), findsOneWidget);
      await tester.tap(find.text('Entendi'));
      await tester.pumpAndSettle();
      expect(find.text('Pendente'), findsWidgets);   // a nota segue pendente na fila
      expect(find.text('Autorizada'), findsNothing);
    });

    testWidgets('nota autorizada não tem botão Emitir e a prévia mostra os códigos e o que falta', (tester) async {
      final f = _Api((m, u) => switch ((m, u.path)) {
            ('GET', '/api/nfce/situacao') => _json(_situacao()),
            ('GET', '/api/nfce/documentos') => _json(_pagina([_nota('n1', 11, situacao: 'Autorizada', numero: 1), _nota('n2', 12)])),
            ('GET', '/api/nfce/vendas/12/previa') => _json({
                'numeroDaVenda': 12,
                'finalizadaEm': '2026-12-19T15:00:00Z',
                'total': 14.98,
                'itens': [
                  {
                    'produtoId': 'p1', 'produtoCodigo': 1, 'nome': 'Leite', 'ncm': '04012010', 'cest': null, 'cfop': '5102',
                    'situacaoIcms': '102', 'situacaoPisCofins': '49', 'quantidade': 2.0, 'unidade': 'UN',
                    'valorUnitario': 5.99, 'desconto': 0.0, 'valor': 11.98, 'pendencias': <String>[],
                  },
                  {
                    'produtoId': 'p2', 'produtoCodigo': 2, 'nome': 'Sabonete', 'ncm': null, 'cest': null, 'cfop': '5102',
                    'situacaoIcms': '102', 'situacaoPisCofins': '49', 'quantidade': 1.0, 'unidade': 'UN',
                    'valorUnitario': 3.0, 'desconto': 0.0, 'valor': 3.0, 'pendencias': ['Falta o NCM.'],
                  },
                ],
                'pendencias': ['Sabonete: Falta o NCM.'],
                'completa': false,
                'documento': _nota('n2', 12),
              }),
            _ => null,
          });
      await _montar(tester, NfceTela(api: f.api));

      expect(find.byKey(const Key('emitirNfce-n1')), findsNothing);
      expect(find.byKey(const Key('emitirNfce-n2')), findsOneWidget);

      await _toque(tester, const Key('previaNfce-n2'));

      expect(find.byKey(const Key('previaDaNfce')), findsOneWidget);
      expect(find.textContaining('NCM 04012010 · CFOP 5102 · ICMS 102 · PIS/COFINS 49'), findsOneWidget);
      expect(find.text('• Sabonete: Falta o NCM.'), findsOneWidget);
      expect(find.byKey(const Key('previaCompleta')), findsNothing);
    });
  });

  group('Menu', () {
    Future<_Api> abrirShell(WidgetTester tester, {required bool nfceLigada, String perfil = 'Admin'}) async {
      // Alto, para o menu inteiro caber (a lista só desenha o que está na tela).
      tester.view.physicalSize = const Size(1600, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final sessao = Sessao(token: 't', nome: 'Villela', perfil: perfil, expiraEm: DateTime.utc(2030));
      final f = _Api((m, u) => switch ((m, u.path)) {
            ('GET', '/api/modulos') => _json({
                'ramo': 'Mercado',
                'nomeDoRamo': 'Mercado',
                'modulos': [
                  {'codigo': 'Fiado', 'nome': 'Fiado', 'descricao': '', 'ativo': true, 'ligadoNoRamo': true, 'impedimento': null},
                  {'codigo': 'Nfce', 'nome': 'NFC-e', 'descricao': '', 'ativo': nfceLigada, 'ligadoNoRamo': false, 'impedimento': null},
                ],
              }),
            ('GET', '/api/nfce/situacao') => _json(_situacao()),
            ('GET', '/api/nfce/documentos') => _json(_pagina([])),
            _ => null,
          });
      f.api.sessao = sessao;
      await tester.pumpWidget(
        Aparencia(
          controller: AparenciaController(),
          child: MaterialApp(
            theme: temaEscuro(),
            home: ShellPrincipal(api: f.api, sessao: sessao, servidor: PreferenciasDeServidor(), aoSair: () {}, relogioAoVivo: false),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return f;
    }

    testWidgets('com o módulo desligado a NFC-e não aparece no menu', (tester) async {
      await abrirShell(tester, nfceLigada: false);

      expect(find.text('Contingência'), findsOneWidget);   // o menu inteiro está na tela
      expect(find.text('NFC-e'), findsNothing);
    });

    testWidgets('com o módulo ligado a NFC-e aparece no menu e abre a fila', (tester) async {
      await abrirShell(tester, nfceLigada: true);

      expect(find.text('NFC-e'), findsOneWidget);
      await tester.tap(find.text('NFC-e'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('faixaDaNfce')), findsOneWidget);
    });

    testWidgets('o operador não vê a NFC-e nem pede a lista de módulos', (tester) async {
      final f = await abrirShell(tester, nfceLigada: true, perfil: 'Operador');

      expect(find.text('NFC-e'), findsNothing);
      expect(f.de('GET', '/api/modulos'), isEmpty);
    });
  });

  group('Cupom', () {
    const base = {
      'numero': 7, 'finalizadaEm': '2026-12-19T15:00:00', 'operador': 'Ana Souza', 'cliente': null,
      'loja': 'Mercadinho Bom Preço', 'cnpj': '12.345.678/0001-95',
      'itens': [
        {'nome': 'Café 500g', 'quantidade': 2.0, 'unidade': 'UN', 'preco': 20.0, 'bruto': 40.0, 'desconto': 0.0},
      ],
      'subtotal': 40.0, 'desconto': 0.0, 'total': 40.0,
      'pagamentos': [{'forma': 'Dinheiro', 'valor': 40.0}], 'troco': 0.0,
    };

    test('sem NFC-e o cupom é o mesmo de sempre', () {
      final t = CupomDaVenda.fromJson(base).texto();
      expect(t, contains('CUPOM NAO FISCAL'));
      expect(t, contains('Sem valor fiscal'));
      expect(t, isNot(contains('NFC-e')));
    });

    test('com a nota pendente o cupom segue sem valor fiscal e avisa em duas linhas que cabem', () {
      final t = CupomDaVenda.fromJson({
        ...base,
        'nfce': {'situacao': 'Pendente', 'texto': 'NFC-e pendente: esta venda ainda não tem nota autorizada', 'protocolo': null},
      }).texto();

      expect(t, contains('CUPOM NAO FISCAL'));
      expect(t, contains('Sem valor fiscal'));
      expect(t, contains('NFC-e pendente: esta venda ainda nao tem'));
      expect(t, contains('nota autorizada'));
      expect(t, isNot(contains('Protocolo')));
      expect(t.split('\n').where((l) => l.isNotEmpty).every((l) => l.length <= CupomDaVenda.largura), isTrue);
    });
  });
}
