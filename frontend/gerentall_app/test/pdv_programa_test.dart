import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/aparencia.dart';
import 'package:gerentall_app/pdv/armazenamento_do_terminal.dart';
import 'package:gerentall_app/pdv/controlador_de_api.dart';
import 'package:gerentall_app/pdv/pdv_app.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/fontes.dart';

// O programa GerentAll PDV (9.1): pareamento (RN-6.1), entrada do operador, faixa da API reserva
// (RN-6.5), menu de configuração (9.3), chave de idempotência (RN-6.6) e relatório de fechamento.

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

http.Response _erro(String detalhe, int status) => _json({'title': 'Erro', 'detail': detalhe}, status: status);

const _leite = {
  'id': 'p1', 'codigo': 1, 'codigoBarras': '7891000100103', 'nome': 'Leite integral 1L',
  'unidade': 'UN', 'preco': 5.99, 'saldo': 24,
};

class _Falsa {
  final pedidos = <({String metodo, String host, String caminho, Map<String, String> cabecalhos, Object? corpo})>[];
  final caidas = <int>{};

  /// Quantas vezes o fechamento deve pedir justificativa antes de aceitar.
  bool exigeJustificativa = false;

  /// A venda falha sem resposta nas primeiras [falhasDaVenda] tentativas.
  int falhasDaVenda = 0;

  late final cliente = MockClient((req) async {
    if (caidas.contains(req.url.port)) throw const SocketException('caiu');
    final corpo = req.body.isEmpty ? null : jsonDecode(req.body);
    final p = req.url.path;
    pedidos.add((metodo: req.method, host: '${req.url.host}:${req.url.port}', caminho: p, cabecalhos: req.headers, corpo: corpo));
    switch ((req.method, p)) {
      case ('GET', '/health/ready'):
        return http.Response('Healthy', 200);
      case ('POST', '/api/terminais/parear'):
        return (corpo as Map)['codigo'] == '123456'
            ? _json({'id': 't1', 'nome': 'Caixa da frente', 'token': 'TOKEN-DO-TERMINAL', 'caixaId': 2})
            : _erro('Código inválido, vencido ou já usado.', 400);
      case ('POST', '/api/autenticacao/pdv'):
        return _json({'token': 'jwt-operador', 'nome': 'Ana Souza', 'perfil': 'Operador', 'expiraEmUtc': '2030-01-01T00:00:00Z'});
      case ('POST', '/api/autenticacao/entrar'):
        final c = corpo as Map;
        if (c['senha'] != 'segredo') return _erro('Login ou senha inválidos.', 401);
        return _json({
          'token': 'jwt-${c['login']}', 'nome': c['login'], 'perfil': c['login'] == 'bia' ? 'Operador' : 'Gerente',
          'expiraEmUtc': '2030-01-01T00:00:00Z',
        });
      case ('GET', '/api/pdv/caixa'):
        return _json({
          'id': 's1', 'caixa': 'Caixa 2', 'abertaEm': '2026-12-17T11:00:00Z', 'valorAbertura': 100,
          'vendas': 0, 'totalVendido': 0, 'dinheiroDisponivel': 100,
        });
      case ('GET', '/api/loja'):
        return _json({'nome': 'Mercadinho', 'cnpj': '12.345.678/0001-95'});
      case ('GET', '/api/pdv/produtos/1'):
        return _json(_leite);
      case ('GET', '/api/pdv/produtos/2'):
        return _json({'id': 'p2', 'codigo': 2, 'codigoBarras': '7891000315507', 'nome': 'Pão de forma tradicional 500g',
          'unidade': 'UN', 'preco': 8.49, 'saldo': 12});
      case ('GET', '/api/pdv/produtos/3'):
        return _json({'id': 'p3', 'codigo': 3, 'codigoBarras': '7896004000121', 'nome': 'Café torrado e moído 500g',
          'unidade': 'UN', 'preco': 18.90, 'saldo': 30});
      case ('GET', '/api/pdv/produtos/4'):
        return _json({'id': 'p4', 'codigo': 4, 'codigoBarras': '2000000000015', 'nome': 'Banana prata',
          'unidade': 'KG', 'preco': 6.99, 'saldo': 18});
      case ('POST', '/api/pdv/troca-de-api'):
        return http.Response('', 204);
      case ('POST', '/api/pdv/vendas'):
        if (falhasDaVenda > 0) {
          falhasDaVenda--;
          throw const SocketException('perdeu a resposta');
        }
        return _json({
          'id': 'v1', 'numero': 7, 'subtotal': 5.99, 'desconto': 0, 'total': 5.99, 'troco': 0.01,
          'cliente': null, 'finalizadaEm': '2026-12-17T15:00:00Z',
        });
      case ('POST', '/api/pdv/caixa/fechar'):
        final c = corpo as Map;
        if (exigeJustificativa && c['justificativa'] == null) {
          return _erro('A gaveta tem R\$ 10,00 a menos e passa da tolerância (R\$ 1,00): escreva uma justificativa.', 400);
        }
        return _json({
          'caixa': 'Caixa 2', 'vendas': 1, 'totalVendido': 5.99, 'porForma': [], 'dinheiroEsperado': 105.99,
          'valorContado': c['valorContado'], 'diferenca': -10.0,
          'impressao': ['GERENTALL', 'FECHAMENTO DE CAIXA', 'Diferenca: -10,00'],
        });
      case ('GET', '/api/pdv/leitor'):
        return _erro('Fim do teste.', 409);
    }
    return _erro('Não encontrado', 404);
  });
}

