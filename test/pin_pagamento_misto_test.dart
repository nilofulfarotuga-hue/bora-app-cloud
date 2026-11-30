// 30/11/2026 (missão pin-pagamento-misto). Caso real: pedido 531f02be (Isabel,
// Continente) pago 27,19 € com saldo Bora e 0,33 € em dinheiro; o estafeta
// fechou a entrega SEM o código porque a app só olhava para
// payment_method == 'cash'. Regra do Danilo: se qualquer parte foi paga online
// (saldo, tokens, crédito de menu, cartão/MB Way) só fecha com o código; só o
// pedido 100% em dinheiro fecha sem código. Igual a
// public.order_precisa_codigo_regra no servidor.
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/utils/conta_curta_dinheiro.dart';
import 'package:bora_app/widgets/admin/admin_codigo_entrega_section.dart';
import 'package:bora_app/widgets/payments/conta_curta_dinheiro_texto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

OrderModel _pedido({
  PaymentMethod pagamento = PaymentMethod.cash,
  double total = 27.52,
  double? cashTotalDue,
  int saldo = 0,
  int tokens = 0,
  int credito = 0,
  int cartao = 0,
}) {
  return OrderModel(
    id: '531f02be-dd20-4835-b986-a5108f8f0bfa',
    total: total,
    cashTotalDue: cashTotalDue,
    serviceType: OrderServiceType.storeShopping,
    orderType: OrderType.nonPartnerPurchase,
    status: OrderStatus.onTheWay,
    paymentMethod: pagamento,
    walletAppliedCents: saldo,
    tokensAppliedValueCents: tokens,
    menuCreditAppliedCents: credito,
    stripeChargeCents: cartao,
    vendorName: 'Continente',
  );
}

void main() {
  group('regra pede código (igual ao servidor)', () {
    test('100% dinheiro fecha sem código', () {
      expect(precisaCodigoEntregaRegra(paymentMethod: PaymentMethod.cash),
          isFalse);
      expect(_pedido().precisaCodigoEntrega, isFalse);
      expect(_pedido().pagoEmParteOnline, isFalse);
    });

    test('dinheiro + saldo só fecha com código (caso 531f02be)', () {
      final o = _pedido(saldo: 2719, cashTotalDue: 0.33);
      expect(o.precisaCodigoEntrega, isTrue);
      expect(o.pagoEmParteOnline, isTrue);
    });

    test('dinheiro + tokens só fecha com código', () {
      expect(_pedido(tokens: 250).precisaCodigoEntrega, isTrue);
    });

    test('dinheiro + crédito de menu só fecha com código', () {
      expect(_pedido(credito: 300).precisaCodigoEntrega, isTrue);
    });

    test('dinheiro + cartão (stripe_charge_cents) só fecha com código', () {
      expect(_pedido(cartao: 120).precisaCodigoEntrega, isTrue);
    });

    test('cartão e MB Way só fecham com código', () {
      expect(_pedido(pagamento: PaymentMethod.card).precisaCodigoEntrega,
          isTrue);
      expect(_pedido(pagamento: PaymentMethod.mbway).precisaCodigoEntrega,
          isTrue);
      // Cartão não é "pago em parte online": esse aviso é só do dinheiro.
      expect(_pedido(pagamento: PaymentMethod.card).pagoEmParteOnline, isFalse);
    });

    test('fromSupabase lê stripe_charge_cents e as outras colunas', () {
      final o = OrderModel.fromSupabase({
        'id': '531f02be-dd20-4835-b986-a5108f8f0bfa',
        'status': 'onTheWay',
        'service_type': 'storeShopping',
        'payment_method': 'cash',
        'price': 27.52,
        'wallet_applied_cents': 2719,
        'tokens_applied_value_cents': 0,
        'menu_credit_applied_cents': 0,
        'stripe_charge_cents': 0,
        'cash_total_due': 0.33,
      });
      expect(o.precisaCodigoEntrega, isTrue);
      final soCartao = OrderModel.fromSupabase({
        'id': '00000000-0000-4000-8000-00000000c4a1',
        'status': 'onTheWay',
        'payment_method': 'cash',
        'price': 10.0,
        'stripe_charge_cents': 500,
      });
      expect(soCartao.stripeChargeCents, 500);
      expect(soCartao.precisaCodigoEntrega, isTrue);
      expect(soCartao.toSupabase()['stripe_charge_cents'], 500);
    });
  });

  group('aviso ao estafeta', () {
    test('cobra só o cash_total_due do servidor e pede o código', () {
      final t = avisoCodigoPagoOnline(_pedido(saldo: 2719, cashTotalDue: 0.33));
      expect(t, isNotNull);
      expect(t, contains('0,33'));
      expect(t, contains('pede o código'));
    });

    test('tudo pago online: não cobra nada mas pede o código', () {
      final t = avisoCodigoPagoOnline(
          _pedido(total: 10, saldo: 1000, cashTotalDue: 0));
      expect(t, contains('Não cobras nada'));
    });

    test('100% dinheiro e cartão não mostram aviso', () {
      expect(avisoCodigoPagoOnline(_pedido()), isNull);
      expect(avisoCodigoPagoOnline(_pedido(pagamento: PaymentMethod.card)),
          isNull);
    });

    testWidgets('o cartão do estafeta mostra o aviso no pedido misto',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ContaCurtaDinheiroTexto(
              order: _pedido(saldo: 2719, cashTotalDue: 0.33)),
        ),
      ));
      expect(find.byKey(const Key('aviso_codigo_pago_online')), findsOneWidget);
      expect(find.byKey(const Key('conta_curta_dinheiro')), findsOneWidget);
    });

    testWidgets('100% dinheiro não mostra aviso nem conta', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: ContaCurtaDinheiroTexto(order: _pedido())),
      ));
      expect(find.byKey(const Key('aviso_codigo_pago_online')), findsNothing);
    });
  });

  group('painel admin: Fecha com código', () {
    test('sim/não e o motivo', () {
      final misto = {
        'payment_method': 'cash',
        'wallet_applied_cents': 2719,
      };
      expect(AdminCodigoEntregaSection.fechaComCodigo(misto), isTrue);
      expect(AdminCodigoEntregaSection.motivo(misto), contains('saldo Bora'));
      final dinheiro = {'payment_method': 'cash'};
      expect(AdminCodigoEntregaSection.fechaComCodigo(dinheiro), isFalse);
      expect(AdminCodigoEntregaSection.motivo(dinheiro), '100% em dinheiro');
      expect(
          AdminCodigoEntregaSection.fechaComCodigo({'payment_method': 'mbway'}),
          isTrue);
      expect(
          AdminCodigoEntregaSection.fechaComCodigo(
              {'payment_method': 'cash', 'tokens_applied_value_cents': 250}),
          isTrue);
    });

    testWidgets('mostra sim e as tentativas de código', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AdminCodigoEntregaSection(
            order: const {
              'id': '531f02be-dd20-4835-b986-a5108f8f0bfa',
              'payment_method': 'cash',
              'wallet_applied_cents': 2719,
            },
            carregarTentativas: (_) async => [
              {'pin_ok': false, 'created_at': '2026-11-30T10:00:00Z'},
              {'pin_ok': true, 'created_at': '2026-11-30T10:01:00Z'},
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Fecha com código: sim'), findsOneWidget);
      expect(find.textContaining('2 (1 certa, 1 errada)'), findsOneWidget);
    });
  });
}
