// Missão pedido-agendado-pronto-2026-12-03: a hora marcada é a chegada ao
// cliente; a loja tem de ter PRONTO = marcada − viagem − 10 min (aos 5 min mais
// próximos) e o estafeta é chamado 5 min antes do pronto (27/12/2026).
import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/services/pedido_agendado_pronto_service.dart';
import 'package:bora_app/utils/pedido_agendado_pronto.dart';
import 'package:bora_app/widgets/horas_pedido_agendado.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 03/12/2026 20:00 em Lisboa (inverno: UTC+0).
  final entrega = DateTime.utc(2026, 12, 3, 20, 0);

  group('viagem loja → cliente (30 km/h, 3 a 60 min, 10 sem distância)', () {
    test('0,5 km → 3 min (mínimo)', () {
      expect(viagemLojaClienteMinutos(0.5), 3);
    });
    test('2,7 km → 6 min', () {
      expect(viagemLojaClienteMinutos(2.7), 6);
    });
    test('2,749 km (caso Boom! Burger) → 6 min', () {
      expect(viagemLojaClienteMinutos(2.749), 6);
    });
    test('2,0 km → 4 min certos (sem erro de arredondamento)', () {
      expect(viagemLojaClienteMinutos(2.0), 4);
    });
    test('8 km → 16 min', () {
      expect(viagemLojaClienteMinutos(8), 16);
    });
    test('45 km → 60 min (máximo)', () {
      expect(viagemLojaClienteMinutos(45), 60);
    });
    test('sem distância (null ou 0) → 10 min', () {
      expect(viagemLojaClienteMinutos(null), 10);
      expect(viagemLojaClienteMinutos(0), 10);
    });
  });

  group('hora de PRONTO', () {
    DateTime? pronto(double? km) =>
        horaProntoAgendado(scheduledFor: entrega, distanciaKm: km);

    test('caso de hoje: 20:00, 2,749 km → pronto 19:45, chamada 19:40', () {
      final p = pronto(2.749)!;
      expect(p, DateTime.utc(2026, 12, 3, 19, 45)); // 19:44 → 19:45
      expect(chamarEstafetaAgendado(p), DateTime.utc(2026, 12, 3, 19, 40));
    });
    test('0,5 km → 19:47 arredonda para 19:45', () {
      expect(pronto(0.5), DateTime.utc(2026, 12, 3, 19, 45));
    });
    test('2,7 km → 19:44 arredonda para 19:45', () {
      expect(pronto(2.7), DateTime.utc(2026, 12, 3, 19, 45));
    });
    test('8 km → 19:34 arredonda para 19:35', () {
      expect(pronto(8), DateTime.utc(2026, 12, 3, 19, 35));
    });
    test('sem distância → 19:40', () {
      expect(pronto(null), DateTime.utc(2026, 12, 3, 19, 40));
    });
    test('arredondamento: 2,5 min a meio sobe, abaixo desce', () {
      // 5 km = 10 min de viagem + 10 = 19:40 certo.
      expect(pronto(5), DateTime.utc(2026, 12, 3, 19, 40));
      // 20:02:30 − 20 min = 19:42:30 → meio caminho → sobe para 19:45.
      expect(
          horaProntoAgendado(
              scheduledFor: DateTime.utc(2026, 12, 3, 20, 2, 30),
              distanciaKm: null),
          DateTime.utc(2026, 12, 3, 19, 45));
      // 19:42 → desce para 19:40.
      expect(
          horaProntoAgendado(
              scheduledFor: DateTime.utc(2026, 12, 3, 20, 2),
              distanciaKm: null),
          DateTime.utc(2026, 12, 3, 19, 40));
    });
    test('a hora que a loja prometeu (ready_at_promised) manda', () {
      final prometida = DateTime.utc(2026, 12, 3, 19, 20);
      expect(
          horaProntoAgendado(
              scheduledFor: entrega,
              distanciaKm: 2.749,
              readyAtPromised: prometida),
          prometida);
    });
    test('sem hora marcada não há hora de pronto', () {
      expect(horaProntoAgendado(scheduledFor: null, distanciaKm: 3), isNull);
    });
  });

  group('texto do cartão', () {
    tearDown(() => BoraLang.notifier.value = AppLang.pt);

    test('loja (PT-PT): as duas horas', () {
      expect(textoHorasAgendadoLoja(entrega, DateTime.utc(2026, 12, 3, 19, 45)),
          'Entrega ao cliente às 20:00 · Ter PRONTO às 19:45');
    });
    test('loja em inglês (ex.: Jyosmi)', () {
      BoraLang.notifier.value = AppLang.en;
      expect(textoHorasAgendadoLoja(entrega, DateTime.utc(2026, 12, 3, 19, 45)),
          'Delivery to customer at 20:00 · Have it READY by 19:45');
    });
    test('hora de Lisboa no verão (UTC+1)', () {
      expect(
          textoHorasAgendadoLoja(DateTime.utc(2026, 7, 3, 19, 0),
              DateTime.utc(2026, 7, 3, 18, 45)),
          'Entrega ao cliente às 20:00 · Ter PRONTO às 19:45');
    });
    test('painel admin (PT-BR): duas horas e quando chama o entregador', () {
      expect(
          textoHorasAgendadoPainel(entrega, DateTime.utc(2026, 12, 3, 19, 45)),
          'Entrega ao cliente às 20:00 · Ter PRONTO às 19:45 '
          '(entregador chamado às 19:40, hora de Lisboa)');
    });
    test('sem hora de pronto: só a entrega', () {
      expect(textoHorasAgendadoLoja(entrega, null),
          'Entrega ao cliente às 20:00');
    });
  });

  group('widget HorasPedidoAgendado', () {
    tearDown(() {
      PedidoAgendadoProntoService.rpcParaTestes = null;
      PedidoAgendadoProntoService.limparCache();
    });

    testWidgets('mostra logo a conta local e troca pela do servidor',
        (tester) async {
      PedidoAgendadoProntoService.rpcParaTestes =
          (_) async => '2026-12-03T19:50:00+00:00';
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: HorasPedidoAgendado(
              orderId: 'p1', entrega: entrega, distanciaKm: 2.749),
        ),
      ));
      expect(find.text('Entrega ao cliente às 20:00 ·'), findsOneWidget);
      expect(find.text('Ter PRONTO às 19:45'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Ter PRONTO às 19:50'), findsOneWidget);
      expect(find.text('Ter PRONTO às 19:45'), findsNothing);
    });

    testWidgets('servidor em baixo: fica a conta local', (tester) async {
      PedidoAgendadoProntoService.rpcParaTestes =
          (_) async => throw Exception('sem rede');
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: HorasPedidoAgendado(
              orderId: 'p2', entrega: entrega, distanciaKm: 2.749),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Entrega ao cliente às 20:00 ·'), findsOneWidget);
      expect(find.text('Ter PRONTO às 19:45'), findsOneWidget);
    });

    testWidgets('painel sem distância e sem servidor: só a entrega',
        (tester) async {
      PedidoAgendadoProntoService.rpcParaTestes = (_) async => null;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: HorasPedidoAgendado(
              orderId: 'p3',
              entrega: entrega,
              painelAdmin: true,
              usarContaLocal: false),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Entrega ao cliente às 20:00 (hora de Lisboa)'),
          findsOneWidget);
    });
  });
}
