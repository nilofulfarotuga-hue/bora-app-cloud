// Missão pedido-seguinte-aparece-2026-12-14 (harness copiado de
// ecra_preto_depois_do_codigo_test.dart, missão de 07/12/2026).
//
// O caso real: pedido 9ac9e22c (Boom! Burger, MB Way), entregue às 20:43:17.
// O estafeta escreveu o código, carregou em Confirmar, o servidor fechou a
// entrega — e a app ficou no mapa, sem pedido nenhum, com o ecrã todo preto,
// até fechar e abrir a app. A 06/12 o mesmo com o pedido da Tiago's Pizza.
//
// A causa: o pedido passa a entregue ANTES de o diálogo do código fechar. O
// botão do chat e a faixa do dinheiro saem do ecrã, o Flutter reaproveita o
// lugar deles para o painel de baixo e desmonta o painel (o dono do diálogo).
// Com o painel desmontado, o "volta ao ecrã de espera" nunca corria. O mesmo
// no pedido a dinheiro (sem código).
//
// Estes testes montam o ecrã do mapa VERDADEIRO por cima de um ecrã de
// espera, com um servidor de brincar (nada toca em produção: 127.0.0.1:1).
import 'dart:async';
import 'dart:convert';

import 'package:bora_app/auth/auth_store.dart';
import 'package:bora_app/models/driver_model.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/screens/driver_map_screen.dart';
import 'package:bora_app/services/fila_estafeta.dart';
import 'package:bora_app/services/viagem_service.dart';
import 'package:bora_app/stores/driver_store.dart';
import 'package:bora_app/stores/order_store.dart';
import 'package:bora_app/stores/restaurant_store.dart';
import 'package:flutter/material.dart';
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

const _json = {'content-type': 'application/json; charset=utf-8'};
const _uid = '00000000-0000-4000-8000-0000000d1414';
const _email = 'pedido.seguinte@driver.bora.app';
const _chaveEspera = Key('ecra_espera_estafeta');

/// Os pedidos que o servidor de brincar tem, por id.
final Map<String, OrderModel> _noServidor = {};

/// Chamadas que o servidor recebeu (para provar que o código foi enviado).
final List<String> _rpcs = [];

/// Leituras de `orders` que a app fez (a query de cada uma).
final List<String> _leiturasOrders = [];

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
      'created_at': '2026-12-07T00:00:00Z',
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

/// O tempo real: a linha do pedido chega à app (aqui, uma releitura dos
/// pedidos, que troca os objetos como o Realtime faz).
Future<void> Function()? _tempoReal;

/// A resposta ao fecho da entrega espera por este portão — o tempo real
/// chega ANTES da resposta, como no telemóvel do estafeta a 07/12.
Completer<void>? _portao;

Future<void> _entregue(String? id) async {
  final o = id == null ? null : _noServidor[id];
  if (o == null) return;
  o.status = OrderStatus.delivered;
  await _tempoReal?.call();
  await _portao?.future;
}

Future<http.Response> _servidor(http.Request req) async {
  final caminho = req.url.path;
  if (caminho.endsWith('/auth/v1/token')) return _ok(req, _sessao());
  if (caminho.endsWith('/auth/v1/user')) return _ok(req, _utilizador());
  if (caminho.contains('/rpc/')) {
    final nome = caminho.split('/rpc/').last;
    _rpcs.add(nome);
    Map<String, dynamic> corpo = const {};
    try {
      corpo = Map<String, dynamic>.from(jsonDecode(req.body) as Map);
    } catch (_) {}
    final id = corpo['p_order_id'] as String?;
    switch (nome) {
      case 'driver_validate_delivery_pin':
        // O servidor aceita o código e fecha a entrega.
        await _entregue(id);
        return _ok(req, {'ok': true});
      case 'driver_finish_cash_order':
        await _entregue(id);
        return _ok(req, {'ok': true, 'status': 'delivered'});
      case 'estafeta_entrega_precisa_foto':
        return _ok(req, {'ok': true, 'exigida': false, 'ja_tem_foto': false});
    }
    return _ok(req, null);
  }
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
    _leiturasOrders.add(req.url.query);
    // Os filtros do PostgREST que a rede de segurança usa
    // (assigned_driver_id=eq.X, status=in.(a,b,c)).
    final q = req.url.queryParameters;
    final porEstafeta = q['assigned_driver_id'];
    final porEstado = q['status'];
    final linhas = _noServidor.values.where((o) {
      if (porEstafeta != null &&
          porEstafeta != 'eq.${o.assignedDriverId ?? ''}') {
        return false;
      }
      if (porEstado != null && porEstado.startsWith('in.(')) {
        final lista = porEstado
            .substring(4, porEstado.length - 1)
            .split(',')
            .map((v) => v.replaceAll('"', ''))
            .toList();
        if (!lista.contains(o.status.name)) return false;
      }
      return true;
    });
    return _ok(req, [for (final o in linhas) o.toSupabase()]);
  }
  return _ok(req, const []);
}

