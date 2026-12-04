import 'dart:io';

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

  // Regra do Danilo (04/12/2026): o "+" nunca salta opções, obrigatórias ou
  // opcionais (casos Jyosmi e Goola Açaí). Cada botão de adicionar confere o
  // conjunto do store, não só a marca do produto.
  test('GUARDA: os "+" contam qualquer grupo de opções (temOpcoes)', () {
    final store = File('lib/stores/restaurant_store.dart').readAsStringSync();
    expect(store, contains('_comOpcoesProductIds'));
    expect(store, contains('hasRequiredOptions: temOpcoes(productId)'),
        reason: 'o _productFromRow deixou de marcar os produtos com opções');

    final contagens = {
      'lib/screens/restaurant_menu_screen.dart': 5,
      'lib/screens/store_products_screen.dart': 2,
      'lib/widgets/juntar_mais_tira.dart': 1,
      'lib/widgets/market/market_product_card.dart': 1,
      'lib/screens/client/assistant/assistant_encher_carrinho.dart': 1,
    };
    contagens.forEach((ficheiro, minimo) {
      final texto = File(ficheiro).readAsStringSync();
      expect('temOpcoes('.allMatches(texto).length, greaterThanOrEqualTo(minimo),
          reason: '$ficheiro deixou de conferir temOpcoes no "+"');
    });
  });
}
