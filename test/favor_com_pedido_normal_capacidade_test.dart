// 31/12/2026 — caso real: o Danilo tinha um Favor em curso, tocou-lhe um pedido
// do Pingo Doce e o botão Aceitar falhava. A app bloqueava antes de chamar o
// servidor, que desde 14/12 já deixa juntar um Favor a pedidos normais.
import 'package:bora_app/dispatch/driver_capacity_service.dart';
import 'package:bora_app/models/driver_model.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

OrderModel _pedido(OrderServiceType tipo) => OrderModel(
      id: 'novo',
      total: 43.44,
      serviceType: tipo,
      status: OrderStatus.callingDriver,
      createdAt: DateTime.utc(2026, 12, 31, 13, 44),
      vendorName: 'Pingo Doce',
      paymentMethod: PaymentMethod.card,
      customerName: 'Cliente Teste',
      pickupLocation: const LatLng(40.5507, -7.2470),
      destination: const LatLng(40.5355, -7.2702),
    );

DriverModel _estafeta(List<OrderServiceType> emCurso, {bool online = true}) =>
    DriverModel(
      id: 'estafeta',
      name: 'Estafeta Teste',
      location: const LatLng(40.5379, -7.2676),
      vehicleType: VehicleType.car,
      isOnline: online,
      activeAssignments: [
        for (var i = 0; i < emCurso.length; i++)
          DriverAssignmentInfo(
            orderId: 'ativo-$i',
            serviceType: emCurso[i],
            isPartnerOrder: false,
          ),
      ],
    );

void main() {
  final capacidade = DriverCapacityService();
  const favor = OrderServiceType.errand;
  const mercado = OrderServiceType.storeShopping;

  test('com um Favor em curso aceita o pedido do mercado', () {
    expect(capacidade.canAssignOrder(_estafeta([favor]), _pedido(mercado)),
        isTrue);
  });

  test('com um pedido do mercado em curso aceita um Favor', () {
    expect(capacidade.canAssignOrder(_estafeta([mercado]), _pedido(favor)),
        isTrue);
  });

  test('nunca 2 Favores juntos', () {
    expect(capacidade.canAssignOrder(_estafeta([favor]), _pedido(favor)),
        isFalse);
    expect(
        capacidade.canAssignOrder(_estafeta([mercado, favor]), _pedido(favor)),
        isFalse);
  });

  test('o máximo de 3 pedidos e o estar online continuam a valer', () {
    expect(
        capacidade.canAssignOrder(
            _estafeta([favor, mercado, mercado]), _pedido(mercado)),
        isFalse);
    expect(
        capacidade.canAssignOrder(
            _estafeta([favor], online: false), _pedido(mercado)),
        isFalse);
  });
}
