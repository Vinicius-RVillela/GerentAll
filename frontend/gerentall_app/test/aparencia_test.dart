import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerentall_app/api/api_cliente.dart';
import 'package:gerentall_app/app.dart';
import 'package:gerentall_app/tema.dart';
import 'package:gerentall_app/widgets/relogio.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoio/sessoes.dart';

Future<void> _abrirApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final falso = MockClient((_) async => http.Response('[]', 200));
  await tester.pumpWidget(GerentAllApp(
    api: ApiCliente(cliente: falso, baseUrl: 'https://api.teste'),
    relogioAoVivo: false,
    sessaoInicial: sessaoAdmin,
  ));
  await tester.pumpAndSettle();
}

Brightness _brilhoAtual(WidgetTester tester) =>
    Theme.of(tester.element(find.text('Fornecedores').first)).brightness;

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

  testWidgets('começa no modo escuro, com janelas de vidro', (tester) async {
    await _abrirApp(tester);

    expect(_brilhoAtual(tester), Brightness.dark);
    expect(_temVidro(tester), isTrue);
  });

  testWidgets('o interruptor liga e desliga o modo escuro', (tester) async {
    await _abrirApp(tester);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(_brilhoAtual(tester), Brightness.light);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(_brilhoAtual(tester), Brightness.dark);
  });

  testWidgets('o botão troca as janelas entre vidro e comum', (tester) async {
    await _abrirApp(tester);

    await tester.tap(find.text('Comum'));
    await tester.pumpAndSettle();
    expect(_temVidro(tester), isFalse);

    await tester.tap(find.text('Vidro'));
    await tester.pumpAndSettle();
    expect(_temVidro(tester), isTrue);
  });

  testWidgets('o menu lateral abre as outras telas', (tester) async {
    await _abrirApp(tester);

    await tester.tap(find.text('Categorias'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('novaCategoria')), findsOneWidget);
    expect(find.text('Cadastros  /  '), findsNothing); // é um TextSpan
    expect(find.textContaining('Categorias'), findsWidgets);
  });

  testWidgets('botão do visual todo branco liga o claro e o escuro desliga ele', (tester) async {
    await _abrirApp(tester);
    final elemento = find.text('Fornecedores').first;

    await tester.tap(find.byKey(const Key('modoBranco')));
    await tester.pumpAndSettle();
    expect(_brilhoAtual(tester), Brightness.light);
    expect(CoresGerentAll.of(tester.element(elemento)).fundo, [Colors.white, Colors.white]);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(_brilhoAtual(tester), Brightness.dark);
    final botao = tester.widget<IconButton>(find.byKey(const Key('modoBranco')));
    expect(botao.isSelected, isFalse);
  });
}