/// O mapa no `flutter test`: o canal antigo do Google Maps, que aqui não fala
/// com ninguém (como em `golden/nota90_b01_fabrica.dart`).
class _MapaDeBrincar extends MethodChannelGoogleMapsFlutter {
  @override
  Future<void> updateGroundOverlays(
    GroundOverlayUpdates groundOverlayUpdates, {
    required int mapId,
  }) async {}
}

OrderModel _pedido(String id,
        {required PaymentMethod pagamento,
        String loja = 'Boom! Burger',
        OrderStatus estado = OrderStatus.onTheWay,
        String cliente = 'Cliente Teste'}) =>
    OrderModel(
      id: id,
      total: 14.90,
      serviceType: OrderServiceType.restaurant,
      status: estado,
      createdAt: DateTime.utc(2026, 12, 7, 20, 10),
      vendorName: loja,
      isPartnerStore: true,
      paymentMethod: pagamento,
      assignedDriverId: _uid,
      customerName: cliente,
      pickupLocation: const LatLng(40.5380, -7.2670),
      destination: const LatLng(40.5400, -7.2700),
    );

/// O ecrã de espera do estafeta (o "À espera de pedidos…" do início).
class _EcraEspera extends StatelessWidget {
  const _EcraEspera();

  @override
  Widget build(BuildContext context) => Scaffold(
        key: _chaveEspera,
        body: Center(
          child: ElevatedButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const DriverMapScreen()),
            ),
            child: const Text('À espera de pedidos…'),
          ),
        ),
      );
}

final _navKey = GlobalKey<NavigatorState>();

/// Dois avisos ANTIGOS do painel de baixo, só do modo de depuração, que nada
/// têm a ver com o ecrã preto (reportados no relatório da missão, não
/// corrigidos aqui): o botão "Chat" com o texto num `Flexible` dentro do
/// `OutlinedButton.icon` (que já põe o seu) e a fila Pedido/Receber/Distância
/// que passa a largura num telemóvel de 390. Qualquer outro erro rebenta.
void _ignorarAvisosAntigosDoPainel() {
  final original = FlutterError.onError;
  FlutterError.onError = (detalhes) {
    // Só a mensagem curta: o texto completo pede ao inspetor a cadeia de
    // widgets, que já pode estar desmontada (e isso é outro erro).
    final texto = detalhes.exceptionAsString();
    final flexibleDuplo =
        texto.contains('Competing ParentDataWidgets') &&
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

/// Monta o ecrã de espera, carrega os [pedidos] e abre o mapa por cima.
Future<OrderStore> _abrirMapa(WidgetTester t, List<OrderModel> pedidos) async {
  _ignorarAvisosAntigosDoPainel();
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);

  _noServidor
    ..clear()
    ..addAll({for (final p in pedidos) p.id: p});
  _rpcs.clear();
  _leiturasOrders.clear();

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
  expect(pedidosStore.myOrders.map((o) => o.id).toSet(),
      pedidos.map((o) => o.id).toSet(),
      reason: 'os pedidos de brincar têm de chegar ao estafeta');

  // O tempo real deste teste: a app relê os pedidos (objetos novos, como o
  // Realtime) e o ecrã redesenha.
  _tempoReal = () => pedidosStore.loadOrders(force: true);
  _paraFechar = () {
    // O "religar em 5 s" do OrderStore não é cancelado pelo dispose; sem
    // estafeta ele desiste (e o canal geral é o dispose que fecha).
    final semEstafeta = DriverStore(ligarAoServidor: false);
    pedidosStore.updateDriverStore(semEstafeta);
    pedidosStore.dispose();
    semEstafeta.dispose();
    lojas.dispose();
    estafetas.dispose();
    conta.dispose();
  };

  await t.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthStore>.value(value: conta),
      ChangeNotifierProvider<DriverStore>.value(value: estafetas),
      ChangeNotifierProvider<RestaurantStore>.value(value: lojas),
      ChangeNotifierProvider<OrderStore>.value(value: pedidosStore),
    ],
    child: MaterialApp(
      navigatorKey: _navKey,
      debugShowCheckedModeBanner: false,
      home: const _EcraEspera(),
    ),
  ));
  await t.pump();
  await t.tap(find.text('À espera de pedidos…'));
  await _deixaResponder(t);
  expect(find.byType(DriverMapScreen), findsOneWidget);
  return pedidosStore;
}

