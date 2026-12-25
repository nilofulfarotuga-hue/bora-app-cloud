// 25/12/2026: o Danilo abriu o painel no telemóvel em modo escuro e a letra
// ficou clara em cima de cartões brancos. O painel fica sempre claro; o resto
// da app continua no modo que a pessoa escolheu.
import 'dart:io';

import 'package:bora_app/config/bora_tema.dart';
import 'package:bora_app/services/aparencia.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _nav = GlobalKey<NavigatorState>();

Widget _app(NavigatorObserver obs, {String inicio = '/'}) => ListenableBuilder(
      listenable: Aparencia.instance,
      builder: (_, __) => MaterialApp(
        navigatorKey: _nav,
        theme: temaDados(Aparencia.instance.claro),
        darkTheme: temaDados(Aparencia.instance.escuro!),
        themeMode: Aparencia.instance.modo,
        navigatorObservers: [obs],
        initialRoute: inicio,
        routes: {
          '/': (_) => const Scaffold(body: Text('casa')),
          '/admin': (_) => const Scaffold(body: Text('painel')),
          '/admin/predio': (_) => const Scaffold(body: Text('predio')),
        },
      ),
    );

Brightness _brilho(WidgetTester t, String texto) =>
    Theme.of(t.element(find.text(texto))).brightness;

void main() {
  setUp(() => Aparencia.instance.definirParaTeste(
      visualV2: true, modoEscuro: true, escolha: EscolhaAparencia.escuro));
  tearDown(Aparencia.instance.definirParaTeste);

  testWidgets('modo escuro: painel e o que abre por cima ficam claros; ao sair volta o escuro', (t) async {
    await t.pumpWidget(_app(PainelSempreClaro()));
    expect(_brilho(t, 'casa'), Brightness.dark);

    _nav.currentState!.pushNamed('/admin');
    await t.pumpAndSettle();
    expect(_brilho(t, 'painel'), Brightness.light);

    // ecrã sem nome (é assim que o menu do painel abre quase todos)
    _nav.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('ficha'))));
    await t.pumpAndSettle();
    expect(_brilho(t, 'ficha'), Brightness.light);

    showDialog<void>(
        context: _nav.currentContext!,
        builder: (_) => const AlertDialog(content: Text('janela')));
    await t.pumpAndSettle();
    expect(_brilho(t, 'janela'), Brightness.light);

    _nav.currentState!.popUntil((r) => r.isFirst);
    await t.pumpAndSettle();
    expect(_brilho(t, 'casa'), Brightness.dark);
    expect(Aparencia.instance.escolha, EscolhaAparencia.escuro);
  });

  testWidgets('link direto para um ecrã do painel também abre claro', (t) async {
    await t.pumpWidget(_app(PainelSempreClaro(), inicio: '/admin/predio'));
    await t.pumpAndSettle();
    expect(_brilho(t, 'predio'), Brightness.light);
  });

  test('a app liga o vigia ao Navigator', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('painelSempreClaro,'));
  });
}
