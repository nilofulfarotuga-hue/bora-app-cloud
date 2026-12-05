// noite-farmacia-17-11 (3.1): a janela do MB WAY do pedido espera 4 minutos, o botão
// voltar do Android não a fecha sem perguntar e só fecha como pago quando o pedido fica pago.
// Pedido 1006af87 (16/11 14:03): a janela fechou 33 s depois do envio, o pedido foi cancelado
// e o cliente pagou às 14:04:47.
import 'package:bora_app/widgets/mbway_espera_pedido_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Resultado {
  bool? valor;
  bool fechou = false;
}

Future<_Resultado> _abrir(WidgetTester t, {required Future<String?> Function(String) ler, int segundos = 240}) async {
  final r = _Resultado();
  await t.pumpWidget(MaterialApp(
    home: Builder(
      builder: (ctx) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () async {
              r.valor = await showDialog<bool>(
                context: ctx,
                barrierDismissible: false,
                builder: (_) => MbwayEsperaPedidoDialog(
                  orderId: 'pedido-teste',
                  amount: 12.5,
                  segundos: segundos,
                  lerEstadoPagamento: ler,
                ),
              );
              r.fechou = true;
            },
            child: const Text('pagar'),
          ),
        ),
      ),
    ),
  ));
  await t.tap(find.text('pagar'));
  await t.pump();
  return r;
}

void main() {
  test('espera 4 minutos (o MB WAY leva ~4 min a chegar)', () {
    expect(mbwayEsperaPedidoSegundos, 240);
  });

  testWidgets('botão voltar não fecha: pergunta; "Continuar à espera" mantém a janela', (t) async {
    final r = await _abrir(t, ler: (_) async => 'pending');
    expect(find.textContaining('4:00'), findsOneWidget);
    await t.binding.handlePopRoute(); // botão voltar do Android
    await t.pump();
    expect(find.byKey(const Key('mbway_cancelar_confirmar')), findsOneWidget);
    await t.tap(find.byKey(const Key('mbway_continuar_espera')));
    await t.pump();
    expect(r.fechou, isFalse);
    expect(find.byKey(const Key('mbway_segundos')), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    expect(find.textContaining('3:55'), findsOneWidget);
    // fecha o teste sem deixar temporizadores: cancela de verdade
    await t.tap(find.byKey(const Key('mbway_cancelar')));
    await t.pump();
    await t.tap(find.byKey(const Key('mbway_cancelar_sim')));
    await t.pumpAndSettle();
    expect(r.fechou, isTrue);
    expect(r.valor, isFalse);
    await t.pump(const Duration(seconds: 5)); // deixa acabar os temporizadores
  });

  testWidgets('pedido fica pago → fecha como pago, mesmo com a pergunta aberta', (t) async {
    var estado = 'pending';
    final r = await _abrir(t, ler: (_) async => estado);
    await t.tap(find.byKey(const Key('mbway_cancelar')));
    await t.pump();
    expect(find.byKey(const Key('mbway_cancelar_confirmar')), findsOneWidget);
    estado = 'paid';
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(r.fechou, isTrue);
    expect(r.valor, isTrue);
    expect(find.byKey(const Key('mbway_cancelar_confirmar')), findsNothing);
    await t.pump(const Duration(seconds: 5));
  });

  // nota-90 (B1, 05/12/2026): 7 MB WAY recusados pela Stripe em 3 a 43 s desde 01/11
  // (pedidos 01e28f4a, 2faa329d, 8ae2a67d, f5077b06, 2250efca...). O servidor cancelava o
  // pedido e a janela continuava a contar até aos 4 minutos.
  testWidgets('a Stripe recusa (failed) → fecha logo sem pago, sem esperar os 4 minutos', (t) async {
    var estado = 'pending';
    final r = await _abrir(t, ler: (_) async => estado);
    await t.pump(const Duration(seconds: 4));
    expect(r.fechou, isFalse, reason: 'à espera, ainda não falhou');
    estado = 'failed';
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(r.fechou, isTrue);
    expect(r.valor, isFalse);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('pedido cancelado sem cobrança, com a pergunta aberta → fecha as duas', (t) async {
    var estado = 'pending';
    final r = await _abrir(t, ler: (_) async => estado);
    await t.tap(find.byKey(const Key('mbway_cancelar')));
    await t.pump();
    expect(find.byKey(const Key('mbway_cancelar_confirmar')), findsOneWidget);
    estado = 'cancelled_no_charge';
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(r.fechou, isTrue);
    expect(r.valor, isFalse);
    expect(find.byKey(const Key('mbway_cancelar_confirmar')), findsNothing);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('mostra o lembrete de aprovar na app MB WAY e a barra do tempo', (t) async {
    final r = await _abrir(t, ler: (_) async => 'pending', segundos: 3);
    expect(find.byKey(const Key('mbway_lembrete')), findsOneWidget);
    expect(find.textContaining('Aprova na app MB WAY'), findsOneWidget);
    expect(find.byKey(const Key('mbway_barra_tempo')), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(r.fechou, isTrue);
    await t.pump(const Duration(seconds: 5));
  });

  test('estados que já não vale a pena esperar', () {
    expect(mbwayPagamentoFalhou('failed'), isTrue);
    expect(mbwayPagamentoFalhou('cancelled_no_charge'), isTrue);
    expect(mbwayPagamentoFalhou('refunded'), isTrue);
    expect(mbwayPagamentoFalhou('pending'), isFalse);
    expect(mbwayPagamentoFalhou('paid'), isFalse);
    expect(mbwayPagamentoFalhou(null), isFalse);
  });

  test('tempo que falta em minutos e segundos', () {
    expect(mbwayTempoRestante(240), '4:00');
    expect(mbwayTempoRestante(235), '3:55');
    expect(mbwayTempoRestante(9), '0:09');
    expect(mbwayTempoRestante(-3), '0:00');
  });

  testWidgets('o tempo acaba → fecha sem pago', (t) async {
    final r = await _abrir(t, ler: (_) async => 'pending', segundos: 3);
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(r.fechou, isTrue);
    expect(r.valor, isFalse);
    await t.pump(const Duration(seconds: 5));
  });
}
