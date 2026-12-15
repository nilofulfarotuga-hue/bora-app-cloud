// Missão pedido-seguinte-aparece-2026-12-14 — testes de unidade do B1.
// Copiar para test/ DEPOIS de correr aplicar_b1.py (usam os métodos novos do
// OrderStore: aoMudarPedidoAtribuido, aoEmitirAtivosDoStream,
// recarregarAtivosDoEstafeta).
//
// O caso real (14/12/2026): 2 pedidos ativos do estafeta — Isabel (Continente,
// aceite por ele) e o Favor do Divan (atribuído pelo admin: UPDATE
// assigned_driver_id NULL → estafeta). Cada UPDATE de um pedido apagava os
// outros da memória da app; ao entregar o da Isabel, ficou "À espera de
// pedidos". Servidor de brincar: nada toca em produção (127.0.0.1:1).
import 'dart:convert';

import 'package:bora_app/models/driver_model.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/stores/driver_store.dart';
import 'package:bora_app/stores/order_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _json = {'content-type': 'application/json; charset=utf-8'};
const _uid = '00000000-0000-4000-8000-0000000d1415';

/// O que a base tem, por id.
final Map<String, OrderModel> _naBase = {};

Future<http.Response> _servidor(http.Request req) async {
  final caminho = req.url.path;
  if (caminho.endsWith('/rest/v1/orders')) {
    final q = req.url.queryParameters;
    final porEstafeta = q['assigned_driver_id'];
    final porEstado = q['status'];
    final linhas = _naBase.values.where((o) {
      if (porEstafeta != null &&
          porEstafeta != 'eq.${o.assignedDriverId ?? ''}') {
        return false;
      }
      if (porEstado != null && porEstado.startsWith('in.(')) {
        final lista = porEstado
            .substring(4, porEstado.length - 1)
            .split(',')
            .map((v) => v.replaceAll('"', ''));
        if (!lista.contains(o.status.name)) return false;
      }
      return true;
    });
    return http.Response(
        jsonEncode([for (final o in linhas) o.toSupabase()]), 200,
        headers: _json, request: req);
  }
  return http.Response('[]', 200, headers: _json, request: req);
}

OrderModel _pedido(String id, OrderStatus estado, {String? estafeta = _uid}) =>
    OrderModel(
      id: id,
      total: 14.90,
      serviceType: OrderServiceType.restaurant,
      status: estado,
      createdAt: DateTime.utc(2026, 12, 14, 18, 30),
      vendorName: 'Continente',
      paymentMethod: PaymentMethod.cash,
      assignedDriverId: estafeta,
      customerName: 'Cliente Teste',
      pickupLocation: const LatLng(40.5380, -7.2670),
      destination: const LatLng(40.5400, -7.2700),
    );

Map<String, dynamic> _linha(OrderModel o) => o.toSupabase();

