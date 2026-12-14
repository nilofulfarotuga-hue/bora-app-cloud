// nota-90 · B0.1 (05/12/2026) — FÁBRICA DOS 10 ECRÃS PRINCIPAIS.
//
// Monta os 10 ecrãs VERDADEIROS da app (não maquetes) em memória, com um
// servidor de brincar (MockClient) e o SDK do Supabase verdadeiro, e
// fotografa cada um com o TEMA que lhe derem. É o mesmo molde de
// `fabrica_de_fotos.dart` (RepaintBoundary → toImage → PNG, Inter real,
// ícones do SDK), com duas diferenças: o tema entra por parâmetro e os ecrãs
// levam os seus `Provider`.
//
// De propósito este ficheiro NÃO conhece o `BoraTema`: recebe um `ThemeData`
// qualquer. Assim o mesmo ficheiro corre num código de ANTES da missão (para
// tirar as fotos "antes") e no de depois, e as duas fotos comparam-se byte a
// byte: com o visual de sempre têm de ser iguais.
//
// Nada daqui toca em produção: o endereço é 127.0.0.1:1 e quem responde é a
// função `_servidor` abaixo, com dados inventados.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bora_app/auth/auth_store.dart';
import 'package:bora_app/models/business_view_models.dart';
import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/screens/cart_screen.dart';
import 'package:bora_app/screens/client_home_screen.dart';
import 'package:bora_app/screens/driver_home_screen.dart';
import 'package:bora_app/screens/order_tracking_screen.dart';
import 'package:bora_app/screens/partner_dashboard_screen.dart';
import 'package:bora_app/screens/payment_method_screen.dart';
import 'package:bora_app/screens/profile_screen.dart';
import 'package:bora_app/screens/restaurant_menu_screen.dart';
import 'package:bora_app/screens/restaurants_screen.dart';
import 'package:bora_app/screens/wallet_history_screen.dart';
import 'package:bora_app/services/talao_pendente_service.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:bora_app/stores/carwash_store.dart';
import 'package:bora_app/stores/casa_store.dart';
import 'package:bora_app/stores/driver_store.dart';
import 'package:bora_app/stores/favorite_store.dart';
import 'package:bora_app/stores/order_store.dart';
import 'package:bora_app/stores/partner_product_store.dart';
import 'package:bora_app/stores/restaurant_store.dart';
import 'package:bora_app/stores/session_store.dart';
import 'package:bora_app/stores/tvde_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// O pacote do mapa vem com o `google_maps_flutter` (não é dependência direta).
// ignore: depend_on_referenced_packages
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart'
    hide LatLng;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fabrica_de_fotos.dart' show carregaFonteInter, carregaFontesSdk;

/// Pasta das fotos (a mesma dos outros goldens; os nomes começam todos por
/// `nota90_b01_`, não tocam em nenhuma foto antiga).
const String kPastaFotos = 'test/golden/_fotos';

/// Telemóvel médio da varredura (390 × 844, densidade 1), como `kEcraMedio`.
const Size kEcra = Size(390, 844);

const _json = {'content-type': 'application/json; charset=utf-8'};
const _uid = '00000000-0000-4000-8000-00000000b001';
const _email = 'nota90.b01@bora.app';
const _lojaId = 'tasca-da-se';

const _dia = {'open': '00:00', 'close': '00:00', 'closed': false};
const _sempre = {
  'mon': _dia,
  'tue': _dia,
  'wed': _dia,
  'thu': _dia,
  'fri': _dia,
  'sat': _dia,
  'sun': _dia,
};

Map<String, Object?> _linhaLoja(String id, String nome, String cozinha,
        {double? lat, double? lng, String categoria = 'restaurant'}) =>
    {
      'id': id,
      'name': nome,
      'address': 'Rua Inventada 1, Guarda',
      'phone': '',
      'email': '',
      'photo_url': '',
      'cuisine_type': cozinha,
      'is_partner': true,
      'category': categoria,
      'is_online': true,
      'lat': lat,
      'lng': lng,
      'business_hours': _sempre,
      'is_active_admin': true,
      'approval_status': 'approved',
    };

