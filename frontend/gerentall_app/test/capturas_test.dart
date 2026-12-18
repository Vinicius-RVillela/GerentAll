// Gera as imagens do README (docs/imagens/*.png) com dados de demonstração.
// Não faz parte da suíte normal: só roda com CAPTURAS=1.
//
//   CAPTURAS=1 flutter test --update-goldens test/capturas_test.dart
//
// As telas são as de verdade (ShellPrincipal, menu e tema incluídos); só a API é de mentira,
// com números inventados.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/aparencia.dart';
import 'package:gerentall_app/modelos/sessao.dart';
import 'package:gerentall_app/servidores.dart';
import 'package:gerentall_app/tema.dart';
import 'apoio/fontes.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object? corpo) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), 200, headers: {'content-type': 'application/json'});

Map<String, Object?> _dia(String d, double e, double s, double saldo, {bool negativo = false, String? causa}) =>
    {'dia': d, 'entradas': e, 'saidas': s, 'saldo': saldo, 'negativo': negativo, 'causa': causa};

Map<String, Object?> _evento(int id, String quando, String usuario, String grupo, String acao, String descricao,
        {String entidade = 'sessao_caixa', String ip = '192.168.0.21'}) =>
    {
      'id': id, 'quando': quando, 'usuarioId': 'u1', 'usuario': usuario, 'origem': 'PDV', 'grupo': grupo, 'acao': acao,
      'descricao': descricao, 'entidade': entidade, 'entidadeId': 's1', 'referente': null, 'antes': null, 'depois': null, 'ip': ip,
    };

http.Response? _rota(String metodo, Uri u) {
  switch (u.path) {
    case '/api/relatorios/resultado':
      return _json({
        'de': '2026-12-01', 'ate': '2026-12-17', 'vendas': 412, 'receitaBruta': 48230.90, 'descontosNosItens': 310.0,
        'descontosDoCliente': 205.5, 'descontosNaVenda': 120.0, 'descontos': 635.5, 'devolucoes': 180.0,
        'receitaLiquida': 47415.40, 'custoDasMercadorias': 31270.10, 'lucroBruto': 16145.30, 'margemBrutaPercentual': 34.05,
        'despesas': [
          {'descricao': 'Aluguel', 'valor': 3200.0}, {'descricao': 'Energia elétrica', 'valor': 1180.4},
          {'descricao': 'Internet e telefone', 'valor': 289.9}, {'descricao': 'Salários e encargos', 'valor': 5400.0},
        ],
        'totalDeDespesas': 10070.30,
        'taxas': [
          {'forma': 'Débito', 'recebido': 9100.0, 'taxaPercentual': 1.5, 'taxa': 136.5},
          {'forma': 'Crédito', 'recebido': 12400.0, 'taxaPercentual': 3.2, 'taxa': 396.8},
        ],
        'totalDeTaxas': 533.3, 'resultado': 5541.70, 'itensComCustoDoCadastro': 0, 'avisos': <String>[],
      });
    case '/api/relatorios/fluxo-de-caixa':
      return _json({
        'realizado': {
          'de': '2026-12-01', 'ate': '2026-12-17', 'entradas': 48230.90, 'saidas': 36410.0, 'saldo': 11820.90,
          'dias': [
            _dia('2026-12-15', 3120.5, 2100.0, 1020.5), _dia('2026-12-16', 2890.0, 650.0, 2240.0),
            _dia('2026-12-17', 1740.3, 4800.0, -3059.7),
          ],
        },
        'projetado': {
          'de': '2026-12-18', 'ate': '2027-01-16', 'saldoInicial': 8000.0, 'entradas': 52000.0, 'saidas': 47100.0,
          'saldoFinal': 12900.0,
          'atrasadas': [{'dia': '2026-12-10', 'tipo': 'ContaAtrasada', 'descricao': 'Distribuidora Sul', 'valor': -1450.0}],
          'dias': [
            _dia('2026-12-18', 2100.0, 900.0, 7200.0), _dia('2026-12-19', 2400.0, 3200.0, 6400.0),
            _dia('2026-12-20', 1900.0, 7800.0, 500.0, negativo: false), _dia('2026-12-21', 2300.0, 2900.0, -100.0, negativo: true, causa: 'Aluguel'),
            _dia('2026-12-22', 2600.0, 300.0, 2200.0),
          ],
          'lancamentos': [], 'primeiroDiaNegativo': '2026-12-21',
        },
      });
    case '/api/auditoria':
      return _json({
        'pagina': 1, 'tamanho': 50, 'total': 1284,
        'itens': [
          _evento(1284, '2026-12-17T17:42:10Z', 'Ana Souza', 'CAIXA', 'FECHAR', 'Fechou o caixa 2 (diferença de R\$ 0,00)'),
          _evento(1283, '2026-12-17T17:30:05Z', 'Bia Martins', 'DESCONTOS', 'AUTORIZAR', 'Autorizou desconto de 10% na venda 4581', entidade: 'venda'),
          _evento(1282, '2026-12-17T16:12:48Z', 'Ana Souza', 'CAIXA', 'SANGRIA', 'Sangria de R\$ 300,00 (troco acima do limite)'),
          _evento(1281, '2026-12-17T14:03:22Z', 'Administrador', 'TERMINAIS', 'PAREAR', 'Registrou o computador "Caixa 3"', entidade: 'terminal_pdv', ip: '192.168.0.10'),
          _evento(1280, '2026-12-17T13:51:00Z', 'Sistema', 'API', 'TROCA', 'PDV trocou para a API reserva (principal sem resposta)', entidade: 'terminal_pdv', ip: '192.168.0.22'),
          _evento(1279, '2026-12-17T11:00:40Z', 'Ana Souza', 'CAIXA', 'ABRIR', 'Abriu o caixa 2 com R\$ 100,00'),
          _evento(1278, '2026-12-17T10:45:12Z', 'Administrador', 'PRECOS', 'ALTERAR', 'Preço do Leite integral 1L: de R\$ 5,49 para R\$ 5,99', entidade: 'produto', ip: '192.168.0.10'),
          _evento(1277, '2026-12-16T21:10:33Z', 'Administrador', 'ESTOQUE', 'AJUSTE', 'Ajuste de estoque: -2 un. de Iogurte natural (vencido)', entidade: 'produto', ip: '192.168.0.10'),
        ],
      });
    case '/api/usuarios':
      return _json([]);
    case '/api/terminais':
      return _json([
        {'id': 't1', 'nome': 'Caixa 1', 'caixaId': 1, 'ativo': true, 'criadoEm': '2026-11-20T12:00:00Z',
         'ultimoUsoEm': '2026-12-17T17:42:00Z', 'pareadoEm': '2026-11-20T12:05:00Z', 'revogadoEm': null},
        {'id': 't2', 'nome': 'Caixa 2', 'caixaId': 2, 'ativo': true, 'criadoEm': '2026-11-20T12:10:00Z',
         'ultimoUsoEm': '2026-12-17T17:30:00Z', 'pareadoEm': '2026-11-20T12:12:00Z', 'revogadoEm': null},
        {'id': 't3', 'nome': 'Caixa 3', 'caixaId': 3, 'ativo': true, 'criadoEm': '2026-12-17T14:03:00Z',
         'ultimoUsoEm': null, 'pareadoEm': null, 'revogadoEm': null},
      ]);
  }
  return null;
}

