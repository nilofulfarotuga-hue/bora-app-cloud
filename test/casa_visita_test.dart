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
          {'id': 'p1', 'nome': 'Montar móvel médio', 'total_cents': 4000},
          {'id': 'p2', 'nome': 'Varão de cortinado', 'total_cents': 3000},
          {'id': 'p3', 'nome': 'Montar estante', 'total_cents': 4000},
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

  testWidgets('concluir pergunta uma vez e mostra cada trabalho e o total',
      (tester) async {
    bool? resposta;
    await tester.pumpWidget(_app((c) async =>
        resposta = await casaConfirmarVisita(c, _pedido().visita!)));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Acabaste os 3 trabalhos?'), findsOneWidget);
    expect(find.text('40,00 €'), findsNWidgets(2));
    expect(find.text('30,00 €'), findsOneWidget);
    expect(find.text('110,00 €'), findsOneWidget);
    await tester.tap(find.byKey(const Key('casa_visita_concluir')));
    await tester.pumpAndSettle();
    expect(resposta, isTrue);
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