final List<Map<String, Object?>> _lojas = [
  _linhaLoja(_lojaId, 'Tasca da Sé', 'Portuguesa', lat: 40.5380, lng: -7.2670),
  _linhaLoja('forno-serra', 'Forno da Serra', 'Pizza',
      lat: 40.5400, lng: -7.2650),
  _linhaLoja('brasa-alta', 'Brasa Alta', 'Churrasco',
      lat: 40.5420, lng: -7.2600),
  _linhaLoja('granito-burger', 'Granito Burger', 'Hambúrguer',
      lat: 40.5450, lng: -7.2620),
  _linhaLoja('sushi-neve', 'Sushi da Neve', 'Sushi',
      lat: 40.5480, lng: -7.2600),
  _linhaLoja('doce-guarda', 'Doce Guarda', 'Pastelaria',
      lat: 40.5500, lng: -7.2580),
];

Map<String, Object?> _linhaProduto(
        String id, String nome, double preco, String prateleira,
        [String descricao = '']) =>
    {
      'id': id,
      'restaurant_id': _lojaId,
      'name': nome,
      'description': descricao,
      'price': preco,
      'is_available': true,
      'category': prateleira,
      'photo_url': '',
    };

final List<Map<String, Object?>> _produtos = [
  _linhaProduto('p1', 'Caldo verde', 3.50, 'Entradas',
      'Com chouriço da serra e broa.'),
  _linhaProduto('p2', 'Queijo da Serra', 6.00, 'Entradas',
      'Amanteigado, com pão da casa.'),
  _linhaProduto('p3', 'Bacalhau à Brás', 11.50, 'Pratos',
      'Batata palha, ovo e azeitonas.'),
  _linhaProduto('p4', 'Cabrito assado', 14.00, 'Pratos',
      'Assado no forno a lenha, com batata.'),
  _linhaProduto('p5', 'Arroz de pato', 10.50, 'Pratos'),
  _linhaProduto('p6', 'Arroz doce', 3.00, 'Sobremesas'),
  _linhaProduto('p7', 'Água 50 cl', 1.20, 'Bebidas'),
];

/// Carteira inventada: 3,50 € de saldo, 240 tokens, 3 movimentos.
final Map<String, Object?> _carteira = {
  'user_id': _uid,
  'free_cents': 350,
  'tokens_balance': 240,
  'token_value_cents_x100': 50,
  'last_transactions': [
    {
      'id': 'm1',
      'amount_cents': 350,
      'kind': 'free',
      'reason': 'refund',
      'related_order_id': null,
      'balance_after_cents': 350,
      'created_at': '2026-12-01T12:00:00+00:00',
    },
    {
      'id': 'm2',
      'amount_cents': -200,
      'kind': 'free',
      'reason': 'order_payment',
      'related_order_id': null,
      'balance_after_cents': 0,
      'created_at': '2026-11-28T19:30:00+00:00',
    },
    {
      'id': 'm3',
      'amount_cents': 200,
      'kind': 'free',
      'reason': 'admin_grant',
      'related_order_id': null,
      'balance_after_cents': 200,
      'created_at': '2026-11-20T09:15:00+00:00',
    },
  ],
};

/// O estafeta inventado: aprovado, desligado, na Guarda.
const Map<String, Object?> _estafeta = {
  'id': _uid,
  'user_id': _uid,
  'name': 'Rui Estrela',
  'phone': '912345678',
  'approval_status': 'approved',
  'is_online': false,
  'vehicle_type': 'car',
  'lat': 40.5373,
  'lng': -7.2676,
  'avg_rating': 4.9,
  'ratings_count': 32,
};

String _b64(Map<String, Object?> m) =>
    base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');