Set<String> _ids(OrderStore s) => s.myOrders.map((o) => o.id).toSet();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const isabel = 'isabel-8deca616-4000-8000-000000000001';
  const favor = 'favor-30cc811b-4000-8000-000000000002';

  late DriverStore estafetas;
  late OrderStore pedidos;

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

  setUp(() async {
    OrderStore.intervaloLeituraAtivos = const Duration(milliseconds: 10);
    _naBase.clear();
    estafetas = DriverStore(ligarAoServidor: false)
      ..configurePrimaryDriver(
        name: 'Danilo',
        phone: '912345678',
        vehicleType: VehicleType.motorcycle,
        driverId: _uid,
      );
    pedidos = OrderStore(driverStore: estafetas)..updateDriverStore(estafetas);
    // A leitura dos ativos do arranque (base vazia) passa.
    await pedidos.recarregarAtivosDoEstafeta();
  });

  tearDown(() async {
    final semEstafeta = DriverStore(ligarAoServidor: false);
    pedidos.updateDriverStore(semEstafeta);
    pedidos.dispose();
    semEstafeta.dispose();
    estafetas.dispose();
    await Supabase.instance.client.removeAllChannels();
  });

  test('(a) 2 pedidos ativos, chega o UPDATE de um: ficam os 2', () async {
    final a = _pedido(isabel, OrderStatus.driverAccepted);
    final b = _pedido(favor, OrderStatus.driverAccepted);
    pedidos.aoMudarPedidoAtribuido(_linha(a), _uid);
    pedidos.aoMudarPedidoAtribuido(_linha(b), _uid);
    expect(_ids(pedidos), {isabel, favor});

    // A Isabel passa a recolhido (UPDATE só dessa linha).
    final aRecolhido = _pedido(isabel, OrderStatus.pickedUp);
    pedidos.aoMudarPedidoAtribuido(_linha(aRecolhido), _uid);
    expect(_ids(pedidos), {isabel, favor},
        reason: 'o UPDATE da Isabel não pode apagar o Favor');
    expect(pedidos.myOrders.firstWhere((o) => o.id == isabel).status,
        OrderStatus.pickedUp);
  });

  test(
      '(b) pedido atribuído pelo admin (UPDATE NULL → estafeta) e depois '
      'emissão do stream 3 sem ele: continua lá', () async {
    final a = _pedido(isabel, OrderStatus.onTheWay);
    final b = _pedido(favor, OrderStatus.driverAccepted);
    _naBase[isabel] = a;
    _naBase[favor] = b;
    pedidos.aoEmitirAtivosDoStream([_linha(a)]);
    // 19:00 — admin_reassign_order: o canal 4 vê a passagem NULL → estafeta.
    pedidos.aoMudarPedidoAtribuido(_linha(b), _uid);
    expect(_ids(pedidos), {isabel, favor});

    // O stream 3 volta a emitir — sem o Favor (não vê NULL → estafeta).
    pedidos.aoEmitirAtivosDoStream([_linha(a)]);
    expect(_ids(pedidos), contains(favor),
        reason: 'o stream 3 não apaga o que o canal 4 juntou');

    // E a leitura à base confirma os 2.
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await pedidos.recarregarAtivosDoEstafeta();
    expect(_ids(pedidos), {isabel, favor});
  });

  test(
      '(c) entrega do 1.º: myOrders fica com o 2.º (mesmo que a app o '
      'tivesse perdido, vem da base)', () async {
    final a = _pedido(isabel, OrderStatus.onTheWay);
    _naBase[isabel] = a;
    pedidos.aoEmitirAtivosDoStream([_linha(a)]);
    // O Favor foi atribuído e a app NÃO recebeu nada (só a base sabe).
    _naBase[favor] = _pedido(favor, OrderStatus.driverAccepted);
    expect(_ids(pedidos), {isabel});

    // Entregue: o canal 4 traz o UPDATE da Isabel (delivered).
    final entregue = _pedido(isabel, OrderStatus.delivered);
    _naBase[isabel] = entregue;
    pedidos.aoMudarPedidoAtribuido(_linha(entregue), _uid);

    // A leitura dos ativos (pedida pelo próprio evento) traz o Favor.
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final depois = await pedidos.recarregarAtivosDoEstafeta();
    expect(depois.map((o) => o.id), [favor]);
    expect(_ids(pedidos), {favor});
  });

  test('a leitura à base não ressuscita um pedido já entregue na app',
      () async {
    final a = _pedido(isabel, OrderStatus.onTheWay);
    pedidos.aoMudarPedidoAtribuido(_linha(a), _uid);
    // A base ainda diz "a caminho" (leitura velha), a app já o tem entregue.
    _naBase[isabel] = a;
    pedidos.aoMudarPedidoAtribuido(
        _linha(_pedido(isabel, OrderStatus.delivered)), _uid);
    await pedidos.recarregarAtivosDoEstafeta();
    expect(_ids(pedidos), isEmpty);
  });

  test('pedido retirado ao estafeta pelo admin sai da app', () async {
    final b = _pedido(favor, OrderStatus.driverAccepted);
    pedidos.aoMudarPedidoAtribuido(_linha(b), _uid);
    expect(_ids(pedidos), {favor});
    pedidos.aoMudarPedidoAtribuido(
        _linha(_pedido(favor, OrderStatus.callingDriver, estafeta: null)),
        _uid);
    expect(_ids(pedidos), isEmpty);
  });
}
