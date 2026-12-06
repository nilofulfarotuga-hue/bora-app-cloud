// 04/12/2026 (pedido do Danilo): o "Pagar ao balcão" do cartão da oferta na
// home do estafeta soma o prémio do check-in ao custo do vale, como a lista.
import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/services/estafeta_premios_service.dart';
import 'package:flutter_test/flutter_test.dart';

CartItem _item(String id, String nome, {String estado = 'pending'}) =>
    CartItem(productId: id, name: nome, price: 0, purchaseStatus: estado);

void main() {
  test('soma o custo do vale pelo id do prémio', () {
    final itens = [
      _item('a1', 'King Fries (+ Cheddar + Bacon + Cebola)'),
      _item('premio-checkin-bk-double',
          'Prémio Bora Todo Dia: Double Cheeseburger'),
    ];
    expect(
        EstafetaPremiosService.premioNoBalcao(
            itens, {'premio-checkin-bk-double': 495}),
        4.95);
  });

  test('um só prémio e um só vale com ids diferentes: é esse', () {
    final itens = [_item('x', 'Prémio Bora Todo Dia: Açaí')];
    expect(
        EstafetaPremiosService.premioNoBalcao(
            itens, {'premio-checkin-acai': 790}),
        7.90);
  });

  test('prémio marcado "não há" não conta; sem vales soma 0', () {
    final itens = [
      _item('premio-checkin-bk-double', 'Prémio Bora Todo Dia: Double',
          estado: 'unavailable'),
    ];
    expect(
        EstafetaPremiosService.premioNoBalcao(
            itens, {'premio-checkin-bk-double': 495}),
        0);
    expect(
        EstafetaPremiosService.premioNoBalcao(
            [_item('premio-checkin-bk-double', 'Prémio Bora Todo Dia: X')],
            const {}),
        0);
  });

  test('pedido sem prémio soma 0 mesmo com vales lidos', () {
    expect(
        EstafetaPremiosService.premioNoBalcao(
            [_item('a1', 'Whopper')], {'premio-checkin-bk-double': 495}),
        0);
  });
}
