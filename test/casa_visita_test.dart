// 23/12/2026 — três trabalhos na mesma casa: um só "Concluir" e a conta toda.
import 'package:bora_app/models/casa_models.dart';
import 'package:bora_app/screens/handyman/casa_visita_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

CasaPedido _pedido({int pagoNaApp = 0}) => CasaPedido.fromJson({
      'id': 'p1',
      'estado': 'em_curso',
      'visita': {
        'itens': [
          {'id': 'p1', 'nome': 'Montar móvel médio', 'total_cents': 4000, 'em_dinheiro': true},
          {'id': 'p2', 'nome': 'Varão de cortinado', 'total_cents': 3000, 'em_dinheiro': pagoNaApp == 0},
          {'id': 'p3', 'nome': 'Montar estante', 'total_cents': 4000, 'em_dinheiro': true},
        ],
        'total_cents': 11000,
        'a_receber_cents': 11000 - pagoNaApp,
        'pago_na_app_cents': pagoNaApp,
      },
    });

Widget _app(void Function(BuildContext) aoTocar) => MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
              onPressed: () => aoTocar(context), child: const Text('abrir')),
        ),
      ),
    );

void main() {
  test('sem visita no servidor, o pedido fica como era', () {
    expect(CasaPedido.fromJson({'id': 'p1', 'visita': null}).visita, isNull);
  });

  testWidgets('acabou os três: fecham todos e o total é 110', (tester) async {
    CasaVisitaFecho? fecho;
    await tester.pumpWidget(_app((c) async =>
        fecho = await casaConfirmarVisita(c, _pedido().visita!)));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    final concluir = find.byKey(const Key('casa_visita_concluir'));
    expect(tester.widget<FilledButton>(concluir).onPressed, isNull);
    for (final id in ['p1', 'p2', 'p3']) {
      await tester.tap(find.byKey(Key('casa_visita_item_$id')));
      await tester.pump();
    }
    expect(find.text('110,00 €'), findsOneWidget);
    expect(find.byKey(const Key('casa_visita_quando')), findsNothing);
    await tester.ensureVisible(concluir);
    await tester.tap(concluir);
    await tester.pumpAndSettle();
    expect(fecho!.feitos, {'p1', 'p2', 'p3'});
    expect(fecho!.restoEm, isNull);
  });

  testWidgets('acabou só um: não fecha sem dizer quando volta para o resto',
      (tester) async {
    await tester.pumpWidget(
        _app((c) => casaConfirmarVisita(c, _pedido().visita!)));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('casa_visita_item_p1')));
    await tester.pump();
    expect(find.text('110,00 €'), findsNothing);
    expect(find.byKey(const Key('casa_visita_quando')), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('casa_visita_concluir')))
            .onPressed,
        isNull);
  });

  test('a conta é só dos que acabou', () {
    final v = _pedido().visita!.so({'p1'});
    expect(v.itens, hasLength(1));
    expect(v.aReceberCents, 4000);
  });

  testWidgets('o total final desconta o que já foi pago na app',
      (tester) async {
    await tester.pumpWidget(_app(
        (c) => casaMostrarTotalVisita(c, _pedido(pagoNaApp: 3000).visita!)));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Recebe 80,00 € em dinheiro'), findsOneWidget);
    expect(find.text('Já pago na app'), findsOneWidget);
    await tester.tap(find.byKey(const Key('casa_visita_fechar')));
    await tester.pumpAndSettle();
    expect(find.text('Recebe 80,00 € em dinheiro'), findsNothing);
  });
}
