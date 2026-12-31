import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' hide LatLng;
import 'package:latlong2/latlong.dart' as ll;
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../config/app_spacing.dart';
import '../models/chat_message.dart';
import '../models/driver_model.dart';
import '../models/order_model.dart';
import '../models/rating_model.dart';
import '../models/restaurant_model.dart' show BusinessCategory;
import '../widgets/order_edit/client_order_edit_banner.dart';
import '../widgets/aviso_estafeta_noutro_pedido.dart';
import '../widgets/farmacia_chegada_cliente.dart';
import '../widgets/saco_ou_embalagem.dart';
import '../widgets/address_text.dart';
import '../widgets/acerto_compra_pedido.dart';
import '../widgets/ajustes_peso_pedido.dart';
import '../widgets/bora_support_fab.dart';
import '../widgets/barra_pedido_ativo.dart' show BarraPedidoAtivoEstado;
import '../widgets/errand_budget_banner.dart';
import '../widgets/favor_diferenca_banner.dart';
import '../widgets/foto_prova_entrega.dart';
import '../widgets/fatura_nif_pedido.dart';
import '../widgets/partilhar_localizacao_card.dart';
import '../widgets/partilhar_seguimento.dart';
import '../widgets/presente_pedido.dart';
import '../widgets/pedido_agendado_aviso.dart';
import '../widgets/entrega_propria_aviso.dart';
// M10 2.12 (09/11/2026): mesmo texto de prazo do diálogo de reembolso.
import '../widgets/refund_choice_dialog.dart'
    show
        detalheOpcaoSaldo,
        prazoDevolucaoAoMeio,
        textoReservaLibertada,
        tituloDevolverAoMeio,
        tituloOpcaoSaldo;
import '../services/entrega_semanal.dart';
import '../services/taxas_cancelamento.dart';
import '../widgets/aviso_cartao_reservado.dart';
import '../widgets/takeaway/pickup_code_card.dart';
import '../widgets/takeaway/preparing_countdown_banner.dart';
import '../services/directions_service.dart';
import '../services/driver_live_feed.dart';
import '../services/order_eta_service.dart';
import '../services/entrega_propria.dart';
import '../services/cliente_viagem_eta.dart';
import '../stores/driver_store.dart';
import '../stores/order_store.dart';
import '../stores/restaurant_store.dart';
import '../utils/constants.dart';
import '../utils/hora_lisboa_ext.dart';
import '../utils/map_marker_helper.dart';
import '../utils/map_utils.dart';
import '../utils/route_deviation.dart' show distanciaARotaMetros;
import '../utils/marcador_animado.dart';
import '../utils/rastreio_interpolacao.dart' show AmostraPosicao;
import '../utils/relogio_primeiro_plano.dart';
import '../services/notification_service.dart';
import '../widgets/chat_bubble_button.dart';
import '../widgets/deposito_volta_nota.dart';
import 'chat_screen.dart';
import 'rating_screen.dart';

import '../l10n/tr.dart';
import '../widgets/cartao_fidelidade.dart';
import '../utils/conta_curta_dinheiro.dart';
import '../utils/euros.dart';
import '../config/bora_tema.dart';
import '../widgets/promessa_entrega_widgets.dart';
import '../widgets/cara_nova/cara_nova.dart';

class OrderTrackingScreen extends StatefulWidget {
  const OrderTrackingScreen({super.key, required this.order});

  final OrderModel order;

