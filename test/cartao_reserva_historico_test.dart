// Missão cartao-reserva-terminar-2026-12-08 — painel admin: o que aconteceu à
// reserva no cartão de um pedido que já não está reservado (cobrado/liberado).
import 'package:bora_app/widgets/admin/reserva_cartao_admin.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('rotuloHistoricoReservaAdmin', () {
    test('pedido sem reserva: não mostra nada', () {
      expect(rotuloHistoricoReservaAdmin(null), isNull);
      expect(rotuloHistoricoReservaAdmin({'reserva_cents': null}), isNull);
    });

    test('reserva cobrada: valor e "cobrado em"', () {
      final t = rotuloHistoricoReservaAdmin({
        'reserva_cents': 2310,
        'reserva_capturada_em': '2026-12-08T12:30:00Z',
        'reserva_libertada_em': null,
      });
      expect(t, contains('€ 23,10'));
      expect(t, contains('cobrado em 08/12'));
    });

    test('reserva liberada: valor e "o cliente não pagou nada"', () {
      final t = rotuloHistoricoReservaAdmin({
        'reserva_cents': 1500,
        'reserva_capturada_em': null,
        'reserva_libertada_em': '2026-12-08T12:30:00Z',
      });
      expect(t, contains('€ 15,00'));
      expect(t, contains('reserva liberada em 08/12'));
      expect(t, contains('não pagou nada'));
    });

    test('reserva ainda por tratar', () {
      expect(rotuloHistoricoReservaAdmin({'reserva_cents': 900}),
          contains('ainda por cobrar ou liberar'));
    });
  });

  testWidgets('a linha aparece só quando o pedido teve reserva', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          HistoricoReservaCartaoAdmin(
            orderId: 'com',
            lerReserva: (_) async => {
              'reserva_cents': 2310,
              'reserva_capturada_em': '2026-12-08T12:30:00Z',
            },
          ),
          HistoricoReservaCartaoAdmin(
            orderId: 'sem',
            lerReserva: (_) async => {'reserva_cents': null},
          ),
        ]),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('reserva_historico_admin')), findsOneWidget);
    expect(find.textContaining('cobrado em'), findsOneWidget);
  });

  testWidgets('sem colunas ou sem rede: não rebenta nem mostra nada', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HistoricoReservaCartaoAdmin(
          orderId: 'x',
          lerReserva: (_) async => throw Exception('coluna não existe'),
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('reserva_historico_admin')), findsNothing);
  });
}