void main() {
  final ligado = Platform.environment['CAPTURAS'] == '1';

  Future<void> abrir(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ApiCliente(
      cliente: MockClient((req) async => _rota(req.method, req.url) ?? http.Response(jsonEncode({'detail': 'sem dados de demonstração'}), 404,
          headers: {'content-type': 'application/json'})),
    );
    final sessao = Sessao(token: 't', nome: 'Administrador', perfil: 'Admin', expiraEm: DateTime.utc(2030));
    api.sessao = sessao;
    await tester.pumpWidget(
      Aparencia(
        controller: AparenciaController(),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: temaEscuro(),
          home: ShellPrincipal(
            api: api, sessao: sessao, servidor: PreferenciasDeServidor(), aoSair: () {}, relogioAoVivo: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> menu(WidgetTester tester, String titulo) async {
    await tester.tap(find.text(titulo).first);
    await tester.pumpAndSettle();
  }

  setUpAll(() async {
    if (ligado) await carregarFontes();
  });

  testWidgets('captura: resultado do mês', (tester) async {
    await abrir(tester);
    await menu(tester, 'Relatórios');
    await tester.tap(find.byKey(const Key('abaResultado')));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../../../docs/imagens/resultado.png'));
  }, skip: !ligado);

  testWidgets('captura: fluxo de caixa', (tester) async {
    await abrir(tester);
    await menu(tester, 'Relatórios');
    await tester.tap(find.byKey(const Key('abaFluxo')));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../../../docs/imagens/fluxo-de-caixa.png'));
  }, skip: !ligado);

  testWidgets('captura: auditoria', (tester) async {
    await abrir(tester);
    await menu(tester, 'Auditoria');
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../../../docs/imagens/auditoria.png'));
  }, skip: !ligado);

  testWidgets('captura: terminais do PDV', (tester) async {
    await abrir(tester);
    await menu(tester, 'Terminais');
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../../../docs/imagens/terminais.png'));
  }, skip: !ligado);
}
