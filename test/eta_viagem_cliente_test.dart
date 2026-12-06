import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/services/cliente_viagem_eta.dart';
import 'package:bora_app/services/order_eta_service.dart';
import 'package:bora_app/widgets/barra_pedido_ativo.dart' show etaDoPedido;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// Pedido do Danilo (04/12/2026 tarde, ponto 3): em todos os pedidos (um ou
/// vários) a hora estimada vai-se recalculando — loja a preparar, estafeta a
/// caminho, paragens antes — e o cliente vê sempre a estimativa atualizada.
void main() {
  const loja = LatLng(40.5000, -7.2600);
  const cliente = LatLng(40.5200, -7.2600); // ~2,2 km
  const estafetaPerto = LatLng(40.5180, -7.2600); // ~220 m do cliente

  setUp(() {
    OrderEtaService.avgSpeedKmh = 30;
    ClienteViagemEta.limparParaTeste();
  });

  OrderModel pedido(OrderStatus status,
          {int? preparacao, OrderServiceType tipo = OrderServiceType.restaurant}) =>
      OrderModel(
        id: 'p1',
        total: 20,
        serviceType: tipo,
        status: status,
        pickupLocation: loja,
        destination: cliente,
        prepTimeMinutes: preparacao,
      );

  group('paragens antes da entrega (vários pedidos)', () {
    final agora = DateTime(2026, 12, 4, 20, 0);

    test('a caminho com 2 entregas antes: conta a hora da viagem, não só a distância', () {
      final o = pedido(OrderStatus.onTheWay);
      final semViagem = OrderEtaService.minutesRemaining(o, driverPos: estafetaPerto, now: agora)!;
      expect(semViagem, 5);
      final comViagem = OrderEtaService.minutesRemaining(o,
          driverPos: estafetaPerto, now: agora, etaViagem: agora.add(const Duration(minutes: 23)))!;
      expect(comViagem, 25);
      final hora = OrderEtaService.horaChegada(o,
          driverPos: estafetaPerto, now: agora, etaViagem: agora.add(const Duration(minutes: 23)))!;
      expect(hora, agora.add(const Duration(minutes: 25)));
    });

    test('a viagem nunca encurta a conta da distância', () {
      final o = pedido(OrderStatus.driverAccepted);
      final base = OrderEtaService.minutesRemaining(o, now: agora)!;
      final comViagem = OrderEtaService.minutesRemaining(o,
          now: agora, etaViagem: agora.add(const Duration(minutes: 1)))!;
      expect(comViagem, base);
    });

    test('sem estafeta (loja a preparar) a viagem não entra', () {
      final o = pedido(OrderStatus.preparing, preparacao: 15);
      expect(
          OrderEtaService.minutesRemaining(o,
              now: agora, etaViagem: agora.add(const Duration(minutes: 90))),
          OrderEtaService.minutesRemaining(o, now: agora));
    });

    test('a barra do pedido ativo mostra a mesma conta', () {
      final o = pedido(OrderStatus.onTheWay);
      final eta = etaDoPedido(o,
          driverPos: estafetaPerto, etaViagem: DateTime.now().add(const Duration(minutes: 23)));
      expect(eta, contains('25'));
    });
  });

  group('loja a preparar: desconta o que já passou', () {
    test('20 min de preparação, 10 já passados: baixa 10 min (nunca abaixo de 5)', () {
      final o = pedido(OrderStatus.preparing, preparacao: 20);
      final inicio = OrderEtaService.minutosAgora(o)!;
      final depois = OrderEtaService.minutosAgora(o, naFase: const Duration(minutes: 10))!;
      expect(inicio - depois, 10);
      expect(OrderEtaService.minutosAgora(o, naFase: const Duration(hours: 3)), 5);
    });

    test('o rótulo do ecrã de acompanhamento usa a mesma conta da barra', () {
      final o = pedido(OrderStatus.preparing, preparacao: 20);
      const fase = Duration(minutes: 10);
      final m = OrderEtaService.minutosAgora(o, naFase: fase)!;
      expect(OrderEtaService.label(o, naFase: fase), 'Chega em ~$m min');
      expect(etaDoPedido(o, naFase: fase), contains('$m'));
    });

    test('estafeta a caminho: não desconta (manda a posição dele)', () {
      final o = pedido(OrderStatus.onTheWay);
      expect(
          OrderEtaService.minutosAgora(o,
              driverPos: estafetaPerto, naFase: const Duration(minutes: 30)),
          OrderEtaService.minutesRemaining(o, driverPos: estafetaPerto));
    });
  });

  group('leitura da viagem no servidor', () {
    test('lê paragens antes e hora; sem viagem ativa não guarda nada', () {
      final v = viagemDoMeuPedidoDe({
        'ok': true,
        'ativo': true,
        'paragens_antes': 2,
        'entregas_antes': 1,
        'eta': '2026-12-04T20:25:00Z',
        'tempo_estimado': false,
      })!;
      expect(v.paragensAntes, 2);
      expect(v.entregasAntes, 1);
      expect(v.estimado, isFalse);
      expect(v.etaComParagensAntes, DateTime.utc(2026, 12, 4, 20, 25).toLocal());
      expect(
          viagemDoMeuPedidoDe({'ok': true, 'ativo': true, 'paragens_antes': 0, 'eta': '2026-12-04T20:25:00Z'})!
              .etaComParagensAntes,
          isNull);
      expect(viagemDoMeuPedidoDe({'ok': true, 'ativo': false}), isNull);
      expect(viagemDoMeuPedidoDe(null), isNull);
    });

    test('pergunta no máximo uma vez por minuto e esquece quando sai', () async {
      var chamadas = 0;
      ClienteViagemEta.rpcParaTeste = (fn, params) async {
        chamadas++;
        expect(fn, 'cliente_viagem_do_pedido');
        expect(params['p_order_id'], 'p1');
        return {'ok': true, 'ativo': true, 'paragens_antes': 1, 'entregas_antes': 1, 'eta': '2026-12-04T20:25:00Z'};
      };
      addTearDown(() => ClienteViagemEta.rpcParaTeste = null);
      final t0 = DateTime(2026, 12, 4, 20, 0);
      await ClienteViagemEta.ler('p1', agora: t0);
      await ClienteViagemEta.ler('p1', agora: t0.add(const Duration(seconds: 30)));
      expect(chamadas, 1);
      expect(ClienteViagemEta.de('p1')?.paragensAntes, 1);
      await ClienteViagemEta.ler('p1', agora: t0.add(const Duration(minutes: 1)));
      expect(chamadas, 2);
      ClienteViagemEta.esquecer('p1');
      expect(ClienteViagemEta.de('p1'), isNull);
    });

    test('Favor e agendado não usam a viagem', () {
      expect(viagemContaParaOPedido(pedido(OrderStatus.onTheWay)), isTrue);
      expect(viagemContaParaOPedido(pedido(OrderStatus.onTheWay, tipo: OrderServiceType.errand)), isFalse);
      expect(viagemContaParaOPedido(pedido(OrderStatus.preparing)), isFalse);
      expect(viagemContaParaOPedido(pedido(OrderStatus.delivered)), isFalse);
    });
  });
}
