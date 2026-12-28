// Entrega longe (Danilo, 24/12, 27/12 e 28/12/2026): até 7 km fica igual; se
// passar, cada km desde o 4.º custa 1,00 € ao cliente — 0,70 € para o estafeta e 0,30 € para a Bora.
import 'package:bora_app/models/order_service_type.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart'
    show erroEntregaLonge, kChavesDinheiroSemMarca, kRotulosEntregaLonge;
import 'package:bora_app/services/pricing_service.dart';
import 'package:flutter_test/flutter_test.dart';

OrderPricingBreakdown _conta(double km,
        {bool parceiro = true,
        OrderServiceType tipo = OrderServiceType.restaurant}) =>
    PricingService.calculateBreakdown(
      serviceType: tipo,
      subtotal: 15.75,
      distanceKm: km,
      isPartnerStore: parceiro,
    );

void main() {
  test('loja parceira: cliente e estafeta, igual ao servidor', () {
    // km: (entrega, estafeta)
    final esperado = <double, (double, double)>{
      4: (2.50, 4.60),
      7: (4.00, 5.20),
      7.1: (5.60, 6.77),
      9.169: (7.67, 8.22),
      10: (8.50, 8.80),
      11.18: (9.68, 9.63),
      15: (13.50, 12.30),
    };
    esperado.forEach((km, v) {
      final c = _conta(km);
      expect(c.deliveryFee, v.$1, reason: 'entrega a $km km');
      expect(c.driverEarnings, v.$2, reason: 'estafeta a $km km');
      expect(PricingService.estimatedDeliveryFee(distanceKm: km, isPartner: true),
          v.$1,
          reason: 'cartão da loja a $km km');
    });
  });

  test('não-parceira: cada km longe dá 0,70 € ao estafeta, sem os 30%', () {
    for (final tipo in [
      OrderServiceType.restaurant,
      OrderServiceType.storeShopping,
    ]) {
      final a4 = _conta(4, parceiro: false, tipo: tipo);
      final a10 = _conta(10, parceiro: false, tipo: tipo);
      expect(a10.deliveryFee - a4.deliveryFee, closeTo(6.00, 0.001));
      expect(a10.driverEarnings - a4.driverEarnings, closeTo(4.20, 0.001));
    }
  });

  test('encomendas não mudam', () {
    final c = _conta(10, tipo: OrderServiceType.sendPackage);
    expect(c.deliveryFee, 9.00);
    expect(c.driverEarnings, 7.00);
  });

  test('painel: as quatro chaves são editáveis, auditadas e validadas', () {
    expect(kRotulosEntregaLonge.keys, [
      'delivery_long_distance_km',
      'delivery_long_counts_from_km',
      'delivery_long_per_km_cents',
      'driver_long_per_km_cents',
    ]);
    expect(kChavesDinheiroSemMarca, contains('delivery_long_distance_km'));
    expect(kChavesDinheiroSemMarca, contains('delivery_long_counts_from_km'));
    expect(erroEntregaLonge('delivery_long_counts_from_km', 4), isNull);
    expect(erroEntregaLonge('delivery_long_counts_from_km', 3), isNotNull);
    expect(erroEntregaLonge('delivery_long_distance_km', 7), isNull);
    expect(erroEntregaLonge('delivery_long_distance_km', 'sete'), isNotNull);
    expect(erroEntregaLonge('delivery_long_per_km_cents', 100), isNull);
    expect(erroEntregaLonge('driver_long_per_km_cents', 70.5), isNotNull);
    expect(erroEntregaLonge('outra', 'x'), isNull);
  });
}