/// "Concluir entrega" do pedido [loja] (o painel abre fechado a 15 %: o toque
/// vai direto ao botão, como o dedo depois de puxar o painel).
Future<void> _concluir(WidgetTester t, {String? loja}) async {
  final botoes = find.byWidgetPredicate((w) {
    if (w is! ElevatedButton) return false;
    final filho = w.child;
    if (filho is! Text) return false;
    final texto = filho.data ?? '';
    return texto.startsWith('Concluir entrega') &&
        (loja == null || texto.contains(loja));
  });
  expect(botoes, findsWidgets, reason: 'botão Concluir entrega');
  t.widget<ElevatedButton>(botoes.first).onPressed!();
  await _deixaResponder(t);
}

/// Voltou ao ecrã de espera: o mapa saiu, a pilha não ficou vazia (o "ecrã
/// preto") e o ecrã de espera é o do topo.
void _voltouAoEcraDeEspera() {
  expect(find.byType(DriverMapScreen), findsNothing,
      reason: 'o mapa sem pedidos tem de fechar sozinho');
  expect(find.byKey(_chaveEspera), findsOneWidget,
      reason: 'tem de voltar ao ecrã de espera, nunca a um ecrã vazio');
  expect(_navKey.currentState!.canPop(), isFalse,
      reason: 'só o ecrã de espera na pilha');
}

/// As lojas de estado do teste (criadas fora da árvore: fecham-se à mão).
void Function()? _paraFechar;

