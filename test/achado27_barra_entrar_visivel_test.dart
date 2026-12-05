// achado-27 (05/12/2026, missão nota-90): na web publicada, o visitante que
// carregava em "Finalizar pedido" chegava ao ecrã de entrar com a barra de topo
// em branco: o título "Entrar ou criar conta" e a seta de voltar estavam lá,
// mas brancos sobre fundo branco (o tema põe as barras a branco-sobre-verde e
// este ecrã troca só o fundo). Este teste desenha a barra com o tema real.
import 'package:bora_app/config/app_colors.dart';
import 'package:bora_app/config/app_theme.dart';
import 'package:bora_app/screens/client_login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Diferença de brilho entre duas cores (0 = iguais, 1 = preto contra branco).
double _contraste(Color a, Color b) => (a.computeLuminance() - b.computeLuminance()).abs();

void main() {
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