class _Mundo {
  _Mundo(this.falsa, this.api, this.dados, this.controlador, this.impressos);

  final _Falsa falsa;
  final ApiCliente api;
  final DadosDoTerminal dados;
  final ControladorDeApi controlador;
  final List<String> impressos;
}

Future<_Mundo> _abrir(WidgetTester tester, {bool pareado = true, bool comReserva = true}) async {
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final falsa = _Falsa();
  final api = ApiCliente(cliente: falsa.cliente, baseUrl: 'http://localhost:5272');
  final memoria = ArmazenamentoEmMemoria();
  final dados = DadosDoTerminal(memoria);
  await dados.guardarEnderecos(principal: 'http://localhost:5272', reserva: comReserva ? 'http://localhost:5273' : null);
  if (pareado) await dados.guardarTerminal(token: 'TOKEN-DO-TERMINAL', nome: 'Caixa da frente', caixa: 2);
  final impressos = <String>[];
  late ControladorDeApi controlador;
  await tester.pumpWidget(PdvApp(
    api: api,
    dados: dados,
    aparencia: AparenciaController(),
    relogioAoVivo: false,
    versao: '2.0.0',
    imprimir: (t) async {
      impressos.add(t);
      return null;
    },
    // Sem relógio de verdade: o teste chama verificar() quando quer.
    criarControlador: (a, principal, reserva) => controlador = ControladorDeApi(
      api: a,
      urlPrincipal: principal,
      urlReserva: reserva,
      intervalo: const Duration(days: 1),
      sondar: (url) async => !falsa.caidas.contains(Uri.parse(url).port),
    ),
  ));
  await tester.pumpAndSettle();
  return _Mundo(falsa, api, dados, controlador, impressos);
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

Future<void> _digitar(WidgetTester tester, String chave, String texto) async {
  await tester.enterText(find.byKey(Key(chave)), texto);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

/// Entra pelo código do operador e passa pela abertura do caixa (já aberto) até a venda.
Future<void> _entrarNoCaixa(WidgetTester tester) async {
  await _digitar(tester, 'codigoDoOperador', '1');
  await _tecla(tester, LogicalKeyboardKey.escape); // "O cliente possui código?" não
  await _tecla(tester, LogicalKeyboardKey.escape); // CPF? não
}

/// Chaveiro que não responde (Linux sem Secret Service) até alguém ligar.
class _ChaveiroQuebrado extends ArmazenamentoEmMemoria {
  bool funcionando = false;

  @override
  Future<void> gravar(String chave, String valor) async {
    if (!funcionando) throw PlatformException(code: 'Libsecret error', message: 'sem serviço');
    return super.gravar(chave, valor);
  }
}

void main() {
  testWidgets('chaveiro indisponível: o PDV avisa antes do pareamento e volta ao normal quando o chaveiro sobe', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final falsa = _Falsa();
    final chaveiro = _ChaveiroQuebrado();
    await tester.pumpWidget(PdvApp(
      api: ApiCliente(cliente: falsa.cliente, baseUrl: 'http://localhost:5272'),
      dados: DadosDoTerminal(chaveiro),
      aparencia: AparenciaController(),
      relogioAoVivo: false,
      versao: '2.0.0',
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chaveiro-titulo')), findsOneWidget);
    expect(find.textContaining('sudo apt install gnome-keyring'), findsOneWidget);
    // Nenhum pedido saiu: o código de pareamento (uso único) não foi gasto.
    expect(falsa.pedidos, isEmpty);

    chaveiro.funcionando = true;
    await tester.tap(find.byKey(const Key('chaveiro-tentar')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chaveiro-titulo')), findsNothing);
    expect(find.text('Código de pareamento'), findsOneWidget);
  });

  testWidgets('sem terminal pareado abre o pareamento; o código certo guarda o token e passa para a entrada', (tester) async {
    final m = await _abrir(tester, pareado: false);

    expect(find.byKey(const Key('codigoDePareamento')), findsOneWidget);
    await _digitar(tester, 'codigoDePareamento', '000000');
    expect(find.text('Código inválido, vencido ou já usado.'), findsOneWidget);
    expect(await m.dados.token(), isNull);

    await _digitar(tester, 'codigoDePareamento', '123456');

    expect(await m.dados.token(), 'TOKEN-DO-TERMINAL');
    expect(await m.dados.caixa(), 2);
    expect(find.byKey(const Key('nomeDoTerminal')), findsOneWidget);
    expect(m.api.tokenDoTerminal, 'TOKEN-DO-TERMINAL');
  });

  testWidgets('pareamento recusa http aberto fora do computador e código com menos de 6 números', (tester) async {
    await _abrir(tester, pareado: false);

    await tester.enterText(find.byKey(const Key('enderecoPrincipal')), 'http://192.168.0.10:5272');
    await _digitar(tester, 'codigoDePareamento', '123456');
    expect(find.textContaining('http://'), findsWidgets);
    expect(find.byKey(const Key('nomeDoTerminal')), findsNothing);

    await tester.enterText(find.byKey(const Key('enderecoPrincipal')), 'http://localhost:5272');
    await _digitar(tester, 'codigoDePareamento', '123');
    expect(find.text('Digite o código de 6 números que o Admin gerou.'), findsOneWidget);
  });

  testWidgets('já pareado: pede o código do operador e todo pedido do caixa leva X-Terminal e X-Versao-Pdv', (tester) async {
    final m = await _abrir(tester);
    expect(find.byKey(const Key('codigoDoOperador')), findsOneWidget);

    await _entrarNoCaixa(tester);

    final caixa = m.falsa.pedidos.firstWhere((p) => p.caminho == '/api/pdv/caixa');
    expect(caixa.cabecalhos['X-Terminal'], 'TOKEN-DO-TERMINAL');
    expect(caixa.cabecalhos['X-Versao-Pdv'], '2.0.0');
    expect(caixa.cabecalhos['Authorization'], 'Bearer jwt-operador');
    expect(find.byKey(const Key('faixaDaReserva')), findsNothing);
  });

  testWidgets('a principal cai: a faixa amarela aparece, a venda segue na reserva e o operador continua logado', (tester) async {
    final m = await _abrir(tester);
    await _entrarNoCaixa(tester);

    m.falsa.caidas.add(5272);
    await m.controlador.verificar();
    await m.controlador.verificar();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('faixaDaReserva')), findsOneWidget);
    expect(m.api.token, 'jwt-operador');
    final aviso = m.falsa.pedidos.singleWhere((p) => p.caminho == '/api/pdv/troca-de-api');
    expect(aviso.host, 'localhost:5273');
    await _digitar(tester, 'entradaDoCaixa', '1');
    expect(m.falsa.pedidos.last.host, 'localhost:5273');
  });

  testWidgets('venda sem resposta, reaberta, vai com a mesma chave; só o sucesso troca a chave', (tester) async {
    final m = await _abrir(tester, comReserva: false); // sem reserva: o erro aparece e a chave tem de ficar
    await _entrarNoCaixa(tester);
    await _digitar(tester, 'entradaDoCaixa', '1');
    m.falsa.falhasDaVenda = 1;

    await _tecla(tester, LogicalKeyboardKey.f10);
    await _tecla(tester, LogicalKeyboardKey.keyD);
    await _digitar(tester, 'valorDoPagamento', '6');
    expect(find.textContaining('Não foi possível falar com o servidor'), findsWidgets);

    // O operador sai do diálogo, volta, e tenta de novo: é a mesma venda.
    await _tecla(tester, LogicalKeyboardKey.escape);
    await _tecla(tester, LogicalKeyboardKey.f10);
    await _tecla(tester, LogicalKeyboardKey.keyD);
    await _digitar(tester, 'valorDoPagamento', '6');
    expect(find.text('Venda nº 7 concluída'), findsOneWidget);

    final vendas = m.falsa.pedidos.where((p) => p.caminho == '/api/pdv/vendas').toList();
    expect(vendas, hasLength(2));
    final primeira = (vendas[0].corpo as Map)['chaveDeIdempotencia'];
    expect(primeira, isNotNull);
    expect((vendas[1].corpo as Map)['chaveDeIdempotencia'], primeira);

    // A próxima venda é outra: chave nova.
    await _tecla(tester, LogicalKeyboardKey.enter);
    await _tecla(tester, LogicalKeyboardKey.escape);
    await _tecla(tester, LogicalKeyboardKey.escape);
    await _digitar(tester, 'entradaDoCaixa', '1');
    await _tecla(tester, LogicalKeyboardKey.f10);
    await _tecla(tester, LogicalKeyboardKey.keyD);
    await _digitar(tester, 'valorDoPagamento', '6');
    final terceira = m.falsa.pedidos.where((p) => p.caminho == '/api/pdv/vendas').last;
    expect((terceira.corpo as Map)['chaveDeIdempotencia'], isNot(primeira));
  });

  testWidgets('Ctrl+G pede a senha do Gerente: Operador não passa, o Gerente passa sem derrubar o operador', (tester) async {
    final m = await _abrir(tester);
    await _entrarNoCaixa(tester);

    await _ctrl(tester, LogicalKeyboardKey.keyG);
    expect(find.byKey(const Key('loginDoGestor')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('loginDoGestor')), 'bia');
    await tester.enterText(find.byKey(const Key('senhaDoGestor')), 'segredo');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Só o Gerente ou o Administrador abre a configuração do PDV.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('loginDoGestor')), 'paulo');
    await tester.enterText(find.byKey(const Key('senhaDoGestor')), 'segredo');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.text('Versão instalada'), findsOneWidget);
    expect(find.text('2.0.0'), findsOneWidget);
    expect(m.api.token, 'jwt-operador');
    expect(m.api.sessao?.perfil, 'Operador');
    // A senha do gerente não leva o token do operador nem do gerente: é só conferência.
    final entrar = m.falsa.pedidos.where((p) => p.caminho == '/api/autenticacao/entrar');
    expect(entrar.every((p) => !p.cabecalhos.containsKey('Authorization')), isTrue);
  });

  testWidgets('menu: Testar mede o tempo, página de teste imprime e salvar guarda os endereços', (tester) async {
    final m = await _abrir(tester);
    await _entrarNoCaixa(tester);
    await _ctrl(tester, LogicalKeyboardKey.keyG);
    await tester.enterText(find.byKey(const Key('loginDoGestor')), 'paulo');
    await tester.enterText(find.byKey(const Key('senhaDoGestor')), 'segredo');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('testar_urlPrincipal')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Respondeu em'), findsOneWidget);

    m.falsa.caidas.add(5273);
    await tester.tap(find.byKey(const Key('testar_urlReserva')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Não respondeu'), findsOneWidget);

    await tester.tap(find.byKey(const Key('paginaDeTeste')));
    await tester.pumpAndSettle();
    expect(m.impressos.single, contains('Página de teste'));

    await tester.enterText(find.byKey(const Key('urlReserva')), 'http://localhost:6000');
    await tester.tap(find.byKey(const Key('salvarConfiguracao')));
    await tester.pumpAndSettle();
    expect(await m.dados.urlReserva(), 'http://localhost:6000');
    expect(m.controlador.urlReserva, 'http://localhost:6000');
  });

  testWidgets('fechar o caixa: passou da tolerância pede a justificativa e o relatório sai na impressora', (tester) async {
    final m = await _abrir(tester);
    m.falsa.exigeJustificativa = true;
    await _entrarNoCaixa(tester);

    await _tecla(tester, LogicalKeyboardKey.f12);
    await _digitar(tester, 'dinheiroContado', '95,99');
    expect(find.byKey(const Key('justificativaDoFechamento')), findsOneWidget);
    expect(m.impressos, isEmpty);

    await _digitar(tester, 'justificativaDoFechamento', 'Troco dado a mais');

    final fechar = m.falsa.pedidos.where((p) => p.caminho == '/api/pdv/caixa/fechar').toList();
    expect(fechar, hasLength(2));
    expect((fechar.last.corpo as Map)['justificativa'], 'Troco dado a mais');
    expect(m.impressos.single, contains('FECHAMENTO DE CAIXA'));
  });

  // Imagem do README (docs/imagens/pdv.png). Só com CAPTURAS=1: flutter test --update-goldens.
  testWidgets('captura: o caixa com uma venda em andamento', (tester) async {
    await tester.runAsync(carregarFontes);
    final m = await _abrir(tester);
    await _entrarNoCaixa(tester);
    for (final codigo in ['2*1', '2', '3', '3']) {
      await _digitar(tester, 'entradaDoCaixa', codigo);
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../../../docs/imagens/pdv.png'));
    expect(m.falsa.pedidos, isNotEmpty);
  }, skip: Platform.environment['CAPTURAS'] != '1');
}
