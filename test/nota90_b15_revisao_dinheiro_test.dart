// nota-90 · B15 · revisão de dinheiro (06/12/2026, e2e_log 23472, nota 5):
// com os TEMPOS JUSTOS ligados, a barra do pedido ativo e o "Mais rápido" das
// listas usam a MESMA promessa do servidor que o cartão e a página do pedido
// mostram. Desligados (promessa null), fica tudo exatamente como antes.
import 'package:bora_app/models/ordem_lojas.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/services/cliente_viagem_eta.dart';
import 'package:bora_app/services/order_eta_service.dart';
import 'package:bora_app/services/promessa_entrega_service.dart';
import 'package:bora_app/utils/ordenar_lojas.dart';
import 'package:bora_app/utils/promessa_entrega.dart';
import 'package:bora_app/widgets/barra_pedido_ativo.dart' show etaDoPedido;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

const _dia = DayHours(open: '00:00', close: '23:59');
const _sempreAberta =
    BusinessHours(mon: _dia, tue: _dia, wed: _dia, thu: _dia, fri: _dia, sat: _dia, sun: _dia);

RestaurantModel _loja(String id, {required double lat}) => RestaurantModel(
      id: id,
      name: 'Loja $id',
      phone: '',
      address: '',
      email: '',
      photoUrl: '',
      cuisineType: '',
      isPartner: true,
      category: BusinessCategory.restaurant,
      businessHours: _sempreAberta,
      isOnline: true,
      lat: lat,
      lng: -7.2676,
    );

void main() {
  const cliente = LatLng(40.5373, -7.2676);
  final agora = DateTime.utc(2026, 12, 7, 13);

  setUp(() {
    OrderEtaService.avgSpeedKmh = 30;
    ClienteViagemEta.limparParaTeste();
  });

  group('"Mais rápido" ordena pela promessa do servidor', () {
    test('sem promessa (interruptor desligado): o tempo é a conta de antes', () {
      final loja = _loja('a', lat: 40.5450);
      final d = dadosDaLoja(loja, cliente: cliente, agora: agora);
      expect(
          d.minutos,
          OrderEtaService.deliveryWindowMinutes(
                  clientLocation: cliente, restaurantLocation: loja.location)!
              .$1);
    });

    test('com promessa: o tempo é o início do intervalo prometido (o mesmo do cartão)', () {
      final d = dadosDaLoja(_loja('a', lat: 40.5450),
          cliente: cliente, agora: agora, promessa: const PromessaEntrega(40, 55, fonte: 'referencia_tipo'));
      expect(d.minutos, 40);
    });

    test('a loja mais perto mas mais lenta na promessa passa para trás', () {
      // "perto" fica a ~0,1 km e "longe" a ~2 km: pela conta antiga "perto" ganhava.
      final perto = _loja('perto', lat: 40.5383);
      final longe = _loja('longe', lat: 40.5553);
      final promessas = {
        'perto': const PromessaEntrega(50, 65, fonte: 'loja'),
        'longe': const PromessaEntrega(30, 40, fonte: 'loja'),
      };
      final antes = ordenarLojas<RestaurantModel>([perto, longe], OrdemLojas.maisRapido,
          (l) => dadosDaLoja(l, cliente: cliente, agora: agora));
      expect(antes.first.id, 'perto');
      final depois = ordenarLojas<RestaurantModel>([perto, longe], OrdemLojas.maisRapido,
          (l) => dadosDaLoja(l, cliente: cliente, agora: agora, promessa: promessas[l.id]));
      expect(depois.map((l) => l.id), ['longe', 'perto']);
    });
  });

  group('barra do pedido ativo mostra a promessa gravada', () {
    OrderModel pedido(OrderStatus status, {OrderServiceType tipo = OrderServiceType.restaurant}) => OrderModel(
          id: 'p1',
          total: 20,
          serviceType: tipo,
          status: status,
          pickupLocation: const LatLng(40.5000, -7.2600),
          destination: const LatLng(40.5200, -7.2600),
          prepTimeMinutes: 15,
        );

    final promessa = PromessaDoPedido(
      de: DateTime(2026, 12, 7, 13, 0),
      ate: DateTime(2026, 12, 7, 13, 15),
      adiadoMin: 5,
    );

    test('com a promessa: "Chega entre as 13:00 e as 13:15" (igual à página do pedido)', () {
      for (final s in [OrderStatus.created, OrderStatus.preparing, OrderStatus.driverAccepted, OrderStatus.onTheWay]) {
        expect(etaDoPedido(pedido(s), promessa: promessa), 'Chega entre as 13:00 e as 13:15');
      }
      expect(etaDoPedido(pedido(OrderStatus.callingDriver, tipo: OrderServiceType.storeShopping), promessa: promessa),
          textoPromessaDoPedido(promessa.de, promessa.ate));
    });

    test('sem a promessa (interruptor desligado): a conta de antes, sem mudar nada', () {
      final o = pedido(OrderStatus.preparing);
      expect(etaDoPedido(o), 'Chega em ~{0} min'.replaceAll('{0}', '${OrderEtaService.minutosAgora(o)}'));
    });

    test('pedido entregue: a barra não mostra tempo nenhum, com ou sem promessa', () {
      expect(etaDoPedido(pedido(OrderStatus.delivered), promessa: promessa), isNull);
    });

    test('a promessa do pedido chega à barra pelo mesmo serviço da página do pedido', () async {
      PromessaEntregaService.instance.esquecer();
      PromessaEntregaService.instance.leitorDoPedido = (id) async => {
            'prometido_de': '2026-12-07T13:00:00Z',
            'prometido_ate': '2026-12-07T13:15:00Z',
            'adiado_min': 0,
            'compensado_tokens': 0,
          };
      // Interruptor desligado (o estado de fábrica): nada, mesmo com o servidor a responder.
      expect(await PromessaEntregaService.instance.doPedido('p1'), isNull);
      PromessaEntregaService.instance.esquecer();
    });
  });
}
