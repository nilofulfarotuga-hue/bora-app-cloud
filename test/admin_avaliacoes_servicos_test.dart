// Painel: avaliações dos serviços e horas do lembrete/fecho (25/12/2026).
import 'package:bora_app/screens/admin/admin_avaliacoes_servicos_screen.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('horas: só inteiros de 1 a 168', () {
    expect(lerHorasFecho(' 24 '), 24);
    for (final mau in ['', '0', '169', '-2', '1,5', 'x']) {
      expect(lerHorasFecho(mau), isNull, reason: mau);
    }
  });

  test('está no menu do painel, uma vez', () {
    expect(
        adminMenuAllItems()
            .where((i) => i.id == 'clientes_avaliacoes_servicos'),
        hasLength(1));
  });

  testWidgets('mostra nota, comentário e gorjeta; muda as horas e relê',
      (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final horas = <String, int>{'carwash_auto_confirm_hours': 24};
    final listas = <Map<String, dynamic>>[];
    await tester.pumpWidget(MaterialApp(
      home: AdminAvaliacoesServicosScreen(rpc: (fn, p) async {
        if (fn == 'get_setting') return horas[p['p_key']];
        if (fn == 'admin_update_setting') {
          horas[p['p_key'] as String] = p['p_value'] as int;
          return null;
        }
        listas.add(p);
        return [
          {
            'categoria': 'lavagem',
            'id': 'x',
            'quando': '2026-12-25T18:00:00Z',
            'cliente': 'Cliente Teste',
            'profissional': 'Rui',
            'nota': 4,
            'comentario': 'ficou bom',
            'gorjeta_cents': 200,
            'gorjeta_estado': 'succeeded',
          }
        ];
      }),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Cliente Teste → Rui'), findsOneWidget);
    expect(find.textContaining('ficou bom'), findsOneWidget);
    expect(find.textContaining('Gorjeta 2,00'), findsOneWidget);

    await tester.tap(find.text('Só 3 estrelas ou menos'));
    await tester.pumpAndSettle();
    expect(listas.last['p_max_nota'], 3);

    await tester.tap(find.byKey(const ValueKey('carwash_auto_confirm_hours')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '36');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(horas['carwash_auto_confirm_hours'], 36);
    expect(find.text('36 h'), findsOneWidget);
  });
}