/// O papel da conta inventada que está com sessão ('client' ou 'driver').
String _papelDaConta = 'client';

Map<String, Object?> _utilizador() => {
      'id': _uid,
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': _email,
      'app_metadata': <String, Object?>{},
      'user_metadata': {
        'bora_role': _papelDaConta,
        'bora_name': _papelDaConta == 'driver' ? 'Rui Estrela' : 'Ana Serra',
        'bora_phone': '912345678',
      },
      'created_at': '2026-12-05T00:00:00Z',
    };

Map<String, Object?> _sessao() {
  final exp =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
          1000;
  return {
    'access_token': '${_b64({'alg': 'HS256', 'typ': 'JWT'})}.'
        '${_b64({'sub': _uid, 'exp': exp, 'role': 'authenticated'})}.assinatura',
    'token_type': 'bearer',
    'expires_in': 3600,
    'refresh_token': 'refresh-de-teste',
    'user': _utilizador(),
  };
}

http.Response _ok(http.Request req, Object? corpo) =>
    http.Response(jsonEncode(corpo), 200, headers: _json, request: req);

/// Respostas a mais do servidor de brincar, por fim do caminho (ex.:
/// `'/rpc/get_user_tokens': 640`). Vazio por omissão: os ecrãs da B0.1 veem
/// exatamente o mesmo servidor de sempre. Quem a enche limpa-a no fim
/// (07/12/2026, fecho-tudo bloco A: cara nova do cliente).
final Map<String, Object?> respostasExtraB01 = <String, Object?>{};

Future<http.Response> _servidor(http.Request req) async {
  final caminho = req.url.path;
  final consulta = Uri.decodeFull(req.url.query);
  for (final extra in respostasExtraB01.entries) {
    if (caminho.endsWith(extra.key)) return _ok(req, extra.value);
  }
  if (caminho.endsWith('/auth/v1/token')) return _ok(req, _sessao());
  if (caminho.endsWith('/auth/v1/user')) return _ok(req, _utilizador());
  final querUmaLinha = (req.headers['Accept'] ?? req.headers['accept'] ?? '')
      .contains('pgrst.object');
  if (caminho.endsWith('/rest/v1/drivers') && _papelDaConta == 'driver') {
    return _ok(req, querUmaLinha ? _estafeta : [_estafeta]);
  }
  if (querUmaLinha) {
    // `.single()` sem linha: o PostgREST responde 406 (o ecrã já trata).
    return http.Response(
        jsonEncode({
          'code': 'PGRST116',
          'details': 'The result contains 0 rows',
          'message': 'JSON object requested, multiple (or no) rows returned',
        }),
        406,
        headers: _json,
        request: req);
  }
  if (caminho.endsWith('/rest/v1/restaurants')) {
    return _ok(
        req, consulta.contains('free_delivery_min_cents') ? const [] : _lojas);
  }
  if (caminho.endsWith('/rest/v1/products')) return _ok(req, _produtos);
  if (caminho.endsWith('/rest/v1/rpc/wallet_get_balance')) {
    return _ok(req, _carteira);
  }
  if (caminho.contains('/rpc/')) return _ok(req, null);
  return _ok(req, const []);
}

/// O mapa no `flutter test`: o canal antigo do Google Maps, que aqui fala com
/// ninguém (o sítio do mapa fica em branco nas fotos). Só falta-lhe uma
/// função que o ecrã de acompanhar o pedido chama ao redesenhar.
class _MapaDeBrincar extends MethodChannelGoogleMapsFlutter {
  @override
  Future<void> updateGroundOverlays(
    GroundOverlayUpdates groundOverlayUpdates, {
    required int mapId,
  }) async {}
}

