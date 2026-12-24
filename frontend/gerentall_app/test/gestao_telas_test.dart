import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/aparencia.dart';
import 'package:gerentall_app/modelos/produto.dart';
import 'package:gerentall_app/tema.dart';
import 'package:gerentall_app/telas/auditoria_tela.dart';
import 'package:gerentall_app/telas/contingencia_tela.dart';
import 'package:gerentall_app/telas/modulos_tela.dart';
import 'package:gerentall_app/telas/relatorios_gestao.dart';
import 'package:gerentall_app/telas/terminais_tela.dart';
import 'package:gerentall_app/telas/unidades_tela.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

typedef _Pedido = ({String metodo, Uri url, Object? corpo});

class _Api {
  _Api(this.resposta);

  /// Devolve a resposta de cada rota (ou 404 quando a rota não é da conversa).
  final http.Response? Function(String metodo, Uri url, Object? corpo) resposta;
  final pedidos = <_Pedido>[];

  late final api = ApiCliente(
    cliente: MockClient((req) async {
      final corpo = req.body.isEmpty ? null : jsonDecode(req.body);
      pedidos.add((metodo: req.method, url: req.url, corpo: corpo));
      return resposta(req.method, req.url, corpo) ?? _json({'detail': 'sem rota de teste'}, status: 404);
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

// ------------------------------------------------------------------ ramo e módulos

Map<String, Object?> _modulo(String codigo, String nome, {bool ativo = true, bool padrao = true, String? impedimento}) => {
      'codigo': codigo, 'nome': nome, 'descricao': 'Descrição de $nome.', 'ativo': ativo, 'ligadoNoRamo': padrao,
      'impedimento': impedimento,
    };

Map<String, Object?> _modulos({String ramo = 'Mercado'}) => {
      'ramo': ramo,
      'nomeDoRamo': ramo,
      'modulos': [
        _modulo('Pdv', 'Frente de caixa', impedimento: 'Há um caixa aberto.'),
        _modulo('Servicos', 'Serviços', ativo: false, padrao: false),
        _modulo('Fiado', 'Fiado'),
      ],
    };

void main() {
  group('Ramo e módulos', () {
    testWidgets('módulo com impedimento fica travado e mostra o motivo; ligar manda o código', (tester) async {
      final f = _Api((m, u, c) => switch ((m, u.path)) {
            ('GET', '/api/modulos') => _json(_modulos()),
            ('PUT', '/api/modulos') => _json(_modulos()..['modulos'] = [
                  _modulo('Pdv', 'Frente de caixa', impedimento: 'Há um caixa aberto.'),
                  _modulo('Servicos', 'Serviços', padrao: false),
                  _modulo('Fiado', 'Fiado'),
                ]),
            _ => null,
          });
      await _montar(tester, ModulosTela(api: f.api));

      expect(find.byKey(const Key('impedimento-Pdv')), findsOneWidget);
      expect(find.text('Há um caixa aberto.'), findsOneWidget);
      expect(tester.widget<Switch>(find.byKey(const Key('ligar-Pdv'))).onChanged, isNull);

      await _toque(tester, const Key('ligar-Servicos'));
      expect(f.de('PUT', '/api/modulos').single.corpo, {
        'modulos': [{'codigo': 'Servicos', 'ativo': true}],
      });
      expect(tester.widget<Switch>(find.byKey(const Key('ligar-Servicos'))).value, isTrue);
    });

    testWidgets('trocar o ramo mostra o que muda antes e deixa só trocar ou aplicar os padrões', (tester) async {
      final f = _Api((m, u, c) => switch ((m, u.path)) {
            ('GET', '/api/modulos') => _json(_modulos()),
            ('GET', '/api/modulos/ramo/Servicos/previa') => _json({
                'ramo': 'Servicos', 'nomeDoRamo': 'Serviços',
                'ligar': [_modulo('Servicos', 'Serviços', ativo: false)],
                'desligar': [_modulo('Fiado', 'Fiado')],
              }),
            ('PUT', '/api/modulos/ramo') => _json(_modulos(ramo: 'Servicos')),
            _ => null,
          });
      await _montar(tester, ModulosTela(api: f.api));

      await tester.tap(find.byKey(const Key('ramoDoNegocio')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Serviços').last);
      await tester.pumpAndSettle();

      // A prévia aparece antes de qualquer mudança.
      expect(f.de('PUT', '/api/modulos/ramo'), isEmpty);
      expect(find.text('Passam a ficar ligados'), findsOneWidget);
      expect(find.text('Passam a ficar desligados'), findsOneWidget);

      await tester.tap(find.byKey(const Key('soTrocarRamo')));
      await tester.pumpAndSettle();
      expect(f.de('PUT', '/api/modulos/ramo').single.corpo, {'ramo': 'Servicos', 'aplicarPadroes': false});
    });
  });

  // ---------------------------------------------------------------- unidades

  Map<String, Object?> unidade(int id, String sigla, String nome, {int casas = 0, bool ativa = true, int usos = 0}) => {
        'id': id, 'sigla': sigla, 'nome': nome, 'casasDecimais': casas, 'ativa': ativa, 'doSistema': id < 50,
        'produtosUsando': usos,
      };

  group('Unidades', () {
    testWidgets('as do sistema não têm ações; criar manda sigla em maiúscula e mostra o erro da API', (tester) async {
      var recusar = true;
      final f = _Api((m, u, c) => switch ((m, u.path)) {
            ('GET', '/api/unidades') => _json([unidade(1, 'UN', 'Unidade'), unidade(50, 'ROLO', 'Rolo', usos: 2)]),
            ('POST', '/api/unidades') =>
              recusar ? _json({'detail': 'Já existe a unidade ROLO.'}, status: 409) : _json(unidade(51, 'SACO', 'Saco')),
            _ => null,
          });
      await _montar(tester, UnidadesTela(api: f.api));

      expect(find.byKey(const Key('editarUnidade-UN')), findsNothing);
      expect(find.byKey(const Key('editarUnidade-ROLO')), findsOneWidget);
      // Em uso: não pode apagar.
      expect(find.byKey(const Key('apagarUnidade-ROLO')), findsNothing);

      await _toque(tester, const Key('novaUnidade'));
      await tester.enterText(find.byKey(const Key('siglaDaUnidade')), 'rolo');
      await tester.enterText(find.byKey(const Key('nomeDaUnidade')), 'Rolo');
      await _toque(tester, const Key('salvarUnidade'));
      expect(find.text('Já existe a unidade ROLO.'), findsOneWidget);
      expect(f.de('POST', '/api/unidades').single.corpo, {'sigla': 'ROLO', 'nome': 'Rolo', 'casasDecimais': 0});

      recusar = false;
      await tester.enterText(find.byKey(const Key('siglaDaUnidade')), 'saco');
      await _toque(tester, const Key('salvarUnidade'));
      expect(find.byKey(const Key('salvarUnidade')), findsNothing);
    });
  });

  // ---------------------------------------------------------------- terminais

  group('Terminais', () {
    testWidgets('o código aparece na resposta e o revogar pede confirmação', (tester) async {
      final f = _Api((m, u, c) => switch ((m, u.path)) {
            ('GET', '/api/terminais') => _json([
                {'id': 't1', 'nome': 'Caixa 1', 'caixaId': 1, 'situacao': 'Ativo', 'criadoEm': '2026-12-10T12:00:00Z',
                 'codigoExpiraEm': null, 'pareadoEm': '2026-12-10T12:05:00Z', 'revogadoEm': null},
                {'id': 't2', 'nome': 'Caixa velho', 'caixaId': 2, 'situacao': 'Revogado', 'criadoEm': '2026-11-10T12:00:00Z',
                 'codigoExpiraEm': null, 'pareadoEm': '2026-11-10T12:05:00Z', 'revogadoEm': '2026-12-01T12:00:00Z'},
              ]),
            ('POST', '/api/terminais/codigos') => _json({
                'terminalId': 't3', 'nome': 'Caixa 3', 'codigo': '482913', 'expiraEm': '2026-12-17T15:10:00Z'}),
            ('DELETE', '/api/terminais/t1') => http.Response('', 204),
            _ => null,
          });
      await _montar(tester, TerminaisTela(api: f.api));

      expect(find.byKey(const Key('revogarTerminal-t1')), findsOneWidget);
      expect(find.byKey(const Key('revogarTerminal-t2')), findsNothing); // já revogado
      // O revogado fica escondido até pedir para ver.
      expect(find.byKey(const Key('terminal-t2')), findsNothing);
      await _toque(tester, const Key('verRevogados'));
      expect(find.byKey(const Key('terminal-t2')), findsOneWidget);

      await _toque(tester, const Key('novoTerminal'));
      await tester.enterText(find.byKey(const Key('nomeDoTerminal')), 'Caixa 3');
      await _toque(tester, const Key('gerarCodigo'));
      expect(find.text('482913'), findsOneWidget);
      expect(f.de('POST', '/api/terminais/codigos').single.corpo, {'nome': 'Caixa 3'});
      await _toque(tester, const Key('fecharCodigo'));

      await _toque(tester, const Key('revogarTerminal-t1'));
      expect(f.de('DELETE', '/api/terminais/t1'), isEmpty); // ainda não: espera a confirmação
      await _toque(tester, const Key('confirmarAcao'));
      expect(f.de('DELETE', '/api/terminais/t1'), hasLength(1));
    });

    testWidgets('com mais de um caixa, o computador novo nasce no caixa escolhido', (tester) async {
      final caixas = [
        {'id': 1, 'nome': 'Caixa 1', 'ativo': true, 'aberto': false, 'terminais': 1},
        {'id': 2, 'nome': 'Balcão', 'ativo': true, 'aberto': false, 'terminais': 0},
        {'id': 3, 'nome': 'Antigo', 'ativo': false, 'aberto': false, 'terminais': 0},
      ];
      final f = _Api((m, u, c) => switch ((m, u.path)) {
            ('GET', '/api/terminais') => _json([
                {'id': 't1', 'nome': 'PC da frente', 'caixaId': 1, 'caixa': 'Caixa 1', 'situacao': 'Ativo',
                 'criadoEm': '2026-12-10T12:00:00Z', 'codigoExpiraEm': null, 'pareadoEm': '2026-12-10T12:05:00Z', 'revogadoEm': null},
              ]),
            ('GET', '/api/caixas') => _json(caixas),
            ('POST', '/api/terminais/codigos') => _json({
                'terminalId': 't3', 'nome': 'PC do balcão', 'codigo': '482913', 'expiraEm': '2026-12-17T15:10:00Z'}),
            _ => null,
          });
      await _montar(tester, TerminaisTela(api: f.api));
      expect(find.text('Caixa 1'), findsOneWidget); // a coluna mostra o nome do caixa, não o número

      await _toque(tester, const Key('novoTerminal'));
      await tester.enterText(find.byKey(const Key('nomeDoTerminal')), 'PC do balcão');
      await tester.tap(find.byKey(const Key('caixaDoTerminal')));
      await tester.pumpAndSettle();
      expect(find.text('Antigo'), findsNothing); // caixa desativado não é opção
      await tester.tap(find.text('Balcão').last);
      await tester.pumpAndSettle();
      await _toque(tester, const Key('gerarCodigo'));

      expect(f.de('POST', '/api/terminais/codigos').single.corpo, {'nome': 'PC do balcão', 'caixaId': 2});
    });

    testWidgets('com um caixa só não pergunta qual', (tester) async {
      final f = _Api((m, u, c) => switch ((m, u.path)) {
            ('GET', '/api/terminais') => _json([]),
            ('GET', '/api/caixas') => _json([
                {'id': 1, 'nome': 'Caixa 1', 'ativo': true, 'aberto': false, 'terminais': 0}]),
            _ => null,
          });
      await _montar(tester, TerminaisTela(api: f.api));

      await _toque(tester, const Key('novoTerminal'));
      expect(find.byKey(const Key('caixaDoTerminal')), findsNothing);
    });

    testWidgets('a janela de caixas cria, renomeia e desativa', (tester) async {
      var caixas = <Map<String, Object?>>[
        {'id': 1, 'nome': 'Caixa 1', 'ativo': true, 'aberto': true, 'terminais': 1},
      ];
      final f = _Api((m, u, c) {
        switch ((m, u.path)) {
          case ('GET', '/api/terminais'):
            return _json([]);
          case ('GET', '/api/caixas'):
            return _json(caixas);
          case ('POST', '/api/caixas'):
            final nome = (c as Map)['nome'];
            caixas = [...caixas, {'id': 2, 'nome': nome, 'ativo': true, 'aberto': false, 'terminais': 0}];
            return _json(caixas.last, status: 201);
          case ('PUT', '/api/caixas/2'):
            caixas = [caixas.first, {...caixas.last, 'nome': (c as Map)['nome']}];
            return _json(caixas.last);
          case ('POST', '/api/caixas/2/desativar'):
            caixas = [caixas.first, {...caixas.last, 'ativo': false}];
            return _json(caixas.last);
        }
        return null;
      });
      await _montar(tester, TerminaisTela(api: f.api));

      await _toque(tester, const Key('gerenciarCaixas'));
      expect(find.textContaining('Aberto agora'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('nomeDoNovoCaixa')), 'Balcão');
      await _toque(tester, const Key('criarCaixa'));
      expect(f.de('POST', '/api/caixas').single.corpo, {'nome': 'Balcão'});
      expect(find.byKey(const Key('caixa-2')), findsOneWidget);

      await _toque(tester, const Key('renomearCaixa-2'));
      await tester.enterText(find.byKey(const Key('novoNomeDoCaixa')), 'Caixa 2');
      await _toque(tester, const Key('salvarNomeDoCaixa'));
      expect(f.de('PUT', '/api/caixas/2').single.corpo, {'nome': 'Caixa 2'});
      expect(find.text('Caixa 2'), findsOneWidget);

      await _toque(tester, const Key('alternarCaixa-2'));
      expect(f.de('POST', '/api/caixas/2/desativar'), hasLength(1));
      expect(find.textContaining('Desativado'), findsOneWidget);
    });

    testWidgets('a janela de caixas mostra o motivo da recusa e nome vazio nem sai', (tester) async {
      final f = _Api((m, u, c) => switch ((m, u.path)) {
            ('GET', '/api/terminais') => _json([]),
            ('GET', '/api/caixas') => _json([
                {'id': 1, 'nome': 'Caixa 1', 'ativo': true, 'aberto': true, 'terminais': 1}]),
            ('POST', '/api/caixas/1/desativar') =>
              _json({'detail': 'Feche o caixa antes de desativar.'}, status: 409),
            _ => null,
          });
      await _montar(tester, TerminaisTela(api: f.api));
      await _toque(tester, const Key('gerenciarCaixas'));

      await _toque(tester, const Key('criarCaixa'));
      expect(find.textContaining('Dê um nome ao caixa'), findsOneWidget);
      expect(f.de('POST', '/api/caixas'), isEmpty);

      await _toque(tester, const Key('alternarCaixa-1'));
      expect(find.text('Feche o caixa antes de desativar.'), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------- auditoria

  Map<String, Object?> linha(int id, String descricao) => {
        'id': id, 'quando': '2026-12-10T12:00:00Z', 'usuarioId': 'u1', 'usuario': 'Villela', 'origem': 'API',
        'grupo': 'CAIXA', 'acao': 'ABRIR', 'descricao': descricao, 'entidade': 'sessao_caixa', 'entidadeId': 's1',
        'referente': null, 'antes': null, 'depois': '{"valor":100}', 'ip': '10.0.0.5',
      };

  group('Auditoria', () {
    testWidgets('filtra por grupo, passa de página e mostra o detalhe', (tester) async {
      final f = _Api((m, u, c) {
        if (m == 'GET' && u.path == '/api/usuarios') return _json([]);
        if (m == 'GET' && u.path == '/api/auditoria') {
          final pagina = int.parse(u.queryParameters['pagina'] ?? '1');
          return _json({'pagina': pagina, 'tamanho': 50, 'total': 120,
              'itens': [linha(pagina == 1 ? 10 : 5, pagina == 1 ? 'Abriu o caixa 1' : 'Registrou sangria')]});
        }
        return null;
      });
      await _montar(tester, AuditoriaTela(api: f.api));

      expect(find.text('Abriu o caixa 1'), findsOneWidget);
      expect(find.text('120 registro(s) · página 1 de 3'), findsOneWidget);

      await _toque(tester, const Key('proximaPagina'));
      expect(f.pedidos.last.url.queryParameters['pagina'], '2');
      expect(find.text('Registrou sangria'), findsOneWidget);

      await tester.tap(find.byKey(const Key('grupoDaAuditoria')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descontos').last);
      await tester.pumpAndSettle();
      // Nova busca volta para a primeira página.
      expect(f.pedidos.last.url.queryParameters['grupo'], 'DESCONTOS');
      expect(f.pedidos.last.url.queryParameters['pagina'], '1');

      await _toque(tester, const Key('detalheAuditoria-10'));
      expect(find.text('{"valor":100}'), findsOneWidget);
      expect(find.text('10.0.0.5'), findsOneWidget);
    });

    testWidgets('conferir a cadeia: íntegra e quebrada', (tester) async {
      var integra = true;
      final f = _Api((m, u, c) {
        if (u.path == '/api/usuarios') return _json([]);
        if (u.path == '/api/auditoria') return _json({'pagina': 1, 'tamanho': 50, 'total': 0, 'itens': []});
        if (u.path == '/api/auditoria/conferencia') {
          return _json(integra
              ? {'em': '2026-12-17T15:00:00Z', 'conferidas': 340, 'integra': true, 'primeiraLinhaComProblema': null,
                 'quando': null, 'problema': null}
              : {'em': '2026-12-17T15:00:00Z', 'conferidas': 340, 'integra': false, 'primeiraLinhaComProblema': 212,
                 'quando': '2026-12-09T10:00:00Z', 'problema': 'O conteúdo não bate com o código.'});
        }
        return null;
      });
      await _montar(tester, AuditoriaTela(api: f.api));

      await _toque(tester, const Key('conferirAuditoria'));
      expect(find.byKey(const Key('cadeiaIntegra')), findsOneWidget);
      expect(find.textContaining('340 registro(s) conferidos'), findsOneWidget);

      integra = false;
      await _toque(tester, const Key('conferirAuditoria'));
      expect(find.byKey(const Key('cadeiaQuebrada')), findsOneWidget);
      expect(find.textContaining('registro 212'), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------- contingência

  Map<String, Object?> pendencia(int id, {String gravidade = 'CRITICA', bool resolvida = false}) => {
        'id': id, 'conferenciaId': 'c1', 'criadaEm': '2026-12-17T12:00:00Z', 'tipo': 'ESTOQUE', 'gravidade': gravidade,
        'vendaId': null, 'numero': 900001, 'chave': null, 'descricao': 'Faltou saldo de Leite 1L.', 'detalhes': null,
        'resolvidaEm': resolvida ? '2026-12-17T13:00:00Z' : null, 'resolvidaPor': resolvida ? 'Villela' : null,
        'observacao': null,
      };

  group('Contingência', () {
    testWidgets('na principal: confere o pacote depois de confirmar e resolve a pendência', (tester) async {
      final abertas = [pendencia(7)];
      final f = _Api((m, u, c) => switch ((m, u.path)) {
            ('GET', '/api/contingencia') => _json({'bancoProprio': false, 'ativa': false, 'iniciadaEm': null}),
            ('GET', '/api/contingencia/pendencias') => _json(abertas),
            ('POST', '/api/contingencia/conferir') => _json({
                'conferenciaId': 'c1', 'contingenciaId': 'k1', 'vendasNoPacote': 3, 'vendasImportadas': 2,
                'vendasJaExistiam': 1, 'vendasRecusadas': 0, 'sangriasImportadas': 1, 'suprimentosImportados': 0,
                'turnosFechados': 1, 'pendencias': 1, 'pendenciasCriticas': 1, 'backupAntes': 'antes-de-conferir.sql',
                'proximoNumeroDaContingencia': 900004}),
            ('POST', '/api/contingencia/pendencias/7/resolver') => http.Response('', 204),
            _ => null,
          });
      await _montar(
        tester,
        ContingenciaTela(api: f.api, escolherPacote: () async => jsonEncode({'contingenciaId': 'k1', 'vendas': []})),
      );

      expect(find.textContaining('API principal'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(find.byKey(const Key('salvarPacote'))).onPressed, isNull);
      expect(find.text('Faltou saldo de Leite 1L.'), findsOneWidget);

      await _toque(tester, const Key('conferirPacote'));
      expect(f.de('POST', '/api/contingencia/conferir'), isEmpty); // antes, a confirmação do backup
      await _toque(tester, const Key('confirmarAcao'));
      expect(f.de('POST', '/api/contingencia/conferir').single.corpo, {'contingenciaId': 'k1', 'vendas': []});
      expect(find.byKey(const Key('resultadoDaConferencia')), findsOneWidget);
      expect(find.text('antes-de-conferir.sql', findRichText: true), findsNothing);
      expect(find.textContaining('antes-de-conferir.sql'), findsOneWidget);

      await _toque(tester, const Key('resolverPendencia-7'));
      await tester.enterText(find.byKey(const Key('observacaoDaPendencia')), 'Estoque ajustado.');
      await _toque(tester, const Key('confirmarResolucao'));
      expect(f.de('POST', '/api/contingencia/pendencias/7/resolver').single.corpo, {'observacao': 'Estoque ajustado.'});
    });

    testWidgets('arquivo que não é JSON não vai para a API', (tester) async {
      final f = _Api((m, u, c) => switch ((m, u.path)) {
            ('GET', '/api/contingencia') => _json({'bancoProprio': false, 'ativa': false, 'iniciadaEm': null}),
            ('GET', '/api/contingencia/pendencias') => _json([]),
            _ => null,
          });
      await _montar(tester, ContingenciaTela(api: f.api, escolherPacote: () async => 'isto não é json'));
      await _toque(tester, const Key('conferirPacote'));
      expect(find.textContaining('não é um pacote'), findsOneWidget);
      expect(f.de('POST', '/api/contingencia/conferir'), isEmpty);
    });

    testWidgets('na reserva em contingência: salva o pacote e não deixa conferir', (tester) async {
      String? salvo;
      final f = _Api((m, u, c) => switch ((m, u.path)) {
            ('GET', '/api/contingencia') => _json({'bancoProprio': true, 'ativa': true, 'iniciadaEm': '2026-12-17T12:00:00Z'}),
            ('GET', '/api/contingencia/pendencias') => _json([]),
            ('GET', '/api/contingencia/exportacao') => _json({'contingenciaId': 'k1', 'vendas': []}),
            _ => null,
          });
      await _montar(
        tester,
        ContingenciaTela(api: f.api, salvarPacote: (nome, conteudo) async {
          salvo = conteudo;
          return '/tmp/$nome';
        }),
      );
      expect(find.textContaining('está em contingência desde'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('conferirPacote'))).onPressed, isNull);

      await _toque(tester, const Key('salvarPacote'));
      expect(jsonDecode(salvo!), {'contingenciaId': 'k1', 'vendas': []});
      expect(find.textContaining('Pacote salvo em'), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------- resultado, fluxo, operadores, fechamentos

  final hoje = DateTime(2026, 12, 17);

  Map<String, Object?> dia(String d, double entradas, double saidas, double saldo, {bool negativo = false, String? causa}) =>
      {'dia': d, 'entradas': entradas, 'saidas': saidas, 'saldo': saldo, 'negativo': negativo, 'causa': causa};

  group('Resultado do mês', () {
    testWidgets('monta a conta da receita ao resultado e avisa do custo do cadastro', (tester) async {
      final f = _Api((m, u, c) => u.path == '/api/relatorios/resultado'
          ? _json({
              'de': '2026-12-01', 'ate': '2026-12-17', 'vendas': 40, 'receitaBruta': 10000.0, 'descontosNosItens': 100.0,
              'descontosDoCliente': 50.0, 'descontosNaVenda': 50.0, 'descontos': 200.0, 'devolucoes': 100.0,
              'receitaLiquida': 9700.0, 'custoDasMercadorias': 6000.0, 'lucroBruto': 3700.0,
              'margemBrutaPercentual': 38.1,
              'despesas': [{'descricao': 'Aluguel', 'valor': 1500.0}], 'totalDeDespesas': 1500.0,
              'taxas': [{'forma': 'Credito', 'recebido': 2000.0, 'taxaPercentual': 3.0, 'taxa': 60.0}],
              'totalDeTaxas': 60.0, 'resultado': 2140.0, 'itensComCustoDoCadastro': 4,
              'avisos': ['Tem conta paga sem forma de pagamento.'],
            })
          : null);
      await _montar(tester, AbaResultado(api: f.api, hoje: hoje));

      expect(f.pedidos.single.url.queryParameters, {'de': '2026-12-01', 'ate': '2026-12-17'});
      expect(find.text('R\$ 2.140,00'), findsWidgets);
      expect(find.text('(−) Aluguel', findRichText: true), findsOneWidget);
      expect(find.textContaining('(−) Taxa de Credito', findRichText: true), findsOneWidget);
      expect(find.byKey(const Key('avisoCustoDoCadastro')), findsOneWidget);
      expect(find.text('Tem conta paga sem forma de pagamento.'), findsOneWidget);

      await tester.tap(find.text('Mês passado'));
      await tester.pumpAndSettle();
      expect(f.pedidos.last.url.queryParameters, {'de': '2026-11-01', 'ate': '2026-11-30'});
    });
  });

  group('Fluxo de caixa', () {
    testWidgets('manda o horizonte e o saldo; o dia negativo avisa e mostra a causa', (tester) async {
      final f = _Api((m, u, c) => u.path == '/api/relatorios/fluxo-de-caixa'
          ? _json({
              'realizado': {'de': '2026-12-01', 'ate': '2026-12-17', 'entradas': 5000.0, 'saidas': 3000.0, 'saldo': 2000.0,
                  'dias': [dia('2026-12-10', 5000.0, 3000.0, 2000.0)]},
              'projetado': {
                'de': '2026-12-18', 'ate': '2027-02-15', 'saldoInicial': 1000.0, 'entradas': 500.0, 'saidas': 2500.0,
                'saldoFinal': -1000.0,
                'atrasadas': [{'dia': '2026-12-05', 'tipo': 'ContaAtrasada', 'descricao': 'Energia', 'valor': -300.0}],
                'dias': [
                  dia('2026-12-18', 500.0, 1700.0, -200.0, negativo: true, causa: 'Fornecedor X'),
                  dia('2026-12-19', 0.0, 0.0, -200.0, negativo: true, causa: null),
                  dia('2026-12-20', 0.0, 0.0, 0.0),
                ],
                'lancamentos': [], 'primeiroDiaNegativo': '2026-12-18',
              },
            })
          : null);
      await _montar(tester, AbaFluxoDeCaixa(api: f.api, hoje: hoje));

      await tester.enterText(find.byKey(const Key('saldoDoFluxo')), '1.000,00');
      await tester.tap(find.text('90 dias'));
      await tester.pumpAndSettle();
      expect(f.pedidos.last.url.queryParameters, {'horizonte': '90', 'saldoInicial': '1000.0'});

      expect(find.byKey(const Key('avisoDiaNegativo')), findsOneWidget);
      expect(find.textContaining('a partir de 18/12/2026'), findsOneWidget);
      expect(find.text('Fornecedor X'), findsOneWidget);
      expect(find.text('Energia'), findsOneWidget);
      // O dia 20 não teve movimento e não está no vermelho: fica de fora.
      expect(find.byKey(const Key('diaFluxo-2026-12-20')), findsNothing);
      expect(find.byKey(const Key('diaFluxo-2026-12-19')), findsOneWidget);
    });
  });

  group('Operadores', () {
    testWidgets('mostra o operador, a falta e o turno acima da tolerância', (tester) async {
      final f = _Api((m, u, c) => u.path == '/api/relatorios/operadores'
          ? _json({
              'periodo': 'Dia', 'de': '2026-12-17', 'ate': '2026-12-17', 'tolerancia': 5.0,
              'operadores': [
                {
                  'operadorId': 'o1', 'operador': 'Ana', 'sessoes': 1, 'vendas': 12, 'total': 840.0, 'ticketMedio': 70.0,
                  'itensPorVenda': 3.5, 'porForma': [{'forma': 'Dinheiro', 'valor': 500.0}],
                  'descontosNosItens': 10.0, 'descontosDoCliente': 0.0, 'descontosNaVenda': 5.0,
                  'autorizacoes': [{'gerente': 'Bia', 'quantidade': 2, 'valor': 15.0}],
                  'sangrias': 1, 'totalSangrias': 200.0, 'suprimentos': 0, 'totalSuprimentos': 0.0, 'diferenca': -12.5,
                  'sessoesAcimaDaTolerancia': 1,
                  'turnos': [
                    {'id': 's1', 'caixa': 'Caixa 1', 'abertaEm': '2026-12-17T11:00:00Z', 'fechadaEm': '2026-12-17T20:00:00Z',
                     'esperado': 600.0, 'contado': 587.5, 'diferenca': -12.5, 'acimaDaTolerancia': true,
                     'justificativa': 'Troco errado'},
                  ],
                },
              ],
            })
          : null);
      await _montar(tester, AbaOperadores(api: f.api, hoje: hoje));

      expect(f.pedidos.single.url.queryParameters, {'periodo': 'Dia', 'data': '2026-12-17'});
      expect(find.text('Ana'), findsOneWidget);
      expect(find.text('1 turno(s) acima da tolerância'), findsOneWidget);
      expect(find.textContaining('Troco errado'), findsOneWidget);
      expect(find.textContaining('Bia (2'), findsOneWidget);

      await tester.tap(find.text('Mês'));
      await tester.pumpAndSettle();
      expect(f.pedidos.last.url.queryParameters['periodo'], 'Mes');
    });
  });

  group('Fechamentos', () {
    testWidgets('2ª via: sem fotografia não abre; íntegra imprime; adulterada grita', (tester) async {
      var integro = true;
      final impressos = <String>[];
      final f = _Api((m, u, c) {
        if (u.path == '/api/relatorios/fechamentos') {
          return _json([
            {'sessaoId': 's1', 'caixa': 'Caixa 1', 'operador': 'Ana', 'abertaEm': '2026-12-16T11:00:00Z',
             'fechadaEm': '2026-12-16T20:00:00Z', 'diferenca': -12.5, 'acimaDaTolerancia': true, 'temFotografia': true},
            {'sessaoId': 's0', 'caixa': 'Caixa 1', 'operador': 'Ana', 'abertaEm': '2026-11-01T11:00:00Z',
             'fechadaEm': '2026-11-01T20:00:00Z', 'diferenca': 0.0, 'acimaDaTolerancia': false, 'temFotografia': false},
          ]);
        }
        if (u.path == '/api/pdv/sessoes/s1/relatorio') {
          return _json({'fechamento': null, 'integro': integro, 'impressao': ['FECHAMENTO DE CAIXA', 'Diferenca  -12,50']});
        }
        return null;
      });
      await _montar(
        tester,
        AbaFechamentos(api: f.api, hoje: hoje, imprimir: (t) async {
          impressos.add(t);
          return null;
        }),
      );

      expect(tester.widget<TextButton>(find.byKey(const Key('segundaVia-s0'))).onPressed, isNull);

      await _toque(tester, const Key('segundaVia-s1'));
      expect(find.byKey(const Key('viaAdulterada')), findsNothing);
      expect(find.textContaining('FECHAMENTO DE CAIXA'), findsOneWidget);
      await _toque(tester, const Key('imprimirVia'));
      expect(impressos.single, 'FECHAMENTO DE CAIXA\nDiferenca  -12,50');
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();

      integro = false;
      await _toque(tester, const Key('segundaVia-s1'));
      expect(find.byKey(const Key('viaAdulterada')), findsOneWidget);
    });

    testWidgets('módulo PDV desligado: mostra o motivo da API e deixa tentar de novo', (tester) async {
      final f = _Api((m, u, c) => u.path == '/api/relatorios/fechamentos'
          ? _json({'detail': 'O módulo Frente de caixa está desligado.'}, status: 409)
          : null);
      await _montar(tester, AbaFechamentos(api: f.api, hoje: hoje));
      expect(find.text('O módulo Frente de caixa está desligado.'), findsOneWidget);
      expect(find.text('Tentar de novo'), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------- produto e unidade

  test('unidade que o app não conhece fica como veio: nunca vira UN', () {
    expect(Unidade.daApi('KG'), Unidade.kg);
    final rolo = Unidade.daApi('ROLO');
    expect(rolo.api, 'ROLO');
    expect(rolo, isNot(Unidade.un));
    expect(Unidade.daApi(null), Unidade.un); // sem nada, o padrão
    final p = Produto.fromJson({
      'id': 'p', 'codigo': 1, 'nome': 'Fita', 'unidade': 'ROLO', 'precoVenda': 5.0, 'estoqueMinimo': 0, 'ativo': true,
      'tipo': 'Servico',
    });
    expect(p.unidade.api, 'ROLO');
    expect(p.ehServico, isTrue);
  });
}
