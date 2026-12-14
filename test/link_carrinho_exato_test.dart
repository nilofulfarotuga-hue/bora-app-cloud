// Link do site do clube (14/12/2026, teste da Claude.ai às 05:48): ao abrir o
// link com a camisola, o carrinho SOMAVA ao que já lá estava de visitas
// anteriores (a mesma camisola M SILVA 7 ficou com quantidade 3). Quem vem do
// site fica com o carrinho EXATAMENTE como o deixou no site.
import 'dart:io';

import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/models/order_service_type.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

CartItem camisola({int qtd = 1}) => CartItem(
      productId: 'gfc-camisola-principal-2026-27',
      name: 'Camisola principal 2026/27',
      price: 30,
      quantity: qtd,
    );

CartStore lojaGfc() => CartStore()
  ..configureSession(
    serviceType: OrderServiceType.restaurant,
    isPartnerStore: true,
    vendorName: 'Guarda FC',
    vendorRestaurantId: 'guarda-fc-loja',
    distanceKm: 2.0,
    pickupLocation: const LatLng(40.5373, -7.2680),
    deliveryLocation: const LatLng(40.5400, -7.2700),
  );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('o mesmo link aberto 3 vezes deixa quantidade 1, não 3', () {
    final cart = lojaGfc();
    for (var i = 0; i < 3; i++) {
      cart.trocarItensPelosDoLink([camisola()]);
    }
    expect(cart.items, hasLength(1));
    expect(cart.items.single.quantity, 1);
  });

  test('o que estava no carrinho desta loja sai; ficam só as linhas do link', () {
    final cart = lojaGfc()
      ..addItem(camisola(qtd: 2))
      ..addItem(CartItem(productId: 'gfc-cachecol', name: 'Cachecol', price: 12, quantity: 1));
    cart.trocarItensPelosDoLink([camisola()]);
    expect(cart.items.map((i) => i.productId), ['gfc-camisola-principal-2026-27']);
    expect(cart.items.single.quantity, 1);
    expect(cart.subtotal, 30);
  });

  test('duas linhas iguais no mesmo link juntam-se como no site', () {
    final cart = lojaGfc()..addItem(camisola(qtd: 5));
    cart.trocarItensPelosDoLink([camisola(), camisola()]);
    expect(cart.items.single.quantity, 2);
  });

  test('link sem nenhuma linha válida não esvazia o carrinho', () {
    final cart = lojaGfc()..addItem(camisola(qtd: 2));
    cart.trocarItensPelosDoLink(const []);
    expect(cart.items.single.quantity, 2);
  });

  test('o ecrã do link (add= e checkout=) troca o carrinho, não soma', () {
    final src = File('lib/screens/deep_link_store_screen.dart').readAsStringSync();
    final inicio = src.indexOf('Future<ResultadoLink> _encherCarrinho');
    final fim = src.indexOf('Future<ResultadoLink> _abrirPedidoDoSite');
    expect(inicio, greaterThan(0));
    expect(fim, greaterThan(inicio));
    final corpo = src.substring(inicio, fim);
    expect(corpo, contains('cart.trocarItensPelosDoLink(r.itens)'));
    expect(corpo, isNot(contains('cart.addItem(')));
    // O pedido do site passa pelo mesmo caminho.
    expect(src.substring(fim), contains('_encherCarrinho(loja, pedido.link)'));
  });
}