/// Liga o Supabase ao servidor de brincar e entra com a conta inventada.
/// Chamar UMA vez, no `setUpAll`.
Future<void> preparaFabricaB01() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  await carregaFonteInter();
  await carregaFontesSdk();
  // Peças nativas que o `flutter test` não tem: o mapa (vista da plataforma)
  // e o som. Respondem "está bem" para o ecrã montar; o sítio do mapa fica em
  // branco nas fotos (no telemóvel é o Google Maps que o pinta).
  GoogleMapsFlutterPlatform.instance = _MapaDeBrincar();
  const codec = StandardMethodCodec();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .allMessagesHandler = (canal, respondeNormal, mensagem) async {
    if (canal == 'flutter/platform_views') {
      final chamada = codec.decodeMethodCall(mensagem);
      return codec.encodeSuccessEnvelope(chamada.method == 'create' ? 1 : null);
    }
    if (canal.startsWith('xyz.luan/audioplayers') ||
        canal.startsWith('plugins.flutter.io/google_maps')) {
      return codec.encodeSuccessEnvelope(null);
    }
    return respondeNormal?.call(mensagem);
  };
  await Supabase.initialize(
    url: 'http://127.0.0.1:1',
    publishableKey: 'teste',
    debug: false,
    authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
    httpClient: MockClient(_servidor),
  );
  await Supabase.instance.client.auth
      .signInWithPassword(email: _email, password: 'x');
}

const _d = DayHours(open: '00:00', close: '00:00');
const _horario =
    BusinessHours(mon: _d, tue: _d, wed: _d, thu: _d, fri: _d, sat: _d, sun: _d);

RestaurantModel _loja() => const RestaurantModel(
      id: _lojaId,
      name: 'Tasca da Sé',
      phone: '271000000',
      address: 'Rua Inventada 1, Guarda',
      email: 'tasca@bora.app',
      photoUrl: '',
      cuisineType: 'Portuguesa',
      isPartner: true,
      category: BusinessCategory.restaurant,
      businessHours: _horario,
    );

OrderModel _pedido() => OrderModel(
      id: 'pedido-b01',
      total: 18.40,
      serviceType: OrderServiceType.restaurant,
      status: OrderStatus.preparing,
      createdAt: DateTime.utc(2026, 12, 5, 12),
      vendorName: 'Tasca da Sé',
      pickupLocation: const LatLng(40.5380, -7.2670),
      destination: const LatLng(40.5400, -7.2700),
      prepTimeMinutes: 20,
    );

/// Carrinho com dois pratos da Tasca da Sé e a conta já feita (a conta é
/// dada à mão: aqui não há servidor de preços, e nada disto é dinheiro real).
Future<CartStore> _carrinhoCheio() async {
  final cart = CartStore()
    ..updateDeliveryAddress(
      street: 'Praça Inventada 1',
      city: 'Guarda',
      postalCode: '6300-000',
      location: const LatLng(40.5400, -7.2700),
    )
    ..configureSession(
      serviceType: OrderServiceType.restaurant,
      isPartnerStore: true,
      vendorName: 'Tasca da Sé',
      vendorRestaurantId: _lojaId,
      distanceKm: 1.2,
      pickupLocation: const LatLng(40.5380, -7.2670),
      deliveryLocation: const LatLng(40.5400, -7.2700),
    )
    ..addItem(CartItem(
        productId: 'p3', name: 'Bacalhau à Brás', price: 11.50, quantity: 1))
    ..addItem(
        CartItem(productId: 'p1', name: 'Caldo verde', price: 3.50, quantity: 2));
  cart.chamarQuoteParaTeste = (_) async => {
        'service_type': cart.serviceType.name,
        'subtotal': cart.subtotal,
        'service_fee': 0.99,
        'delivery_fee': 2.50,
        'bag_fee': 0,
        'apartment_surcharge': 0,
        'small_order_fee': 0,
        'customer_total': cart.subtotal + 3.49,
      };
  await cart.quoteOrderPricing();
  return cart;
}

CartStore _carrinhoVazio() => CartStore()
  ..updateDeliveryAddress(
    street: 'Praça Inventada 1',
    city: 'Guarda',
    postalCode: '6300-000',
    location: const LatLng(40.5400, -7.2700),
  );

