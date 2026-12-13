import 'package:flutter/material.dart';

import '../models/restaurant_model.dart';
import '../screens/restaurants_screen.dart';
import '../screens/stores_screen.dart';
import '../stores/restaurant_store.dart';
import 'business_mapper.dart';

/// Abre um negócio a partir de QUALQUER secção do cliente (Restaurantes,
/// Supermercados, Lojas, Farmácias) — incluindo as secções em que ele só
/// aparece por `extra_categories`.
///
/// É sempre a MESMA loja: mesmo `restaurant_id`, mesmo catálogo, mesmo dono.
/// O detalhe abre com o layout da **categoria principal** do negócio
/// (cardápio para `restaurant`, grelha/categorias para mercado ou loja),
/// para não partir nem ficar em branco quando a secção difere.
Future<void> openBusiness(
  BuildContext context,
  RestaurantStore restaurantStore,
  RestaurantModel business, {
  bool reservationsOnly = false,
}) async {
  final ecra = await prepararNegocio(context, restaurantStore, business,
      reservationsOnly: reservationsOnly);
  if (ecra == null || !context.mounted) return;
  Navigator.push(context, MaterialPageRoute(builder: (_) => ecra));
}

/// O mesmo que [openBusiness] sem empurrar o ecrã: pergunta "Carrinho activo"
/// se houver carrinho de outra loja, configura o carrinho para ESTA loja e
/// devolve o ecrã a mostrar (null = o cliente disse "Voltar"). O link da loja
/// (`DeepLinkStoreScreen`) usa esta — adendo 2, 13/12/2026: os ovos entraram
/// no carrinho da Boom porque o link saltava estes passos.
Future<Widget?> prepararNegocio(
  BuildContext context,
  RestaurantStore restaurantStore,
  RestaurantModel business, {
  bool reservationsOnly = false,
}) async {
  final retailStore = BusinessMapper.buildRetailStore(
    restaurantStore: restaurantStore,
    business: business,
  );
  if (retailStore == null) {
    // Categoria principal = restaurant → fluxo de restaurante.
    return prepararRestaurante(
      context,
      restaurantStore,
      business,
      reservationsOnly: reservationsOnly,
    );
  }
  return prepararRetail(context, business, retailStore);
}