  @override
  State<OrderTrackingScreen> createState() => _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends State<OrderTrackingScreen> {
  final Completer<GoogleMapController> _mapController = Completer();
  final DirectionsService _directionsService = DirectionsService();

  // ── [Rastreio em tempo real · 07/10] o estafeta EXACTO no mapa ───────────
  // Canal Realtime na linha do estafeta em `driver_locations` (+ poll de
  // reserva ao `tvde_driver_card_poll_seconds`), interpolado pelo
  // `MarcadorAnimado`: nunca anda para trás, rumo pelo heading, anda por cima
  // da rota desenhada, dura o intervalo real entre amostras. Antes a posição
  // vinha do DriverStore (`drivers` por Realtime) — que a RLS de `drivers` não
  // deixa chegar ao cliente: o estafeta não aparecia.
  late final MarcadorAnimado _estafeta =
      MarcadorAnimado(onFrame: _onEstafetaFrame);
  DriverLiveFeed? _feed;
  String? _feedDriverId;
  Timer? _pollReserva;
  DateTime? _ultimaRotaEm;

  /// [Pontinho azul · 07/10] partilhar a minha posição com o estafeta.
  PartilharLocalizacaoController? _partilha;

  List<ll.LatLng> _routePoints = <ll.LatLng>[];
  String? _activeRouteKey;
  int _routeRequestId = 0;
  ll.LatLng? _lastCameraDriver;
  ll.LatLng? _lastCameraTarget;
  bool _ratingNavigated = false;

  // BUG #3 (sessão exec post-test 2026-05-12) — fallback fetch para o nome
  // do estafeta quando DriverStore.getDriverById retorna null (driver não
  // está carregado em memória mas existe em DB).
  String? _fetchedDriverName;
  // BLOCO 3 — veículo + matrícula do estafeta para o cliente ver no tracking
  // (padrão Uber/Glovo). Vêm do mesmo fetch best-effort do nome.
  String? _fetchedVehicleType;
  String? _fetchedLicensePlate;
  // Avaliação REAL do estafeta (era um '4.9' fixo — a tela nunca inventa).
  double? _fetchedAvgRating;
  String? _fetchedFor;

  // ── Waze-style camera (BUG B) — client overview pose ────────────────────
  // Wider than driver's pose so origin+destination+driver fit on screen.
  static const double _wazeZoom = 16.5;
  static const double _wazeTilt = 30.0;
  static const Duration _followResumeDelay = Duration(seconds: 15);
  bool _followCamera = true;
  Timer? _followResumeTimer;
  bool _programmaticMove = false;
  Timer? _programmaticMoveTimer;

  @override
  void initState() {
    super.initState();
    // A barra do pedido em curso esconde-se aqui: o acompanhamento já é isto.
    BarraPedidoAtivoEstado.pedidoAVer.value = widget.order.id;
    MapMarkerHelper.preload();
    // [31/08] carrega as chaves eta_* das definições (uma vez, best-effort).
    OrderEtaService.ensureConfigured();
    unawaited(RastreioSettings.carregar());
    // 13/12/2026: loja semanal/diária? (o "Fica pronto" da loja não se mostra
    // por cima da janela que o cliente escolheu).
    unawaited(EntregaSemanalEstado.instance.verificarLoja(widget.order.restaurantId));
  }

  /// [07/10] Abre/troca/fecha o canal do estafeta conforme o pedido.
  void _sincronizarFeed(OrderModel order) {
    // 24/12/2026 (Danilo): loja não parceira só depois da compra finalizada
    // ([OrderModel.clientCanSeeDriver]) — até lá nem canal nem poll.
    final ativo = order.clientCanSeeDriver &&
        order.status.index >= OrderStatus.driverAccepted.index &&
        order.status.index < OrderStatus.delivered.index;
    final id = ativo ? order.assignedDriverId : null;
    if (id == _feedDriverId) return;
    final velho = _feed;
    _feed = null;
    _feedDriverId = id;
    if (velho != null) unawaited(velho.parar());
    _estafeta.limpar();
    _pollReserva?.cancel();
    _pollReserva = null;
    if (id == null || id.isEmpty) return;
    final feed = _feed = DriverLiveFeed(
      driverUserId: id,
      onAmostra: _aceitarAmostra,
    )..iniciar();
    unawaited(feed.lerAgora().then((a) {
      if (a != null && mounted && _feed == feed) _aceitarAmostra(a);
    }));
    final s = RastreioSettings.driverCardPollSeconds.clamp(1, 60);
    _pollReserva = Timer.periodic(Duration(seconds: s), (_) async {
      final f = _feed;
      if (f == null || !mounted) return;
      final a = await f.lerAgora();
      if (a != null && mounted && _feed == f) _aceitarAmostra(a);
    });
  }

  /// Uma amostra do estafeta (Realtime ou poll). A mesma leitura pelas duas
  /// portas é ignorada pelo interpolador (hora igual).
  void _aceitarAmostra(AmostraPosicao a) {
    if (!mounted) return;
    // Só a rota REAL (>2 pontos) serve para colar o estafeta à estrada; a
    // linha de recurso origem→destino não é estrada.
    final rota = _routePoints.length > 2 ? _routePoints : const <ll.LatLng>[];
    final ok = _estafeta.aceitar(
      a,
      rota: rota,
      intervaloEsperadoMs: RastreioSettings.driverCardPollSeconds * 1000,
    );
    if (!ok) return;
    final target = _resolveTarget(_freshOrder(context.read<OrderStore>()));
    if (target != null) {
      _updateRoute(a.ponto, target);
      // A câmara acompanha por AMOSTRA (4-5 s), não por fotograma: encaixar
      // os limites 12× por segundo fazia o mapa tremer.
      _fitCamera(a.ponto, target);
    }
  }

  void _onEstafetaFrame() {
    if (mounted) setState(() {});
  }

  /// BUG #3 + BLOCO 3 — Best-effort fetch de nome/veículo/matrícula do estafeta
  /// quando DriverStore não tem o driver carregado. Idempotente (cache por
  /// driverId). Silencioso: se falhar, cai nos defaults ('Estafeta', sem veículo).
  Future<void> _maybeFetchDriverInfo(String driverId) async {
    if (_fetchedFor == driverId) return;
    _fetchedFor = driverId;
    try {
      // IDENTIDADE (16/09): assigned_driver_id é o user_id; por `id` não
      // vinha nada para quem tem id ≠ user_id (conta registada pela app).
      final row = await Supabase.instance.client
          .from('drivers')
          .select('name, vehicle_type, license_plate, avg_rating')
          .or('user_id.eq.$driverId,id.eq.$driverId')
          .limit(1)
          .maybeSingle();
      if (row == null || !mounted) return;
      setState(() {
        final name = row['name'] as String?;
        if (name != null && name.isNotEmpty) _fetchedDriverName = name;
        _fetchedVehicleType = row['vehicle_type'] as String?;
        _fetchedLicensePlate = row['license_plate'] as String?;
        _fetchedAvgRating = (row['avg_rating'] as num?)?.toDouble();
      });
    } catch (_) {/* silent — falls back to 'Estafeta' */}
  }

  @override
  void dispose() {
    final idAVer = widget.order.id;
    scheduleMicrotask(() {
      if (BarraPedidoAtivoEstado.pedidoAVer.value == idAVer) {
        BarraPedidoAtivoEstado.pedidoAVer.value = null;
      }
    });
    _directionsService.dispose();
    _followResumeTimer?.cancel();
    _programmaticMoveTimer?.cancel();
    _pollReserva?.cancel();
    _estafeta.dispose();
    final feed = _feed;
    _feed = null;
    if (feed != null) unawaited(feed.parar());
    _partilha?.dispose();
    super.dispose();
  }

  Future<void> _animateCameraProgrammatic(CameraUpdate update) async {
    _programmaticMove = true;
    _programmaticMoveTimer?.cancel();
    _programmaticMoveTimer = Timer(const Duration(milliseconds: 250), () {
      _programmaticMove = false;
    });
    if (!_mapController.isCompleted) return;
    final controller = await _mapController.future;
    await controller.animateCamera(update);
  }

  CameraUpdate _wazeCameraUpdate(ll.LatLng target) =>
      CameraUpdate.newCameraPosition(CameraPosition(
        target: target.toGMaps(),
        zoom: _wazeZoom,
        tilt: _wazeTilt,
        bearing: 0, // client view is north-up
      ));

  void _onUserCameraMoveStarted() {
    if (_programmaticMove) return;
    _followResumeTimer?.cancel();
    _followResumeTimer = Timer(_followResumeDelay, () {
      if (!mounted) return;
      setState(() => _followCamera = true);
      // Force a re-fit on next build by clearing the dedup memo.
      _lastCameraDriver = null;
      _lastCameraTarget = null;
    });
    if (_followCamera) {
      setState(() => _followCamera = false);
    }
  }

  void _onRecenter() {
    _followResumeTimer?.cancel();
    setState(() => _followCamera = true);
    _lastCameraDriver = null;
    _lastCameraTarget = null;
    // Force an immediate camera refresh on the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  OrderModel _freshOrder(OrderStore orderStore) {
    try {
      return orderStore.orders.firstWhere((o) => o.id == widget.order.id);
    } catch (_) {
      return widget.order;
    }
  }

  // BR §26.2 — Auto-abrir ecrã de avaliação após entrega.
  // T2.1: avalia driver E parceiro (sequencial, ambos opcionais skip).
  void _maybeOpenRating(OrderModel order) {
    if (_ratingNavigated) return;
    if (order.status != OrderStatus.delivered) return;
    final driverId = order.assignedDriverId;
    // BLOCO 2.1 — subject_id partner deve ser restaurant_id (UUID), nunca
    // vendor_name. Se restaurantId estiver vazio, NÃO abrir partial rating
    // (evita ambíguos legacy).
    final restaurantId = order.restaurantId;
    final hasPartner = order.isPartnerStore &&
        restaurantId != null &&
        restaurantId.isNotEmpty;
    if ((driverId == null || driverId.isEmpty) && !hasPartner) return;
    _ratingNavigated = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // 1) Avaliar estafeta
      if (driverId != null && driverId.isNotEmpty) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => RatingScreen(
              order: order,
              subjectType: RatingSubjectType.driver,
              subjectId: driverId,
            ),
          ),
        );
      }
      if (!mounted) return;
      // 2) Avaliar parceiro (se aplicável)
      if (hasPartner) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => RatingScreen(
              order: order,
              subjectType: RatingSubjectType.partner,
              subjectId: restaurantId,
            ),
          ),
        );
      }
    });
  }

  ll.LatLng? _resolveTarget(OrderModel order) {
    if (order.status.index <= OrderStatus.driverAccepted.index) {
      return order.pickupLocation ?? order.destination;
    }
    if (order.status.index < OrderStatus.delivered.index) {
      return order.destination ?? order.pickupLocation;
    }
    return null;
  }

  void _updateRoute(ll.LatLng origin, ll.LatLng destination) {
    final key =
        '${origin.latitude.toStringAsFixed(4)},${origin.longitude.toStringAsFixed(4)}'
        '|${destination.latitude.toStringAsFixed(4)},${destination.longitude.toStringAsFixed(4)}';
    if (_activeRouteKey == key && _routePoints.isNotEmpty) return;
    // [07/10] Antes pedia-se uma rota nova ao Directions a cada ~11 m do
    // estafeta (4 casas decimais). Agora só com destino novo, ou passados
    // 45 s, ou se ele saiu da linha desenhada (>60 m).
    final destinoMudou = _activeRouteKey == null ||
        !_activeRouteKey!.endsWith('|${key.split('|').last}');
    final agora = DateTime.now();
    final ha = _ultimaRotaEm;
    final foraDaRota = _routePoints.length > 2 &&
        distanciaARotaMetros(origin, _routePoints) > 60;
    if (!destinoMudou &&
        _routePoints.isNotEmpty &&
        ha != null &&
        agora.difference(ha).inSeconds < 45 &&
        !foraDaRota) {
      return;
    }
    _ultimaRotaEm = agora;
    _activeRouteKey = key;
    final requestId = ++_routeRequestId;
    _directionsService
        .fetchRoute(origin: origin, destination: destination)
        .then((route) {
      if (!mounted || _routeRequestId != requestId) return;
      setState(() {
        _routePoints = (route != null && route.points.isNotEmpty)
            ? route.points
            : <ll.LatLng>[origin, destination];
      });
    });
  }

  Future<void> _fitCamera(ll.LatLng driver, ll.LatLng target) async {
    if (!_followCamera) return; // user is panning manually
    if (!_mapController.isCompleted) return;
    if (_lastCameraDriver == driver && _lastCameraTarget == target) return;
    _lastCameraDriver = driver;
    _lastCameraTarget = target;
    final bounds = boundsFromPoints(
      _routePoints.isNotEmpty ? _routePoints : <ll.LatLng>[driver, target],
    );
    if (bounds != null) {
      await _animateCameraProgrammatic(
        CameraUpdate.newLatLngBounds(bounds, 100),
      );
    } else {
      // Single point fallback: Waze pose centred on the driver.
      await _animateCameraProgrammatic(_wazeCameraUpdate(driver));
    }
  }

  // 07/12/2026 (fecho-tudo, bloco A): a cara nova do cliente pendura-se por
  // cima do ecrã de sempre (só com `feature_cara_nova_cliente` e o visual v2).
  @override
  Widget build(BuildContext context) =>
      CaraNovaCliente(builder: _construir);

  /// 16/12/2026 (Ovos Fulfaro): a loja entrega ela própria — o mapa mostra a
  /// posição de quem entrega lida de orders.driver_lat/lng. Lista de lojas
  /// primeiro; se faltar, o servidor responde uma vez (cache no serviço).
  bool? _entregaPropriaServidor;
  bool _ehEntregaPropria(BuildContext context, OrderModel order) {
    final loja = context.read<RestaurantStore?>()?.restaurantById(order.restaurantId);
    if (loja != null) return loja.entregaPropria;
    if (_entregaPropriaServidor == null) {
      _entregaPropriaServidor = false;
      EntregaPropriaService.ehEntregaPropria(order.restaurantId).then((v) {
        if (mounted && v) setState(() => _entregaPropriaServidor = true);
      });
    }
    return _entregaPropriaServidor ?? false;
  }

  Widget _construir(BuildContext context) {
    final orderStore = context.watch<OrderStore>();
    // PERFORMANCE: read DriverStore (no full subscription) and use a scoped
    // selector below to react ONLY to the assigned driver's location. Without
    // this scoping, the screen rebuilt on every interpolation step (10×/sec)
    // of EVERY driver received via the `drivers` realtime channel.
    final driverStore = context.read<DriverStore>();
    final order = _freshOrder(orderStore);

    _maybeOpenRating(order);

    // 24/12/2026 (Danilo): em loja NÃO parceira o estafeta só aparece ao
    // cliente depois de a compra estar finalizada. Até lá este ecrã trata o
    // pedido como se ainda não houvesse estafeta: sem marcador, rota, câmara,
    // nome, veículo nem hora de chegada pelo estafeta. O chat com o estafeta
    // (no cartão de baixo) continua: serve para produto em falta.
    final verEstafeta = order.clientCanSeeDriver;
    final assignedId = verEstafeta ? order.assignedDriverId : null;
    final driver =
        assignedId != null ? driverStore.getDriverById(assignedId) : null;
    // BUG #3 + BLOCO 3 — fetch best-effort de nome/veículo/matrícula via
    // Supabase (o realtime channel não traz matrícula). Idempotente.
    if (assignedId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _maybeFetchDriverInfo(assignedId);
      });
    }
    // Veículo + matrícula para o cliente ver. Prefere o fetch da DB; cai no
    // DriverStore em memória como último recurso.
    final vehicleRaw = _fetchedVehicleType ?? driver?.vehicleType.dbValue;
    final driverVehicleLabel =
        vehicleRaw != null ? VehicleTypeDb.fromDb(vehicleRaw).label : null;
    final driverPlate = (_fetchedLicensePlate ?? driver?.licensePlate ?? '')
            .trim()
            .isNotEmpty
        ? (_fetchedLicensePlate ?? driver?.licensePlate)!.trim()
        : null;
    // [Rastreio em tempo real · 07/10] Fonte da posição, por ordem: (1) o
    // canal em `driver_locations` + poll de reserva, interpolado
    // (`_estafeta`); (2) o DriverStore em memória (legado — a RLS de
    // `drivers` não deixa chegar nada ao cliente, fica como último recurso).
    final legado = assignedId == null
        ? null
        : context.select<DriverStore, ll.LatLng?>(
            (s) => s.getDriverById(assignedId)?.location,
          );
    final vivo = _estafeta.posicao;
    // Entrega própria (16/12/2026): sem estafeta, a posição de quem entrega
    // vem de orders.driver_lat/driver_lng (enviada pelo telemóvel do dono a
    // cada ~10 s) — a linha do pedido já chega em tempo real pelo OrderStore.
    final proprio = _ehEntregaPropria(context, order) &&
            order.status == OrderStatus.onTheWay &&
            order.driverLat != null &&
            order.driverLng != null
        ? ll.LatLng(order.driverLat!, order.driverLng!)
        : null;
    final driverPosition = !verEstafeta
        ? null
        : vivo != null
            ? ll.LatLng(vivo.latitude, vivo.longitude)
            : (proprio ?? legado);
    final target = _resolveTarget(order);
    _partilha ??= PartilharLocalizacaoController(orderId: order.id);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _sincronizarFeed(order);
      _partilha?.aChegar =
          order.status == OrderStatus.onTheWay && assignedId != null;
      // Só o legado encaixa a câmara a partir do build; com o canal vivo a
      // câmara acompanha por amostra (em `_aceitarAmostra`).
      // 23/12: a entrega própria também (posição vem na linha do pedido).
      final semCanal = proprio ?? legado;
      if (vivo == null && semCanal != null && target != null) {
        _updateRoute(semCanal, target);
        _fitCamera(semCanal, target);
      }
    });

    // ── Markers ──────────────────────────────────────────────────────────────
    final markers = <Marker>{};

    if (order.destination != null) {
      markers.add(Marker(
        markerId: const MarkerId('client'),
        position: order.destination!.toGMaps(),
        icon: MapMarkerHelper.clientIcon,
        infoWindow: InfoWindow(title: 'Destino'.tr),
        zIndexInt: 1,
      ));
    }
    if (order.pickupLocation != null) {
      markers.add(Marker(
        markerId: const MarkerId('pickup'),
        position: order.pickupLocation!.toGMaps(),
        icon: MapMarkerHelper.pickupIcon,
        infoWindow: InfoWindow(title: 'Recolha'.tr),
        zIndexInt: 1,
      ));
    }
    if (driverPosition != null) {
      markers.add(Marker(
        markerId: const MarkerId('driver'),
        position: driverPosition.toGMaps(),
        icon: MapMarkerHelper.driverIcon,
        infoWindow: InfoWindow(title: (driver?.name ?? _fetchedDriverName ?? 'Estafeta')),
        zIndexInt: 2,
      ));
    }

    // ── Polyline ─────────────────────────────────────────────────────────────
    final polylines = <Polyline>{};
    if (_routePoints.isNotEmpty) {
      polylines.add(Polyline(
        polylineId: const PolylineId('route'),
        color: context.tema.acao,
        width: 5,
        points: _routePoints.toGMaps(),
      ));
    } else if (driverPosition != null && target != null) {
      polylines.add(Polyline(
        polylineId: const PolylineId('route'),
        color: context.tema.acao,
        width: 4,
        points: [driverPosition.toGMaps(), target.toGMaps()],
      ));
    }

    final mapCenter = driverPosition ??
        order.destination ??
        order.pickupLocation ??
        const ll.LatLng(kGuardaLat, kGuardaLng);

    return Scaffold(
      floatingActionButton: BoraSupportFab(orderId: widget.order.id),
      body: Stack(
        children: [
          // ── Fullscreen map ─────────────────────────────────────────────────
          GoogleMap(
            initialCameraPosition: CameraPosition(
              target: mapCenter.toGMaps(),
              zoom: _wazeZoom,
              tilt: _wazeTilt,
            ),
            markers: markers,
            polylines: polylines,
            myLocationEnabled: true,
            myLocationButtonEnabled: false,
            compassEnabled: false,
            zoomControlsEnabled: false,
            onMapCreated: (c) {
              if (!_mapController.isCompleted) _mapController.complete(c);
            },
            onCameraMoveStarted: _onUserCameraMoveStarted,
          ),

          // ── Recenter button (BUG E) — mid-right, doesn't collide with
          // BoraSupportFab (top-right) or the draggable bottom sheet.
          Positioned(
            right: 16,
            top: MediaQuery.of(context).size.height * 0.62,
            child: Semantics(
              label: 'Centralizar mapa'.tr,
              button: true,
              child: FloatingActionButton.small(
                heroTag: 'map_recenter_btn_client',
                backgroundColor: context.tema.acao,
                foregroundColor: context.tema.sobreAcao,
                onPressed: _onRecenter,
                child: const Icon(Icons.my_location),
              ),
            ),
          ),

          // ── Takeaway preparing countdown banner ────────────────────────────
          // Quando o parceiro aceita o pedido takeaway com um ETA, o servidor
          // grava takeawayReadyAt. Mostramos uma barra com headline dinâmico
          // ("Pronto em ~X min") que actualiza a cada 30s.
          if (widget.order.isTakeaway &&
              widget.order.status == OrderStatus.preparing &&
              widget.order.takeawayReadyAt != null)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    Spacing.lg, 60, Spacing.lg, Spacing.lg),
                child: PreparingCountdownBanner(order: widget.order),
              ),
            ),

          // ── Takeaway readyForPickup banner ─────────────────────────────────
          // BR §14.11 — quando o parceiro marca pronto, sobrepõe um card grande
          // sobre o mapa com o pickup_code. Mantém o mapa atrás (UX consistente
          // com o resto do ecrã) e desaparece ao mudar de estado.
          if (widget.order.status == OrderStatus.readyForPickup)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    Spacing.lg, 60, Spacing.lg, Spacing.lg),
                child: PickupCodeCard(order: widget.order),
              ),
            ),

          // ── Back button ────────────────────────────────────────────────────
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: context.tema.superficie,
                  borderRadius: BorderRadius.circular(50),
                  boxShadow: context.tema.sombraSm,
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(50),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(50),
                    onTap: () => Navigator.maybePop(context),
                    child: const Padding(
                      padding: EdgeInsets.all(10),
                      child: Icon(Icons.arrow_back, size: 22),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // ── Draggable bottom sheet ─────────────────────────────────────────
          DraggableScrollableSheet(
            initialChildSize: 0.38,
            minChildSize: 0.22,
            maxChildSize: 0.80,
            snap: true,
            snapSizes: const [0.22, 0.38, 0.80],
            builder: (_, scrollController) => _BottomCard(
              scrollController: scrollController,
              order: order,
              driverName: driver?.name ?? _fetchedDriverName,
              driverVehicleLabel: driverVehicleLabel,
              driverPlate: driverPlate,
              driverRating: _fetchedAvgRating ?? driver?.avgRating,
              // [31/08] posição VIVA do estafeta (realtime) → ETA nunca
              // congela na coordenada velha gravada na linha do pedido.
              driverPos: driverPosition,
              partilha: _partilha,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Bottom draggable card
// ─────────────────────────────────────────────────────────────────────────────

class _BottomCard extends StatefulWidget {
  const _BottomCard({
    required this.scrollController,
    required this.order,
    required this.driverName,
    this.driverVehicleLabel,
    this.driverPlate,
    this.driverRating,
    this.driverPos,
    this.partilha,
  });

  final ScrollController scrollController;
  final OrderModel order;
  final String? driverName;
  final String? driverVehicleLabel;
  final String? driverPlate;

  /// [31/08] Posição realtime do estafeta (DriverStore) para o ETA vivo.
  final ll.LatLng? driverPos;

  /// Avaliação média REAL do estafeta (null/0 = esconder a linha).
  final double? driverRating;

  /// [Pontinho azul · 07/10] dono do envio da posição do cliente (vive no
  /// ecrã; aqui só se pinta o cartão).
  final PartilharLocalizacaoController? partilha;

  @override
  State<_BottomCard> createState() => _BottomCardState();
}

class _BottomCardState extends State<_BottomCard> {
  bool _sendingCode = false;

  /// 04/12/2026 (pedido do Danilo): a hora estimada vai-se recalculando com
  /// o ecrã aberto — de minuto a minuto desconta o que a loja já preparou e
  /// lê as paragens da viagem do estafeta antes desta entrega.
  RelogioPrimeiroPlano? _relogio;
  ({OrderStatus estado, DateTime desde})? _fase;

  @override
  void initState() {
    super.initState();
    _relogio = RelogioPrimeiroPlano(const Duration(minutes: 1), () {
      if (!mounted) return;
      setState(() {});
      _lerViagem();
    }, tiqueAoVoltar: true);
    ClienteViagemEta.porPedido.addListener(_viagemMudou);
    _lerViagem();
  }

  @override
  void didUpdateWidget(covariant _BottomCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.order.status != widget.order.status ||
        oldWidget.order.isPurchaseFinalized !=
            widget.order.isPurchaseFinalized) {
      _lerViagem();
    }
  }

  @override
  void dispose() {
    _relogio?.cancel();
    ClienteViagemEta.porPedido.removeListener(_viagemMudou);
    super.dispose();
  }

  void _viagemMudou() {
    if (mounted) setState(() {});
  }

  void _lerViagem() {
    final o = widget.order;
    if (viagemContaParaOPedido(o)) {
      unawaited(ClienteViagemEta.ler(o.id));
    } else {
      ClienteViagemEta.esquecer(o.id);
    }
  }

  /// Há quanto tempo o pedido está neste estado (visto por este ecrã).
  Duration _naFase(OrderModel o) {
    final agora = DateTime.now();
    final f = _fase;
    // 24/12/2026: pelo estado VISÍVEL — enquanto o estafeta está escondido o
    // cliente continua em "a preparar" e o tempo da fase não reinicia.
    final estado = o.clientVisibleStatus;
    if (f == null || f.estado != estado) {
      _fase = (estado: estado, desde: agora);
      return Duration.zero;
    }
    return agora.difference(f.desde);
  }

  DateTime? get _etaViagem =>
      ClienteViagemEta.de(widget.order.id)?.etaComParagensAntes;

  /// 24/12/2026 (Danilo): em loja não parceira o cartão do estafeta só
  /// aparece depois da compra finalizada ([OrderModel.clientCanSeeDriver]).
  bool get _driverAssigned =>
      widget.order.clientCanSeeDriver &&
      widget.order.status.index >= OrderStatus.driverAccepted.index &&
      widget.order.status != OrderStatus.rejected;

  bool get _isActive =>
      widget.order.status != OrderStatus.delivered &&
      widget.order.status != OrderStatus.rejected &&
      widget.order.status != OrderStatus.cancelled;

  /// Encomenda de uma loja de Festas (a data vem do `festas_set_schedule` e
  /// tem o aviso próprio). Loja desconhecida conta como não-Festas.
  bool _ehDeFestas(BuildContext context, OrderModel order) =>
      context
          .read<RestaurantStore?>()
          ?.restaurantById(order.restaurantId)
          ?.belongsTo(BusinessCategory.festas) ??
      false;

  /// 16/12/2026 (Ovos Fulfaro): a loja entrega ela própria. Vem da lista de
  /// lojas já carregada; se a loja não estiver na lista, o servidor responde
  /// uma vez ([_entregaPropriaServidor]) e o ecrã redesenha.
  bool _ehEntregaPropria(BuildContext context, OrderModel order) {
    final loja = context.read<RestaurantStore?>()?.restaurantById(order.restaurantId);
    if (loja != null) return loja.entregaPropria;
    if (_entregaPropriaServidor == null) {
      _entregaPropriaServidor = false;
      EntregaPropriaService.ehEntregaPropria(order.restaurantId).then((v) {
        if (mounted && v) setState(() => _entregaPropriaServidor = true);
      });
    }
    return _entregaPropriaServidor ?? false;
  }

  bool? _entregaPropriaServidor;

  /// 14/11/2026 (farmácias): o cartão "um produto só chega às HH:MM" só se liga
  /// em farmácias. Loja desconhecida conta como possível farmácia (não esconde
  /// o aviso a quem tem de responder).
  bool _podeSerFarmacia(BuildContext context, OrderModel order) =>
      context
          .read<RestaurantStore?>()
          ?.restaurantById(order.restaurantId)
          ?.belongsTo(BusinessCategory.pharmacy) ??
      true;

  /// Estados em que o servidor (`client-cancel-order`, `baseTier`) aceita o
  /// cancelamento pelo cliente. Fee tier is decided server-side.
  ///
  /// app-15-11 (varredura 9166, n.º 20): antes contava qualquer estado não
  /// final e o botão aparecia em "pronto para levantar" (takeaway), que o
  /// servidor recusa com `cannot_cancel_at_status`.
  static const Set<OrderStatus> estadosQueOServidorDeixaCancelar = {
    OrderStatus.created,
    OrderStatus.preparing,
    OrderStatus.callingDriver,
    OrderStatus.driverAccepted,
    OrderStatus.pickedUp,
    OrderStatus.onTheWay,
  };

  bool get _canCancel =>
      estadosQueOServidorDeixaCancelar.contains(widget.order.status);

  Future<void> _resendDeliveryCode() async {
    final order = widget.order;
    // 31/10/2026: vai pelo id do cliente (o telefone nunca foi lido pelo servidor).
    final clientId = order.userId;
    if (clientId == null || clientId.trim().isEmpty) return;
    if (_sendingCode) return;
    setState(() => _sendingCode = true);
    await NotificationService.instance.notifyClient(
      clientId: clientId,
      orderId: order.id,
      title: 'O seu código de entrega'.tr,
      body: 'Código: {0} — Mostre ao estafeta na entrega.'.trArgs([order.deliveryCode]),
    );
    if (!mounted) return;
    setState(() => _sendingCode = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Código reenviado por notificação.'.tr)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final driverName = widget.driverName;
    final scrollController = widget.scrollController;
    final theme = Theme.of(context);

    return Container(
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.vertical(top: Radius.circular(context.tema.raioXxl)),
        boxShadow: context.tema.sombraNav,
      ),
      child: ListView(
        controller: scrollController,
        padding: EdgeInsets.zero,
        physics: const ClampingScrollPhysics(),
        children: [
          Center(
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: Spacing.md),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: context.tema.divisor,
                borderRadius: BorderRadius.circular(context.tema.raioSm / 2),
              ),
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── 8.2 Banner de autorização de orçamento (errand) ──────
                ErrandBudgetBanner(order: order),
                FavorDiferencaBanner(order: order),
                // ── Loja parceira mudou o pedido (acrescentar/em falta) ──
                ClientOrderEditBanner(order: order),
                // ── Adenda 1 (14/11): estafeta a acabar outro pedido ─────
                AvisoEstafetaNoutroPedido(order: order),
                // ── Farmácia: "um produto só chega às HH:MM" (14/11/2026) ─
                if (_podeSerFarmacia(context, order))
                  ClienteChegadaTardiaCartao(
                      key: ValueKey('chegada_${order.id}'), order: order),
                // ── Foto de prova da entrega (adendo 4 · item 2) ─────────
                FotoProvaEntregaCliente(
                    orderId: order.id, status: order.status),
                // ── Ajustado ao peso (31/10/2026): "1,12 € → 1,40 €" ─────
                AjustesPesoPedido(
                    orderId: order.id,
                    status: order.status,
                    metodoPagamento: order.paymentMethod,
                    soReservado: order.cartaoSoReservado),
                // ── Conta final da compra (07/12/2026) ─────────────────
                AcertoCompraPedido(orderId: order.id, status: order.status),
                // ── NIF que não ficou na fatura: "Tentar de novo" ────────
                FaturaNifAviso(order: order),
                // ── nota-90 B14: é um presente — partilhar o link ────────
                PresenteDoPedidoCartao(
                    key: ValueKey('presente_${order.id}'), order: order),
                // ── Order code + status ──────────────────────────────────
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            // Agendado (30/10): "Pedido agendado" enquanto
                            // espera pela hora, nunca "À procura de estafeta".
                            // Entrega própria (16/12): a loja entrega ela
                            // própria — "O teu pedido saiu para entrega".
                            _ehEntregaPropria(context, order)
                                ? tituloEntregaPropria(order)
                                : tituloDoSeguimento(order, DateTime.now()),
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Pedido {0}'.trArgs([order.orderCode]),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: context.tema.textoSecundario,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Partilhar o seguimento com a hora prevista (04/10).
                    BotaoPartilharSeguimento(
                        order: order, driverPos: widget.driverPos),
                    // Status dot
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: _statusColor(order.clientVisibleStatus),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: _statusColor(order.clientVisibleStatus)
                                .withValues(alpha: 0.4),
                            blurRadius: 8,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                // ── Pedido agendado (30/10/2026): restaurantes, mercados e
                // lojas não parceiras — "Agendado para sáb 01/11, 10:00–10:30".
                if (order.scheduledFor != null && !_ehDeFestas(context, order)) ...[
                  const SizedBox(height: 14),
                  // Entrega própria (16/12/2026, Ovos Fulfaro): "Entrega entre
                  // as 14h e as 16h", nunca hora exata nem "estafeta".
                  if (_ehEntregaPropria(context, order))
                    AvisoEntregaPropria(order: order)
                  else
                    AvisoPedidoAgendado(order: order),
                ],
                // ── Cartão só reservado, por cobrar (30/11/2026) ───────────
                if (mostraAvisoCartaoReservado(order)) ...[
                  const SizedBox(height: 14),
                  AvisoCartaoReservado(order: order),
                ],
                // ── Festas: encomenda agendada + tempo anunciado ──────────
                if (order.scheduledFor != null && _ehDeFestas(context, order)) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFDF2F8),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFBCFE8)),
                    ),
                    child: Text(
                      // app-15-11: dia e hora de Lisboa, não os do aparelho.
                      '📅 Encomenda para {0}/{1} às {2}:{3}{4}'.trArgs([order.scheduledFor!.toLisboa().day.toString().padLeft(2, '0'), order.scheduledFor!.toLisboa().month.toString().padLeft(2, '0'), order.scheduledFor!.toLisboa().hour.toString().padLeft(2, '0'), order.scheduledFor!.toLisboa().minute.toString().padLeft(2, '0'), order.status == OrderStatus.preparing && order.prepTimeMinutes != null ? ' · fica pronta em ${order.prepTimeMinutes} min' : '']),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        color: Color(0xFF9D174D),
                      ),
                    ),
                  ),
                ],
                // ── 17/11/2026: a loja marcou quando fica pronto (horas ou
                // dias à frente) — "Fica pronto sexta, 21/11, às 15:00".
                // 13/12/2026 (Danilo): nas lojas semanais/diárias a hora é a
                // janela do cliente (aviso de cima) — sem "Fica pronto" da loja.
                if (OrderEtaService.textoProntoLonge(order) != null &&
                    !EntregaSemanalEstado.instance
                        .horaDoCliente(order.restaurantId, order.scheduledFor)) ...[
                  const SizedBox(height: 14),
                  Container(
                    key: const Key('aviso_fica_pronto'),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: context.tema.marcaLavada,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '📅 ${OrderEtaService.textoProntoLonge(order)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: Color(0xFF166534),
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Hora marcada pela loja.',
                          style: TextStyle(
                              fontSize: 12.5, color: Color(0xFF166534)),
                        ),
                      ],
                    ),
                  ),
                ],
                // ── ETA badge ────────────────────────────────────────────
                // Encomenda agendada: o ETA por distância não faz sentido
                // (o pedido sai na data marcada) — esconder o badge.
                if (OrderEtaService.label(order,
                            driverPos: widget.driverPos) !=
                        null &&
                    order.scheduledFor == null) ...[
                  const SizedBox(height: 14),
                  _EtaBadge(
                    label: OrderEtaService.label(order,
                        driverPos: widget.driverPos,
                        naFase: _naFase(order),
                        etaViagem: _etaViagem)!,
                    // Estado que o cliente vê (não parceiro antes da compra
                    // = "em preparação").
                    status: order.clientVisibleStatus,
                    serviceType: order.serviceType,
                    vendorName: order.vendorName,
                    // M7 (08/11/2026): paridade com o Bora Motorista.
                    chegaAs: OrderEtaService.horaChegada(order,
                        driverPos: widget.driverPos,
                        naFase: _naFase(order),
                        etaViagem: _etaViagem),
                    estafetaNaRecolha: OrderEtaService.estafetaNaRecolha(
                        order,
                        driverPos: widget.driverPos),
                  ),
                ],
                // nota-90 · B15: a hora PROMETIDA (gravada no servidor quando o
                // pedido foi feito), a nova hora se a loja pediu mais tempo e
                // o pedido de desculpa se chegou atrasado. Sem TEMPOS JUSTOS
                // ligados (ou pedido sem promessa) não desenha nada.
                if (order.scheduledFor == null)
                  AvisoPromessaPedido(
                    orderId: order.id,
                    entregue: order.status == OrderStatus.delivered,
                    versao:
                        '${order.status.name}|${order.prepTimeMinutes}|${order.readyAtPromised?.toIso8601String()}',
                  ),
                // Festas "na hora" aceite com tempo: mostrar o prazo anunciado.
                if (order.scheduledFor == null &&
                    order.clientVisibleStatus == OrderStatus.preparing &&
                    order.prepTimeMinutes != null &&
                    // 17/11/2026: a loja mudou para uma hora marcada → vale
                    // o "Fica pronto…" de cima, não os minutos do aceite.
                    order.readyAtPromised == null) ...[
                  const SizedBox(height: 8),
                  // [Bloco 6 · 04/10] padrão Glovo/Uber: hora prevista, não
                  // só minutos (vale também para as lojas por telefone).
                  Text(
                    'A loja está a preparar o teu pedido — pronto por volta das {0}.'.trArgs([
                      () {
                        // app-15-11: hora de Lisboa (o createdAt vem em UTC).
                        final t = order.createdAt
                            .add(Duration(minutes: order.prepTimeMinutes!))
                            .toLisboa();
                        return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
                      }()
                    ]),
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ],

                const SizedBox(height: 20),

                // ── Driver card ──────────────────────────────────────────
                if (_driverAssigned) ...[
                  Container(
                    padding: const EdgeInsets.all(Spacing.lg),
                    decoration: BoxDecoration(
                      color: context.tema.superficie,
                      borderRadius: BorderRadius.circular(context.tema.raioLg),
                      border: Border.all(color: context.tema.divisor),
                      boxShadow: context.tema.sombraSm,
                    ),
                    child: Row(
                      children: [
                        Stack(
                          children: [
                            CircleAvatar(
                              radius: 26,
                              backgroundColor:
                                  context.tema.marca.withValues(alpha: 0.12),
                              child: Icon(
                                Icons.delivery_dining,
                                size: 28,
                                color: context.tema.marcaTexto,
                              ),
                            ),
                            Positioned(
                              bottom: 0,
                              right: 0,
                              child: Container(
                                width: 14,
                                height: 14,
                                decoration: BoxDecoration(
                                  color: context.tema.sucesso,
                                  shape: BoxShape.circle,
                                  border:
                                      Border.all(color: Colors.white, width: 2),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: Spacing.md),
                        // Name + details
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                driverName ?? 'Estafeta',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 3),
                              // Avaliação REAL (era '4.9' fixo). Sem avaliação
                              // → só a distância, nunca um número inventado.
                              Row(
                                children: [
                                  if ((widget.driverRating ?? 0) > 0) ...[
                                    Icon(Icons.star_rounded,
                                        size: 14,
                                        color: Colors.amber.shade600),
                                    const SizedBox(width: 3),
                                    Text(
                                      widget.driverRating!.toStringAsFixed(1),
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: context.tema.texto,
                                      ),
                                    ),
                                  ],
                                  if (order.distanceKm > 0) ...[
                                    Text(
                                      (widget.driverRating ?? 0) > 0
                                          ? '  ·  ${order.distanceKm.toStringAsFixed(1)} km'
                                          : '${order.distanceKm.toStringAsFixed(1)} km',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                              color: context.tema.textoSecundario),
                                    ),
                                  ],
                                ],
                              ),
                              if ((order.driverPhone ?? '').isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  order.driverPhone!,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: context.tema.textoSecundario,
                                  ),
                                ),
                              ],
                              // BLOCO 3 — veículo + matrícula do estafeta
                              if (widget.driverVehicleLabel != null ||
                                  (widget.driverPlate ?? '').isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Row(
                                  children: [
                                    Icon(_vehicleIcon(widget.driverVehicleLabel),
                                        size: 14,
                                        color: context.tema.textoSecundario),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        [
                                          if (widget.driverVehicleLabel != null)
                                            widget.driverVehicleLabel!,
                                          if ((widget.driverPlate ?? '')
                                              .isNotEmpty)
                                            widget.driverPlate!,
                                        ].join('  ·  '),
                                        overflow: TextOverflow.ellipsis,
                                        style:
                                            theme.textTheme.bodySmall?.copyWith(
                                          color: context.tema.textoSecundario,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // [Pontinho azul · 07/10] partilhar a minha posição com o
                  // estafeta enquanto ele vem a caminho (opt-in).
                  if (widget.partilha != null &&
                      order.status == OrderStatus.onTheWay) ...[
                    PartilharLocalizacaoCard(
                      controller: widget.partilha!,
                      quem: QuemChega.estafeta,
                    ),
                    const SizedBox(height: Spacing.sm),
                  ],

                  // M11 (padrão Uber Eats): 2 acessos de chat com badge de
                  // não-lidas + preview — restaurante E estafeta (após aceitar).
                  // Lojas NÃO-parceiras (mercados, Wells, Leroy...) não têm
                  // ninguém do outro lado — chat com a loja só se parceiro.
                  if (_isActive) ...[
                    if (order.isPartnerStore)
                      ChatBubbleButton(
                        order: order,
                        senderType: ChatSenderType.client,
                        chatTarget: ChatTarget.partner,
                        label: 'Falar com o Restaurante'.tr,
                        showPreview: true,
                      ),
                    if (order.assignedDriverId != null) ...[
                      if (order.isPartnerStore) const SizedBox(height: Spacing.sm),
                      ChatBubbleButton(
                        order: order,
                        senderType: ChatSenderType.client,
                        chatTarget: ChatTarget.driver,
                        label: 'Falar com o Estafeta'.tr,
                        showPreview: true,
                      ),
                    ],
                  ],

                  // ── Cancel order (BR §8.3) ─────────────────────────────
                  if (_canCancel) ...[
                    const SizedBox(height: Spacing.sm),
                    SizedBox(
                      width: double.infinity,
                      child: Semantics(
                        identifier: 'btn_cancelar_pedido',
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: context.tema.erro,
                            side: BorderSide(color: context.tema.erro),
                            padding: const EdgeInsets.symmetric(
                                vertical: Spacing.md),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(context.tema.raioMd + 2),
                            ),
                          ),
                          onPressed: () => _confirmClientCancel(context),
                          icon: const Icon(Icons.cancel_outlined, size: 18),
                          label: Text('Cancelar pedido'.tr),
                        ),
                      ),
                    ),
                  ],

                  // ── Delivery code ──────────────────────────────────────
                  if (_isActive) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 14),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            context.tema.avisoFundo,
                            context.tema.ouroFundo,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.orange.shade200),
                      ),
                      child: Column(
                        children: [
                          Text(
                            'Código de entrega'.tr,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: context.tema.avisoVivo,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (final ch in order.deliveryCode.split(''))
                                _CodeDigit(digit: ch),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Mostre ao estafeta na entrega'.tr,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.orange.shade600,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextButton.icon(
                            onPressed: _sendingCode
                                ? null
                                : _resendDeliveryCode,
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: _sendingCode
                                ? SizedBox(
                                    width: 13,
                                    height: 13,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: context.tema.avisoVivo,
                                    ),
                                  )
                                : Icon(Icons.notifications_outlined,
                                    size: 15,
                                    color: context.tema.avisoVivo),
                            label: Text(
                              _sendingCode
                                  ? 'A reenviar…'.tr
                                  : 'Reenviar código',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: context.tema.avisoVivo),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 20),
                  Divider(color: context.tema.pedra200, height: 1),
                  const SizedBox(height: 16),
                ],

                // ── Addresses ────────────────────────────────────────────
                if ((order.pickupAddress ?? '').isNotEmpty ||
                    order.pickupLocation != null)
                  _AddressRow(
                    icon: Icons.store_outlined,
                    iconColor: Colors.blueGrey.shade400,
                    child: AddressText(
                      rawAddress: order.pickupAddress,
                      coords: order.pickupLocation,
                      prefix: 'Recolha: '.tr,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                if ((order.dropoffAddress ?? '').isNotEmpty ||
                    order.destination != null) ...[
                  const SizedBox(height: 8),
                  _AddressRow(
                    icon: Icons.place_outlined,
                    iconColor: Colors.red.shade400,
                    child: AddressText(
                      rawAddress: order.dropoffAddress,
                      coords: order.destination,
                      prefix: 'Entrega: '.tr,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],

                // ── Resumo do pedido ─────────────────────────────────────
                // BUG #4 (2026-05-13) — decomposição completa em vez do
                // total monolítico. Mostra subtotal, taxa entrega, taxa
                // serviço, gorjeta, saldo aplicado + total final.
                const SizedBox(height: 16),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: context.tema.superficie2,
                    borderRadius: BorderRadius.circular(context.tema.raioMd),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (order.subtotal > 0)
                        _SummaryRow(
                            label: 'Subtotal'.tr, value: order.subtotal),
                      if (order.deliveryFee > 0)
                        _SummaryRow(
                            label: 'Taxa de entrega'.tr,
                            value: order.deliveryFee),
                      if (order.serviceFee > 0)
                        _SummaryRow(
                            label: 'Taxa de serviço'.tr,
                            value: order.serviceFee),
                      // 2026-09-22: o saco entra no total — sem esta linha a
                      // soma do resumo não batia com o total (0,30 € a menos).
                      if (order.bagFee > 0)
                        // 23/11/2026: "Embalagem" quando é a da loja.
                        SacoOuEmbalagem(
                          restaurantId: order.restaurantId,
                          bagFee: order.bagFee,
                          builder: (context, embalagem) => _SummaryRow(
                              label: embalagem ? 'Embalagem'.tr : 'Saco'.tr,
                              value: order.bagFee),
                        ),
                      // Depósito Volta (09/11/2026): linha à parte por lei;
                      // o valor do servidor, já com os acertos.
                      if (order.depositoVoltaTotal > 0)
                        _SummaryRow(
                            key: const Key('linha_deposito_volta'),
                            label: DepositoVoltaNota.rotulo(
                                order.depositAjusteCents == 0
                                    ? order.depositUnits
                                    : 0),
                            value: order.depositoVoltaTotal),
                      if (order.tipCents > 0)
                        _SummaryRow(
                            label: 'Gorjeta'.tr,
                            value: order.tipCents / 100,
                            accent: true),
                      if (order.walletAppliedCents > 0)
                        _SummaryRow(
                            label: 'Saldo Bora aplicado'.tr,
                            value: -(order.walletAppliedCents / 100),
                            isDiscount: true),
                      // 13/10: dívida anterior cobrada neste pedido — o total
                      // passa a ser o que o estafeta cobra à porta.
                      if (order.debtCollectedCents > 0)
                        _SummaryRow(
                            label: 'Dívida anterior'.tr,
                            value: order.debtCollectedCents / 100),
                      Divider(color: context.tema.pedra300, height: 16),
                      // 28/10/2026 (C3): total do pedido (talão quando há) +
                      // dívida; com saldo/tokens, o que se paga em dinheiro
                      // vai à parte (antes o total era só o `price`).
                      _SummaryRow(
                        label: order.debtCollectedCents > 0
                            ? 'Total a pagar'.tr
                            : 'Total do pedido'.tr,
                        value: order.debtCollectedCents > 0
                            ? order.totalWithDebt
                            : (order.finalTotal ?? order.total),
                        isStrong: true,
                      ),
                      // 05/11/2026: com tokens, a conta fecha à vista do
                      // cliente: total, menos o desconto, igual ao pago.
                      if (order.tokensAppliedValueCents > 0)
                        _SummaryRow(
                            key: const Key('linha_desconto_tokens'),
                            label: 'Desconto de tokens'.tr,
                            value: -(order.tokensAppliedValueCents / 100),
                            isDiscount: true),
                      // 05/12/2026 (B4): prémio do cartão da loja descontado
                      // neste pedido; e, entregue, quantas compras faltam.
                      if (order.menuCreditAppliedCents > 0)
                        PremioDoPedidoLinha(
                            orderId: order.id, paraCliente: true),
                      if (order.status == OrderStatus.delivered &&
                          (order.restaurantId ?? '').isNotEmpty)
                        CartaoFidelidadeClienteBanner(
                            restaurantId: order.restaurantId!),
                      if (pagoPorCartaoOuMbWay(order) case final pago?)
                        _SummaryRow(
                            key: const Key('linha_pago'),
                            // 30/11/2026: reservado no cartão ainda não é "pago".
                            label: order.cartaoSoReservado
                                ? 'Reservado no cartão'.tr
                                : 'Pago'.tr,
                            value: pago,
                            isStrong: true),
                      if (dinheiroDoCliente(order) case final d?) ...[
                        _SummaryRow(
                            label: 'Já pago com saldo/tokens'.tr,
                            value: d.jaPago),
                        _SummaryRow(
                            label: 'Paga em dinheiro'.tr,
                            value: d.emDinheiro,
                            isStrong: true),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  IconData _vehicleIcon(String? label) {
    switch (label) {
      case 'Carro':
      case 'Carro — Passageiros':
        return Icons.directions_car_outlined;
      case 'Bicicleta':
        return Icons.pedal_bike_outlined;
      default:
        return Icons.two_wheeler_outlined;
    }
  }

  Color _statusColor(OrderStatus status) {
    switch (status) {
      case OrderStatus.delivered:
        return context.tema.sucesso;
      case OrderStatus.rejected:
      case OrderStatus.cancelled:
        return context.tema.erro;
      case OrderStatus.driverAccepted:
      case OrderStatus.pickedUp:
      case OrderStatus.onTheWay:
        return context.tema.info;
      default:
        return context.tema.aviso;
    }
  }

  // ── Client cancel (BR §8.3) ──────────────────────────────────────────────
  // 30/11/2026: a taxa mostrada vem do servidor (TaxasCancelamento). Antes
  // estava fixa aqui ("€1,00" sem estafeta) e já não batia com o que o
  // servidor cobra — quem via "€1,00" num pedido marcado ia ao suporte.
  Future<void> _confirmClientCancel(BuildContext context) async {
    final taxas = await TaxasCancelamento.ler();
    if (!context.mounted) return;
    // BUG #2 (2026-05-12) — dropdown 8 motivos fixos PT-PT + campo livre se "Outro motivo".
    const reasonOptions = <String>[
      'Esperei muito tempo',
      'Fiz o pedido por engano',
      'Quero alterar o pedido',
      'Restaurante/loja demorou demais',
      'Preço diferente do esperado',
      'Problema com o pagamento',
      'Endereço de entrega errado',
      'Outro motivo',
    ];
    String? selectedReason;
    final otherReasonController = TextEditingController();
    // Bloco 4 — estágio de cancelamento ao vivo (o servidor é a fonte da verdade).
    const graceSeconds = 180;
    final ageSeconds =
        DateTime.now().difference(widget.order.createdAt).inSeconds;
    final isGrace =
        widget.order.assignedDriverId == null && ageSeconds <= graceSeconds;
    final graceLeft = (graceSeconds - ageSeconds).clamp(0, graceSeconds);
    final isElectronic = widget.order.paymentMethod.name != 'cash';
    const refundableStatuses = [
      OrderStatus.created,
      OrderStatus.preparing,
      OrderStatus.callingDriver,
      OrderStatus.driverAccepted,
    ];
    // 30/11/2026: o cartão só tem o valor RESERVADO (ainda não foi cobrado):
    // cancelar liberta a reserva — não há reembolso, logo não há escolha.
    final soReservado = widget.order.cartaoSoReservado;
    final canChooseRefund = isElectronic &&
        !soReservado &&
        refundableStatuses.contains(widget.order.status);
    // M10 2.12 (09/11/2026): nada vem marcado à partida — o cliente escolhe
    // entre Carteira Bora e devolver ao meio original (regra do Danilo).
    // Os valores enviados ao servidor são os mesmos: 'wallet' | 'card'.
    String? refundTarget;
    final feeLabel = isGrace || soReservado
        ? 'Grátis'.tr
        : taxas.rotulo(widget.order.status, widget.order.total);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Cancelar pedido'.tr),
          // M10 2.12 (09/11/2026): com as duas opções grandes o conteúdo
          // cresce — rola em ecrãs pequenos em vez de transbordar.
          content: SingleChildScrollView(
           child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Taxa de cancelamento: {0}'.trArgs([feeLabel]),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              if (isGrace)
                Text(
                  'Cancelamento grátis — ainda dentro do tempo de cortesia{0}.'.trArgs([graceLeft > 0 ? ' (${(graceLeft ~/ 60).toString().padLeft(2, '0')}:${(graceLeft % 60).toString().padLeft(2, '0')})' : '']),
                  style: TextStyle(
                      color: context.tema.marcaTexto, fontWeight: FontWeight.w600),
                )
              else
                Text('Tens a certeza que queres cancelar este pedido?'.tr),
              if (soReservado && isElectronic) ...[
                const SizedBox(height: 12),
                Text(textoReservaLibertada(),
                    key: const Key('texto_reserva_libertada')),
              ],
              if (canChooseRefund) ...[
                const SizedBox(height: 12),
                Text('Como queres o reembolso?'.tr,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                // M10 2.12 (09/11/2026): o mesmo padrão e os mesmos textos do
                // RefundChoiceDialog (detalhe do pedido). Saiu o texto antigo
                // "80% saldo + 20% pontos": o servidor (client-cancel-order)
                // põe 100% em saldo e os tokens voltam como tokens.
                const SizedBox(height: 8),
                _OpcaoReembolso(
                  key: const Key('opcao_reembolso_wallet'),
                  selecionada: refundTarget == 'wallet',
                  icon: Icons.account_balance_wallet_outlined,
                  // 30/11/2026: o saldo é a 1.ª opção e diz "o valor todo, já".
                  titulo: tituloOpcaoSaldo(),
                  detalhe: detalheOpcaoSaldo(),
                  onTap: () => setDialogState(() => refundTarget = 'wallet'),
                ),
                const SizedBox(height: 8),
                _OpcaoReembolso(
                  key: const Key('opcao_reembolso_meio'),
                  selecionada: refundTarget == 'card',
                  icon: Icons.undo_rounded,
                  // "Devolver ao cartão" / "Devolver ao MB Way", com o prazo.
                  titulo: tituloDevolverAoMeio(
                      widget.order.paymentMethod.name),
                  detalhe: prazoDevolucaoAoMeio(
                      widget.order.paymentMethod.name),
                  onTap: () => setDialogState(() => refundTarget = 'card'),
                ),
                if (widget.order.tokensAppliedValueCents > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Os teus tokens (€{0}) voltam como tokens, com a mesma validade.'
                        .trArgs([
                      (widget.order.tokensAppliedValueCents / 100)
                          .toStringAsFixed(2)
                          .replaceAll('.', ',')
                    ]),
                    style: TextStyle(
                        fontSize: 12, color: context.tema.textoSecundario),
                  ),
                ],
              ],
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: selectedReason,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'Motivo (obrigatório)'.tr,
                  border: const OutlineInputBorder(),
                ),
                items: reasonOptions
                    .map((r) => DropdownMenuItem<String>(
                          value: r,
                          child: Text(r, overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (v) => setDialogState(() => selectedReason = v),
              ),
              if (selectedReason == 'Outro motivo') ...[
                const SizedBox(height: 8),
                TextField(
                  controller: otherReasonController,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: 'Descreve o motivo (opcional)'.tr,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ],
           ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('Não'.tr),
            ),
            TextButton(
              // M10 2.12 (09/11/2026): sem escolha de reembolso feita, o
              // botão fica desligado — fechar o diálogo nunca cancela.
              onPressed: selectedReason == null ||
                      (canChooseRefund && refundTarget == null)
                  ? null
                  : () => Navigator.of(ctx).pop(true),
              style: TextButton.styleFrom(foregroundColor: context.tema.erroVivo),
              child: Text('Confirmar cancelamento'.tr),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !context.mounted) return;

    final orderStore = context.read<OrderStore>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    // Compor reason final: dropdown + campo livre se "Outro motivo"
    // Fica SEMPRE em português, mesmo com a app em inglês: este texto é
    // gravado no pedido e quem o lê é o painel admin (PT-BR), não o cliente.
    final finalReason = selectedReason == 'Outro motivo' &&
            otherReasonController.text.trim().isNotEmpty
        ? 'Outro motivo: ${otherReasonController.text.trim()}'
        : (selectedReason ?? '');

    final result = await orderStore.clientCancelOrder(
      widget.order,
      reason: finalReason,
      // M10 2.12 (09/11/2026): sem escolha possível (dinheiro, ou estado sem
      // reembolso) vai 'card', o mesmo valor que ia até aqui por defeito.
      refundTarget: refundTarget ?? 'card',
    );

    if (!context.mounted) return;

    if (result.success) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(result.feeEur != null && result.feeEur! > 0
              ? 'Pedido cancelado. Taxa: {0} €.'.trArgs([result.feeEur!.toStringAsFixed(2).replaceAll('.', ',')])
              : soReservado
                  ? 'Pedido cancelado. A reserva no teu cartão foi libertada: não pagaste nada.'.tr
                  : 'Pedido cancelado.'),
        ),
      );
      navigator.pop();
    } else {
      // Bloco 4 — mensagens PT-PT para os bloqueios do servidor.
      final raw = result.error ?? '';
      // 2026-08-16: "already_finalized" cobre delivered E cancelled. Se o
      // pedido JÁ está cancelado (outro device / admin / cron), isso é
      // sucesso para o cliente — confirmar e sair, nunca o botão ficar mudo.
      if (raw.contains('already_finalized')) {
        OrderModel? atual;
        for (final o in orderStore.orders) {
          if (o.id == widget.order.id) {
            atual = o;
            break;
          }
        }
        if (atual != null && atual.status == OrderStatus.cancelled) {
          messenger.showSnackBar(
              SnackBar(content: Text('O pedido já estava cancelado.'.tr)));
          navigator.pop();
          return;
        }
      }
      final msg = raw.contains('errand_already_purchased')
          ? 'A compra já foi feita pelo estafeta — a entrega vai continuar e não pode ser cancelada.'.tr
          : raw.contains('already_finalized')
              ? 'Este pedido já não pode ser cancelado.'.tr
              : 'Falha ao cancelar. Tenta novamente.';
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Helpers
// ─────────────────────────────────────────────────────────────────────────────

/// M10 2.12 (09/11/2026): opção grande de reembolso, o mesmo padrão do
/// `RefundChoiceDialog` (cartão com borda, ícone e bolinha à direita).
/// Nenhuma vem marcada à partida — quem escolhe é o cliente.
class _OpcaoReembolso extends StatelessWidget {
  const _OpcaoReembolso({
    super.key,
    required this.selecionada,
    required this.icon,
    required this.titulo,
    required this.detalhe,
    required this.onTap,
  });

  final bool selecionada;
  final IconData icon;
  final String titulo;
  final String detalhe;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cor = Theme.of(context).colorScheme.primary;
    return Semantics(
      button: true,
      selected: selecionada,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selecionada ? cor : context.tema.textoSuave,
              width: selecionada ? 2 : 1,
            ),
            color: selecionada ? cor.withValues(alpha: 0.08) : null,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: selecionada ? cor : context.tema.textoSecundario),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo,
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(detalhe,
                        style: TextStyle(
                            fontSize: 13, color: context.tema.textoSecundario)),
                  ],
                ),
              ),
              Icon(
                selecionada
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
                color: selecionada ? cor : context.tema.textoSuave,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CodeDigit extends StatelessWidget {
  const _CodeDigit({required this.digit});

  final String digit;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 52,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.tema.avisoTraco, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        digit,
        style: TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w900,
          color: context.tema.avisoTextoForte,
          height: 1,
        ),
      ),
    );
  }
}

class _AddressRow extends StatelessWidget {
  const _AddressRow({
    required this.icon,
    required this.iconColor,
    required this.child,
  });

  final IconData icon;
  final Color iconColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 16, color: iconColor),
        ),
        const SizedBox(width: 8),
        Expanded(child: child),
      ],
    );
  }
}

