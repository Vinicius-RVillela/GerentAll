import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/aparencia.dart';
import 'package:gerentall_app/pdv/atualizacao_do_pdv.dart';
import 'package:gerentall_app/pdv/configuracao_do_pdv.dart';
import 'package:gerentall_app/tema.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

class _Servidor {
  bool disponivel = true;
  http.Response? preparo;
  Future<void>? segurar;
  List<String> arquivos = ['manifesto.json', 'manifesto.json.sig', 'gerentall-pdv-2.6.0-linux-x64.tar.gz'];
  final pedidos = <http.Request>[];

  late final cliente = MockClient((req) async {
    pedidos.add(req);
    final caminho = req.url.path;
    if (caminho == '/api/pdv/atualizacao') {
      return _json({
        'disponivel': disponivel, 'versaoNova': disponivel ? '2.6.0' : null, 'notas': 'Atalhos novos.',
        'tamanhoMb': 20.0, 'mensagem': disponivel ? 'Versão 2.6.0 disponível.' : 'O PDV já está na versão mais nova.',
      });
    }
    if (caminho == '/api/pdv/atualizacao/preparar') await segurar;
    if (caminho == '/api/pdv/atualizacao/preparar') return preparo ?? _json({'versao': '2.6.0', 'arquivos': arquivos});
    if (caminho.startsWith('/api/pdv/atualizacao/arquivos/')) return http.Response(caminho.split('/').last, 200);
    return http.Response('', 404);
  });
}

Future<(_Servidor, List<Map<String, Uint8List>>, ApiCliente)> _abrir(WidgetTester tester,
    {String? motivo}) async {
  final servidor = _Servidor();
  final instalados = <Map<String, Uint8List>>[];
  final api = ApiCliente(cliente: servidor.cliente, baseUrl: 'https://api.teste')
    ..token = 'do-operador'
    ..tokenDoTerminal = 'terminal-1';
  await tester.pumpWidget(Aparencia(
    controller: AparenciaController(),
    child: MaterialApp(
      theme: temaEscuro(),
      home: Scaffold(
        body: ConfiguracaoDoPdvDialogo(
          api: api,
          versao: '2.5.0',
          urlPrincipal: 'https://api.teste',
          imprimir: (_) async => null,
          aoSalvarEnderecos: (_, _) async {},
          aoParearDeNovo: () async {},
          tokenDoGestor: 'do-gestor',
          atualizador: AtualizadorDoPdv(
            sistema: 'linux',
            procurar: () => (script: motivo == null ? '/pdv/atualizador-pdv.sh' : null, motivo: motivo),
            instalar: (_, arquivos) async => instalados.add(arquivos),
          ),
        ),
      ),
    ),
  ));
  return (servidor, instalados, api);
}

Future<void> _procurar(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('procurarAtualizacao')));
  await tester.tap(find.byKey(const Key('procurarAtualizacao')));
  await tester.pumpAndSettle();
}

Future<void> _instalar(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('instalarAtualizacao')));
  await tester.tap(find.byKey(const Key('instalarAtualizacao')));
  // O aviso de "instalando" fica com o indicador girando: não dá para esperar assentar.
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('baixa os três arquivos com o login do gestor, sem trocar o do operador', (tester) async {
    final (servidor, instalados, api) = await _abrir(tester);
    await _procurar(tester);
    expect(find.text('Versão 2.6.0 disponível.'), findsOneWidget);
    expect(find.text('Atalhos novos.'), findsOneWidget);

    await _instalar(tester);

    expect(instalados.single.keys, servidor.arquivos);
    expect(utf8.decode(instalados.single['manifesto.json']!), 'manifesto.json');
    for (final p in servidor.pedidos) {
      expect(p.headers['Authorization'], 'Bearer do-gestor');
      expect(p.headers['X-Terminal'], 'terminal-1');
    }
    expect(api.token, 'do-operador');
  });

  testWidgets('com o caixa aberto o servidor recusa e nada é instalado', (tester) async {
    final (servidor, instalados, _) = await _abrir(tester);
    servidor.preparo = _json({'detail': 'Feche o caixa antes de atualizar o PDV.'}, status: 409);
    await _procurar(tester);

    await _instalar(tester);

    expect(find.text('Feche o caixa antes de atualizar o PDV.'), findsOneWidget);
    expect(instalados, isEmpty);
  });

  testWidgets('baixando, a janela não fecha nem salva', (tester) async {
    final (servidor, _, _) = await _abrir(tester);
    await _procurar(tester);
    final soltar = Completer<void>();
    servidor.segurar = soltar.future;

    await _instalar(tester);

    expect(tester.widget<PopScope>(find.byType(PopScope).first).canPop, isFalse);
    expect(tester.widget<FilledButton>(find.byKey(const Key('salvarConfiguracao'))).onPressed, isNull);
    soltar.complete();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  });

  testWidgets('nome de arquivo com caminho não é gravado', (tester) async {
    final (servidor, instalados, _) = await _abrir(tester);
    servidor.arquivos = ['../../.bashrc'];
    await _procurar(tester);

    await _instalar(tester);

    expect(find.textContaining('nome de arquivo inválido'), findsOneWidget);
    expect(instalados, isEmpty);
  });

  testWidgets('PDV na pasta do servidor: avisa e não oferece instalar', (tester) async {
    final (_, _, _) = await _abrir(tester, motivo: 'Este PDV é atualizado junto com o servidor.');

    await _procurar(tester);

    expect(find.textContaining('atualizado junto com o servidor'), findsOneWidget);
    expect(find.byKey(const Key('instalarAtualizacao')), findsNothing);
  });

  testWidgets('na versão mais nova não oferece instalar', (tester) async {
    final (servidor, _, _) = await _abrir(tester);
    servidor.disponivel = false;

    await _procurar(tester);

    expect(find.text('O PDV já está na versão mais nova.'), findsOneWidget);
    expect(find.byKey(const Key('instalarAtualizacao')), findsNothing);
  });
}
