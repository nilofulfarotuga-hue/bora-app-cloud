import 'package:bora_app/stores/restaurant_store.dart';
import 'package:flutter_test/flutter_test.dart';

// Missão tamanhos-menu (04/12/2026): o resumo que aparece no cartão do menu
// por baixo do nome do prato ("Pequena · Média · Grande").
void main() {
  group('RestaurantStore.resumoDeOpcoes', () {
    test('tamanhos do Jyosmi: tira parênteses, brindes e repetidos', () {
      final itens = [
        {'name': 'Grande (44 peças)', 'is_available': true, 'sort_order': 3},
        {'name': 'Pequena (12 peças)', 'is_available': true, 'sort_order': 0},
        {
          'name': 'Média (18 peças) + Pepsi grátis',
          'is_available': true,
          'sort_order': 2
        },
        {'name': 'Média (18 peças)', 'is_available': true, 'sort_order': 1},
      ];
      expect(RestaurantStore.resumoDeOpcoes(itens), 'Pequena · Média · Grande');
    });

    test('opções indisponíveis ficam de fora', () {
      final itens = [
        {'name': 'Pequena', 'is_available': true, 'sort_order': 0},
        {'name': 'Média', 'is_available': false, 'sort_order': 1},
        {'name': 'Grande', 'sort_order': 2},
      ];
      expect(RestaurantStore.resumoDeOpcoes(itens), 'Pequena · Grande');
    });

    test('menos de 2 nomes dá vazio', () {
      expect(RestaurantStore.resumoDeOpcoes(const []), '');
      expect(
        RestaurantStore.resumoDeOpcoes([
          {'name': 'Média (18 peças)', 'is_available': true, 'sort_order': 0},
          {'name': 'média + Água', 'is_available': true, 'sort_order': 1},
        ]),
        '',
      );
    });
  });
}
