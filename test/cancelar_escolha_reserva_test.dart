// Missão cancelar-escolha-reserva-2026-11-30 (ordem do Danilo de 30/11/2026 05:09).
// B1: o cliente escolhe sempre para onde vai o dinheiro (saldo Bora primeiro) e o painel mostra
//     a escolha, deixa o admin escolher e diz a taxa da Stripe que a Bora perde ao devolver ao cartão.
// B2: cartão só reservado ('authorized'), por cobrar — a app conta-o como pago e diz "reservado".
// Tudo sem rede: nada chama a Stripe nem o Supabase.
import 'dart:io';

import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/screens/admin/_admin_cancel_order_dialog.dart';
import 'package:bora_app/services/admin/admin_order_service.dart';
import 'package:bora_app/services/admin/previsao_cancelamento.dart';
import 'package:bora_app/services/taxas_cancelamento.dart';
import 'package:bora_app/widgets/admin/destino_reembolso_admin.dart';
import 'package:bora_app/widgets/admin/reserva_cartao_admin.dart';
import 'package:bora_app/widgets/aviso_cartao_reservado.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _pedido({String pagamento = 'paid', String estado = 'callingDriver'}) => {
      'id': 'def452f4-0000-4000-8000-000000000001',
      'status': estado,
      'service_type': 'storeShopping',
      'order_type': 'nonPartnerPurchase',
      'payment_method': 'card',
      'payment_status': pagamento,
      'price': 23.10,
      'vendor_name': 'Continente',
      'is_partner_store': false,
      'items': const [],
    };

PrevisaoCancelamento _previsao({
  String metodo = 'card',
  bool reservado = false,
  int stripe = 2310,
  int saldoNoMeio = 0,
  int? taxa = 60,
  String? escolha,
}) =>
    PrevisaoCancelamento.fromJson({
      'previsao': true,
      'payment_method': metodo,
      'reservado': reservado,
      'reserva_cents': reservado ? 2310 : 0,
      'meio': {'stripe_cents': reservado ? 0 : stripe, 'saldo_cents': saldoNoMeio},
      'carteira': {'saldo_cents': reservado ? 0 : stripe + saldoNoMeio},
      'taxa_stripe_cents': taxa,
      'escolha_cliente': escolha,
    });

