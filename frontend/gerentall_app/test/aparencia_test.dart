import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/aparencia.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/tema.dart';
import 'package:gerentall_app/widgets/relogio.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'apoio/sessoes.dart';

Future<void> _abrirApp(
  WidgetTester tester, {
  AparenciaController? aparencia,
}) async {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final falso = MockClient((_) async => http.Response('[]', 200));
  await tester.pumpWidget(
    GerentAllApp(
      api: ApiCliente(cliente: falso, baseUrl: 'https://api.teste'),
      relogioAoVivo: false,
      sessaoInicial: sessaoAdmin,
      aparencia: aparencia,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _abrirAparencia(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('abrirAparencia')));
  await tester.pumpAndSettle();
}

ThemeData _tema(WidgetTester tester) =>
    Theme.of(tester.element(find.text('Fornecedores').first));

bool _temVidro(WidgetTester tester) =>
    find.byType(BackdropFilter).evaluate().isNotEmpty;

void main() {
  group('relógio', () {
    test('formata a hora com dois dígitos', () {
      expect(formatarHora(DateTime(2026, 11, 27, 9, 5, 3)), '09:05:03');
    });

    test('formata a data em português', () {
      // 27/11/2026 é uma sexta-feira.
      expect(formatarData(DateTime(2026, 11, 27)), 'sex, 27 nov 2026');
      expect(formatarData(DateTime(2026, 3, 1)), 'dom, 1 mar 2026');
    });
  });

  testWidgets('começa no claro, roxo e sem vidro (o leve)', (tester) async {
    await _abrirApp(tester);

    expect(_tema(tester).brightness, Brightness.light);
    expect(_tema(tester).colorScheme.primary, CorPrincipal.roxo.cor);
    expect(_temVidro(tester), isFalse);
    // A faixa do Início com a saudação e os atalhos.
    expect(find.text('Boas-vindas, Administrador'), findsOneWidget);
    expect(find.text('Atalhos'), findsOneWidget);
  });

  testWidgets('o interruptor da barra liga e desliga o modo escuro', (
    tester,
  ) async {
    await _abrirApp(tester);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(_tema(tester).brightness, Brightness.dark);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(_tema(tester).brightness, Brightness.light);
  });

  testWidgets('o atalho do Início abre a tela', (tester) async {
    await _abrirApp(tester);

    await tester.tap(find.text('Fazer um pedido'));
    await tester.pumpAndSettle();

    expect(find.text('Boas-vindas, Administrador'), findsNothing);
  });

  testWidgets(
    'Configurações → Aparência liga o vidro e troca o tema para branco',
    (tester) async {
      await _abrirApp(tester);
      await _abrirAparencia(tester);

      await tester.tap(find.byKey(const Key('aparenciaVidro')));
      await tester.pumpAndSettle();
      expect(_temVidro(tester), isTrue);

      await tester.tap(find.text('Branco'));
      await tester.pumpAndSettle();
      expect(_tema(tester).brightness, Brightness.light);
      expect(
        CoresGerentAll.of(tester.element(find.text('Fornecedores').first))
            .fundo,
        [Colors.white, Colors.white],
      );

      await tester.tap(find.text('Escuro'));
      await tester.pumpAndSettle();
      expect(_tema(tester).brightness, Brightness.dark);
    },
  );

  testWidgets('trocar a cor principal muda o tema e os ícones fixos', (
    tester,
  ) async {
    await _abrirApp(tester);
    await _abrirAparencia(tester);

    await tester.tap(find.byKey(const Key('cor-verde')));
    await tester.pumpAndSettle();

    expect(_tema(tester).colorScheme.primary, CorPrincipal.verde.cor);
    expect(Paleta.destaque, CorPrincipal.verde.cor);
    // O ícone do bloco usa Paleta.destaque direto: foi redesenhado com a cor nova.
    final icone = tester.widget<Icon>(find.byIcon(Icons.palette_outlined).last);
    expect(icone.color, CorPrincipal.verde.cor);
  });

  testWidgets('tamanho da letra e fonte valem para o programa todo', (
    tester,
  ) async {
    await _abrirApp(tester);
    await _abrirAparencia(tester);

    await tester.tap(find.text('120%'));
    await tester.pumpAndSettle();
    final mq = MediaQuery.of(tester.element(find.text('Fornecedores').first));
    expect(mq.textScaler.scale(10), closeTo(12, 0.001));

    await tester.tap(find.byKey(const ValueKey('aparenciaFonte-inter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Noto Serif (com serifa)').last);
    await tester.pumpAndSettle();
    expect(_tema(tester).textTheme.bodyMedium?.fontFamily, 'Noto Serif');

    await tester.tap(find.byKey(const Key('aparenciaPadrao')));
    await tester.pumpAndSettle();
    expect(_tema(tester).textTheme.bodyMedium?.fontFamily, 'Inter');
    expect(
      MediaQuery.of(tester.element(find.text('Fornecedores').first)).textScaler
          .scale(10),
      closeTo(10, 0.001),
    );
  });

  testWidgets('o menu lateral abre as outras telas', (tester) async {
    await _abrirApp(tester);

    await tester.tap(find.text('Categorias'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('novaCategoria')), findsOneWidget);
    expect(find.textContaining('Categorias'), findsWidgets);
  });

  group('salvo no computador', () {
    test('cada usuário guarda a sua aparência', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final ana = AparenciaController(prefs: prefs)..usarDoUsuario('Ana Souza');
      ana
        ..modo = ModoDoTema.escuro
        ..cor = CorPrincipal.azul
        ..fonte = FonteDoApp.notoSans
        ..tamanhoDaLetra = 1.2
        ..vidro = true;

      // Ao abrir de novo (login), vem a última escolha.
      final depois = AparenciaController(prefs: prefs);
      expect(depois.modo, ModoDoTema.escuro);
      expect(depois.cor, CorPrincipal.azul);

      // Outro usuário sem nada salvo fica com o que está na tela e muda só o dele.
      depois.usarDoUsuario('Bruno');
      depois.cor = CorPrincipal.rosa;
      final deNovoAna = AparenciaController(prefs: prefs)
        ..usarDoUsuario('ana souza');
      expect(deNovoAna.cor, CorPrincipal.azul);
      expect(deNovoAna.fonte, FonteDoApp.notoSans);
      expect(deNovoAna.tamanhoDaLetra, 1.2);
      expect(deNovoAna.vidro, isTrue);
    });

    test('valor estragado no arquivo fica no padrão', () async {
      SharedPreferences.setMockInitialValues({
        'aparencia.ultima':
            '{"modo":"roxo","cor":42,"tamanho":9,"vidro":"sim"}',
      });
      final a = AparenciaController(
        prefs: await SharedPreferences.getInstance(),
      );
      expect(a.modo, ModoDoTema.claro);
      expect(a.cor, CorPrincipal.roxo);
      expect(a.tamanhoDaLetra, 1.0);
      expect(a.vidro, isFalse);
    });
  });
}
