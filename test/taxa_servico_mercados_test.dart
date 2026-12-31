import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/models/order_service_type.dart';
import 'package:bora_app/services/remote_fees_service.dart';
import 'package:bora_app/services/small_order_fee.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:flutter_test/flutter_test.dart';

/// Taxa de serviço própria dos mercados sem contrato: 1,69 € (31/12/2026).
///
/// Número do servidor a 31/12/2026: pricing_calculate_loja('storeShopping',
/// 22.89 [19,90 x 1,15], 1.3 km, 'auchan-guarda') → entrega 2,50, serviço 1,69,
/// total 27,18.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SmallOrderFeeService.definirMercadoParaTeste('auchan-guarda', true);
    SmallOrderFeeService.definirMercadoParaTeste('mcdonalds-guarda', false);
    RemoteFeesService.definirMercadoParaTeste(169);
  });
  tearDown(() {
    SmallOrderFeeService.definirMercadoParaTeste('auchan-guarda', false);
    RemoteFeesService.definirMercadoParaTeste(null);
  });

  CartStore carrinho(String id, String nome, OrderServiceType tipo) =>
      CartStore()
        ..configureSession(
          serviceType: tipo,
          isPartnerStore: false,
          vendorName: nome,
          vendorRestaurantId: id,
          distanceKm: 1.3,
        );

  test('mercado: 1,69 €, sem valor riscado, total igual ao servidor', () {
    final cart = carrinho(
        'auchan-guarda', 'Auchan', OrderServiceType.storeShopping)
      ..addItem(CartItem(
          productId: 'p1', name: 'Frango', price: 22.89, quantity: 1));
    expect(cart.taxaServicoNaoParceiro, 1.69);
    expect(cart.taxaServicoRiscada, isNull);
    expect(cart.pricingBreakdown.serviceFee, 1.69);
    expect(cart.pricingBreakdown.customerTotal, closeTo(27.18, 0.001));
  });

  test('restaurante sem contrato fica a 0,99 €', () {
    final cart = carrinho(
        'mcdonalds-guarda', "McDonald's", OrderServiceType.restaurant);
    expect(cart.taxaServicoNaoParceiro, 0.99);
    expect(cart.taxaServicoRiscada, 2.50);
  });

  test('sem a chave no servidor, o mercado volta à taxa geral', () {
    RemoteFeesService.definirMercadoParaTeste(null);
    final cart =
        carrinho('auchan-guarda', 'Auchan', OrderServiceType.storeShopping);
    expect(cart.taxaServicoNaoParceiro, 0.99);
  });
}
