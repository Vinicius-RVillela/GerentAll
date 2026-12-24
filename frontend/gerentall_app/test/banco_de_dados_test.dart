import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/aparencia.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/modelos/banco.dart';
import 'package:gerentall_app/modelos/sessao.dart';
import 'package:gerentall_app/tema.dart';
import 'package:gerentall_app/telas/banco_de_dados_dialogo.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

const _nome = 'gerentall-2026-12-05_230000-automatico.sql.gz';
const _antigo = 'gerentall-2026-11-20_230000-automatico.sql.gz';

Map<String, Object?> _backup(String nome, {bool compativel = true}) => {
  'nome': nome,
  'criadoEm': '2026-12-05T23:00:00Z',
  'tipo': 'automatico',
  'tamanho': 1572864,
  'compativel': compativel,
};

class _Api {
  bool disponivel = true;
  bool restauracao = true;
  Map<String, Object?>? ultimaRestauracao;
  String restauradorDaApi = '/base/api/restaurador.sh';
  String arquivoDaApi = '/base/backups/$_nome';
  final caminhos = <String>[];

  late final cliente = MockClient((req) async {
    caminhos.add('${req.method} ${req.url.path}');
    return switch (req.url.path) {
      '/api/banco' => _json({
        'backupDisponivel': disponivel,
        'motivo': disponivel ? null : 'Falta o arquivo migracao.cnf com o usuário do banco.',
        'pasta': '/base/backups',
        'automatico': true,
        'hora': 23,
        'guardarAutomaticos': 14,
        'restauracaoDisponivel': restauracao,
        'motivoDaRestauracao': restauracao ? null : 'A restauração só funciona no GerentAll instalado.',
        'ultimaRestauracao': ultimaRestauracao,
        'backups': [_backup(_nome), _backup(_antigo, compativel: false)],
      }),
      '/api/banco/backups' => _json(_backup(_nome)),
      '/api/banco/verificacao' => _json({
        'em': '2026-12-05T23:10:00Z',
        'tudoCerto': false,
        'itens': [
          {'titulo': 'Tabelas do banco', 'situacao': 'ok', 'detalhe': '19 tabelas conferidas, nenhum problema.'},
          {'titulo': 'Espaço em disco', 'situacao': 'aviso', 'detalhe': '0,8 GB livres.'},
        ],
      }),
      '/api/banco/restauracao/preparar' => _json({
        'arquivo': arquivoDaApi,
        'restaurador': restauradorDaApi,
        'criadoEm': '2026-12-05T23:00:00Z',
      }),
      final p when p == '/api/banco/backups/$_nome' => http.Response.bytes([31, 139, 8, 0, 1, 2, 3], 200),
      '/health/live' => http.Response('Healthy', 200),
      '/api/sistema/versao' => _json({'versao': '1.0.0', 'ambiente': 'Production'}),
      '/api/fornecedores' => _json([]),
      _ => http.Response('', 404),
    };
  });
}

