// Gorjeta sem limite no ecrã (missão erros-visitante-2026-12-15, ponto 4).
//
// Cicatriz (relatório forcar-erro-2026-12-15, folha 1): o campo "Outro valor"
// aceitava 999999 € e o carrinho mostrava "Total a pagar 1000009,67 €". O
// servidor trava em `tip_max_cents` (50 €), por isso não se cobrava — mas o
// ecrã mentia.
//
// O que se prova aqui:
//  - escrever acima do máximo deixa a gorjeta NO máximo e diz qual é;
//  - o máximo vem de onde o servidor o lê (get_setting('tip_max_cents')), com
//    o mesmo valor por defeito (5000);
//  - um máximo mais baixo esconde os botões acima dele;
//  - o painel admin mostra o limite.
import 'package:bora_app/screens/admin/admin_gorjetas_screen.dart';
import 'package:bora_app/services/tip_service.dart';
import 'package:bora_app/widgets/tip_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<List<int>> _abre(WidgetTester t, {int maximo = 5000}) async {
  final emitidos = <int>[];
  await t.pumpWidget(MaterialApp(
    home: Scaffold(
      body: TipSelector(
        onChanged: emitidos.add,
        lerMaximo: () async => maximo,
      ),
    ),
  ));
  await t.pumpAndSettle();
  return emitidos;
}

void main() {
  testWidgets('999999 € fica em 50 € e o ecrã diz o máximo', (t) async {
    final emitidos = await _abre(t);
    expect(find.text('Máximo 50 €'), findsOneWidget);

    await t.enterText(find.byType(TextField), '999999');
    await t.pump();

    expect(emitidos.last, 5000);
    expect(find.text('A gorjeta máxima é 50 €. Fica 50 €.'), findsOneWidget);
  });

  testWidgets('dentro do limite passa como foi escrito', (t) async {
    final emitidos = await _abre(t);
    await t.enterText(find.byType(TextField), '12,5');
    await t.pump();
    expect(emitidos.last, 1250);
    expect(find.textContaining('A gorjeta máxima'), findsNothing);
  });

  testWidgets('o máximo do servidor manda: 2 € esconde os botões de 3 € e 5 €',
      (t) async {
    final emitidos = await _abre(t, maximo: 200);
    expect(find.text('€1'), findsOneWidget);
    expect(find.text('€2'), findsOneWidget);
    expect(find.text('€3'), findsNothing);
    expect(find.text('€5'), findsNothing);
    await t.enterText(find.byType(TextField), '7');
    await t.pump();
    expect(emitidos.last, 200);
  });

  test('o máximo lê-se como o servidor: número, texto, ou 5000 por defeito', () {
    expect(TipService.maximoPorDefeitoCents, 5000);
    expect(TipService.lerMaximoCents(5000), 5000);
    expect(TipService.lerMaximoCents('3000'), 3000);
    expect(TipService.lerMaximoCents(null), 5000);
    expect(TipService.lerMaximoCents('lixo'), 5000);
    expect(TipService.lerMaximoCents(0), 5000);
  });

  testWidgets('o painel admin mostra o limite da gorjeta', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: LinhaGorjetaMaxima(cents: 5000)),
    ));
    expect(find.text('Gorjeta máxima: 50,00 € por gorjeta.'), findsOneWidget);
    expect(textoGorjetaMaxima(null), contains('valor padrão'));
  });
}