class _EtaBadge extends StatelessWidget {
  const _EtaBadge({
    required this.label,
    required this.status,
    this.serviceType,
    this.vendorName,
    this.chegaAs,
    this.estafetaNaRecolha = false,
  });

  final String label;
  final OrderStatus status;
  // BUG 3 — opcionais para text dinâmico por service_type.
  final OrderServiceType? serviceType;
  final String? vendorName;
  // M7 (08/11/2026) — paridade com o Bora Motorista: hora de chegada e
  // "o estafeta já chegou para levantar o pedido".
  final DateTime? chegaAs;
  final bool estafetaNaRecolha;

  /// "Chega em ~15 min · às 19:45" (só no ETA de número, não no intervalo
  /// "Entrega estimada: A–B min" das compras em lojas sem parceria).
  String get _labelComHora {
    final hora = chegaAs;
    if (hora == null || !label.startsWith('Chega em')) return label;
    final l = hora.toLisboa();
    final hhmm =
        '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
    return '$label · ${'às {0}'.trArgs([hhmm])}';
  }

  @override
  Widget build(BuildContext context) {
    final isClose = status == OrderStatus.pickedUp ||
        status == OrderStatus.onTheWay;
    // Cara nova (07/12/2026): a hora de chegada em letra grande ("Chega às
    // 12:41") e a frase do estado por baixo. Os mesmos dados de sempre.
    if (context.tema.ehCaraNova) return _caraNova(context, isClose);
    final accent = isClose ? Colors.green.shade600 : context.tema.avisoVivo;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(context.tema.raioMd),
            ),
            child: Icon(Icons.delivery_dining, color: accent, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _labelComHora,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _subLabel(status),
                  style: TextStyle(
                    fontSize: 12,
                    color: context.tema.textoSecundario,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _caraNova(BuildContext context, bool isClose) {
    final t = context.tema;
    final hora = chegaAs;
    final String titulo;
    if (hora != null && label.startsWith('Chega em')) {
      final l = hora.toLisboa();
      titulo = 'Chega às {0}'.trArgs([
        '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}'
      ]);
    } else {
      titulo = label;
    }
    final sub = _subLabel(status);
    return Column(
      key: const Key('cara_nova_eta'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isClose)
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: t.sucessoTexto,
            ),
          ),
        Text(
          titulo,
          style: TextStyle(
            fontFamily: t.letraTitulos,
            fontSize: 30,
            height: 1.1,
            fontWeight: FontWeight.w700,
            color: t.texto,
          ),
        ),
        if (sub.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(sub,
              style: TextStyle(fontSize: 14, color: t.textoSecundario)),
        ],
      ],
    );
  }

  String _subLabel(OrderStatus s) {
    // BUG 3 — texto dinâmico por service_type (memory: sessão 17-bugs 2026-05-11).
    final vendor = (vendorName ?? '').trim();
    final isStore = serviceType == OrderServiceType.storeShopping;
    final isErrand = serviceType == OrderServiceType.errand;
    final pickupLabel = isStore
        ? (vendor.isEmpty ? 'da loja' : 'do $vendor')
        : 'do restaurante'.tr;
    final preparingLabel = isStore
        ? (vendor.isEmpty
            ? 'A loja a preparar o pedido'.tr
            : '$vendor a preparar o pedido')
        : 'Restaurante a preparar o pedido'.tr;
    // FAVORES — textos próprios (NUNCA textos de restaurante)
    if (isErrand) {
      switch (s) {
        case OrderStatus.created:
        case OrderStatus.preparing:
          return 'A organizar o teu favor'.tr;
        case OrderStatus.callingDriver:
          return 'À procura de estafeta'.tr;
        case OrderStatus.driverAccepted:
          return 'Estafeta a caminho da tua casa'.tr;
        case OrderStatus.pickedUp:
          return 'Estafeta a tratar do teu favor'.tr;
        case OrderStatus.onTheWay:
          return 'A caminho da entrega'.tr;
        default:
          return '';
      }
    }
    switch (s) {
      case OrderStatus.created:
      case OrderStatus.preparing:
        return preparingLabel;
      case OrderStatus.callingDriver:
        return 'À procura de estafeta'.tr;
      case OrderStatus.driverAccepted:
        if (estafetaNaRecolha) {
          return 'Estafeta já chegou para levantar o pedido'.tr;
        }
        return 'Estafeta a caminho {0}'.trArgs([pickupLabel]);
      case OrderStatus.pickedUp:
      case OrderStatus.onTheWay:
        return 'Estafeta a caminho da tua morada'.tr;
      default:
        return '';
    }
  }
}

// BUG #4 (2026-05-13) — _SummaryRow privado para a decomposição do resumo
// no _BottomCard. Espelha o widget homónimo em cart_screen.dart, com extra
// `isDiscount` para mostrar valores negativos (saldo aplicado).
class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    super.key,
    required this.label,
    required this.value,
    this.isStrong = false,
    this.accent = false,
    this.isDiscount = false,
  });

  final String label;
  final double value;
  final bool isStrong;
  final bool accent;
  final bool isDiscount;

  @override
  Widget build(BuildContext context) {
    final color = accent
        ? context.tema.nota
        : (isDiscount
            ? context.tema.sucesso
            : (isStrong ? context.tema.texto : context.tema.textoSecundario));
    final style = TextStyle(
      fontSize: isStrong ? 16 : 14,
      fontWeight: isStrong ? FontWeight.w800 : FontWeight.w500,
      color: color,
    );
    final displayValue = isDiscount
        ? '-${eur(value.abs())}'
        : eur(value);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text(displayValue, style: style),
        ],
      ),
    );
  }
}