/// Um dos 10 ecrãs: o nome da foto, se leva carrinho cheio e como se constrói.
class EcraB01 {
  const EcraB01(this.nome, this.constroi,
      {this.carrinhoCheio = false, this.papel = UserRole.client});
  final String nome;
  final Widget Function() constroi;
  final bool carrinhoCheio;
  final UserRole papel;
}

/// Os 10 ecrãs principais da missão, pela ordem do pedido.
final List<EcraB01> kEcrasB01 = [
  EcraB01('01_inicio_cliente', () => const ClientHomeScreen()),
  EcraB01('02_lista_restaurantes', () => const RestaurantsScreen()),
  EcraB01('03_pagina_loja',
      () => const RestaurantMenuScreen(
          restaurant:
              Restaurant(name: 'Tasca da Sé', isPartner: true, menu: []),
          restaurantId: _lojaId)),
  EcraB01('04_carrinho', () => const CartScreen(), carrinhoCheio: true),
  EcraB01('05_pagamento', () => const PaymentMethodScreen(),
      carrinhoCheio: true),
  EcraB01('06_acompanhar_pedido', () => OrderTrackingScreen(order: _pedido())),
  EcraB01('07_perfil', () => const ProfileScreen()),
  EcraB01('08_carteira_tokens', () => const WalletHistoryScreen()),
  EcraB01('09_inicio_estafeta', () => const DriverHomeScreen(),
      papel: UserRole.driver),
  EcraB01('10_painel_parceiro', () => PartnerDashboardScreen(restaurant: _loja()),
      papel: UserRole.partner),
];

final _chaveFoto = GlobalKey();

/// O título da barra de cima tem `fontFamily: null` no tema; no telemóvel isso
/// é a letra do sistema, no `flutter test` são blocos. Passa a Inter (como
/// `gorjetas_taxa_capturas_test.dart` já faz). Vale igual para todos os temas.
ThemeData _comTituloLegivel(ThemeData tema) => tema.copyWith(
      appBarTheme: tema.appBarTheme.copyWith(
        titleTextStyle:
            tema.appBarTheme.titleTextStyle?.copyWith(fontFamily: 'Inter'),
      ),
    );

Future<void> _servidorResponde(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 400));
}