/// Desmonta, fecha as lojas e deixa correr o que ficou agendado (como em
/// `golden/nota90_b01_fabrica.dart`).
Future<void> _arrumar(WidgetTester t) async {
  await t.pump(const Duration(seconds: 10));
  await t.pumpWidget(const SizedBox.shrink());
  _paraFechar?.call();
  _paraFechar = null;
  _tempoReal = null;
  await t.runAsync(() async {
    await Supabase.instance.client.removeAllChannels();
    await Supabase.instance.client.realtime.disconnect();
  });
  await t.pump(const Duration(minutes: 5));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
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

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FilaEstafeta.limparParaTeste();
    ViagemService.limparParaTeste();
    // Sem portão: a resposta do servidor ao fecho chega logo.
    _portao = null;
  });

  // Ids novos em cada teste: a "prova de entrega" guarda a resposta do
  // servidor por pedido (cache estática) e o teste seguinte não a pode herdar.
  var n = 0;
  late String isabel;
  late String favor;
  setUp(() {
    n++;
    isabel = 'isabel-8deca616-4000-8000-00000000000$n';
    favor = 'favor-30cc811b-4000-8000-00000000010$n';
  });

  /// O pedido aberto no mapa: o nome da loja dele aparece no painel.
  Finder lojaNoMapa(String loja) => find.descendant(
      of: find.byType(DriverMapScreen),
      matching: find.textContaining(loja));

  testWidgets(
      'caso de 14/12: o pedido atribuído pelo admin não chegou à memória da '
      'app; ao entregar o da Isabel o mapa NÃO fecha, pergunta à base e abre '
      'o Favor com o aviso "Próximo pedido"', (t) async {
    final pedidos = await _abrirMapa(t, [
      _pedido(isabel,
          pagamento: PaymentMethod.cash,
          loja: 'Continente',
          cliente: 'Isabel Rebelo'),
    ]);
    // O tempo real NÃO traz o Favor (foi isto que falhou a 14/12): a app só
    // sabe do pedido da Isabel.
    _tempoReal = null;

    // 19:00 — o admin passa o Favor ao estafeta (admin_reassign_order:
    // assigned_driver_id NULL → estafeta, driverAccepted). Só a base sabe.
    _noServidor[favor] = _pedido(favor,
        pagamento: PaymentMethod.cash,
        loja: 'Favor do Divan',
        estado: OrderStatus.driverAccepted,
        cliente: 'Divan');
    expect(pedidos.myOrders.map((o) => o.id), [isabel]);

    // 19:23 — entrega o da Isabel.
    await _concluir(t);
    expect(_rpcs, contains('driver_finish_cash_order'));
    await _deixaResponder(t);
    await t.pump(const Duration(seconds: 1));
    await _deixaResponder(t, voltas: 6);

    // A app perguntou à base pelos ativos deste estafeta.
    expect(
        _leiturasOrders.any((q) =>
            q.contains('assigned_driver_id=eq.$_uid') &&
            q.contains('status=in.')),
        isTrue,
        reason: 'antes de fechar, pergunta à base pelos ativos');

    // Nunca "À espera de pedidos" com um pedido atribuído.
    expect(find.byType(DriverMapScreen), findsOneWidget,
        reason: 'com o Favor por entregar o mapa não fecha');
    expect(find.byKey(_chaveEspera), findsNothing);
    expect(pedidos.myOrders.map((o) => o.id), [favor]);

    // O aviso "Próximo pedido" com o Favor.
    expect(find.byKey(const Key('aviso_proximo_pedido')), findsOneWidget);
    expect(find.text('Próximo pedido'), findsOneWidget);
    await t.tap(find.text('Abrir pedido'));
    await t.pump(const Duration(seconds: 1)); // a animação de saída do aviso
    await _deixaResponder(t, voltas: 4);
    expect(find.byKey(const Key('aviso_proximo_pedido')), findsNothing);
    expect(find.byKey(const Key('mapa_sem_entregas')), findsNothing);
    expect(lojaNoMapa('Favor do Divan'), findsWidgets,
        reason: 'o Favor está aberto no mapa');
    expect(lojaNoMapa('Continente'), findsNothing);
    await _arrumar(t);
  });

  testWidgets(
      'dois pedidos na memória (Isabel em curso, Favor na fila): entregar o '
      '1.º abre o 2.º com o aviso "Próximo pedido" e o mapa não fecha',
      (t) async {
    final pedidos = await _abrirMapa(t, [
      _pedido(isabel,
          pagamento: PaymentMethod.cash,
          loja: 'Continente',
          cliente: 'Isabel Rebelo'),
      _pedido(favor,
          pagamento: PaymentMethod.cash,
          loja: 'Favor do Divan',
          estado: OrderStatus.driverAccepted,
          cliente: 'Divan'),
    ]);
    _tempoReal = null;
    final fila = FilaEstafeta.doEstafeta(pedidos.myOrders);
    expect(fila.emCurso?.id, isabel, reason: 'a Isabel é a do em curso');
    expect(fila.emEspera.map((o) => o.id), [favor],
        reason: 'o Favor espera na fila');

    await _concluir(t);
    expect(_rpcs, contains('driver_finish_cash_order'));
    await _deixaResponder(t);
    await t.pump(const Duration(seconds: 1));
    await _deixaResponder(t, voltas: 6);

    expect(find.byType(DriverMapScreen), findsOneWidget,
        reason: 'com o Favor por entregar o mapa não fecha');
    expect(pedidos.myOrders.map((o) => o.id), [favor]);
    expect(find.byKey(const Key('aviso_proximo_pedido')), findsOneWidget);
    await t.tap(find.text('Abrir pedido'));
    await t.pump(const Duration(seconds: 1));
    await _deixaResponder(t, voltas: 4);
    expect(find.byKey(const Key('aviso_proximo_pedido')), findsNothing);
    expect(lojaNoMapa('Favor do Divan'), findsWidgets);
    expect(lojaNoMapa('Continente'), findsNothing);
    await _arrumar(t);
  });

  testWidgets(
      'a base também não tem mais nenhum: volta ao ecrã de espera (como antes)',
      (t) async {
    await _abrirMapa(t, [
      _pedido(isabel, pagamento: PaymentMethod.cash, loja: 'Continente'),
    ]);
    _tempoReal = null;
    await _concluir(t);
    await _deixaResponder(t);
    await t.pump(const Duration(seconds: 1));
    await _deixaResponder(t, voltas: 6);
    expect(find.text('Próximo pedido'), findsNothing);
    _voltouAoEcraDeEspera();
    await _arrumar(t);
  });
}