void main() {
  group('B2 — o modelo do pedido lê o cartão reservado', () {
    test("'authorized' conta como pago para a app e fica marcado como reservado", () {
      final o = OrderModel.fromSupabase(_pedido(pagamento: 'authorized'));
      expect(o.paymentStatus, PaymentStatus.paid,
          reason: 'o cliente já fez a parte dele: o resto da app trata-o como pago');
      expect(o.cartaoSoReservado, isTrue);
    });

    test("'paid' não é reserva; estado desconhecido continua a cair em pendente", () {
      expect(OrderModel.fromSupabase(_pedido()).cartaoSoReservado, isFalse);
      final estranho = OrderModel.fromSupabase(_pedido(pagamento: 'cancelled_no_charge'));
      expect(estranho.paymentStatus, PaymentStatus.pending);
      expect(estranho.cartaoSoReservado, isFalse);
    });

    test('reler o pedido a partir do próprio mapa não perde o "reservado"', () {
      final o = OrderModel.fromSupabase(_pedido(pagamento: 'authorized'));
      expect(o.toSupabase()['payment_status'], 'authorized');
      final outraVez = OrderModel.fromSupabase(
          {...o.toSupabase(), 'status': 'driverAccepted'});
      expect(outraVez.cartaoSoReservado, isTrue);
      // quando o servidor passa a dizer 'paid' (cobrado), o sinal sai
      final cobrado = OrderModel.fromSupabase(
          {...o.toSupabase(), 'payment_status': 'paid'});
      expect(cobrado.cartaoSoReservado, isFalse);
      expect(cobrado.paymentStatus, PaymentStatus.paid);
    });
  });

  group('B2 — o cliente vê "reservado"', () {
    testWidgets('aviso aparece com o cartão reservado e some quando é cobrado ou o pedido acaba',
        (tester) async {
      Future<void> mostra(OrderModel o) => tester.pumpWidget(
          MaterialApp(home: Scaffold(body: AvisoCartaoReservado(order: o))));
      await mostra(OrderModel.fromSupabase(
          {..._pedido(pagamento: 'authorized'), 'is_partner_store': true}));
      expect(find.byKey(const Key('aviso_cartao_reservado')), findsOneWidget);
      expect(find.textContaining('se cancelares antes, não pagas nada'), findsOneWidget);
      // 31/12/2026: onde o estafeta compra, só se cobra depois do talão
      await mostra(OrderModel.fromSupabase(
          {..._pedido(pagamento: 'authorized'), 'is_partner_store': false}));
      expect(find.textContaining('Só cobramos depois da compra feita'), findsOneWidget);
      await mostra(OrderModel.fromSupabase(_pedido()));
      expect(find.byKey(const Key('aviso_cartao_reservado')), findsNothing);
      await mostra(OrderModel.fromSupabase(_pedido(pagamento: 'authorized', estado: 'cancelled')));
      expect(find.byKey(const Key('aviso_cartao_reservado')), findsNothing);
    });

    test('linha "Pagamento": Cartão (reservado) enquanto não é cobrado', () {
      expect(rotuloPagamentoDoPedido(OrderModel.fromSupabase(_pedido(pagamento: 'authorized'))),
          'Cartão (reservado)');
      expect(rotuloPagamentoDoPedido(OrderModel.fromSupabase(_pedido())), 'Cartão');
    });
  });

  group('B1 — a taxa de cancelamento mostrada vem do servidor', () {
    const total = 23.10;
    test('sem estafeta e com a taxa a zero: "Grátis" (antes dizia sempre €1,00)', () {
      const t = TaxasCancelamento.padrao;
      for (final s in [OrderStatus.created, OrderStatus.preparing, OrderStatus.callingDriver]) {
        expect(t.rotulo(s, total), 'Grátis');
      }
      expect(t.rotulo(OrderStatus.driverAccepted, total), '€2,50');
      expect(t.rotulo(OrderStatus.onTheWay, total), '100% (€23,10)');
      expect(t.rotulo(OrderStatus.delivered, total), '—');
    });

    test('se o servidor voltar a cobrar antes do estafeta, o ecrã mostra esse valor', () {
      const t = TaxasCancelamento(antesDoEstafetaEur: 1.5);
      expect(t.rotulo(OrderStatus.callingDriver, total), '€1,50');
      expect(t.taxaEur(OrderStatus.callingDriver, total), 1.5);
    });

    test('o rastreio já não tem a taxa fixa no código e lê as do servidor', () {
      final src = File('lib/screens/order_tracking_screen.dart').readAsStringSync();
      expect(src, isNot(contains("return '€1,00';")));
      expect(src, contains('TaxasCancelamento.ler()'));
      expect(src, contains('taxas.rotulo(widget.order.status, widget.order.total)'));
    });
  });

  group('B1 — painel: para onde vai o dinheiro', () {
    test('lê a escolha do cliente do campo novo ou do motivo ("DINHEIRO PARA: …")', () {
      expect(destinoEscolhidoPeloCliente('carteira'), 'carteira');
      expect(destinoEscolhidoPeloCliente('meio'), 'meio');
      expect(destinoEscolhidoPeloCliente(null, motivo: 'client_request: engano. DINHEIRO PARA: SALDO BORA'),
          'carteira');
      expect(destinoEscolhidoPeloCliente(null, motivo: 'client_request: engano. DINHEIRO PARA: CARTAO'), 'meio');
      expect(destinoEscolhidoPeloCliente(null, motivo: 'client_request: engano'), isNull);
      expect(destinoEscolhidoPeloCliente('lua'), isNull);
    });

    test('o caso da Isabel: 23,10 € no cartão, a Bora perde 0,60 € se devolver ao cartão', () {
      final p = _previsao(escolha: 'carteira');
      expect(p.temEscolha, isTrue);
      expect(p.avisoTaxa, 'A Bora perde € 0,60 de taxa da Stripe se devolver ao cartão.');
      expect(p.detalheCarteira, contains('€ 23,10 no saldo, na hora'));
      expect(p.tituloMeio, 'Devolver ao cartão');
      expect(p.detalheMeio, '€ 23,10 ao cartão, 5 a 10 dias úteis.');
      expect(p.destinoInicial(), 'carteira', reason: 'vem marcada a escolha do cliente');
      expect(_previsao().destinoInicial(), 'meio', reason: 'sem escolha vale o meio original (regra 10/10)');
    });

    test('MB Way volta normalmente na hora; taxa por ler não inventa número', () {
      final p = _previsao(metodo: 'mbway', taxa: null, saldoNoMeio: 300);
      expect(p.tituloMeio, 'Devolver ao MB Way');
      expect(p.detalheMeio, contains('normalmente na hora'));
      expect(p.detalheMeio, isNot(contains('dias')));
      expect(p.detalheMeio, contains('€ 3,00 que voltam ao saldo'));
      expect(p.avisoTaxa, contains('não foi possível ler o valor'));
    });

    test('cartão só reservado ou sem nada na Stripe: não há escolha nem taxa', () {
      expect(_previsao(reservado: true).temEscolha, isFalse);
      expect(_previsao(reservado: true).avisoTaxa, isNull);
      expect(_previsao(stripe: 0).temEscolha, isFalse);
    });

    testWidgets('mostra a escolha do cliente, as duas opções, o aviso da taxa e avisa a mudança',
        (tester) async {
      final mudou = <String?>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DestinoReembolsoAdmin(
              orderId: 'p1',
              escolhaDoCliente: 'carteira',
              carregar: (_) async => _previsao(),
              onMudou: mudou.add,
            ),
          ),
        ),
      ));
      expect(find.byKey(const Key('destino_a_ler')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('O cliente escolheu: saldo Bora'), findsOneWidget);
      expect(find.text('Saldo Bora do cliente'), findsOneWidget);
      expect(find.text('Devolver ao cartão'), findsOneWidget);
      expect(find.text('A Bora perde € 0,60 de taxa da Stripe se devolver ao cartão.'), findsOneWidget);
      expect(mudou, ['carteira'], reason: 'começa na escolha do cliente');
      await tester.tap(find.byKey(const Key('destino_opcao_meio')));
      await tester.pump();
      expect(mudou.last, 'meio');
    });

    testWidgets('cartão reservado: explica que cancelar libera a reserva e não manda escolha',
        (tester) async {
      final mudou = <String?>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DestinoReembolsoAdmin(
            orderId: 'p1',
            carregar: (_) async => _previsao(reservado: true),
            onMudou: mudou.add,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('destino_reservado')), findsOneWidget);
      expect(find.textContaining('Cancelar libera a reserva'), findsOneWidget);
      expect(find.byKey(const Key('destino_opcao_carteira')), findsNothing);
      expect(mudou, [null]);
    });

    testWidgets('servidor sem resposta: sem escolha, e diz que volta ao meio original', (tester) async {
      final mudou = <String?>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DestinoReembolsoAdmin(
            orderId: 'p1',
            carregar: (_) async => throw Exception('função antiga no ar'),
            onMudou: mudou.add,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('destino_indisponivel')), findsOneWidget);
      expect(mudou, [null]);
    });

    testWidgets('o diálogo de cancelar do admin mostra o bloco num pedido de cartão e não em dinheiro',
        (tester) async {
      Future<void> abre(Map<String, dynamic> pedido) => tester.pumpWidget(MaterialApp(
            home: Scaffold(
              body: AdminCancelOrderDialog(
                order: pedido,
                escolhaDoCliente: 'carteira',
                carregarPrevisao: (_) async => _previsao(),
              ),
            ),
          ));
      await abre({'id': 'p1', 'payment_method': 'card', 'payment_status': 'paid', 'total': 23.10});
      await tester.pumpAndSettle();
      expect(find.text('Para onde vai o dinheiro'), findsOneWidget);
      expect(find.text('O cliente escolheu: saldo Bora'), findsOneWidget);
      await abre({'id': 'p2', 'payment_method': 'cash', 'payment_status': 'pending', 'total': 10});
      await tester.pumpAndSettle();
      expect(find.text('Para onde vai o dinheiro'), findsNothing);
    });

    test('resumo depois de cancelar: saldo Bora, reserva liberada, ou o de sempre', () {
      expect(
          AdminOrderService.resumoDoCancelamento({
            'refund_destination': 'carteira',
            'carteira': {'result': 'succeeded', 'cents': 2310},
          }),
          'Pedido cancelado. € 23,10 já estão no saldo Bora do cliente (sem reembolso na Stripe).');
      expect(
          AdminOrderService.resumoDoCancelamento({'reserva_libertada': true, 'reserva_cents': 2310}),
          contains('A reserva no cartão foi liberada (€ 23,10)'));
      expect(
          AdminOrderService.resumoDoCancelamento({
            'refund_destination': 'carteira',
            'carteira': {'result': 'failed', 'cents': 0},
          }),
          contains('FALHOU'));
      expect(AdminOrderService.resumoDoCancelamento({'refund_destination': 'meio'}), isNull);
      expect(AdminOrderService.resumoDoCancelamento({'idempotent': true, 'reserva_libertada': true}), isNull);
    });
  });

  group('B2 — painel: cartão reservado', () {
    test('o estado aparece em palavras de gente', () {
      expect(rotuloEstadoPagamentoAdmin('authorized'), 'Reservado no cartão (ainda não cobrado)');
      expect(rotuloEstadoPagamentoAdmin('paid'), 'paid');
      expect(rotuloEstadoPagamentoAdmin(null), '—');
    });

    test('o que o admin lê depois de carregar num botão', () {
      expect(resumoDaAcaoNaReserva({'ok': true, 'acao': 'capturada', 'cents': 2310}),
          'Cobrado € 23,10 no cartão do cliente. O pedido está pago.');
      expect(resumoDaAcaoNaReserva({'ok': true, 'acao': 'libertada', 'reservado_cents': 2310}),
          contains('o cliente não paga nada'));
      expect(resumoDaAcaoNaReserva({'ok': true, 'acao': 'falhou_definitivo', 'erro': 'reserva caiu'}),
          contains('O pedido foi cancelado'));
      expect(resumoDaAcaoNaReserva({'ok': false, 'error': 'forbidden'}), contains('forbidden'));
      expect(resumoDaAcaoNaReserva(null), contains('sem resposta'));
    });

    testWidgets('pedido vivo: "Cobrar agora" chama capturar; pedido cancelado: "Liberar reserva" chama libertar',
        (tester) async {
      final chamadas = <String>[];
      Future<void> mostra(String estado) => tester.pumpWidget(MaterialApp(
            home: Scaffold(
              body: ReservaCartaoAdmin(
                orderId: 'p1',
                statusDoPedido: estado,
                lerReserva: (_) async => {
                  'reserva_cents': 2310,
                  'reserva_expira_em': '2026-12-04T10:00:00Z',
                  'reserva_tentativas': 2,
                  'reserva_erro': 'stripe_500',
                },
                chamar: (acao, id) async {
                  chamadas.add('$acao:$id');
                  return {'ok': true, 'acao': acao == 'capturar' ? 'capturada' : 'libertada', 'cents': 2310};
                },
              ),
            ),
          ));
      await mostra('driverAccepted');
      await tester.pumpAndSettle();
      expect(find.textContaining('€ 23,10 reservados'), findsOneWidget);
      expect(find.byKey(const Key('reserva_erro')), findsOneWidget);
      expect(find.byKey(const Key('reserva_btn_liberar')), findsNothing);
      await tester.tap(find.byKey(const Key('reserva_btn_cobrar')));
      await tester.pumpAndSettle();
      expect(find.text('Cobrar agora?'), findsOneWidget, reason: 'cobrar pede confirmação');
      expect(chamadas, isEmpty);
      await tester.tap(find.text('Cobrar'));
      await tester.pumpAndSettle();
      expect(chamadas, ['capturar:p1']);

      await mostra('cancelled');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reserva_btn_cobrar')), findsNothing);
      await tester.tap(find.byKey(const Key('reserva_btn_liberar')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Liberar'));
      await tester.pumpAndSettle();
      expect(chamadas.last, 'libertar:p1');
    });
  });
}
