// Missão pedido-agendado-pronto-2026-12-03, adendo do Danilo (03/12 21:16):
// secção "Agendados" do painel da loja (pela hora de PRONTO, com contagem),
// e linha do lembrete à loja no painel admin.
import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/models/order_service_type.dart';
import 'package:bora_app/services/pedido_agendado_pronto_service.dart';
import 'package:bora_app/widgets/horas_pedido_agendado.dart';
import 'package:bora_app/widgets/partner/agendados_contagem.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

OrderModel _pedido(String id,
        {DateTime? agendado,
        OrderStatus status = OrderStatus.preparing,
        double km = 2.749,
        OrderServiceType tipo = OrderServiceType.restaurant}) =>
    OrderModel(
      id: id,
      total: 20,
      serviceType: tipo,
      status: status,
      isPartnerStore: true,
      vendorName: 'Boom! Burger',
      distanceKm: km,
      scheduledFor: agendado,
    );

void main() {
  final as20 = DateTime.utc(2026, 12, 3, 20, 0); // pronto 19:45
  final as1930 = DateTime.utc(2026, 12, 3, 19, 30); // pronto 19:15

  tearDown(() {
    BoraLang.notifier.value = AppLang.pt;
    PedidoAgendadoProntoService.rpcParaTestes = null;
    PedidoAgendadoProntoService.limparCache();
  });

  group('separar os agendados', () {
    test('aceites vão para Agendados, pela hora de PRONTO', () {
      final g = separarAgendados([
        _pedido('a', agendado: as20),
        _pedido('agora'),
        _pedido('b', agendado: as1930),
      ]);
      expect(g.agora.map((o) => o.id), ['agora']);
      expect(g.agendados.map((o) => o.id), ['b', 'a']);
    });
    test('por aceitar fica em cima (tem de tocar para aceitar)', () {
      final g = separarAgendados(
          [_pedido('novo', agendado: as20, status: OrderStatus.created)]);
      expect(g.agora.map((o) => o.id), ['novo']);
      expect(g.agendados, isEmpty);
    });
    test('já levantado pelo estafeta volta à lista normal', () {
      final g = separarAgendados(
          [_pedido('ia', agendado: as20, status: OrderStatus.pickedUp)]);
      expect(g.agendados, isEmpty);
    });
    test('levantamento na loja (takeaway) não entra', () {
      final g = separarAgendados([
        _pedido('tk', agendado: as20, tipo: OrderServiceType.takeaway)
      ]);
      expect(g.agendados, isEmpty);
    });
    test('loja que não é de comida fica como estava', () {
      final g = separarAgendados([_pedido('f', agendado: as20)],
          lojaNaoComida: true);
      expect(g.agora.map((o) => o.id), ['f']);
      expect(g.agendados, isEmpty);
    });
  });

  group('contagem para ter PRONTO', () {
    final pronto = DateTime.utc(2026, 12, 3, 19, 45);
    test('faltam 25 min', () {
      expect(textoFaltaPronto(pronto, DateTime.utc(2026, 12, 3, 19, 20)),
          'Faltam 25 min para ter PRONTO');
    });
    test('30 s em falta ainda conta 1 min', () {
      expect(textoFaltaPronto(pronto, DateTime.utc(2026, 12, 3, 19, 44, 30)),
          'Faltam 1 min para ter PRONTO');
    });
    test('mais de uma hora: 2 h 05 min', () {
      expect(textoFaltaPronto(pronto, DateTime.utc(2026, 12, 3, 17, 40)),
          'Faltam 2 h 05 min para ter PRONTO');
    });
    test('passou da hora', () {
      expect(textoFaltaPronto(pronto, DateTime.utc(2026, 12, 3, 19, 50)),
          'Já devia estar PRONTO (19:45)');
    });
    test('em inglês', () {
      BoraLang.notifier.value = AppLang.en;
      expect(textoFaltaPronto(pronto, DateTime.utc(2026, 12, 3, 19, 20)),
          '25 min left to have it READY');
      expect(textoFaltaPronto(pronto, DateTime.utc(2026, 12, 3, 19, 50)),
          'Should already be READY (19:45)');
    });

    testWidgets('faixa usa a hora do servidor quando chega', (tester) async {
      PedidoAgendadoProntoService.rpcParaTestes =
          (_) async => '2026-12-03T19:50:00+00:00';
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Column(children: [
            const CabecalhoAgendados(quantos: 1),
            ContagemProntoAgendado(
              pedido: _pedido('p1', agendado: as20),
              agora: () => DateTime.utc(2026, 12, 3, 19, 20),
            ),
          ]),
        ),
      ));
      expect(find.text('Agendados (1)'), findsOneWidget);
      expect(find.text('Faltam 25 min para ter PRONTO'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Faltam 30 min para ter PRONTO'), findsOneWidget);
      // O relógio de 20 s é cancelado ao sair.
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('painel admin: lembrete à loja', () {
    test('texto com a hora de Lisboa e o preparo', () {
      expect(textoLembreteLojaAdmin(DateTime.utc(2026, 12, 3, 19, 25), 20),
          'Lembrete à loja enviado às 19:25 (preparo de 20 min)');
      expect(textoLembreteLojaAdmin(null, null),
          'Lembrete à loja ("começa agora"): ainda não enviado');
    });

    testWidgets('lê a tabela de lembretes', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: LembreteLojaAdmin(
            orderId: 'p1',
            carregar: (_) async => {
              'enviado_em': '2026-07-03T18:25:00+00:00',
              'preparo_min': 20,
            },
          ),
        ),
      ));
      await tester.pumpAndSettle();
      // Verão: UTC+1.
      expect(find.text('Lembrete à loja enviado às 19:25 (preparo de 20 min)'),
          findsOneWidget);
    });
  });
}
