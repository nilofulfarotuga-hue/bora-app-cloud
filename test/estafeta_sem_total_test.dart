// Missão estafeta-sem-total-2026-12-15 (harness copiado de
// pedido_seguinte_aparece_test.dart).
//
// O caso real: pedido Boom! 4c8f093a, pago por MB Way — o estafeta via
// "Pedido 34,37 €" no ecrã da entrega. Decisão do Danilo (15/12/2026): o
// estafeta NÃO vê quanto o cliente pagou. Padrão Uber Eats / Glovo / iFood:
// vê o que ganha, distância, loja, cliente e tokens; dinheiro só quando tem
// de fazer alguma coisa com ele (RECEBER à porta, PAGAR na loja).
//
// Estes testes montam o ecrã do mapa VERDADEIRO com um servidor de brincar
// (nada toca em produção: 127.0.0.1:1), nos 3 casos, e gravam as fotos em
// docs/missoes/estafeta-sem-total-2026-12-15/.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bora_app/auth/auth_store.dart';
import 'package:bora_app/models/driver_model.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/screens/driver_map_screen.dart';
import 'package:bora_app/services/fila_estafeta.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/viagem_service.dart';
import 'package:bora_app/stores/driver_store.dart';
import 'package:bora_app/stores/order_store.dart';
import 'package:bora_app/stores/restaurant_store.dart';
import 'package:bora_app/utils/estafeta_ve_total.dart';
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

import 'golden/fabrica_de_fotos.dart' show carregaFonteInter, carregaFontesSdk;

const _json = {'content-type': 'application/json; charset=utf-8'};
const _uid = '00000000-0000-4000-8000-0000000e1512';
const _email = 'sem.total@driver.bora.app';
const _pastaFotos = 'docs/missoes/estafeta-sem-total-2026-12-15';

final Map<String, OrderModel> _noServidor = {};

String _b64(Map<String, Object?> m) =>
    base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');

