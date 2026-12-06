// nota-90-2026-12-05 · B8 — o separador de baixo do cliente que mostra os
// pedidos chamava-se "Entrega". Passou a "Pedidos" (em inglês "Orders"), de
// propósito: é lá que o cliente vê os pedidos todos, não só a entrega em curso.
import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/widgets/bora/bora_bottom_nav_v2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _barra({ValueChanged<BoraNavTab>? aoTocar}) => MaterialApp(
      home: Scaffold(
        bottomNavigationBar: BoraBottomNavV2(
          current: BoraNavTab.home,
          onTabChanged: aoTocar ?? (_) {},
        ),
      ),
    );

void main() {
  tearDown(() => BoraLang.notifier.value = AppLang.pt);

  testWidgets('o separador chama-se "Pedidos" e já não "Entrega"', (t) async {
    await t.pumpWidget(_barra());
    expect(find.text('Pedidos'), findsOneWidget);
    expect(find.text('Entrega'), findsNothing);
    // Os outros três ficam como estavam.
    expect(find.text('Início'), findsOneWidget);
    expect(find.text('Reservas'), findsOneWidget);
    expect(find.text('Perfil'), findsOneWidget);
  });

  testWidgets('tocar em "Pedidos" continua a abrir o separador dos pedidos',
      (t) async {
    BoraNavTab? tocado;
    await t.pumpWidget(_barra(aoTocar: (tab) => tocado = tab));
    await t.tap(find.text('Pedidos'));
    expect(tocado, BoraNavTab.delivery);
  });

  testWidgets('em inglês a barra diz "Orders" (e os outros três também)',
      (t) async {
    BoraLang.notifier.value = AppLang.en;
    await t.pumpWidget(_barra());
    expect(find.text('Orders'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Reservations'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('Pedidos'), findsNothing);
  });
}