/// Grava a foto do que está no ecrã AGORA em [ficheiro] (para uma 2.ª foto
/// dentro de `depoisDaFoto`, ex.: o cartão do carrinho em baixo).
Future<void> gravaFotoAtualB01(WidgetTester tester, File ficheiro) async {
  final boundary =
      _chaveFoto.currentContext!.findRenderObject() as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (!ficheiro.parent.existsSync()) ficheiro.parent.createSync(recursive: true);
    ficheiro.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// Monta [ecra] com [tema], deixa o servidor de brincar responder e grava a
/// foto em `test/golden/_fotos/nota90_b01_<nome>_<sufixo>.png`.
///
/// Devolve os erros apanhados durante a montagem (lista vazia = limpo). Não
/// rebenta aqui: quem chama decide (a foto "antes" e a "depois" passam pelo
/// mesmíssimo caminho, por isso comparam-se).
///
/// [prefixo] muda o começo do nome da foto (por omissão `nota90_b01_`) e
/// [depoisDaFoto], se vier, corre com o ecrã ainda montado, logo a seguir à
/// foto — é aí que um teste confere o que está no ecrã (07/12/2026).
Future<List<Object>> fotografaEcraB01(
  WidgetTester tester, {
  required EcraB01 ecra,
  required ThemeData tema,
  required String sufixo,
  String prefixo = 'nota90_b01_',
  Future<void> Function(WidgetTester tester)? depoisDaFoto,
  Size tamanho = kEcra,
  Future<CartStore> Function()? carrinho,
}) async {
  // 14/12/2026 (carrinho-cartao-arrastar): [tamanho] e [carrinho] opcionais —
  // por omissão é tudo como antes (390×844 e o carrinho da Tasca da Sé).
  tester.view.physicalSize = tamanho;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final erros = <Object>[];
  void apanha() {
    Object? e;
    while ((e = tester.takeException()) != null) {
      erros.add(e!);
    }
  }

  final papel = ecra.papel == UserRole.driver ? 'driver' : 'client';
  if (papel != _papelDaConta) {
    _papelDaConta = papel;
    await tester.runAsync(() => Supabase.instance.client.auth
        .signInWithPassword(email: _email, password: 'x'));
  }

  final lojas = RestaurantStore();
  final estafetas = DriverStore();
  final sessao = SessionStore();
  final conta = (await tester.runAsync(() async {
    final a = AuthStore();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    return a;
  }))!;
  final carrinhoDoEcra = carrinho != null
      ? (await tester.runAsync(carrinho))!
      : ecra.carrinhoCheio
          ? (await tester.runAsync(_carrinhoCheio))!
          : _carrinhoVazio();
  await tester.runAsync(() => sessao.setRole(ecra.papel));
  final pedidos = OrderStore(driverStore: estafetas)
    ..updateAuthStore(conta)
    ..updateDriverStore(estafetas)
    ..updateRestaurantStore(lojas);
  final produtosDoParceiro = PartnerProductStore()
    ..updateRestaurantStore(lojas);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SessionStore>.value(value: sessao),
        ChangeNotifierProvider<AuthStore>.value(value: conta),
        ChangeNotifierProvider<CartStore>.value(value: carrinhoDoEcra),
        ChangeNotifierProvider<FavoriteStore>(create: (_) => FavoriteStore()),
        ChangeNotifierProvider<DriverStore>.value(value: estafetas),
        ChangeNotifierProvider<RestaurantStore>.value(value: lojas),
        ChangeNotifierProvider<TvdeStore>(create: (_) => TvdeStore()),
        ChangeNotifierProvider<CarwashStore>(create: (_) => CarwashStore()),
        ChangeNotifierProvider<CasaStore>(create: (_) => CasaStore()),
        ChangeNotifierProvider<PartnerProductStore>.value(
            value: produtosDoParceiro),
        ChangeNotifierProvider<OrderStore>.value(value: pedidos),
      ],
      child: RepaintBoundary(
        key: _chaveFoto,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: _comTituloLegivel(tema),
          home: ecra.constroi(),
        ),
      ),
    ),
  );
  apanha();
  await _servidorResponde(tester);
  apanha();

  final boundary =
      _chaveFoto.currentContext!.findRenderObject() as RenderRepaintBoundary;
  final ficheiro = File('$kPastaFotos/$prefixo${ecra.nome}_$sufixo.png');
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (!ficheiro.parent.existsSync()) ficheiro.parent.createSync(recursive: true);
    ficheiro.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
  if (depoisDaFoto != null) {
    await depoisDaFoto(tester);
    apanha();
  }

  // Desmonta e deixa correr o que ficou agendado (temporizadores das lojas,
  // do carrinho e do mapa), como fazem os outros testes que montam estes ecrãs.
  await tester.pump(const Duration(seconds: 10));
  await tester.pumpWidget(const SizedBox.shrink());
  // As lojas de estado foram criadas aqui (fora da árvore): fecham-se à mão,
  // e o canal de tempo real (que no teste nunca liga) deixa de tentar.
  pedidos.dispose();
  produtosDoParceiro.dispose();
  lojas.dispose();
  estafetas.dispose();
  conta.dispose();
  await tester.runAsync(() async {
    await Supabase.instance.client.removeAllChannels();
    await Supabase.instance.client.realtime.disconnect();
  });
  TalaoPendenteService.reiniciarMemoriaParaTeste();
  await tester.pump(const Duration(minutes: 5));
  apanha();
  return erros;
}