Map<String, Object?> _utilizador() => {
      'id': _uid,
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': _email,
      'app_metadata': <String, Object?>{},
      'user_metadata': {
        'bora_role': 'driver',
        'bora_name': 'Rui Estrela',
        'bora_phone': '912345678',
      },
      'created_at': '2026-12-15T00:00:00Z',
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

Future<http.Response> _servidor(http.Request req) async {
  final caminho = req.url.path;
  if (caminho.endsWith('/auth/v1/token')) return _ok(req, _sessao());
  if (caminho.endsWith('/auth/v1/user')) return _ok(req, _utilizador());
  if (caminho.contains('/rpc/')) return _ok(req, null);
  final querUmaLinha = (req.headers['Accept'] ?? req.headers['accept'] ?? '')
      .contains('pgrst.object');
  if (querUmaLinha) {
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
  if (caminho.endsWith('/rest/v1/orders')) {
    // As colunas que só o servidor escreve (gatilhos) e que o toSupabase não
    // manda: vêm na linha como na produção.
    return _ok(req, [
      for (final o in _noServidor.values)
        {
          ...o.toSupabase(),
          'loja_pagamento_estado': o.lojaPagamentoEstado,
          'loja_pagar_valor': o.lojaPagarValor,
          'cash_total_due': o.cashTotalDue,
          'wallet_applied_cents': o.walletAppliedCents,
          'driver_earnings': o.driverEarnings,
          'payment_status': o.paymentStatus.name,
        }
    ]);
  }
  return _ok(req, const []);
}

class _MapaDeBrincar extends MethodChannelGoogleMapsFlutter {
  @override
  Future<void> updateGroundOverlays(
    GroundOverlayUpdates groundOverlayUpdates, {
    required int mapId,
  }) async {}
}

OrderModel _base(
  String id, {
  required PaymentMethod pagamento,
  required double total,
  String loja = 'Boom! Burger',
  OrderStatus estado = OrderStatus.onTheWay,
  double? cashTotalDue,
  int saldoCents = 0,
  String? lojaEstado,
  double lojaPagar = 0,
}) =>
    OrderModel(
      id: id,
      total: total,
      serviceType: OrderServiceType.restaurant,
      status: estado,
      createdAt: DateTime.utc(2026, 12, 15, 12, 10),
      vendorName: loja,
      isPartnerStore: true,
      paymentMethod: pagamento,
      paymentStatus: pagamento == PaymentMethod.cash
          ? PaymentStatus.pending
          : PaymentStatus.paid,
      assignedDriverId: _uid,
      customerName: 'Cliente Teste',
      driverEarnings: 4.24,
      distanceKm: 2.3,
      cashTotalDue: cashTotalDue,
      walletAppliedCents: saldoCents,
      lojaPagamentoEstado: lojaEstado,
      lojaPagarValor: lojaPagar,
      pickupLocation: const LatLng(40.5380, -7.2670),
      destination: const LatLng(40.5400, -7.2700),
    );

/// Avisos antigos do painel de baixo, só de depuração (os mesmos de
/// pedido_seguinte_aparece_test.dart). Qualquer outro erro rebenta.
void _ignorarAvisosAntigosDoPainel() {
  final original = FlutterError.onError;
  FlutterError.onError = (detalhes) {
    final texto = detalhes.exceptionAsString();
    final flexibleDuplo = texto.contains('Competing ParentDataWidgets') &&
        texto.contains('Flexible(flex: 1)');
    final filaLarga = detalhes.library == 'rendering library' &&
        texto.contains('A RenderFlex overflowed by');
    if (flexibleDuplo || filaLarga) return;
    original?.call(detalhes);
  };
  addTearDown(() => FlutterError.onError = original);
}

Future<void> _deixaResponder(WidgetTester t, {int voltas = 12}) async {
  for (var i = 0; i < voltas; i++) {
    await t
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

void Function()? _paraFechar;
final _chaveFoto = GlobalKey();

Future<void> _abrirMapa(WidgetTester t, OrderModel pedido) async {
  _ignorarAvisosAntigosDoPainel();
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);

  _noServidor
    ..clear()
    ..[pedido.id] = pedido;

  final lojas = RestaurantStore();
  final estafetas = DriverStore(ligarAoServidor: false)
    ..configurePrimaryDriver(
      name: 'Rui Estrela',
      phone: '912345678',
      vehicleType: VehicleType.motorcycle,
      driverId: _uid,
    );
  final conta = (await t.runAsync(() async {
    final a = AuthStore();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    return a;
  }))!;
  final pedidosStore = OrderStore(driverStore: estafetas)
    ..updateAuthStore(conta)
    ..updateDriverStore(estafetas)
    ..updateRestaurantStore(lojas);
  await t.runAsync(() => pedidosStore.loadOrders(force: true));
  expect(pedidosStore.myOrders.map((o) => o.id), [pedido.id],
      reason: 'o pedido de brincar tem de chegar ao estafeta');

  _paraFechar = () {
    final semEstafeta = DriverStore(ligarAoServidor: false);
    pedidosStore.updateDriverStore(semEstafeta);
    pedidosStore.dispose();
    semEstafeta.dispose();
    lojas.dispose();
    estafetas.dispose();
    conta.dispose();
  };

  await t.pumpWidget(RepaintBoundary(
    key: _chaveFoto,
    child: MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthStore>.value(value: conta),
        ChangeNotifierProvider<DriverStore>.value(value: estafetas),
        ChangeNotifierProvider<RestaurantStore>.value(value: lojas),
        ChangeNotifierProvider<OrderStore>.value(value: pedidosStore),
      ],
      child: const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: DriverMapScreen(),
      ),
    ),
  ));
  await _deixaResponder(t);
  expect(find.byType(DriverMapScreen), findsOneWidget);
}

/// Puxa o painel de baixo para cima (como o dedo) e grava a foto.
Future<void> _foto(WidgetTester t, String nome) async {
  // O painel abre fechado (a pega fica perto do fundo): o dedo puxa-o.
  for (var i = 0; i < 3; i++) {
    await t.dragFrom(const Offset(195, 740), const Offset(0, -300));
    await _deixaResponder(t, voltas: 4);
  }
  // O aviso "GPS desligado" do teste (sem GPS) tapa o fundo: fora da foto.
  ScaffoldMessenger.maybeOf(t.element(find.byType(DriverMapScreen)))
      ?.clearSnackBars();
  await _deixaResponder(t, voltas: 6);
  final boundary =
      _chaveFoto.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) return;
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) return;
    final dir = Directory(_pastaFotos);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    File('$_pastaFotos/$nome.png')
        .writeAsBytesSync(bytes.buffer.asUint8List());
  });
}

Future<void> _arrumar(WidgetTester t) async {
  await t.pump(const Duration(seconds: 10));
  await t.pumpWidget(const SizedBox.shrink());
  _paraFechar?.call();
  _paraFechar = null;
  await t.runAsync(() async {
    await Supabase.instance.client.removeAllChannels();
    await Supabase.instance.client.realtime.disconnect();
  });
  await t.pump(const Duration(minutes: 5));
}

