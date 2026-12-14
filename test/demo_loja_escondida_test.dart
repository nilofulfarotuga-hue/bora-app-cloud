// Visitante com &demo (14/12/2026, teste da Claude.ai às 06:30): o arranque
// lê lojas e produtos ANTES de o link ligar a chave da demonstração, por isso
// a guarda-fc-loja (loja escondida) nunca entrava na RestaurantStore:
//  (1) /l/loja/guarda-fc-loja?demo=… ficava com a roda a girar para sempre;
//  (2) o carrinho vindo do site mostrava "Alergénios: contacta a loja antes
//      de pagar" nas camisolas (produtos da loja vazios).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bora_app/auth/auth_store.dart';
import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/models/order_service_type.dart';
import 'package:bora_app/models/partner_product.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/screens/cart_screen.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:bora_app/stores/restaurant_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _json = {'content-type': 'application/json; charset=utf-8'};
const _aviso = 'Alergénios: contacta a loja antes de pagar.';
const _loja = 'guarda-fc-loja';
const _camisolaId = 'gfc-camisola-principal-2026-27';

Future<http.Response> _servidor(http.Request req) async {
  final corpo = req.url.path.endsWith('/rest/v1/rpc/get_setting') ? null : [];
  return http.Response(jsonEncode(corpo), 200, headers: _json, request: req);
}

PartnerProduct _produto(String id, {String categoria = '', List<String> alergenios = const []}) =>
    PartnerProduct(
      id: id,
      restaurantId: _loja,
      name: id,
      description: '',
      price: 30,
      photoUrl: '',
      isAvailable: true,
      category: categoria,
      allergens: alergenios,
    );