Future<(_Api, List<RestauracaoPreparada>)> _abrir(
  WidgetTester tester, {
  _Api? api,
  String? restauradorLocal = '/base/api/restaurador.sh',
  String? destino,
  Map<String, List<int>>? gravados,
}) async {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final falsa = api ?? _Api();
  final iniciados = <RestauracaoPreparada>[];
  await tester.pumpWidget(
    Aparencia(
      controller: AparenciaController(),
      child: MaterialApp(
        theme: temaEscuro(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => BancoDeDadosDialogo(
                  api: ApiCliente(cliente: falsa.cliente, baseUrl: 'https://api.teste'),
                  iniciar: (p) async => iniciados.add(p),
                  restauradorLocal: () => restauradorLocal,
                  escolherOndeSalvar: (_) async => destino,
                  gravarCopia: (d, bytes) async => gravados?[d] = bytes,
                ),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  return (falsa, iniciados);
}

Future<void> _tocarRestaurar(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('restaurar-$_nome')));
  await tester.tap(find.byKey(const Key('restaurar-$_nome')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('mostra o automático e os backups; o botão faz um backup agora', (tester) async {
    final (api, _) = await _abrir(tester);

    expect(find.text('Todo dia às 23h · guarda os últimos 14'), findsOneWidget);
    expect(find.text('Automático · 1,5 MB'), findsNWidgets(2));
    await tester.tap(find.byKey(const Key('fazerBackup')));
    await tester.pumpAndSettle();

    expect(api.caminhos, contains('POST /api/banco/backups'));
    expect(find.byKey(const Key('avisoBanco')), findsOneWidget);
    expect(find.textContaining('Backup feito'), findsOneWidget);
  });

  testWidgets('verificar mostra cada ponto conferido', (tester) async {
    await _abrir(tester);

    await tester.tap(find.byKey(const Key('verificarBanco')));
    await tester.pumpAndSettle();

    expect(find.text('Verificação: veja os pontos abaixo'), findsOneWidget);
    expect(find.textContaining('19 tabelas conferidas'), findsOneWidget);
    expect(find.textContaining('0,8 GB livres'), findsOneWidget);
  });

  testWidgets('sem o usuário do banco, explica e não deixa fazer backup', (tester) async {
    await _abrir(tester, api: _Api()..disponivel = false);

    expect(find.textContaining('migracao.cnf'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('fazerBackup'))).onPressed, isNull);
  });

  testWidgets('restaurar pede confirmação e chama o restaurador da instalação', (tester) async {
    final (api, iniciados) = await _abrir(tester);

    await _tocarRestaurar(tester);
    expect(find.textContaining('deixa de existir'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('confirmarRestauracao'))).onPressed, isNull);
    await tester.tap(find.byKey(const Key('entendiRestauracao')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('confirmarRestauracao')));
    // Depois de chamar o restaurador o programa fecha: o indicador gira para sempre.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(api.caminhos, contains('POST /api/banco/restauracao/preparar'));
    expect(iniciados.single.arquivo, '/base/backups/$_nome');
    expect(find.textContaining('vai fechar e abrir de novo'), findsOneWidget);
  });

  testWidgets('cancelar a confirmação não restaura nada', (tester) async {
    final (api, iniciados) = await _abrir(tester);

    await _tocarRestaurar(tester);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    expect(api.caminhos, isNot(contains('POST /api/banco/restauracao/preparar')));
    expect(iniciados, isEmpty);
  });

  testWidgets('não chama restaurador que não é o desta instalação', (tester) async {
    final (_, iniciados) = await _abrir(tester, api: _Api()..restauradorDaApi = '/tmp/outro/restaurador.sh');

    await _tocarRestaurar(tester);
    await tester.tap(find.byKey(const Key('entendiRestauracao')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('confirmarRestauracao')));
    await tester.pumpAndSettle();

    expect(find.textContaining('não é o instalado'), findsOneWidget);
    expect(iniciados, isEmpty);
  });

  // Link simbólico e restaurador.sh são do Linux; a restauração no Windows (restaurador.ps1) tem os
  // testes dela, na etapa do instalador do Windows.
  testWidgets('aceita a instalação vista por um link simbólico (/home -> /data/home)', skip: Platform.isWindows,
      (tester) async {
    final real = Directory.systemTemp.createTempSync('gerentall-base-').resolveSymbolicLinksSync();
    final link = Link('$real-link')..createSync(real);
    addTearDown(() {
      link.deleteSync();
      Directory(real).deleteSync(recursive: true);
    });
    File('$real/api/restaurador.sh').createSync(recursive: true);
    File('$real/backups/$_nome').createSync(recursive: true);
    // A API vê o caminho com o link; o programa, o caminho real.
    final api = _Api()
      ..restauradorDaApi = '${link.path}/api/restaurador.sh'
      ..arquivoDaApi = '${link.path}/backups/$_nome';
    final (_, iniciados) = await _abrir(tester, api: api, restauradorLocal: '$real/api/restaurador.sh');

    await _tocarRestaurar(tester);
    await tester.tap(find.byKey(const Key('entendiRestauracao')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('confirmarRestauracao')));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.textContaining('não é o instalado'), findsNothing);
    expect(iniciados, hasLength(1));
  });

  testWidgets('backup de antes da última atualização não pode ser restaurado', (tester) async {
    await _abrir(tester);

    final botao = tester.widget<TextButton>(find.byKey(const Key('restaurar-$_antigo')));
    expect(botao.onPressed, isNull);
  });

  testWidgets('sem a instalação, nenhum backup pode ser restaurado', (tester) async {
    await _abrir(tester, api: _Api()..restauracao = false);

    expect(tester.widget<TextButton>(find.byKey(const Key('restaurar-$_nome'))).onPressed, isNull);
  });

  testWidgets('mostra o resultado da última restauração', (tester) async {
    await _abrir(
      tester,
      api: _Api()
        ..ultimaRestauracao = {
          'sucesso': false,
          'mensagem': 'A API não subiu com o backup restaurado; o banco voltou a como estava.',
          'backup': _nome,
          'em': '2026-12-05T10:00:00-03:00',
        },
    );

    expect(find.textContaining('o banco voltou a como estava'), findsOneWidget);
  });

  testWidgets('salvar cópia grava o arquivo onde o usuário escolheu', (tester) async {
    final gravados = <String, List<int>>{};
    await _abrir(tester, destino: '/copias/$_nome', gravados: gravados);

    await tester.tap(find.text('Salvar cópia').first);
    await tester.pumpAndSettle();

    expect(gravados['/copias/$_nome'], [31, 139, 8, 0, 1, 2, 3]);
    expect(find.textContaining('Cópia salva em'), findsOneWidget);
  });

  testWidgets('salvar cópia não passa por cima de um arquivo que a janela não perguntou', (tester) async {
    final pasta = Directory.systemTemp.createTempSync('gerentall-existe-');
    addTearDown(() => pasta.deleteSync(recursive: true));
    File('${pasta.path}/copia.sql.gz').writeAsBytesSync([1]);
    final gravados = <String, List<int>>{};
    await _abrir(tester, destino: '${pasta.path}/copia', gravados: gravados);

    await tester.tap(find.text('Salvar cópia').first);
    await tester.pumpAndSettle();

    expect(gravados, isEmpty);
    expect(find.textContaining('Já existe o arquivo'), findsOneWidget);
  });

  test('a cópia salva sempre termina em .sql.gz', () {
    expect(comExtensaoDeBackup('/p/gerentall-manual.sql.gz'), '/p/gerentall-manual.sql.gz');
    expect(comExtensaoDeBackup('/p/gerentall-manual.sql'), '/p/gerentall-manual.sql.gz');
    expect(comExtensaoDeBackup('/p/copia'), '/p/copia.sql.gz');
  });

  test('a cópia gravada no computador só o dono lê', () async {
    final pasta = Directory.systemTemp.createTempSync('gerentall-copia-');
    addTearDown(() => pasta.deleteSync(recursive: true));
    final destino = '${pasta.path}/$_nome';

    await gravarCopiaDoBackup(destino, [31, 139, 8, 0]);

    expect(File(destino).readAsBytesSync(), [31, 139, 8, 0]);
    if (!Platform.isWindows) expect(File(destino).statSync().mode & 0x1FF, 0x180);
  });

  testWidgets('o bloco Banco de dados aparece nas Configurações só para o Admin', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> abrir(Sessao sessao) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        GerentAllApp(
          api: ApiCliente(cliente: _Api().cliente, baseUrl: 'https://api.teste'),
          relogioAoVivo: false,
          sessaoInicial: sessao,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('menuUsuario')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Configurações'));
      await tester.pumpAndSettle();
    }

    await abrir(sessaoAdmin);
    expect(find.byKey(const Key('abrirBancoDeDados')), findsOneWidget);
    await tester.tap(find.byKey(const Key('abrirBancoDeDados')));
    await tester.pumpAndSettle();
    expect(find.text('Banco de dados'), findsWidgets);
    expect(find.text('Todo dia às 23h · guarda os últimos 14'), findsOneWidget);

    await abrir(Sessao(token: 't', nome: 'Ana', perfil: 'Gerente', expiraEm: DateTime.utc(2030)));
    expect(find.byKey(const Key('abrirBancoDeDados')), findsNothing);
  });
}
