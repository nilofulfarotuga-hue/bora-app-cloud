// Adendo 2 (13/12/2026), pontos 8 e 9: a ficha da camisola do Guarda FC é
// igual à loja do site do clube — kit (principal / guarda-redes), tamanho M
// por defeito, personalização nome +5 € e número +5 € (um ou os dois, número
// 0 a 99), preço ao vivo 20 → 25 → 30 €, quantidade e "Adicionar ao carrinho".
// O kit, o tamanho, o nome e o número vão no carrinho (e daí para o pedido,
// o painel do parceiro, o talão e o painel admin).
import 'dart:convert';

import 'package:bora_app/config/app_theme.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/models/partner_product.dart';
import 'package:bora_app/models/product_option.dart';
import 'package:bora_app/screens/camisola_gfc_ficha.dart';
import 'package:bora_app/screens/product_detail_screen.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:bora_app/stores/restaurant_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _principal = PartnerProduct(
  id: kGfcCamisolaPrincipal,
  restaurantId: 'guarda-fc-loja',
  name: 'Camisola principal 2026/27',
  description: '',
  price: 20,
  photoUrl: '',
  isAvailable: true,
);

const _gr = PartnerProduct(
  id: kGfcCamisolaGr,
  restaurantId: 'guarda-fc-loja',
  name: 'Camisola de guarda-redes 2026/27',
  description: '',
  price: 20,
  photoUrl: '',
  isAvailable: true,
);

/// Os grupos como as migrações 4 e 5 os põem no servidor.
List<Map<String, dynamic>> _grupos(String produto, String p) => [
      {
        'id': '$p-tamanho', 'product_id': produto, 'name': 'Tamanho', 'description': 'Escolhe o tamanho',
        'is_required': true, 'min_choices': 1, 'max_choices': 1, 'sort_order': 1,
        'product_option_items': [
          for (final (i, t) in ['S', 'M', 'L', 'XL', 'XXL'].indexed)
            {'id': '$p-tamanho-$t', 'name': t, 'price_add': 0, 'is_available': true, 'sort_order': i + 1},
        ],
      },
      {
        'id': '$p-nome', 'product_id': produto, 'name': 'Nome', 'description': 'Nome nas costas (até 12 letras)',
        'is_required': false, 'min_choices': 0, 'max_choices': 1, 'sort_order': 2,
        'input_tipo': 'texto', 'input_max_len': 12,
        'product_option_items': [
          {'id': '$p-nome-sim', 'name': 'Com nome', 'price_add': 5.0, 'is_available': true, 'sort_order': 1},
        ],
      },
      {
        'id': '$p-numero', 'product_id': produto, 'name': 'Número', 'description': 'Número nas costas (0 a 99)',
        'is_required': false, 'min_choices': 0, 'max_choices': 1, 'sort_order': 3,
        'input_tipo': 'numero', 'input_min': 0, 'input_max': 99,
        'product_option_items': [
          {'id': '$p-numero-sim', 'name': 'Com número', 'price_add': 5.0, 'is_available': true, 'sort_order': 1},
        ],
      },
    ];

final _todos = [
  ..._grupos(kGfcCamisolaPrincipal, 'gfc-camisola-2627'),
  ..._grupos(kGfcCamisolaGr, 'gfc-camisola-gr-2627'),
];

List<ProductOptionGroup> _gruposDe(String produto) => _todos
    .where((g) => g['product_id'] == produto)
    .map(ProductOptionGroup.fromMap)
    .toList();

Future<CartStore> _abrir(WidgetTester tester, PartnerProduct produto, {ThemeData? tema}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final cart = CartStore()
    ..configureSession(serviceType: OrderServiceType.restaurant, vendorName: 'Guarda FC');
  final navegador = GlobalKey<NavigatorState>();
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<CartStore>.value(value: cart),
      ChangeNotifierProvider<RestaurantStore>(create: (_) => RestaurantStore()),
    ],
    child: MaterialApp(navigatorKey: navegador, theme: tema, home: const Scaffold(body: Text('casa'))),
  ));
  navegador.currentState!.push(MaterialPageRoute<void>(
    builder: (_) => ProductDetailScreen(product: produto, isPartnerStore: true),
  ));
  final pronto = find.textContaining('Adicionar ao carrinho');
  for (var i = 0; i < 30 && pronto.evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 500));
  expect(pronto, findsOneWidget);
  return cart;
}

Future<void> _arrumar(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 10));
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(minutes: 5));
  tester.takeException();
}

String _preco(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('gfc_preco'))).data!;