RestaurantModel _lojaGfc() => const RestaurantModel(
      id: _loja,
      name: 'Guarda FC',
      phone: '',
      address: '',
      email: '',
      photoUrl: '',
      cuisineType: '',
      category: BusinessCategory.store,
      isPartner: true,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await Supabase.initialize(
      url: 'http://127.0.0.1:1',
      publishableKey: 'teste',
      debug: false,
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
      httpClient: MockClient(_servidor),
    );
  });

  // Os testes do ecrã primeiro: as lojas dos testes de baixo abrem o tempo
  // real e deixam temporizadores que não podem cair dentro de um testWidgets.
  group('aviso de alergénios no carrinho que vem do site', () {
    Future<RestaurantStore> abrir(WidgetTester t,
        Future<PartnerProduct?> Function(String) servidor, String produtoId) async {
      late RestaurantStore lojas;
      t.view.physicalSize = const Size(390 * 3, 844 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final cart = CartStore()
        ..configureSession(
          serviceType: OrderServiceType.restaurant,
          isPartnerStore: true,
          vendorName: 'Guarda FC',
          vendorRestaurantId: _loja,
          distanceKm: 2.0,
          pickupLocation: const LatLng(40.5373, -7.2680),
          deliveryLocation: const LatLng(40.5400, -7.2700),
        );
      cart.chamarQuoteParaTeste = (_) async => {
            'service_type': cart.serviceType.name,
            'subtotal': cart.subtotal,
            'service_fee': 0.99,
            'delivery_fee': 2.50,
            'customer_total': cart.subtotal + 3.49,
          };
      cart.addItem(CartItem(productId: produtoId, name: 'Artigo', price: 30, quantity: 1));
      final auth = (await t.runAsync(() async {
        final a = AuthStore();
        await a.entrarComoVisitante();
        return a;
      }))!;
      addTearDown(auth.dispose);
      await t.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthStore>.value(value: auth),
          ChangeNotifierProvider<CartStore>.value(value: cart),
          ChangeNotifierProvider<RestaurantStore>(create: (_) {
            lojas = RestaurantStore()..buscarProdutoParaTeste = servidor;
            return lojas;
          }),
        ],
        child: const MaterialApp(home: CartScreen()),
      ));
      return lojas;
    }

    Future<void> deixarCorrer(WidgetTester t) async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await t.pump();
      }
    }

    Future<void> arrumar(WidgetTester t) async {
      await t.pump(const Duration(seconds: 10));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(minutes: 5));
      t.takeException();
    }

    testWidgets('camisola de loja ainda por carregar: sem aviso (antes e depois de chegar)',
        (t) async {
      final resposta = Completer<PartnerProduct?>();
      final lojas = await abrir(t, (_) => resposta.future, _camisolaId);
      await t.pump();
      expect(find.text(_aviso), findsNothing, reason: 'ainda não se sabe o que é o artigo');
      resposta.complete(_produto(_camisolaId, categoria: 'Camisolas'));
      await deixarCorrer(t);
      expect(lojas.partnerProductsForRestaurant(_loja), hasLength(1));
      expect(find.text(_aviso), findsNothing, reason: 'camisolas não são comida');
      await arrumar(t);
    });

    testWidgets('prato sem alergénios: o aviso aparece quando o produto chega', (t) async {
      final resposta = Completer<PartnerProduct?>();
      final lojas = await abrir(t, (_) => resposta.future, 'prato-1');
      await t.pump();
      expect(find.text(_aviso), findsNothing);
      resposta.complete(_produto('prato-1', categoria: 'Pratos'));
      await deixarCorrer(t);
      expect(lojas.produtoPorDecidir(_loja, 'prato-1'), isFalse);
      expect(find.text(_aviso), findsOneWidget);
      await arrumar(t);
    });
  });

  group('loja escondida aberta com a chave', () {
    test('o link junta a loja à lista (o ecrã da loja deixa de girar)', () {
      final store = RestaurantStore();
      expect(store.restaurantById(_loja), isNull);
      store.juntarLojaDaDemo(_lojaGfc());
      store.juntarLojaDaDemo(_lojaGfc());
      expect(store.restaurants.where((r) => r.id == _loja), hasLength(1));
      expect(store.restaurantById(_loja)!.isPartner, isTrue,
          reason: 'parceira → abrirLoja carrega os produtos dela inteiros');
    });

    test('o ecrã do link junta a loja quando a leu com a chave', () {
      final src = File('lib/screens/deep_link_store_screen.dart').readAsStringSync();
      expect(src, contains('if (VitrineDemo.chave != null) restaurantStore.juntarLojaDaDemo(loja);'));
    });

    test('a lista de lojas e a de produtos, quando recomeçam, voltam a juntá-la', () {
      final src = File('lib/stores/restaurant_store.dart').readAsStringSync();
      final carga = src.substring(src.indexOf('_restaurants.clear();'));
      expect(carga.substring(0, 400), contains('_juntarLojasDaDemo();'));
      expect(src, contains('for (final id in _lojasDaDemo.keys) {\n        unawaited(loadFullStoreProducts(id));'));
    });

    test('artigos do carrinho que faltam: pede-se cada um uma vez', () async {
      final store = RestaurantStore();
      final pedidos = <String>[];
      final resposta = Completer<PartnerProduct?>();
      store.buscarProdutoParaTeste = (id) {
        pedidos.add(id);
        return resposta.future;
      };
      expect(store.produtoPorDecidir(_loja, _camisolaId), isTrue);
      final f = store.garantirProdutosDoCarrinho(_loja, [_camisolaId, _camisolaId]);
      unawaited(store.garantirProdutosDoCarrinho(_loja, [_camisolaId]));
      expect(store.produtoPorDecidir(_loja, _camisolaId), isTrue, reason: 'ainda à espera');
      resposta.complete(_produto(_camisolaId, categoria: 'Camisolas'));
      await f;
      expect(pedidos, [_camisolaId]);
      expect(store.produtoPorDecidir(_loja, _camisolaId), isFalse);
      expect(store.partnerProductsForRestaurant(_loja).single.category, 'Camisolas');
    });

    test('sem resposta do servidor o artigo fica decidido (o aviso pode aparecer)', () async {
      final store = RestaurantStore();
      store.buscarProdutoParaTeste = (_) async => null;
      await store.garantirProdutosDoCarrinho(_loja, ['x']);
      expect(store.produtoPorDecidir(_loja, 'x'), isFalse);
      expect(store.partnerProductsForRestaurant(_loja), isEmpty);
    });
  });
}
