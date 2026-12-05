import 'package:bora_app/widgets/partner/mais_tempo_chips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 05/12/2026 — "+2/+5/+10/+15 min" num pedido já aceite. Servidor falso.
void main() {
  Widget app(PedirMaisTempo pedir, {String? prontoAs}) => MaterialApp(
        home: Scaffold(
          body: MaisTempoChips(orderId: 'p1', prontoAs: prontoAs, pedir: pedir),
        ),
      );

  testWidgets('mostra as 4 opções', (tester) async {
    await tester.pumpWidget(app((_, __) async => {'ok': true}));
    for (final m in MaisTempoChips.opcoes) {
      expect(find.byKey(Key('mais_tempo_$m')), findsOneWidget);
    }
    expect(find.text('Precisa de mais tempo?'), findsOneWidget);
  });

  testWidgets('+5 chama o servidor com 5 min e mostra a hora nova', (tester) async {
    final chamadas = <String>[];
    await tester.pumpWidget(app((id, m) async {
      chamadas.add('$id:$m');
      return {'ok': true, 'pronto_as': '12:40'};
    }, prontoAs: '12:35'));
    expect(find.text('Pronto às 12:35 · precisa de mais tempo?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('mais_tempo_5')));
    await tester.pumpAndSettle();

    expect(chamadas, ['p1:5']);
    expect(find.text('Pronto às 12:40 · precisa de mais tempo?'), findsOneWidget);
  });

  testWidgets('estafeta já chamado: avisa e não muda a hora', (tester) async {
    await tester.pumpWidget(app((_, __) async => {'ok': false, 'error': 'estafeta_ja_chamado'},
        prontoAs: '12:35'));
    await tester.tap(find.byKey(const Key('mais_tempo_10')));
    await tester.pumpAndSettle();

    expect(find.text('O estafeta já foi chamado. Fale com ele pelo pedido.'), findsOneWidget);
    expect(find.text('Pronto às 12:35 · precisa de mais tempo?'), findsOneWidget);
  });
}