/// Todo o texto visível no ecrã do mapa, numa linha (para procurar valores).
String _textoDoEcra(WidgetTester t) => t
    .widgetList<Text>(find.descendant(
        of: find.byType(DriverMapScreen), matching: find.byType(Text)))
    .map((w) => w.data ?? w.textSpan?.toPlainText() ?? '')
    .join(' | ');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await carregaFonteInter();
    await carregaFontesSdk();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    GoogleMapsFlutterPlatform.instance = _MapaDeBrincar();
    const codec = StandardMethodCodec();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .allMessagesHandler = (canal, respondeNormal, mensagem) async {
      if (canal == 'flutter/platform_views') {
        final chamada = codec.decodeMethodCall(mensagem);
        return codec
            .encodeSuccessEnvelope(chamada.method == 'create' ? 1 : null);
      }
      if (canal.startsWith('xyz.luan/audioplayers') ||
          canal.startsWith('plugins.flutter.io/google_maps') ||
          canal.startsWith('flutter.baseflow.com/geolocator')) {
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
  });

  var n = 0;
  setUp(() {
    n++;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FilaEstafeta.limparParaTeste();
    ViagemService.limparParaTeste();
    InterruptoresApp.instance.esquecer();
  });

  group('o interruptor estafeta_ve_total_cliente', () {
    test('sem nada lido do servidor: escondido', () {
      expect(estafetaVeTotalCliente(), isFalse);
    });
    test('ligado no painel: mostra', () {
      InterruptoresApp.instance.definirParaTeste(
          {InterruptoresApp.estafetaVeTotalCliente: true});
      expect(estafetaVeTotalCliente(), isTrue);
    });
  });

  testWidgets(
      'caso 1 — pago por MB Way (Boom! 34,37 €): nenhum valor do cliente, '
      'ficam Ganhos, Distância e Tokens', (t) async {
    await _abrirMapa(
        t,
        _base('mbway-4c8f093a-4000-8000-00000000000$n',
            pagamento: PaymentMethod.mbway,
            total: 34.37,
            lojaEstado: 'ja_pago'));
    final texto = _textoDoEcra(t);
    expect(texto, isNot(contains('34,37')), reason: texto);
    expect(find.text('Pedido'), findsNothing);
    expect(find.text('Receber'), findsNothing);
    expect(find.text('Ganhos'), findsOneWidget);
    expect(find.text('+4,24 €'), findsOneWidget);
    expect(find.text('Distância'), findsOneWidget);
    expect(find.text('Tokens'), findsOneWidget);
    await _foto(t, '1-mbway-sem-total');
    await _arrumar(t);
  });

  testWidgets(
      'caso 2 — dinheiro com parte paga em saldo: só "Receber 13,40 €", '
      'nunca o total 18,40 € nem o saldo 5,00 €', (t) async {
    await _abrirMapa(
        t,
        _base('cash-5e0d0a00-4000-8000-00000000000$n',
            pagamento: PaymentMethod.cash,
            total: 18.40,
            cashTotalDue: 13.40,
            saldoCents: 500));
    final texto = _textoDoEcra(t);
    expect(texto, isNot(contains('18,40')), reason: texto);
    expect(texto, isNot(contains('5,00 €')), reason: texto);
    expect(texto, contains('13,40'));
    expect(find.text('Pedido'), findsNothing);
    expect(find.text('Receber'), findsOneWidget);
    expect(texto, contains('Parte já paga na app'));
    await _foto(t, '2-dinheiro-so-receber');
    await _arrumar(t);
  });

  testWidgets(
      'caso 3 — pagar na loja: "Pagas 13,80 € na loja" e o que cobra; sem o '
      'chip "Pedido"', (t) async {
    await _abrirMapa(
        t,
        _base('loja-7a1b2c3d-4000-8000-00000000000$n',
            pagamento: PaymentMethod.cash,
            total: 19.71,
            cashTotalDue: 19.71,
            estado: OrderStatus.driverAccepted,
            lojaEstado: 'pagar_loja',
            lojaPagar: 13.80));
    final texto = _textoDoEcra(t);
    expect(texto, contains('13,80'), reason: texto);
    expect(find.text('Pedido'), findsNothing);
    await _foto(t, '3-pagar-na-loja');
    await _arrumar(t);
  });

  testWidgets(
      'interruptor ligado no painel: o chip "Pedido" com o total volta',
      (t) async {
    InterruptoresApp.instance.definirParaTeste(
        {InterruptoresApp.estafetaVeTotalCliente: true});
    await _abrirMapa(
        t,
        _base('ligado-4c8f093a-4000-8000-00000000000$n',
            pagamento: PaymentMethod.mbway,
            total: 34.37,
            lojaEstado: 'ja_pago'));
    expect(find.text('Pedido'), findsOneWidget);
    expect(_textoDoEcra(t), contains('34,37'));
    await _arrumar(t);
  });
}
