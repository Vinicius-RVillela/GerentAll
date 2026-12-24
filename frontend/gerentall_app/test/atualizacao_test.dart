import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/versao.dart';
import 'package:gerentall_app/aparencia.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/modelos/atualizacao.dart';
import 'package:gerentall_app/modelos/sessao.dart';
import 'package:gerentall_app/tema.dart';
import 'package:gerentall_app/telas/atualizacao_dialogo.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

http.Response _json(Object? corpo, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(corpo)), status, headers: {'content-type': 'application/json'});

Map<String, Object?> _achada({bool disponivel = true, bool instalado = true}) => {
      'disponivel': disponivel, 'versaoDaApi': '2.0.0', 'versaoDoApp': '2.0.0',
      'versaoNova': disponivel ? '2.1.0' : null, 'atualizaApi': disponivel, 'atualizaApp': disponivel,
      'apiNova': '2.1.0', 'appNovo': '2.1.0', 'notas': disponivel ? 'Estoque e importação de NF-e.' : null,
      'tamanhoMb': 42.3, 'instalado': instalado,
      'mensagem': disponivel ? 'Versão 2.1.0 disponível.' : 'Você já está na versão mais nova.',
    };

class _Api {
  Map<String, Object?> achada = _achada();
  http.Response? preparo;
  final caminhos = <String>[];

  late final cliente = MockClient((req) async {
    caminhos.add(req.url.path);
    return switch (req.url.path) {
      '/api/sistema/atualizacao' => _json(achada),
      '/api/sistema/atualizacao/preparar' => preparo ??
          _json({'versaoNova': '2.1.0', 'atualizaApi': true, 'atualizaApp': true,
                 'pasta': '/base/atualizacao/2.1.0', 'atualizador': '/base/atualizador.sh'}),
      '/health/live' => http.Response('Healthy', 200),
      '/api/sistema/versao' => _json({'versao': '2.0.0', 'ambiente': 'Production'}),
      '/api/fornecedores' => _json([]),
      _ => http.Response('', 404),
    };
  });
}

Future<(_Api, List<AtualizacaoPreparada>)> _abrirDialogo(WidgetTester tester,
    {bool existe = true, String local = '/base/atualizador.sh'}) async {
  final api = _Api();
  final iniciados = <AtualizacaoPreparada>[];
  await tester.pumpWidget(Aparencia(
    controller: AparenciaController(),
    child: MaterialApp(
      theme: temaEscuro(),
      home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => AtualizacaoDialogo(
            api: ApiCliente(cliente: api.cliente, baseUrl: 'https://api.teste'),
            iniciar: (p) async => iniciados.add(p),
            atualizadorLocal: () => existe ? local : null,
            // Os caminhos destes testes são de Linux, também quando eles rodam no Windows.
            windows: false,
          ),
        ),
        child: const Text('abrir'),
      ))),
    ),
  ));
  return (api, iniciados);
}

