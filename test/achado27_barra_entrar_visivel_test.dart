// achado-27 (05/12/2026, missão nota-90): na web publicada, o visitante que
// carregava em "Finalizar pedido" chegava ao ecrã de entrar com a barra de topo
// em branco: o título "Entrar ou criar conta" e a seta de voltar estavam lá,
// mas brancos sobre fundo branco (o tema põe as barras a branco-sobre-verde e
// este ecrã troca só o fundo). Este teste desenha a barra com o tema real.
import 'dart:io';

import 'package:bora_app/config/app_colors.dart';
import 'package:bora_app/config/app_theme.dart';
import 'package:bora_app/screens/client_login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Diferença de brilho entre duas cores (0 = iguais, 1 = preto contra branco).
double _contraste(Color a, Color b) => (a.computeLuminance() - b.computeLuminance()).abs();

/// Barras de topo (`AppBar(...)`) de fundo claro que não dizem a cor dos
/// ícones: herdam o branco do tema e a seta/fechar deixa de se ver.
List<String> _barrasClarasSemCorDeIcones() {
  final claro = RegExp(
      r'backgroundColor:\s*(AppColors\.(surface|background|white|surfaceAlt)|Colors\.white|Colors\.transparent)\b');
  // Barras que desenham a sua própria seta e o seu próprio título.
  const comDesenhoProprio = {'lib/screens/client/assistant/amigo_screen.dart'};
  final achadas = <String>[];
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
    final caminho = f.path.replaceAll(r'\', '/');
    if (!caminho.endsWith('.dart') || comDesenhoProprio.contains(caminho)) continue;
    final s = f.readAsStringSync();
    for (final m in RegExp(r'\bAppBar\(').allMatches(s)) {
      var i = m.end, fundo = 1;
      while (i < s.length && fundo > 0) {
        if (s[i] == '(') fundo++;
        if (s[i] == ')') fundo--;
        i++;
      }
      final bloco = s.substring(m.start, i);
      if (claro.hasMatch(bloco) && !bloco.contains('iconTheme')) {
        achadas.add('$caminho:${'\n'.allMatches(s.substring(0, m.start)).length + 1}');
      }
    }
  }
  return achadas;
}

void main() {
  test('achado-28 — nenhuma barra de fundo claro herda os ícones brancos do tema', () {
    expect(AppTheme.lightTheme.appBarTheme.iconTheme?.color, Colors.white,
        reason: 'se o tema mudar, esta vigia pode sair');
    expect(_barrasClarasSemCorDeIcones(), isEmpty,
        reason: 'junta iconTheme: IconThemeData(color: <cor escura>) a estas barras');
  });

  for (final (nome, barra) in <(String, PreferredSizeWidget)>[
    ('fundo branco, só foregroundColor (como estava)', AppBar(backgroundColor: Colors.white, foregroundColor: Colors.black)),
  ]) {
    testWidgets('achado-28 — prova do defeito: $nome dá seta branca com o tema da app', (t) async {
      await t.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: const Scaffold(body: SizedBox())));
      t.state<NavigatorState>(find.byType(Navigator)).push(
          MaterialPageRoute<void>(builder: (_) => Scaffold(appBar: barra, body: const SizedBox())));
      await t.pumpAndSettle();
      final seta = find.descendant(of: find.byType(AppBar), matching: find.byType(Icon));
      expect(IconTheme.of(t.element(seta)).color, Colors.white,
          reason: 'é por isto que cada barra clara tem de dizer a cor dos ícones');
    });
  }

  testWidgets('o título e a seta de voltar veem-se sobre o fundo claro', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: const Scaffold(body: SizedBox()),
    ));
    // Abre por cima, como no carrinho: assim a barra ganha a seta de voltar.
    final nav = t.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(appBar: barraEntrarOuCriarConta(), body: const SizedBox()),
    ));
    await t.pumpAndSettle();

    final barra = t.widget<AppBar>(find.byType(AppBar));
    final fundo = barra.backgroundColor!;
    expect(fundo, AppColors.surface);

    final titulo = t.renderObject<RenderParagraph>(find.text('Entrar ou criar conta'));
    final corTitulo = titulo.text.style!.color!;
    expect(_contraste(corTitulo, fundo), greaterThan(0.5),
        reason: 'título $corTitulo sobre fundo $fundo não se lê');

    final seta = find.descendant(of: find.byType(AppBar), matching: find.byType(Icon));
    expect(seta, findsOneWidget, reason: 'tem de haver seta de voltar');
    final corSeta = IconTheme.of(t.element(seta)).color!;
    expect(_contraste(corSeta, fundo), greaterThan(0.5),
        reason: 'seta $corSeta sobre fundo $fundo não se vê');
  });
}