void main() {
  group('escolha (sem ecrã)', () {
    final g = _gruposDe(kGfcCamisolaPrincipal);

    test('M por defeito, sem personalização = 20 €', () {
      final e = CamisolaGfcEscolha(grupos: g);
      expect(e.tamanho, 'M');
      expect(e.precoUnidade(20), 20);
      expect(e.opcoes.map((o) => o.resumo), ['Tamanho: M']);
    });

    test('SILVA 7 = 30 €, com o nome e o número nas opções', () {
      final e = CamisolaGfcEscolha(grupos: g, personalizar: true, nome: 'silva', numero: '7');
      expect(e.valida, isTrue);
      expect(e.precoUnidade(20), 30);
      expect(e.opcoes.map((o) => o.resumo),
          ['Tamanho: M', 'Nome: Com nome «SILVA»', 'Número: Com número «7»']);
    });

    test('só um dos dois = 25 €; o número 0 vale', () {
      expect(CamisolaGfcEscolha(grupos: g, personalizar: true, nome: 'SILVA').precoUnidade(20), 25);
      final zero = CamisolaGfcEscolha(grupos: g, personalizar: true, numero: '0');
      expect(zero.valida, isTrue);
      expect(zero.precoUnidade(20), 25);
    });

    test('interruptor desligado ignora o que está escrito', () {
      final e = CamisolaGfcEscolha(grupos: g, nome: 'SILVA', numero: '7');
      expect(e.precoUnidade(20), 20);
      expect(e.opcoes, hasLength(1));
    });

    test('nome com algarismos não serve', () {
      expect(CamisolaGfcEscolha(grupos: g, personalizar: true, nome: 'SILVA7').valida, isFalse);
    });

    test('sem grupos no servidor não se vende (falta o tamanho)', () {
      expect(CamisolaGfcEscolha(grupos: const []).valida, isFalse);
    });
  });

  group('ficha', () {
    setUpAll(() async {
      CamisolaGfcFicha.palco3dLigado = false;
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
        url: 'http://127.0.0.1:1',
        anonKey: 'teste',
        debug: false,
        authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
        httpClient: MockClient((req) async => http.Response(
            req.url.path.endsWith('/product_option_groups') ? jsonEncode(_todos) : '[]', 200,
            request: req, headers: {'content-type': 'application/json; charset=utf-8'})),
      );
    });
    setUp(() => SharedPreferences.setMockInitialValues({}));

    testWidgets('principal: SILVA 7 nas costas, 20 → 25 → 30 €, vai ao carrinho com tudo', (tester) async {
      final cart = await _abrir(tester, _principal);
      expect(_preco(tester), '20,00 €');
      expect(find.text('M'), findsOneWidget);

      await tester.tap(find.byKey(const Key('gfc_personalizar')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('gfc_nome')), 'silva');
      await tester.pump();
      expect(_preco(tester), '25,00 €');
      await tester.enterText(find.byKey(const Key('gfc_numero')), '7');
      await tester.pump();
      expect(_preco(tester), '30,00 €');
      expect(find.textContaining('Camisola com nome e número: 30,00 €'), findsOneWidget);

      await tester.tap(find.byKey(const Key('gfc_mais')));
      await tester.pump();
      expect(find.textContaining('60,00 €'), findsOneWidget);

      await tester.tap(find.byKey(const Key('gfc_adicionar')));
      await tester.pump();
      expect(cart.items, hasLength(1));
      final it = cart.items.single;
      expect(it.productId, kGfcCamisolaPrincipal);
      expect(it.price, 30);
      expect(it.basePrice, 20);
      expect(it.quantity, 2);
      expect(it.selectedOptions.map((o) => o.resumo),
          ['Tamanho: M', 'Nome: Com nome «SILVA»', 'Número: Com número «7»']);
      await _arrumar(tester);
    });

    testWidgets('modo claro: o título da barra de cima lê-se (não é branco sobre branco)', (tester) async {
      await _abrir(tester, _principal, tema: AppTheme.lightTheme);
      final titulo = find.descendant(of: find.byType(AppBar), matching: find.text(_principal.name));
      expect(titulo, findsOneWidget);
      final estilo = tester
          .widget<DefaultTextStyle>(find.ancestor(of: titulo, matching: find.byType(DefaultTextStyle)).first)
          .style;
      expect(estilo.color, isNot(Colors.white));
      await _arrumar(tester);
    });

    testWidgets('guarda-redes: aberta pelo seu produto, XL com número 1 = 25 €', (tester) async {
      final cart = await _abrir(tester, _gr);
      await tester.tap(find.byKey(const Key('gfc_tamanho_XL')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('gfc_personalizar')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('gfc_numero')), '1');
      await tester.pump();
      expect(_preco(tester), '25,00 €');
      await tester.tap(find.byKey(const Key('gfc_adicionar')));
      await tester.pump();
      final it = cart.items.single;
      expect(it.productId, kGfcCamisolaGr);
      expect(it.name, 'Camisola de guarda-redes 2026/27');
      expect(it.selectedOptions.map((o) => o.resumo), ['Tamanho: XL', 'Número: Com número «1»']);
      await _arrumar(tester);
    });
  });

  test('o "+" da loja abre sempre a ficha da camisola', () {
    expect(RestaurantStore().temOpcoes(kGfcCamisolaPrincipal), isTrue);
    expect(RestaurantStore().temOpcoes(kGfcCamisolaGr), isTrue);
  });
}
