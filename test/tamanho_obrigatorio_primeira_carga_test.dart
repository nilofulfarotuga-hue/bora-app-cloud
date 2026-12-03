// TAMANHO OBRIGATÓRIO LOGO NA PRIMEIRA CARGA DO MENU (03/12/2026).
//
// Caso Jyosmi (pedido bfefe16b, 28/11): a "Caixa de Sushi Fritos" tem o grupo
// "Tamanho" obrigatório (is_required, min_choices 1). O "+" do menu só abre a
// escolha quando o produto vem com hasRequiredOptions=true. O RestaurantStore
// montava os produtos com o conjunto de obrigatórios da carga ANTERIOR e só o
// trocava no fim — na primeira carga estava vazio, o "+" juntava o prato ao
// carrinho sem tamanho e o pedido chegava ao estafeta e ao recibo sem ele.
//
// Servidor de brincar: 2 pratos, um deles com grupo obrigatório. Depois da
// PRIMEIRA carga, só esse tem de vir marcado.
import 'dart:convert';

import 'package:bora_app/stores/restaurant_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _loja = 'loja-teste-tamanho';

http.Response _json(http.Request req, Object corpo) => http.Response(
      jsonEncode(corpo),
      200,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:1',
      publishableKey: 'teste',
      debug: false,
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
      httpClient: MockClient((req) async {
        switch (req.url.path) {
          case '/rest/v1/restaurants':
            return _json(req, [
              {
                'id': _loja,
                'name': 'Sushi de teste',
                'is_partner': true,
                'category': 'restaurant',
                'approval_status': 'approved',
                'is_active_admin': true,
              }
            ]);
          case '/rest/v1/products':
            return _json(req, [
              {
                'id': 'caixa-sushi',
                'restaurant_id': _loja,
                'name': 'Caixa de Sushi Fritos',
                'price': 11.0,
                'is_available': true,
                'category': 'Sushi',
              },
              {
                'id': 'agua',
                'restaurant_id': _loja,
                'name': 'Água',
                'price': 1.0,
                'is_available': true,
                'category': 'Bebidas',
              },
            ]);
          case '/rest/v1/product_option_groups':
            return _json(req, [
              {'product_id': 'caixa-sushi'}
            ]);
          default:
            return _json(req, const []);
        }
      }),
    );
  });

  test('primeira carga: o prato com tamanho obrigatório vem marcado', () async {
    final store = RestaurantStore(); // o _init() arranca sozinho
    // Fotografa o catálogo na PRIMEIRA vez que ele aparece (uma segunda carga
    // já herdava o conjunto da primeira e escondia o defeito).
    Map<String, bool>? primeira;
    store.addListener(() {
      final lista = store.partnerProductsForRestaurant(_loja);
      if (primeira == null && lista.isNotEmpty) {
        primeira = {for (final p in lista) p.id: p.hasRequiredOptions};
      }
    });
    for (var i = 0; i < 60 && primeira == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }

    expect(primeira, isNotNull, reason: 'o catálogo não carregou');
    expect(primeira!.keys, containsAll(['caixa-sushi', 'agua']));
    expect(primeira!['caixa-sushi'], isTrue,
        reason: 'o "+" do menu juntava a caixa sem escolher o tamanho');
    expect(primeira!['agua'], isFalse);
  });
}