void main() {
  testWidgets('mostra o que muda e instala: prepara na API e chama o atualizador', (tester) async {
    final (api, iniciados) = await _abrirDialogo(tester);
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.text('Versão 2.1.0 disponível.'), findsOneWidget);
    expect(find.text('Programa: $versaoDoApp para 2.1.0'), findsOneWidget);
    expect(find.text('API: 2.0.0 para 2.1.0'), findsOneWidget);
    expect(find.text('Download: 42,3 MB'), findsOneWidget);
    expect(find.text('Estoque e importação de NF-e.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('instalarAtualizacao')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(api.caminhos, contains('/api/sistema/atualizacao/preparar'));
    expect(iniciados.single.atualizador, '/base/atualizador.sh');
    expect(iniciados.single.pasta, '/base/atualizacao/2.1.0');
  });

  testWidgets('em dia ou rodando pelo código-fonte: não oferece instalar', (tester) async {
    final (api, _) = await _abrirDialogo(tester);
    api.achada = _achada(disponivel: false);
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Você já está na versão mais nova.'), findsOneWidget);
    expect(find.byKey(const Key('instalarAtualizacao')), findsNothing);

    await tester.tap(find.byTooltip('Fechar'));
    await tester.pumpAndSettle();
    api.achada = {..._achada(instalado: false), 'mensagem': 'só no instalado'};
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('instalarAtualizacao')), findsNothing);
  });

  testWidgets('erro da API (ex.: assinatura inválida) aparece e não instala', (tester) async {
    final (api, iniciados) = await _abrirDialogo(tester);
    api.preparo = _json({'detail': 'A versão publicada não tem uma assinatura válida do GerentAll.'}, status: 503);
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('instalarAtualizacao')));
    await tester.pumpAndSettle();

    expect(find.textContaining('assinatura válida'), findsOneWidget);
    expect(iniciados, isEmpty);
  });

  testWidgets('API em outra máquina: não chama o atualizador', (tester) async {
    final (_, iniciados) = await _abrirDialogo(tester, existe: false);
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('instalarAtualizacao')));
    await tester.pumpAndSettle();

    expect(find.textContaining('outra máquina'), findsOneWidget);
    expect(iniciados, isEmpty);
  });

  testWidgets('caminho do atualizador vindo da API que não é o da instalação: não chama', (tester) async {
    final (_, iniciados) = await _abrirDialogo(tester, local: '/outra/base/atualizador.sh');
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('instalarAtualizacao')));
    await tester.pumpAndSettle();

    expect(find.textContaining('outra máquina'), findsOneWidget);
    expect(iniciados, isEmpty);
  });

  test('no Windows aceita só o atualizador e a pasta desta instalação', () {
    const local = r'C:\ProgramData\GerentAll\atualizador.ps1';
    bool confere({String atualizador = local, String pasta = r'C:\ProgramData\GerentAll\atualizacao\2.5.1',
            String versao = '2.5.1'}) =>
        ehDaMesmaInstalacao(AtualizacaoPreparada(versaoNova: versao, pasta: pasta, atualizador: atualizador), local,
            windows: true);

    expect(confere(), isTrue);
    expect(confere(atualizador: r'c:\programdata\gerentall\ATUALIZADOR.ps1'), isTrue);
    expect(confere(atualizador: r'C:\Temp\atualizador.ps1'), isFalse);
    expect(confere(pasta: r'C:\Temp\atualizacao\2.5.1'), isFalse);
    expect(confere(pasta: r'C:\ProgramData\GerentAll\atualizacao\..\..\Temp'), isFalse);
    expect(confere(versao: '2.5.1 -Elevado'), isFalse);
  });

  // No Windows é o teste de verdade do botão: quem abre o PowerShell fecha em seguida, como o programa faz.
  test('o atualizador continua depois que o programa fecha e recebe os argumentos', () async {
    final pasta = Directory.systemTemp.createTempSync('atualizador-teste-');
    addTearDown(() {
      try {
        pasta.deleteSync(recursive: true);
      } on FileSystemException {
        // No Windows o processo pode ainda estar saindo.
      }
    });
    final marca = File('${pasta.path}${Platform.pathSeparator}marca.txt');
    final windows = Platform.isWindows;
    final script = File('${pasta.path}${Platform.pathSeparator}teste.${windows ? 'ps1' : 'sh'}')
      ..writeAsStringSync(windows
          ? r'param([string]$Versao, [string]$Onde) $ErrorActionPreference = "Stop"; Start-Sleep -Seconds 5; try { Write-Host "sem janela" } catch { }; Set-Content -Path $Onde -Value $Versao'
          : 'sleep 5\necho "\$2" > "\$4"\n');
    final dart = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/dart-sdk/bin/dart${windows ? '.exe' : ''}';

    final quemAbre = await Process.run(
        dart, ['test/apoio/abrir_e_fechar.dart', script.path, '-Versao', '2.5.1', '-Onde', marca.path]);
    expect(quemAbre.exitCode, 0, reason: '${quemAbre.stderr}');
    expect(marca.existsSync(), isFalse, reason: 'quem abriu tem de fechar antes de o script terminar');

    for (var i = 0; i < 300 && !(marca.existsSync() && marca.readAsStringSync().trim().isNotEmpty); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    expect(marca.existsSync(), isTrue, reason: 'o script não rodou até o fim');
    expect(marca.readAsStringSync().trim(), '2.5.1');
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('o botão fica nas Configurações só para o Admin', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> abrir(Sessao sessao) async {
      await tester.pumpWidget(const SizedBox());   // começa do zero a cada sessão
      await tester.pumpWidget(GerentAllApp(
        api: ApiCliente(cliente: _Api().cliente, baseUrl: 'https://api.teste'),
        relogioAoVivo: false,
        sessaoInicial: sessao,
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('menuUsuario')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Configurações'));
      await tester.pumpAndSettle();
    }

    await abrir(sessaoAdmin);
    expect(find.byKey(const Key('procurarAtualizacoes')), findsOneWidget);

    await abrir(Sessao(token: 't', nome: 'Ana', perfil: 'Gerente', expiraEm: DateTime.utc(2030)));
    expect(find.byKey(const Key('procurarAtualizacoes')), findsNothing);
  });

  testWidgets('mostra o resultado da última atualização ao abrir', (tester) async {
    await tester.pumpWidget(GerentAllApp(
      api: ApiCliente(cliente: _Api().cliente, baseUrl: 'https://api.teste'),
      relogioAoVivo: false,
      avisoInicial: 'Atualizado para a versão 2.1.0.',
    ));
    await tester.pumpAndSettle();

    expect(find.text('Atualizado para a versão 2.1.0.'), findsOneWidget);
  });
}
