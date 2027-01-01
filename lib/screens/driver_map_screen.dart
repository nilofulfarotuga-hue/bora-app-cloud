import 'dart:async';
import 'dart:convert' show jsonEncode;
import '../utils/io_compat.dart' show File, boraLocalImage;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:image_picker/image_picker.dart';

import '../utils/safe_image_picker.dart';
import '../utils/euros.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/preco_balcao.dart';
import '../widgets/saco_ou_embalagem.dart';
import '../services/talao_pendente_service.dart';
import '../services/compra_rascunho_service.dart';
import '../services/saco_viagem_service.dart';
import '../services/ativos_estafeta_service.dart';
import '../services/fila_estafeta.dart';
import '../services/weight_portions.dart';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback, SystemSound, SystemSoundType;
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' hide LatLng;
import 'package:latlong2/latlong.dart' as ll;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_colors.dart';
import '../config/business_rules.dart' show BRBags, BRBusiness, BRDriver;
import '../models/cart_item.dart';
import '../models/order_model.dart';
import '../services/client_live_location_service.dart';
import '../services/directions_service.dart';
import '../services/driver_live_feed.dart' show RastreioSettings;
import '../services/driver_location_ping_service.dart';
import '../utils/marcador_animado.dart';
import '../utils/rastreio_interpolacao.dart' show InterpoladorDePosicao;
import '../services/localizacao_online.dart'
    show podeLigarServicoDeLocalizacao, gpsLigadoSemServicoPorEstarEmFundo;
import '../services/navigation_service.dart';
import '../widgets/order_edit/driver_order_edit_notice.dart';
import '../widgets/bora_support_fab.dart';
import '../services/route_optimizer.dart';
import '../models/viagem_model.dart';
import '../services/viagem_service.dart';
import '../widgets/viagem_widgets.dart';
import '../widgets/talao_trocado.dart';
import '../services/talao_mover_service.dart';
import '../stores/driver_store.dart';
import '../services/talao_nao_parceiro_service.dart';
import '../services/peso_variavel_estafeta_service.dart';
import '../widgets/peso_variavel_sheet.dart';
import '../stores/order_store.dart';
import '../stores/restaurant_store.dart';
import '../utils/constants.dart';
import '../utils/map_marker_helper.dart';
import '../utils/map_utils.dart';
import '../utils/valor_em_centimos.dart';
import '../widgets/address_text.dart';
import '../widgets/cliente_nome_destaque.dart';
import '../widgets/loja_contacto_estafeta.dart';
import '../widgets/driver_chat_fab.dart';
import '../widgets/payments/loja_pagamento.dart';
import '../widgets/driver_invoice_nif_card.dart';
import '../widgets/driver_item_options.dart';
import '../widgets/driver_linha_compra.dart';
import '../services/estafeta_premios_service.dart';
import '../widgets/estado_gravacao_compra.dart';
import '../widgets/fila_estafeta_widgets.dart';
import '../widgets/entrega_marcada_estafeta.dart';
import 'driver_order_action_helper.dart';
import '../widgets/bora/maior_18.dart';
import '../widgets/verificacao_idade_sheet.dart';
import '../l10n/tr.dart';
import '../utils/favor_passos.dart';
import '../widgets/bora_foto_ecra_inteiro.dart';
import '../widgets/favor_passos_card.dart';
import '../widgets/payments/conta_curta_dinheiro_texto.dart';
import '../utils/conta_curta_dinheiro.dart' show avisoCodigoPagoOnline;
import '../utils/estafeta_ve_total.dart';
import '../widgets/substituicao_seletor.dart';
import '../widgets/presente_pedido.dart';
import '../utils/premio_checkin_linha.dart';
import '../widgets/bora/bora_bottom_action_bar.dart';
import '../services/definicoes_cache.dart';
import '../services/tamanho_produto.dart';
import '../services/talao_tamanho_service.dart';
import '../services/codigo_barras_service.dart';
import '../widgets/driver_tamanho_produto.dart';

// BUG 29: Google sobrepunha o nome da rua mais próxima (ex: "Alexandre
// Herculano") perto do marker do dropoff, fazendo crer ao estafeta que a
// entrega era nessa rua e não na real (Rua do Torreão). orders.dropoff_address
// na DB é correcto; era o Google a renderizar o POI label nativo.
// Fix: esconder labels de texto em road.local (mantém arterial+highway para
// orientação geral). Driver navega pela polyline + GPS da app de mapas.
const String _mapStyle = '''[
  {"featureType":"poi","stylers":[{"visibility":"off"}]},
  {"featureType":"transit","stylers":[{"visibility":"simplified"}]},
  {"featureType":"road","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"featureType":"road.local","elementType":"labels.text","stylers":[{"visibility":"off"}]},
  {"featureType":"road","elementType":"geometry.fill","stylers":[{"color":"#FFFFFF"}]},
  {"featureType":"road.arterial","elementType":"geometry.fill","stylers":[{"color":"#F3F4F6"}]},
  {"featureType":"road.highway","elementType":"geometry.fill","stylers":[{"color":"#E5E7EB"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#BAE6FD"}]},
  {"featureType":"landscape","elementType":"geometry","stylers":[{"color":"#F9FAFB"}]},
  {"featureType":"administrative","elementType":"labels.text.fill","stylers":[{"color":"#6B7280"}]}
]''';

class DriverMapScreen extends StatefulWidget {
  const DriverMapScreen({super.key});

  @override
  State<DriverMapScreen> createState() => _DriverMapScreenState();
}

class _DriverMapScreenState extends State<DriverMapScreen> {
  GoogleMapController? _mapController;
  late DriverStore _driverStore;
  final DirectionsService _directionsService = DirectionsService();

  /// One-shot GPS result — drives the camera follow logic AFTER the map is
  /// already rendered. Does NOT gate rendering.
  ll.LatLng? _gpsCenter;

  /// IMMUTABLE initial camera target. Captured ONCE in [initState] and never
  /// recomputed — GoogleMap.initialCameraPosition only reads this on the very
  /// first creation, and Flutter Web is sensitive to target values changing
  /// during the first frame. Keeping it stable guarantees the PlatformView
  /// mounts deterministically on frame 1.
  late final ll.LatLng _stableInitialCenter;

  /// Fallback coordinate used when nothing else is known (centro de Portugal).
  static const ll.LatLng _defaultFallbackCenter =
      ll.LatLng(kGuardaLat, kGuardaLng);

  /// GoogleMap created once, never destroyed. Prevents PlatformView crash.
  bool _mapReady = false;

  String? _lastAnimatedStopsKey;
  List<ll.LatLng> _routePoints = <ll.LatLng>[];
  String? _activeRouteKey;
  int _routeRequestId = 0;
  StreamSubscription<Position>? _positionSubscription;
  double? _routeDurationMinutes;
  ll.LatLng? _lastRouteOrigin;

  // ── Smooth movement interpolation (Uber-style) ────────────────────────────
  //
  // Every GPS fix triggers an interpolation from the CURRENT displayed
  // position (_smoothedPosition) to the new raw GPS position. Both the
  // marker and the camera animate in sync, frame by frame, at ~60 fps.
  //
  // Key invariants:
  //   • _smoothedPosition is the source of truth for the MARKER/CAMERA.
  //   • driver.location (DriverStore) remains the raw GPS source of truth
  //     and drives routes / RouteOptimizer (no jitter in polylines).
  //   • Restarting mid-animation always resumes from the current interpolated
  //     position, never from the previous start — no snap-back artefacts.
  ll.LatLng? _smoothedPosition;
  Timer? _interpolationTimer;

  // ── [Rastreio em tempo real · 07/10] posição para o servidor em entrega ──
  // A cada `tvde_ride_gps_interval_seconds` (5 s) a posição (com heading e
  // velocidade) sobe a `driver_locations` — é o que o cliente vê a mexer no
  // rastreio. Antes só subia pelo batimento (30 s) e sem heading: o estafeta
  // saltava de 30 em 30 s no mapa do cliente. Parado, o relógio reenvia a
  // última leitura. Nada disto muda o despacho (só torna a posição mais
  // fresca).
  Position? _ultimaPosicaoLida;
  DateTime? _ultimoEnvioAoServidor;
  Timer? _feedTicker;

  // ── [Pontinho azul · 07/10] o cliente a mexer-se enquanto o estafeta chega
  ClientLiveLocationFeed? _clienteFeed;
  final Map<String, MarcadorAnimado> _pontosCliente = {};
  BitmapDescriptor? _pontoAzulIcon;

  // ── Driver-arrow marker (Uber-style bearing rotation) ─────────────────────
  double _bearing = 0.0;
  BitmapDescriptor? _driverArrowIcon;
  static const Duration _interpolationDuration = Duration(milliseconds: 600);
  static const Duration _interpolationFrame =
      Duration(milliseconds: 16); // ~60 fps
  static const double _jitterThresholdMetres = 1.0; // skip animation below this

  // ── Waze-style camera (BUG B) ─────────────────────────────────────────────
  // Driver pose: closer zoom, 3D tilt, bearing follows direction of travel.
  static const double _wazeZoom = 17.5;
  static const double _wazeTilt = 45.0;
  // Auto-resume follow after 15 s if user pans manually.
  static const Duration _followResumeDelay = Duration(seconds: 15);
  bool _followCamera = true;
  Timer? _followResumeTimer;
  // Differentiate user-initiated vs programmatic camera moves. Set true
  // immediately before any animateCamera call; reset after 250 ms.
  bool _programmaticMove = false;
  Timer? _programmaticMoveTimer;

  // Debounce timer: delays the Directions API call by 2.5 s after the last
  // qualifying movement, preventing bursts during rapid position updates.
  Timer? _debounceTimer;

  // Off-route rerouting throttle — prevents hammering the Directions API.
  DateTime? _lastRerouteTime;
  static const double _offRouteThresholdMetres = 50.0;
  static const int _rerouteThrottleSeconds = 15;

  /// [03/10] Grossura da linha da rota — `map_route_line_width`, a MESMA do
  /// mapa do motorista TVDE (12). Antes era 6 e o Danilo achou-a fina.
  double _larguraRota = 12;

  Future<void> _lerLarguraRota() async {
    try {
      final v = await lerDefinicao(Supabase.instance.client, 'map_route_line_width');
      final n = double.tryParse(v?.toString() ?? '');
      if (n != null && n > 0 && n <= 40 && mounted) {
        setState(() => _larguraRota = n);
      }
    } catch (_) {/* fica o 12 */}
  }

  /// Compra guardada (14/11/2026): pedido que o estafeta escolheu à mão (ou
  /// abriu do aviso "Próximo pedido"). Ganha a qualquer cálculo automático.
  String? _pedidoEscolhidoId;

  /// Viagem 03/12: vistos da recolha com vários pedidos (por paragem), as
  /// entregas que já arrancaram sozinhas e os avisos da viagem.
  final Set<String> _conferidos = <String>{};
  String? _conferidosDaParagem;
  final Set<String> _aCaminhoAuto = <String>{};
  StreamSubscription<String>? _avisosViagem;

  void _viagemMudou() {
    if (mounted) setState(() {});
  }

  void _avisoViagem(String texto) {
    if (!mounted) return;
    unawaited(HapticFeedback.mediumImpact());
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(texto),
      duration: const Duration(seconds: 5),
    ));
  }

  /// Adenda 1 (14/11/2026): o que estava em espera no último desenho, para
  /// saber quando o seguinte abre (depois de entregar o atual).
  Set<String> _idsEmEspera = <String>{};
  Set<String> _idsAtivosAntes = <String>{};
  bool _avisoProximoAberto = false;
  String? _ultimoAvisadoId;

  /// Só avisa quando um pedido ativo SAIU (entregue/cancelado) e um da fila
  /// abriu — não quando o servidor só corrige qual é o em curso.
  void _verSeAbriuOProximo(FilaEstafeta fila, List<OrderModel> meusTodos) {
    final idsMeus = meusTodos.map((o) => o.id).toSet();
    final saiuUm = _idsAtivosAntes.any((id) => !idsMeus.contains(id));
    final abriram = fila.ativos
        .where((o) => _idsEmEspera.contains(o.id))
        .toList(growable: false);
    _idsEmEspera = fila.emEspera.map((o) => o.id).toSet();
    _idsAtivosAntes = fila.ativos.map((o) => o.id).toSet();
    if (abriram.isEmpty || !saiuUm) return;
    // Viagem 03/12: com a viagem no ecrã, a paragem seguinte abre sozinha.
    if (ViagemService.atual.value.pedidos.length >= 2) return;
    final proximo = abriram.first;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_avisarProximo(proximo));
    });
  }

  /// "Próximo pedido" — com som e vibração, um toque para abrir.
  Future<void> _avisarProximo(OrderModel o) async {
    if (_avisoProximoAberto) return;
    // [14/12/2026] O mesmo pedido avisa-se uma vez só (o fecho do mapa e o
    // painel de baixo podem pedir o aviso ao mesmo tempo).
    if (_ultimoAvisadoId == o.id) return;
    _ultimoAvisadoId = o.id;
    _avisoProximoAberto = true;
    unawaited(HapticFeedback.heavyImpact());
    unawaited(SystemSound.play(SystemSoundType.alert));
    final abrir = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('aviso_proximo_pedido'),
        icon: Icon(Icons.notifications_active,
            color: Colors.green.shade700, size: 40),
        title: const Text('Próximo pedido'),
        content: Text(descreverPedidoFila(o)),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Abrir pedido'),
          ),
        ],
      ),
    );
    _avisoProximoAberto = false;
    if (!mounted) return;
    if (abrir ?? true) setState(() => _pedidoEscolhidoId = o.id);
  }

  // ── Ecrã preto depois do código (07/12/2026, pedido 9ac9e22c) ─────────────
  // Acabou a entrega → volta SEMPRE ao ecrã de espera (Uber Eats, Glovo).
  // Antes quem fechava o mapa era o painel de baixo, depois do diálogo do
  // código; mas o pedido passa a entregue ANTES de o diálogo fechar, o painel
  // era desmontado e o fecho nunca corria: o estafeta ficava no mapa sem
  // pedido nenhum (ecrã preto) até fechar a app. Agora é o próprio ecrã.

  /// Já houve pelo menos um pedido (ativo ou em espera) neste mapa.
  bool _teveEntregas = false;

  /// No último desenho não havia pedido nenhum, ativo nem em espera.
  bool _semEntregas = false;

  /// O mapa fecha-se sozinho UMA vez só.
  bool _fechouSozinho = false;
  Timer? _fecharTimer;

  void _verSeFicouSemEntregas(List<OrderModel> meusTodos) {
    _semEntregas = meusTodos.isEmpty;
    if (!_semEntregas) {
      _teveEntregas = true;
      return;
    }
    if (!_teveEntregas || _fechouSozinho) return;
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _fecharSeSemEntregas());
  }

  /// O painel de baixo chama isto depois de uma entrega fechada (com código,
  /// a dinheiro ou sem código). Não depende de o painel ainda existir.
  void _entregaConcluida() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _fecharSeSemEntregas());
  }

  /// Fecha o mapa e volta ao ecrã inicial do estafeta — só se continuar sem
  /// pedidos, se este mapa estiver no topo (um diálogo ou a câmara por cima:
  /// espera que fechem) e se houver ecrã por baixo (nunca a pilha vazia).
  void _fecharSeSemEntregas() {
    if (!mounted || _fechouSozinho || !_teveEntregas || !_semEntregas) return;
    final rota = ModalRoute.of(context);
    if (rota != null && !rota.isCurrent) {
      _fecharTimer?.cancel();
      _fecharTimer = Timer(
          const Duration(milliseconds: 300), _fecharSeSemEntregas);
      return;
    }
    final nav = Navigator.of(context);
    if (!nav.canPop()) return;
    if (_aConfirmarNaBase) return;
    _aConfirmarNaBase = true;
    unawaited(_confirmarNaBaseEFechar());
  }

  /// [14/12/2026 pedido-seguinte-aparece] Antes de fechar, a BASE diz se o
  /// estafeta ainda tem pedidos (o Favor do Divan, atribuído pelo admin,
  /// tinha sumido da memória da app). Se tiver: fica no mapa e abre o
  /// seguinte com o aviso "Próximo pedido". Só sem nenhum é que fecha.
  bool _aConfirmarNaBase = false;

  Future<void> _confirmarNaBaseEFechar() async {
    List<OrderModel> ativos = const [];
    try {
      ativos = await AtivosEstafetaService.confirmar(
          context.read<OrderStore>(), _driverStore.currentDriverId);
    } finally {
      _aConfirmarNaBase = false;
    }
    if (!mounted || _fechouSozinho) return;
    if (ativos.isNotEmpty) {
      final fila = FilaEstafeta.doEstafeta(ativos);
      final proximo = fila.ativos.isNotEmpty ? fila.ativos.first : ativos.first;
      setState(() {});
      unawaited(_avisarProximo(proximo));
      return;
    }
    if (!_semEntregas) return;
    final rota = ModalRoute.of(context);
    if (rota != null && !rota.isCurrent) {
      _fecharTimer?.cancel();
      _fecharTimer = Timer(
          const Duration(milliseconds: 300), _fecharSeSemEntregas);
      return;
    }
    final nav = Navigator.of(context);
    if (!nav.canPop()) return;
    _fechouSozinho = true;
    nav.pop();
  }

  @override
  void initState() {
    super.initState();
    // Capture DriverStore once in initState so fallback logic can access it
    // safely without async context issues.
    _driverStore = context.read<DriverStore>();
    ViagemService.atual.addListener(_viagemMudou);
    _avisosViagem = ViagemService.avisos.stream.listen(_avisoViagem);
    unawaited(_lerLarguraRota());
    // Compra guardada (14/11/2026): o que ficou só no telemóvel sobe agora, e
    // a fila lembra-se do pedido em curso mesmo depois de a app reiniciar.
    unawaited(CompraRascunhoService.reenviarPendentes().then((_) async {
      await FilaEstafeta.carregarMemoria();
      if (mounted) setState(() {});
    }));

    // Freeze the initial camera target for the lifetime of this State.
    // Priority: current driver location → fallback padrão.
    // This value is passed to GoogleMap.initialCameraPosition ONCE and then
    // never changes, regardless of GPS, store, realtime, or any async event.
    _stableInitialCenter =
        _driverStore.currentDriver?.location ?? _defaultFallbackCenter;

    MapMarkerHelper.preload();
    _ciclo = AppLifecycleListener(onResume: () {
      if (mounted && _gpsSemServicoPorFundo) _startLocationTracking();
    });
    _startLocationTracking();
    _loadDriverArrowIcon();
    unawaited(RastreioSettings.carregar());
    _ligarPontoDoCliente();
    _feedTicker = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!mounted) return;
      final p = _ultimaPosicaoLida;
      if (p != null) _alimentarServidor(p);
      var mudou = false;
      _pontosCliente.removeWhere((_, m) {
        final fora = m.expirado(ClientLiveLocationFeed.validade);
        if (fora) {
          m.dispose();
          mudou = true;
        }
        return fora;
      });
      if (mudou) setState(() {});
    });
  }

  /// [Rastreio em tempo real · 07/10] Uma posição a cada
  /// `tvde_ride_gps_interval_seconds` para `driver_locations`, com heading e
  /// velocidade (o `updateDriverLocation` do store continua a tratar de
  /// `drivers`/`orders.driver_lat` com o travão dele).
  void _alimentarServidor(Position p) {
    if (!mounted) return;
    _ultimaPosicaoLida = p;
    final agora = DateTime.now();
    final intervalo =
        Duration(seconds: RastreioSettings.rideGpsIntervalSeconds.clamp(1, 60));
    final ultimo = _ultimoEnvioAoServidor;
    if (ultimo != null && agora.difference(ultimo) < intervalo) return;
    _ultimoEnvioAoServidor = agora;
    unawaited(DriverLocationPingService.instance.ping(
      latitude: p.latitude,
      longitude: p.longitude,
      heading: p.heading.isFinite ? p.heading : null,
      speedKmh: p.speed.isFinite ? p.speed * 3.6 : null,
      isOnline: true,
      intervaloMinimo: intervalo,
    ));
  }

  /// [Pontinho azul · 07/10] Ouve a posição dos clientes dos MEUS pedidos
  /// (filtro `driver_user_id = eu`); um ponto por pedido (há entregas em
  /// lote).
  void _ligarPontoDoCliente() {
    if (_clienteFeed != null) return;
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid == null) return;
    unawaited(_loadPontoAzulIcon());
    _clienteFeed = ClientLiveLocationFeed(
      driverUserId: uid,
      onAmostra: (a, rideId, orderId) {
        if (!mounted || orderId == null) return; // corridas TVDE têm o seu ecrã
        final m = _pontosCliente.putIfAbsent(
          orderId,
          () => MarcadorAnimado(
            interpolador: InterpoladorDePosicao(msPorPasso: 120),
            onFrame: () {
              if (mounted) setState(() {});
            },
          ),
        );
        m.aceitar(a,
            intervaloEsperadoMs:
                RastreioSettings.clientLiveLocationIntervalSeconds * 1000);
      },
      onApagado: () {
        if (!mounted) return;
        // O DELETE não diz de que pedido é (só chega a linha inteira com
        // REPLICA IDENTITY FULL): limpa-se tudo e, se outro cliente continuar
        // a partilhar, o ponto dele volta na amostra seguinte (≤ 4 s).
        for (final m in _pontosCliente.values) {
          m.dispose();
        }
        _pontosCliente.clear();
        setState(() {});
      },
    )..iniciar();
  }

  Future<void> _loadPontoAzulIcon() async {
    if (kIsWeb) return;
    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      const size = 44.0;
      canvas.drawCircle(const Offset(size / 2, size / 2), size / 2,
          Paint()..color = AppColors.info.withValues(alpha: 0.25));
      canvas.drawCircle(const Offset(size / 2, size / 2), 11,
          Paint()..color = Colors.white);
      canvas.drawCircle(const Offset(size / 2, size / 2), 8,
          Paint()..color = AppColors.info);
      final img =
          await recorder.endRecording().toImage(size.toInt(), size.toInt());
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      if (!mounted || bytes == null) return;
      setState(
          () => _pontoAzulIcon = BitmapDescriptor.bytes(bytes.buffer.asUint8List()));
    } catch (_) {/* fica o pino azul de recurso */}
  }

  /// [GPS em fundo · 07/10] O GPS da entrega nasceu sem serviço em primeiro
  /// plano só porque a app estava em fundo — religa-se ao voltar à frente.
  bool _gpsSemServicoPorFundo = false;
  AppLifecycleListener? _ciclo;
  int _gpsGeracao = 0;

  /// Builds the green arrow marker used for the driver. Runs off Web
  /// (BitmapDescriptor.fromBytes is not supported on the web platform);
  /// on Web the driver simply falls back to the native blue dot.
  Future<void> _loadDriverArrowIcon() async {
    if (kIsWeb) return;
    try {
      final bytes = await _createArrowIcon();
      if (!mounted) return;
      setState(() => _driverArrowIcon = BitmapDescriptor.bytes(bytes));
    } catch (_) {
      // Silent fallback — marker simply remains null and the Marker is skipped.
    }
  }

  Future<Uint8List> _createArrowIcon() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const size = 56.0;
    final paint = Paint()..color = AppColors.primary; // Bora deep green
    final path = Path()
      ..moveTo(size / 2, 0) // top point
      ..lineTo(size, size) // bottom-right
      ..lineTo(size / 2, size * 0.7) // notch
      ..lineTo(0, size) // bottom-left
      ..close();
    canvas.drawPath(path, paint);
    final stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawPath(path, stroke);
    final picture = recorder.endRecording();
    final img = await picture.toImage(size.toInt(), size.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  @override
  void dispose() {
    ViagemService.atual.removeListener(_viagemMudou);
    _avisosViagem?.cancel();
    _fecharTimer?.cancel();
    _ciclo?.dispose();
    _feedTicker?.cancel();
    for (final m in _pontosCliente.values) {
      m.dispose();
    }
    _pontosCliente.clear();
    final feed = _clienteFeed;
    _clienteFeed = null;
    if (feed != null) unawaited(feed.parar());
    _debounceTimer?.cancel();
    _interpolationTimer?.cancel();
    _followResumeTimer?.cancel();
    _programmaticMoveTimer?.cancel();
    _positionSubscription?.cancel();
    _directionsService.dispose();
    super.dispose();
  }

  /// Single entry point for all GPS tracking.
  ///
  /// Flow:
  ///   1. Check GPS service enabled   → show snackbar + fallback if not.
  ///   2. Check/request permission    → show snackbar + fallback if denied.
  ///   3. getLastKnownPosition()      → instant unblock of GPS-first guard.
  ///   4. getPositionStream()         → continuous real-time tracking.
  ///      On Android: uses AndroidSettings with ForegroundNotificationConfig
  ///      so the stream survives app minimisation (foreground service).
  Future<void> _startLocationTracking() async {
    // [GPS órfão · 07/10] Só o arranque mais recente subscreve.
    final geracao = ++_gpsGeracao;
    // ── 1. GPS service check ────────────────────────────────────────────────
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();

    if (!serviceEnabled) {
      if (!mounted) return;
      // GPS is disabled — attempt to unblock rendering with DriverStore fallback
      final fallback = _driverStore.currentDriver?.location;

      if (fallback != null && mounted) {
        setState(() => _gpsCenter = fallback);
        _mapController
            ?.animateCamera(CameraUpdate.newLatLng(fallback.toGMaps()));
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('GPS desligado. Ativa a localização para seguir a entrega.'),
          duration: Duration(seconds: 8),
          action: SnackBarAction(
            label: 'Ativar',
            onPressed: Geolocator.openLocationSettings,
          ),
        ),
      );
      return;
    }

    // ── 2. Permission check/request ─────────────────────────────────────────
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (!mounted) return;

    if (permission == LocationPermission.deniedForever) {
      // Location permission permanently denied — attempt to unblock rendering
      final fallback = _driverStore.currentDriver?.location;
      if (fallback != null && mounted) {
        setState(() => _gpsCenter = fallback);
        _mapController
            ?.animateCamera(CameraUpdate.newLatLng(fallback.toGMaps()));
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Permissão de localização bloqueada. Ativa-a nas definições.'),
          duration: Duration(seconds: 8),
          action: SnackBarAction(
            label: 'Definições',
            onPressed: Geolocator.openAppSettings,
          ),
        ),
      );
      return;
    }
    if (permission == LocationPermission.denied) {
      // Location permission denied — attempt to unblock rendering
      final fallback = _driverStore.currentDriver?.location;
      if (fallback != null && mounted) {
        setState(() => _gpsCenter = fallback);
        _mapController
            ?.animateCamera(CameraUpdate.newLatLng(fallback.toGMaps()));
      }
      return;
    }

    // ── 3. Fast path: last known position (OS cache, no hardware query) ─────
    // Unblocks the GPS-first rendering guard without waiting for a new fix.
    // On Web, getLastKnownPosition may be slow or unreliable, so use timeout.
    try {
      final last = await Geolocator.getLastKnownPosition()
          .timeout(const Duration(seconds: 5), onTimeout: () {
        return null;
      });

      if (last != null && mounted && _gpsCenter == null) {
        final loc = ll.LatLng(last.latitude, last.longitude);
        setState(() => _gpsCenter = loc);
        _mapController?.animateCamera(CameraUpdate.newLatLng(loc.toGMaps()));
        // DO NOT add postFrameCallback here — setState above already triggers
        // rebuild. The GoogleMap's ValueKey(_gpsCenter) detects the change.
        // F5.1 (2026-08-16, 1º dia real): getLastKnownPosition é o CACHE do
        // SO — no pedido 4db5882d devolveu uma posição do Algarve (37.18) numa
        // entrega na Guarda e envenenou orders.driver_lat. Serve SÓ para
        // centrar a câmara; NUNCA se propaga ao store/servidor. O stream de
        // GPS real (abaixo) é quem escreve posição.
      } else if (mounted && _gpsCenter == null) {
        // getLastKnownPosition() returned null (cold start / no OS cache).
        // Attempt to unblock the rendering guard using the last position
        // already held by DriverStore. If that's also null, use a safe default
        // and wait for stream to refine with real GPS.
        final fallback = _driverStore.currentDriver?.location;

        if (fallback != null) {
          setState(() => _gpsCenter = fallback);
          _mapController
              ?.animateCamera(CameraUpdate.newLatLng(fallback.toGMaps()));
        } else {
          // Último recurso: centro padrão para desbloquear renderização.
          // O stream substituirá com GPS real assim que disponível.
          setState(() => _gpsCenter = _defaultFallbackCenter);
          _mapController?.animateCamera(
              CameraUpdate.newLatLng(_defaultFallbackCenter.toGMaps()));
        }
        // Stream will refine with real GPS location (see line 214-220)
      }
    } catch (e) {
      // Non-fatal — stream still provides a real fix.
    }

    // ── 4. Continuous stream ─────────────────────────────────────────────────
    // Real-time GPS tracking (Uber-style): continuous position updates
    // with best accuracy and no distance filtering.
    // AndroidSettings with ForegroundNotificationConfig keeps the stream alive
    // even when the app is minimised (Android foreground service).
    // On iOS, standard LocationSettings suffice (the OS handles background).
    final LocationSettings locationSettings;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      // [GPS em fundo · 07/10] O serviço em primeiro plano só com a app à
      // frente (ou permissão "sempre") — ver podeLigarServicoDeLocalizacao.
      // Com a app em fundo o Android recusava-o, o Flutter só registava o
      // erro e o GPS da entrega ficava morto; agora liga sem serviço e
      // religa-se com serviço quando a app volta à frente ([_ciclo]).
      final comServico = podeLigarServicoDeLocalizacao(
        localizacaoLigada: true,
        permissao: await Geolocator.checkPermission(),
        estadoDaApp: WidgetsBinding.instance.lifecycleState,
      );
      locationSettings = AndroidSettings(
        // bestForNavigation: highest accuracy, continuous updates
        accuracy: LocationAccuracy.bestForNavigation,
        // 5 m: a conduzir é contínuo na mesma; parado (semáforo, espera no
        // restaurante) o GPS cala-se em vez de emitir a cada segundo.
        distanceFilter: 5,
        // Update frequency: 1 second (fast enough for real-time tracking)
        intervalDuration: const Duration(seconds: 1),
        foregroundNotificationConfig: comServico
            ? const ForegroundNotificationConfig(
                notificationTitle: 'BORA em execução',
                notificationText: 'Localização ativa para entregas',
                enableWakeLock: true,
              )
            : null,
      );
    } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      // [GPS em fundo no iPhone · 07/10] As definições simples paravam o GPS
      // quando a app ia para fundo (o estafeta abre o Waze a meio da entrega):
      // o cliente via a mota parada. O mesmo que o GPS "online" já faz.
      locationSettings = AppleSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 5,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
        activityType: ActivityType.automotiveNavigation,
        allowBackgroundLocationUpdates: true,
      );
    } else {
      locationSettings = const LocationSettings(
        // bestForNavigation: highest accuracy for navigation apps
        accuracy: LocationAccuracy.bestForNavigation,
        // 5 m: mesmo racional do ramo Android — sem ticks quando parado.
        distanceFilter: 5,
      );
    }
    if (!mounted || geracao != _gpsGeracao) return;
    _gpsSemServicoPorFundo = gpsLigadoSemServicoPorEstarEmFundo(locationSettings);
    final anterior = _positionSubscription;
    _positionSubscription = null;
    if (anterior != null) unawaited(anterior.cancel());

    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).listen((position) {
      if (!mounted) return;
      final newLoc = ll.LatLng(position.latitude, position.longitude);

      // Update _gpsCenter (always)
      if (_gpsCenter != newLoc) {
        _gpsCenter = newLoc;
        // Start a smooth interpolation from the currently-displayed position
        // to the new raw GPS fix (marker + camera together).
        _animateToNewPosition(newLoc);
      }

      // DriverStore remains the single source of truth for raw location.
      // Route computation (RouteOptimizer) still reads driver.location —
      // the smoothed overlay only affects the marker and camera.
      final driverStore = context.read<DriverStore>();
      driverStore.updateDriverLocation(driverStore.currentDriverId, newLoc);
      // [Rastreio em tempo real · 07/10] e para `driver_locations`, com
      // heading, à cadência da corrida (o cliente vê isto).
      _alimentarServidor(position);

      // 2B: trim polyline segments already passed by the driver.
      _trimPassedRoutePoints(newLoc);
      // 2C/2D: reroute if driver strays > 50 m from the current polyline.
      _checkOffRouteAndReroute(newLoc);
    }, onError: (Object e) {
      // GPS desligado a meio do stream emite LocationServiceDisabledException.
      // Sem este handler, o erro fica por tratar e rebenta o app.
      if (!mounted) return;
      if (e is LocationServiceDisabledException) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('GPS desligado. Ativa a localização para seguir a entrega.'),
            duration: Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Ativar',
              onPressed: Geolocator.openLocationSettings,
            ),
          ),
        );
      }
    });
  }

  /// Removes polyline points the driver has already passed.
  /// Finds the closest point in [_routePoints] to [currentPos] and discards
  /// everything before it (keeping one point behind for a smooth visual start).
  void _trimPassedRoutePoints(ll.LatLng currentPos) {
    if (_routePoints.length < 3) return;
    int closestIdx = 0;
    double closestDist = double.infinity;
    for (int i = 0; i < _routePoints.length; i++) {
      final d = const ll.Distance()
          .as(ll.LengthUnit.Meter, currentPos, _routePoints[i]);
      if (d < closestDist) {
        closestDist = d;
        closestIdx = i;
      }
    }
    final trimFrom = closestIdx > 0 ? closestIdx - 1 : 0;
    if (trimFrom > 0) {
      setState(() {
        _routePoints = _routePoints.sublist(trimFrom);
      });
    }
  }

  /// Returns the distance in metres from [pos] to the nearest point in
  /// [_routePoints]. Used to detect when the driver left the route.
  double _nearestPolylineDistanceMetres(ll.LatLng pos) {
    if (_routePoints.isEmpty) return 0.0;
    double min = double.infinity;
    for (final pt in _routePoints) {
      final d = const ll.Distance().as(ll.LengthUnit.Meter, pos, pt);
      if (d < min) min = d;
    }
    return min;
  }

  /// Detects off-route situations and forces a route recalculation.
  /// Bypasses the 50 m movement throttle in [_updateRouteMulti] by resetting
  /// the cached route key/origin. Throttled to once every 15 s.
  void _checkOffRouteAndReroute(ll.LatLng currentPos) {
    if (_routePoints.length < 2) return;
    final now = DateTime.now();
    if (_lastRerouteTime != null &&
        now.difference(_lastRerouteTime!).inSeconds < _rerouteThrottleSeconds) {
      return;
    }
    final dist = _nearestPolylineDistanceMetres(currentPos);
    if (dist <= _offRouteThresholdMetres) return;
    _lastRerouteTime = now;
    // Reset cached keys so _updateRouteMulti fetches immediately (no 50 m gate).
    _activeRouteKey = null;
    _lastRouteOrigin = null;
    debugPrint(
        '[DriverMap] Off-route (${dist.toStringAsFixed(0)} m) — forcing reroute');
    // A setState here triggers build() → postFrameCallback → _updateRouteMulti.
    if (mounted) setState(() {});
  }

  /// Wraps animateCamera so user-vs-programmatic moves can be told apart.
  /// Sets [_programmaticMove] for ~250 ms; onCameraMoveStarted treats moves
  /// during that window as system-driven and won't pause follow mode.
  void _animateCameraProgrammatic(CameraUpdate update) {
    _programmaticMove = true;
    _programmaticMoveTimer?.cancel();
    _programmaticMoveTimer = Timer(const Duration(milliseconds: 250), () {
      _programmaticMove = false;
    });
    _mapController?.animateCamera(update);
  }

  /// Builds the Waze-style camera pose for the driver map (zoom 17.5,
  /// tilt 45°, bearing follows direction of travel).
  CameraUpdate _wazeCameraUpdate(ll.LatLng target) {
    return CameraUpdate.newCameraPosition(CameraPosition(
      target: target.toGMaps(),
      zoom: _wazeZoom,
      tilt: _wazeTilt,
      bearing: _bearing,
    ));
  }

  /// User panned the map manually → pause auto-follow for [_followResumeDelay].
  void _onUserCameraMoveStarted() {
    if (_programmaticMove) return; // ignore our own animateCamera triggers
    _followResumeTimer?.cancel();
    _followResumeTimer = Timer(_followResumeDelay, () {
      if (!mounted) return;
      setState(() => _followCamera = true);
      final pos = _smoothedPosition;
      if (pos != null) {
        _animateCameraProgrammatic(_wazeCameraUpdate(pos));
      }
    });
    if (_followCamera) {
      setState(() => _followCamera = false);
    }
  }

  /// Recenter button → snap to driver with full Waze pose + resume follow.
  void _onRecenter() {
    final pos = _smoothedPosition;
    _followResumeTimer?.cancel();
    setState(() => _followCamera = true);
    if (pos != null) {
      _animateCameraProgrammatic(_wazeCameraUpdate(pos));
    }
  }

  /// Smooth Uber-style interpolation from the CURRENT displayed position to
  /// the new GPS fix. Updates both the marker (via [_smoothedPosition] +
  /// setState) and the camera (via [animateCamera]) in lockstep at ~60 fps.
  ///
  /// Re-entrancy safe: if a new GPS fix arrives while an animation is
  /// running, the current interpolated position becomes the new start — no
  /// snap-back, no concurrent animations.
  void _animateToNewPosition(ll.LatLng newPos) {
    // Cancel any running animation. The next call will start from whatever
    // _smoothedPosition is RIGHT NOW (the last interpolated frame), not from
    // the previous animation's starting point.
    _interpolationTimer?.cancel();
    _interpolationTimer = null;

    // First fix ever — snap directly, no animation required.
    if (_smoothedPosition == null) {
      _smoothedPosition = newPos;
      if (mounted) setState(() {});
      if (_followCamera) {
        _animateCameraProgrammatic(_wazeCameraUpdate(newPos));
      } else {
        _animateCameraProgrammatic(
          CameraUpdate.newLatLng(newPos.toGMaps()),
        );
      }
      return;
    }

    final startPos = _smoothedPosition!;

    // Jitter filter: ignore sub-metre noise to avoid pointless animations
    // when the driver is stationary.
    final distanceMetres = const ll.Distance().as(
      ll.LengthUnit.Meter,
      startPos,
      newPos,
    );
    if (distanceMetres < _jitterThresholdMetres) {
      return;
    }

    // Compute bearing once per animation (direction of travel). Updating it
    // per frame would amplify sub-metre noise into marker rotation jitter.
    final dLng = (newPos.longitude - startPos.longitude) * math.pi / 180;
    final lat1 = startPos.latitude * math.pi / 180;
    final lat2 = newPos.latitude * math.pi / 180;
    final y = math.sin(dLng) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
    final newBearing = math.atan2(y, x) * 180 / math.pi;
    _bearing = (newBearing + 360) % 360;

    final totalFrames = (_interpolationDuration.inMilliseconds /
            _interpolationFrame.inMilliseconds)
        .round();
    var currentFrame = 0;

    _interpolationTimer = Timer.periodic(_interpolationFrame, (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      currentFrame++;
      final progress = (currentFrame / totalFrames).clamp(0.0, 1.0);

      // Linear interpolation (fast, predictable, matches Uber's behaviour).
      final lat =
          startPos.latitude + (newPos.latitude - startPos.latitude) * progress;
      final lng = startPos.longitude +
          (newPos.longitude - startPos.longitude) * progress;
      final intermediate = ll.LatLng(lat, lng);

      // Marker position (drives build()) + camera follow in lockstep.
      setState(() {
        _smoothedPosition = intermediate;
      });
      if (_followCamera) {
        _animateCameraProgrammatic(_wazeCameraUpdate(intermediate));
      }

      if (currentFrame >= totalFrames) {
        // Clamp to exact target and stop.
        _smoothedPosition = newPos;
        timer.cancel();
        _interpolationTimer = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Watch OrderStore so the widget rebuilds when an order is accepted/updated.
    // DriverStore uses read (location updates handled via setState in GPS stream).
    final driverStore = context.read<DriverStore>();
    final orderStore = context.watch<OrderStore>();
    final restaurantStore = context.watch<RestaurantStore>();

    // NO early returns. GoogleMap must mount on the FIRST frame regardless of
    // whether the driver has been hydrated yet. When the driver is null we
    // still render a fully functional map using the stable fallback center;
    // markers/routes simply populate on the next rebuild once the driver
    // becomes available.
    final driver = driverStore.currentDriver;

    // Mark map as ready on first render (kept for future diagnostics).
    if (!_mapReady) {
      _mapReady = true;
    }

    // Adenda 1 (14/11/2026): fila do estafeta. O que ele aceitou por cima do
    // pedido em curso fica EM ESPERA — não aparece nem troca o pedido; abre
    // quando ele entregar o atual (lib/services/fila_estafeta.dart).
    final meusTodos =
        driver != null ? orderStore.myOrders : const <OrderModel>[];
    final fila = FilaEstafeta.doEstafeta(meusTodos);
    final myOrders = fila.ativos;
    _verSeAbriuOProximo(fila, meusTodos);
    _verSeFicouSemEntregas(meusTodos);
    // O em curso guardado no servidor (uma pergunta por mudança nos pedidos).
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (await FilaEstafeta.atualizarDoServidor(meusTodos) && mounted) {
        setState(() {});
      }
    });
    // Raw GPS position — used for routes, RouteOptimizer, polylines.
    // Never jitters on every animation frame (drives expensive computations).
    final driverPosition = driver?.location ?? _stableInitialCenter;
    // Visually-displayed position — interpolated in _animateToNewPosition.
    // Used ONLY for the driver marker and camera follow. Falls back to the
    // raw position until the first GPS fix kicks the interpolation loop.
    final displayPosition = _smoothedPosition ?? driverPosition;

    // Viagem 03/12 (2+ pedidos): a ORDEM vem do servidor (viagem_do_estafeta);
    // o ecrã mostra uma paragem de cada vez. Sem resposta, fica o de sempre.
    final ativosTodos = meusTodos
        .where((o) =>
            o.status == OrderStatus.driverAccepted ||
            o.status == OrderStatus.pickedUp ||
            o.status == OrderStatus.onTheWay)
        .toList();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ViagemService.atualizarSeMudou(
        [for (final o in ativosTodos) '${o.id}:${o.status.name}'],
        foiCancelado: (id) => orderStore.orders
            .any((o) => o.id == id && o.status == OrderStatus.cancelled),
      );
    });
    final viagemServidor = ViagemService.atual.value;
    final paragemViagem = viagemServidor.paragemAtual;
    final pedidosParagem = paragemViagem == null
        ? const <OrderModel>[]
        : [
            for (final p in paragemViagem.pedidos)
              ...ativosTodos.where((o) => o.id == p.orderId),
          ];
    final viagem = viagemServidor.pedidos.length >= 2 &&
            paragemViagem != null &&
            pedidosParagem.isNotEmpty &&
            pedidosParagem.length == paragemViagem.pedidos.length
        ? viagemServidor
        : null;

    final optimizedRoute = viagem != null
        ? OptimizedRoute(
            stops: [
              for (final p in viagem.paragens)
                if (p.lat != null && p.lng != null)
                  RouteStop(
                    type: p.tipo == TipoParagem.entrega
                        ? RouteStopType.delivery
                        : RouteStopType.pickup,
                    orderId: p.pedidos.first.orderId,
                    location: ll.LatLng(p.lat!, p.lng!),
                    label: '${p.verbo} ${p.letras}'
                        '${p.tipo == TipoParagem.entrega ? ' — ${ViagemPedido.primeiroNome(p.pedidos.first.cliente)}' : ' — ${p.loja ?? ''}'}',
                  ),
            ],
            totalDistanceKm: 0,
          )
        : _withRealPickupCoords(
            RouteOptimizer.optimize(myOrders, driverPosition),
            myOrders,
            restaurantStore,
          );
    final nextStop =
        optimizedRoute.stops.isNotEmpty ? optimizedRoute.stops.first : null;

    // D1 (2026-05-16): focusOrder = primeiro pedido com acção pendente,
    // ordenado pela RouteOptimizer (pickups primeiro, dropoffs depois).
    // Antes era "primeiro stop optimizado" — mas com stacking esse stop podia
    // ser uma entrega de pedido already-picked-up (mais próximo do estafeta),
    // deixando Chat / Notas / Apartment-banner a referenciar um pedido sem
    // acção activa. business_rules.md §6.6 + §7.x.
    // Compra guardada (14/11/2026): o pedido que o estafeta escolheu, ou o que
    // tem uma compra a meio, nunca perde o foco sozinho.
    final escolhido = _pedidoEscolhidoId;
    OrderModel? focusOrder = escolhido == null
        ? null
        : myOrders.where((o) => o.id == escolhido).firstOrNull;
    focusOrder ??= myOrders
        .where((o) =>
            !o.isPurchaseFinalized &&
            o.status == OrderStatus.driverAccepted &&
            CompraRascunhoService.temCompraEmCurso(o.id))
        .firstOrNull;
    if (focusOrder == null) {
      for (final stop in optimizedRoute.stops) {
        final candidates = myOrders.where((o) => o.id == stop.orderId);
        if (candidates.isEmpty) continue;
        final o = candidates.first;
        if (resolveDriverOrderAction(orderStore, o) != null) {
          focusOrder = o;
          break;
        }
      }
    }
    // Viagem 03/12: o pedido em foco é SEMPRE um da paragem atual (na compra
    // com 2–3 pedidos, o separador que o estafeta abriu).
    if (viagem != null) {
      focusOrder = pedidosParagem
              .where((o) => o.id == _pedidoEscolhidoId)
              .firstOrNull ??
          pedidosParagem.first;
    }
    // Fallback: nenhum pedido com acção pendente → usar o pedido cuja paragem
    // é primeira (ou o primeiro pedido na lista).
    focusOrder ??= myOrders.isNotEmpty
        ? (nextStop != null
            ? myOrders.firstWhere(
                (o) => o.id == nextStop.orderId,
                orElse: () => myOrders.first,
              )
            : myOrders.first)
        : null;

    // Route updates are deferred to AFTER the current frame is painted.
    // Using addPostFrameCallback (instead of microtask) guarantees the
    // GoogleMap has a chance to mount on frame 1 without competing with
    // async side-effects. Guarded by _mapController so nothing runs before
    // the PlatformView is alive.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_mapController == null) return;
      if (nextStop != null) {
        _updateRouteMulti(driverPosition, optimizedRoute.stops);
      } else if (_routePoints.isNotEmpty) {
        setState(() {
          _routePoints = <ll.LatLng>[];
          _activeRouteKey = null;
          _routeDurationMinutes = null;
          _lastRouteOrigin = null;
        });
      }
    });

    // ── Markers ────────────────────────────────────────────────────────────
    // Driver rendered as a green arrow that rotates with the direction of
    // travel (bearing). Falls back to the native blue dot on Web (where the
    // custom BitmapDescriptor is not supported) by leaving the marker off and
    // re-enabling myLocationEnabled only when the icon hasn't loaded yet.
    final markers = <Marker>{};

    if (_driverArrowIcon != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('driver_self'),
          position: displayPosition.toGMaps(),
          rotation: _bearing,
          icon: _driverArrowIcon!,
          anchor: const Offset(0.5, 0.5),
          flat: true,
          zIndexInt: 2,
        ),
      );
    }

    // [Pontinho azul · 07/10] Cliente(s) a partilhar onde estão.
    _pontosCliente.forEach((orderId, m) {
      final p = m.posicao;
      if (p == null) return;
      markers.add(Marker(
        markerId: MarkerId('cliente_$orderId'),
        position: ll.LatLng(p.latitude, p.longitude).toGMaps(),
        icon: _pontoAzulIcon ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        anchor: _pontoAzulIcon != null
            ? const Offset(0.5, 0.5)
            : const Offset(0.5, 1),
        flat: true,
        zIndexInt: 3,
        infoWindow: const InfoWindow(title: 'Cliente'),
      ));
    });

    // BUG 7 (Fase 6 / 2026-04-30): mostrar TODOS os stops simultaneamente.
    // Antes: só o NEXT stop tinha marker → estafeta não via partner pin
    // depois de marcar pickup nem em pedidos com batching.
    // Agora: pickup laranja + delivery verde sempre visíveis em paralelo.
    final totalStops = optimizedRoute.stops.length;
    final favoresComPassoAtual = <String>{};
    for (var i = 0; i < totalStops; i++) {
      final stop = optimizedRoute.stops[i];
      final isPickup = stop.isPickup;
      final stepLabel = totalStops > 1 ? ' ${i + 1}/$totalStops' : '';
      // Favor (08/10): bolas numeradas 1/2/3; a do passo atual (a primeira
      // paragem do favor na rota) maior e destacada.
      final passo = stop.passoFavor;
      final atual = passo != null && favoresComPassoAtual.add(stop.orderId);
      // 28/10/2026 (Bloco B): o pino da recolha diz também o nome da loja.
      var loja = '';
      if (isPickup && passo == null) {
        for (final o in myOrders) {
          if (o.id == stop.orderId) {
            loja = o.vendorName?.trim() ?? '';
            break;
          }
        }
      }
      markers.add(
        Marker(
          markerId: MarkerId('stop_${i}_${stop.orderId}'),
          position: stop.location.toGMaps(),
          icon: passo != null
              ? MapMarkerHelper.passoIcon(passo, atual: atual, feito: false)
              : (isPickup
                  ? MapMarkerHelper.pickupIcon
                  : MapMarkerHelper.deliveryIcon),
          anchor: passo != null ? const Offset(0.5, 0.5) : const Offset(0.5, 1),
          infoWindow: InfoWindow(
            title: passo != null
                ? 'Passo $passo — ${stop.tituloPasso ?? ''}'
                : (isPickup
                    ? 'Recolha$stepLabel${loja.isNotEmpty ? ' — $loja' : ''}'
                    : 'Entrega$stepLabel'),
            snippet: stop.label,
          ),
          // Stop seguinte (i==0) tem zIndex maior para destaque.
          zIndexInt: (i == 0 || atual) ? 2 : 1,
        ),
      );
    }
    // Favor: os passos já feitos ficam no mapa, a cinzento.
    for (final o in myOrders) {
      final rota = FavorRota.de(o);
      if (rota == null ||
          (o.status != OrderStatus.driverAccepted &&
              o.status != OrderStatus.pickedUp &&
              o.status != OrderStatus.onTheWay)) {
        continue;
      }
      for (var j = 0; j < rota.indiceAtual; j++) {
        final p = rota.passos[j];
        if (p.coords == null) continue;
        markers.add(Marker(
          markerId: MarkerId('favor_feito_${p.numero}_${o.id}'),
          position: p.coords!.toGMaps(),
          icon: MapMarkerHelper.passoIcon(p.numero, atual: false, feito: true),
          anchor: const Offset(0.5, 0.5),
          infoWindow: InfoWindow(title: 'Passo ${p.numero} feito — ${p.nome}'),
          zIndexInt: 0,
        ));
      }
    }

    // ── Polyline ────────────────────────────────────────────────────────────
    // Uber/Glovo style: câmara e polyline fallback focam só no próximo stop.
    final allStopPoints = [
      driverPosition,
      if (nextStop != null) nextStop.location,
    ];

    final polylines = <Polyline>{};
    if (_routePoints.isNotEmpty) {
      polylines.add(
        Polyline(
          polylineId: const PolylineId('driver-route'),
          color: const Color(0xFF1C6EF2),
          width: _larguraRota.round(),
          points: _routePoints.toGMaps(),
          startCap: Cap.roundCap,
          endCap: Cap.roundCap,
          jointType: JointType.round,
        ),
      );
    } else if (nextStop != null) {
      polylines.add(
        Polyline(
          polylineId: const PolylineId('driver-route'),
          color: const Color(0xFF1C6EF2),
          width: 5,
          points: allStopPoints.toGMaps(),
          patterns: [PatternItem.dash(20), PatternItem.gap(10)],
          startCap: Cap.roundCap,
          endCap: Cap.roundCap,
        ),
      );
    }

    // ── Camera ──────────────────────────────────────────────────────────────
    // Only ONE camera-update path is allowed at a time:
    //   • Stops change   → overview: fit all waypoints + driver in view
    //     (handled here, in a postFrameCallback).
    //   • Position-only  → follow: handled ENTIRELY by _animateToNewPosition
    //     which runs the 60 fps interpolation loop. No camera update for
    //     position changes is scheduled here to avoid competing with the
    //     interpolation timer.
    // Favor: o mesmo pedido muda de paragem a cada passo — a chave leva o
    // passo para a câmara voltar a enquadrar quando o estafeta avança.
    final stopsKey = optimizedRoute.stops
        .map((s) => '${s.orderId}#${s.passoFavor ?? ''}')
        .join(',');

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (_mapController == null) return;

      final stopsChanged = _lastAnimatedStopsKey != stopsKey;
      if (!stopsChanged) return;

      final controller = _mapController!;
      if (!mounted) return;

      // New or completed stop → full route overview.
      _lastAnimatedStopsKey = stopsKey;
      final bounds = boundsFromPoints(
        _routePoints.isNotEmpty ? _routePoints : allStopPoints,
      );
      if (bounds != null) {
        await controller.animateCamera(
          CameraUpdate.newLatLngBounds(bounds, 100),
        );
      }
    });

    // BUG-STACKING-BOTAO (2026-05-16): with multiple stacked orders, a single
    // `nextAction` tied to focusOrder could be null (e.g. focusOrder is a
    // delivery for an already-picked-up order while another order still waits
    // for pickup) → driver had no button to advance the pending pickup.
    // Build one action per pending order, ordered by RouteOptimizer
    // (pickups first, then deliveries per business_rules.md §6.6).
    final pendingActions =
        <({OrderModel order, DriverOrderAction action})>[];
    final seenOrderIds = <String>{};
    for (final stop in optimizedRoute.stops) {
      if (seenOrderIds.contains(stop.orderId)) continue;
      final candidates = myOrders.where((x) => x.id == stop.orderId);
      if (candidates.isEmpty) continue;
      final o = candidates.first;
      seenOrderIds.add(o.id);
      final a = resolveDriverOrderAction(orderStore, o);
      if (a == null) continue;
      pendingActions.add((order: o, action: a));
    }
    if (pendingActions.isEmpty && focusOrder != null) {
      final a = resolveDriverOrderAction(orderStore, focusOrder);
      if (a != null) {
        pendingActions.add((order: focusOrder, action: a));
      }
    }
    // Viagem 03/12: UM só botão, o da paragem atual, com a letra e o nome
    // ("Recolhi o A — Bruna", "Entreguei o A — Bruna"). Nunca dois botões de
    // recolher ou de entregar ao mesmo tempo.
    String? acaoBloqueada;
    if (viagem != null && paragemViagem != null && focusOrder != null) {
      pendingActions.clear();
      final foco = focusOrder;
      final x = viagem.pedido(foco.id);
      if (_conferidosDaParagem != paragemViagem.chave) {
        _conferidosDaParagem = paragemViagem.chave;
        _conferidos.clear();
      }
      // A entrega da paragem atual começa sozinha (o cliente vê "a caminho").
      if (paragemViagem.tipo == TipoParagem.entrega &&
          foco.status == OrderStatus.pickedUp &&
          _aCaminhoAuto.add(foco.id)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(orderStore.startDelivery(foco));
        });
      }
      final plano = acaoDaParagem(
        paragemViagem,
        comAcao: {
          for (final o in pedidosParagem)
            if (resolveDriverOrderAction(orderStore, o) != null) o.id,
        },
        estados: {for (final o in pedidosParagem) o.id: o.status.name},
        conferidos: _conferidos,
      );
      switch (paragemViagem.tipo) {
        case TipoParagem.recolha:
        case TipoParagem.entrega:
          acaoBloqueada = plano?.bloqueada;
          final rotulo = plano?.rotulo;
          final alvo = [
            for (final id in plano?.pedidos ?? const <String>[])
              ...pedidosParagem.where((o) => o.id == id),
          ];
          if (rotulo != null && alvo.isNotEmpty) {
            final fecha = paragemViagem.tipo == TipoParagem.entrega &&
                alvo.first.status == OrderStatus.onTheWay;
            final base = resolveDriverOrderAction(orderStore, alvo.first);
            pendingActions.add((
              order: alvo.first,
              action: DriverOrderAction(
                label: rotulo,
                successMessage: fecha
                    ? 'Pedido ${x?.rotulo ?? ''} entregue'
                    : (alvo.length > 1
                        ? 'Pedidos recolhidos — escreve a letra em cada saco'
                        : (base?.successMessage ?? 'Feito')),
                execute: () async {
                  var ok = true;
                  for (final o in alvo) {
                    final a = resolveDriverOrderAction(orderStore, o);
                    if (a == null) continue;
                    ok = await a.execute() && ok;
                  }
                  unawaited(ViagemService.recarregar());
                  return ok;
                },
              ),
            ));
          }
        case TipoParagem.compra:
        case TipoParagem.favor:
          // Compra: o talão primeiro (botão "Agora pagar o A"); Favor: os passos.
          final a = resolveDriverOrderAction(orderStore, foco);
          if (a != null) {
            pendingActions.add((
              order: foco,
              action: x == null
                  ? a
                  : DriverOrderAction(
                      label: '${a.label} — ${x.rotulo}',
                      successMessage: a.successMessage,
                      execute: a.execute,
                    ),
            ));
          }
      }
    }
    final nextAction =
        pendingActions.isNotEmpty ? pendingActions.first.action : null;
    final topPadding = MediaQuery.of(context).padding.top;

    return Scaffold(
      floatingActionButton: const BoraSupportFab(
        position: FabPosition.topRight,
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endTop,
      body: Stack(
        children: [
          // GoogleMap must have explicit size on Web (PlatformView requirement).
          // Use SizedBox.expand to fill entire Stack with the map.
          SizedBox.expand(
            child: GoogleMap(
              // DO NOT use ValueKey — causes PlatformView recreation which crashes.
              // GoogleMap created once, never destroyed.
              initialCameraPosition: CameraPosition(
                // IMMUTABLE: captured once in initState. Never depends on
                // GPS, store state, realtime events, or any async value.
                // Guarantees the map mounts on frame 1 with a valid target.
                target: _stableInitialCenter.toGMaps(),
                zoom: 14,
              ),
              markers: markers,
              polylines: polylines,
              style: _mapStyle,
              // Use the native blue dot only when the custom arrow icon hasn't
              // loaded yet (e.g. on Web, where fromBytes isn't supported).
              myLocationEnabled: _driverArrowIcon == null,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              mapToolbarEnabled: false,
              onMapCreated: (controller) {
                _mapController = controller;
              },
              onCameraMoveStarted: _onUserCameraMoveStarted,
            ),
          ),

          // Back button
          Positioned(
            top: topPadding + 8,
            left: 12,
            child: _MapButton(
              icon: Icons.arrow_back,
              onTap: () => Navigator.of(context).maybePop(),
            ),
          ),

          // Recenter button — restores Waze pose (zoom 17.5, tilt 45°,
          // bearing) and resumes follow mode. Positioned mid-right so it
          // doesn't collide with the support FAB (top) or the bottom sheet.
          Positioned(
            right: 16,
            top: MediaQuery.of(context).size.height * 0.62,
            child: Semantics(
              label: 'Centrar o mapa',
              button: true,
              child: FloatingActionButton.small(
                heroTag: 'map_recenter_btn_driver',
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                onPressed: _onRecenter,
                child: const Icon(Icons.my_location),
              ),
            ),
          ),

          // Parte C (2026-06-12): chat do pedido ativo SEMPRE visível como
          // botão flutuante com badge de não-lidas — antes só existia dentro
          // do bottom sheet e o estafeta não percebia mensagens novas.
          if (focusOrder != null)
            Positioned(
              right: 16,
              top: MediaQuery.of(context).size.height * 0.62 + 52,
              child: DriverChatFab(order: focusOrder),
            ),

          // pagar-na-loja (10/11/2026): o dinheiro do pedido em letra grande e
          // SEMPRE à vista — a caminho da loja, na loja e a caminho do cliente.
          // O painel de baixo abre fechado (15 %): o estafeta não tem de o
          // abrir para saber quanto paga à loja e quanto cobra ao cliente.
          if (focusOrder != null && FaixaDinheiroEstafeta.temFaixa(focusOrder))
            Positioned(
              top: topPadding + 80,
              left: 12,
              right: 12,
              child: FaixaDinheiroEstafeta(order: focusOrder),
            ),

          // 07/12/2026: sem pedido nenhum (ativo ou em espera) o mapa nunca
          // fica vazio — diz-o e dá o caminho de volta.
          if (_semEntregas && (driver != null || _teveEntregas))
            Positioned(
              key: const ValueKey('mapa_sem_entregas_pos'),
              left: 24,
              right: 24,
              top: MediaQuery.of(context).size.height * 0.30,
              child: const _SemEntregasEmCurso(),
            ),

          // Bottom info panel — draggable sheet: map fills most of the screen,
          // panel minimised by default, expands on drag.
          // 07/12/2026 (ecrã preto): a chave segura o painel no seu lugar.
          // Sem ela, quando o botão do chat e a faixa do dinheiro saíam (o
          // pedido passava a entregue), o Flutter reaproveitava o lugar deles
          // para o painel e desmontava-o com o diálogo do código ainda aberto.
          Positioned.fill(
            key: const ValueKey('mapa_painel_baixo'),
            child: DraggableScrollableSheet(
              initialChildSize: 0.15,
              minChildSize: 0.15,
              maxChildSize: 0.50,
              snap: true,
              snapSizes: const [0.15, 0.50],
              builder: (context, scrollController) {
                return SingleChildScrollView(
                  controller: scrollController,
                  physics: const ClampingScrollPhysics(),
                  child: _BottomPanel(
                    focusOrder: focusOrder,
                    nextStop: nextStop,
                    allStops: optimizedRoute.stops,
                    orders: viagem != null ? ativosTodos : myOrders,
                    driverPosition: displayPosition,
                    nextAction: nextAction,
                    pendingActions: pendingActions,
                    routeDurationMinutes: _routeDurationMinutes,
                    emEspera: fila.emEspera,
                    onEscolherPedido: (id) =>
                        setState(() => _pedidoEscolhidoId = id),
                    viagem: viagem,
                    viagemFeitas: ViagemService.paragensFeitas,
                    conferidos: _conferidos,
                    onConferir: (id, visto) => setState(() {
                      visto ? _conferidos.add(id) : _conferidos.remove(id);
                    }),
                    acaoBloqueada: acaoBloqueada,
                    onEntregaConcluida: _entregaConcluida,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Visual-only override: for each pickup stop, if the order has a
  /// vendorName that matches a known restaurant, replace the stop location
  /// with the real restaurant coordinates. Does NOT mutate the order or
  /// affect pricing — only the marker/polyline rendering.
  OptimizedRoute _withRealPickupCoords(
    OptimizedRoute route,
    List<OrderModel> orders,
    RestaurantStore restaurantStore,
  ) {
    if (route.stops.isEmpty) return route;
    final corrected = route.stops.map((stop) {
      if (!stop.isPickup) return stop;
      // Favor: as paragens já vêm com as moradas certas de cada passo.
      if (stop.passoFavor != null) return stop;
      OrderModel? order;
      for (final o in orders) {
        if (o.id == stop.orderId) {
          order = o;
          break;
        }
      }
      final vendorName = order?.vendorName;
      if (vendorName == null || vendorName.isEmpty) return stop;
      ll.LatLng? realLoc;
      for (final r in restaurantStore.restaurants) {
        if (r.name == vendorName) {
          realLoc = r.location;
          break;
        }
      }
      if (realLoc == null) return stop;
      return RouteStop(
        type: stop.type,
        orderId: stop.orderId,
        location: realLoc,
        label: stop.label,
      );
    }).toList();
    return OptimizedRoute(
      stops: corrected,
      totalDistanceKm: route.totalDistanceKm,
    );
  }

  void _updateRouteMulti(ll.LatLng origin, List<RouteStop> stops) {
    if (stops.isEmpty) return;

    // Uber/Glovo style: mapa mostra SÓ a rota para o PRÓXIMO ponto.
    // A lista completa de stops é mostrada no painel inferior (_StopList).
    final destination = stops.first.location;
    const waypointLocations = <ll.LatLng>[];

    // Build a key encoding origin + every stop location.
    final stopPart = stops
        .map(
          (s) =>
              '${s.location.latitude.toStringAsFixed(5)},${s.location.longitude.toStringAsFixed(5)}',
        )
        .join('|');
    final key =
        '${origin.latitude.toStringAsFixed(5)},${origin.longitude.toStringAsFixed(5)}|$stopPart';

    // Exact same request already pending or resolved — nothing to do.
    if (_activeRouteKey == key && _routePoints.isNotEmpty) return;

    // 50 m throttle: when only the origin changes (stops are the same),
    // skip unless the driver has moved at least 50 m since the last fetch.
    if (_routePoints.isNotEmpty && _lastRouteOrigin != null) {
      final lastStopPart = _activeRouteKey?.split('|').skip(1).join('|') ?? '';
      if (stopPart == lastStopPart) {
        final movedKm = const ll.Distance().as(
          ll.LengthUnit.Kilometer,
          _lastRouteOrigin!,
          origin,
        );
        if (movedKm < 0.05) return;
      }
    }

    // Record now so duplicate calls within the debounce window return early.
    _activeRouteKey = key;
    _lastRouteOrigin = origin;
    _debounceTimer?.cancel();

    // Capture before async gap — needed for the fallback straight-line.
    final isFirstLoad = _routePoints.isEmpty;

    void execute() {
      if (!mounted) return;
      final requestId = ++_routeRequestId;

      _directionsService
          .fetchRoute(
        origin: origin,
        destination: destination,
        waypoints: waypointLocations,
      )
          .then((route) {
        if (!mounted || _routeRequestId != requestId) return;

        if (route != null && route.points.isNotEmpty) {
          // Only rebuild if the route meaningfully changed — prevents flicker
          // when the driver moves slightly and the road path is unchanged.
          if (_routePointsChanged(route.points)) {
            setState(() {
              _routePoints = route.points;
              _routeDurationMinutes = route.durationMinutes;
            });
          }
        } else {
          // API failed: preserve last real polyline and ETA to avoid flicker
          // and ETA reset. Show straight-line only on the very first load.
          if (isFirstLoad) {
            setState(() {
              _routePoints = [origin, ...stops.map((s) => s.location)];
              // _routeDurationMinutes left null — no ETA yet.
            });
          }
          // else: keep existing polyline and existing _routeDurationMinutes.
        }
      });
    }

    if (isFirstLoad) {
      // No prior polyline — fetch immediately so the real route appears
      // as soon as the API responds instead of after an arbitrary wait.
      execute();
    } else {
      // Subsequent position updates: short debounce batches rapid GPS ticks
      // into a single Directions API call (300 ms << previous 2500 ms).
      _debounceTimer = Timer(const Duration(milliseconds: 300), execute);
    }
  }

  /// Returns true when [newPoints] differs enough from [_routePoints] to
  /// warrant a polyline redraw. Compares point count + first/last coordinates.
  bool _routePointsChanged(List<ll.LatLng> newPoints) {
    if (newPoints.length != _routePoints.length) return true;
    if (newPoints.isEmpty) return false;
    const eps = 1e-6;
    final nf = newPoints.first;
    final nl = newPoints.last;
    final cf = _routePoints.first;
    final cl = _routePoints.last;
    return (nf.latitude - cf.latitude).abs() > eps ||
        (nf.longitude - cf.longitude).abs() > eps ||
        (nl.latitude - cl.latitude).abs() > eps ||
        (nl.longitude - cl.longitude).abs() > eps;
  }
}

// ─── Sem entregas em curso (07/12/2026) ──────────────────────────────────────

/// O mapa sem pedido para mostrar nunca fica vazio (o "ecrã preto" do pedido
/// 9ac9e22c): diz-o e dá o caminho de volta ao ecrã de espera.
class _SemEntregasEmCurso extends StatelessWidget {
  const _SemEntregasEmCurso();

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const Key('mapa_sem_entregas'),
      color: Colors.white,
      elevation: 6,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.check_circle_outline,
                color: AppColors.primary, size: 40),
            const SizedBox(height: 10),
            const Text(
              'Sem entregas em curso',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('btn_voltar_sem_entregas'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Voltar'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Bottom panel ─────────────────────────────────────────────────────────────

class _BottomPanel extends StatefulWidget {
  const _BottomPanel({
    required this.focusOrder,
    required this.nextStop,
    required this.allStops,
    required this.orders,
    required this.driverPosition,
    required this.nextAction,
    required this.pendingActions,
    this.routeDurationMinutes,
    this.emEspera = const [],
    this.onEscolherPedido,
    this.viagem,
    this.viagemFeitas = 0,
    this.conferidos = const {},
    this.onConferir,
    this.acaoBloqueada,
    this.onEntregaConcluida,
  });

  /// 07/12/2026 (ecrã preto): o ecrã do mapa decide se fecha depois de uma
  /// entrega. Guarda-se ANTES do diálogo do código: este painel pode já não
  /// existir quando o diálogo fecha.
  final VoidCallback? onEntregaConcluida;

  /// Viagem com 2+ pedidos (03/12): uma paragem de cada vez, um só botão com
  /// o nome. Null = o painel de sempre (um pedido).
  final Viagem? viagem;
  final int viagemFeitas;

  /// Recolha com 2–3 pedidos: os já conferidos (o botão só fica ativo com todos).
  final Set<String> conferidos;
  final void Function(String orderId, bool visto)? onConferir;

  /// Texto do botão desativado ("Confere os 2 pedidos primeiro").
  final String? acaoBloqueada;

  final OrderModel? focusOrder;
  final RouteStop? nextStop;
  final List<RouteStop> allStops;
  final List<OrderModel> orders;
  final ll.LatLng? driverPosition;
  final DriverOrderAction? nextAction;
  final List<({OrderModel order, DriverOrderAction action})> pendingActions;
  final double? routeDurationMinutes;

  /// Adenda 1 (14/11/2026): pedidos aceites que esperam pelo atual.
  final List<OrderModel> emEspera;

  /// Toque num pedido ativo (quando há mais de um da mesma volta).
  final ValueChanged<String>? onEscolherPedido;

  @override
  State<_BottomPanel> createState() => _BottomPanelState();
}

class _BottomPanelState extends State<_BottomPanel> {
  bool _isLoading = false;

  /// Mover talão 04/12/2026: o talão deste pedido passou para outro. Foto do
  /// talão certo e o mesmo fecho de sempre (finalizar_talao_nao_parceiro: com
  /// a compra já fechada só grava o talão e o valor pago na loja).
  Future<void> _tirarTalaoCerto(OrderModel order) async {
    final messenger = ScaffoldMessenger.of(context);
    final foto = await _captureReceiptForV2(context, order);
    if (!mounted || foto == null) return;
    final talao = await TalaoPendenteService.guardar(
        orderId: order.id, foto: foto.$1, totalCents: foto.$2);
    final caminho = await TalaoPendenteService.enviar(talao);
    if (!mounted) return;
    if (caminho == null) {
      messenger.showSnackBar(SnackBar(
          content: Text(TalaoPendenteService.avisoNaoEnviado(
              TalaoPendenteService.porFotoId(talao.fotoId) ?? talao))));
      return;
    }
    final r = await TalaoNaoParceiroService.finalizar(
      orderId: order.id,
      photoStoragePath: caminho,
      driverTypedTotalCents: foto.$2,
    );
    if (!mounted) return;
    if (!r.ok) {
      messenger.showSnackBar(SnackBar(
          content: Text(r.mensagem ?? 'Não foi possível gravar o talão.')));
      return;
    }
    // Estado local já; o realtime confirma a seguir.
    setState(() => order.finalPurchaseValue = foto.$2 / 100);
    messenger.showSnackBar(
        const SnackBar(content: Text('Talão gravado. Já podes entregar.')));
    unawaited(ViagemService.recarregar());
  }

  // ── [ronda 04/10 · #6] Reportar problema na entrega (padrão Glovo/Uber) ──
  static const List<(String, String)> _motivosProblema = [
    ('loja_fechada', 'A loja está fechada'),
    ('cliente_ausente', 'O cliente não atende / não está'),
    ('morada_errada', 'A morada está errada'),
    ('produto_em_falta', 'Falta um produto'),
    ('outro', 'Outro problema'),
  ];

  Future<void> _reportarProblema(OrderModel order) async {
    final motivo = await showModalBottomSheet<(String, String)>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text('Qual é o problema?',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
            for (final m in _motivosProblema)
              ListTile(
                title: Text(m.$2),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(ctx).pop(m),
              ),
          ],
        ),
      ),
    );
    if (motivo == null || !mounted) return;
    // Produto em falta numa compra feita pelo estafeta: já existe o fluxo
    // próprio na lista de compras (marcar "não há") que tira do total.
    final temListaDeCompras = !order.isPartnerStore &&
        (order.serviceType == OrderServiceType.storeShopping ||
            order.serviceType == OrderServiceType.restaurant) &&
        !order.isPurchaseFinalized;
    if (motivo.$1 == 'produto_em_falta' && temListaDeCompras) {
      // 28/10/2026: a explicação vai DENTRO da lista (por SnackBar ficava
      // escondida atrás da folha que se acabou de abrir).
      _showShoppingListSheet(context, order,
          aviso: 'Marca o produto em falta como "Não há" na lista — '
              'sai do total do cliente.');
      return;
    }
    final detalheCtrl = TextEditingController();
    final enviar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(motivo.$2),
        content: TextField(
          controller: detalheCtrl,
          maxLines: 3,
          maxLength: 500,
          decoration: const InputDecoration(
            hintText: 'Detalhes (opcional)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Enviar ao suporte'),
          ),
        ],
      ),
    );
    final detalhe = detalheCtrl.text.trim();
    detalheCtrl.dispose();
    if (enviar != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final loja = order.vendorName?.trim().isNotEmpty == true
        ? order.vendorName!.trim()
        : order.serviceType.label;
    try {
      final r = await Supabase.instance.client.rpc('file_complaint', params: {
        'p_role': 'driver',
        'p_category': 'order_issue',
        'p_subject': 'Estafeta: ${motivo.$2}',
        'p_body': 'Motivo: ${motivo.$2} (${motivo.$1})\n'
            'Pedido: ${order.id}\nLoja: $loja\n'
            'Estado: ${order.status.name}'
            '${detalhe.isNotEmpty ? '\nDetalhes: $detalhe' : ''}',
        'p_related_order_id': order.id,
      }).timeout(const Duration(seconds: 10));
      if (r is Map && r['success'] == true) {
        messenger.showSnackBar(const SnackBar(
          content: Text('Problema enviado. O suporte vai ver e responder-te.'),
        ));
      } else {
        throw Exception('$r');
      }
    } catch (e) {
      debugPrint('[reportar-problema] file_complaint: $e');
      messenger.showSnackBar(const SnackBar(
        content: Text('Não foi possível enviar. Verifica a ligação e tenta '
            'de novo, ou usa o chat de suporte.'),
      ));
    }
  }

  bool get _isMultiStop => widget.allStops.length > 1;

  /// Metros do estafeta à morada deste cliente (null sem GPS ou sem morada).
  double? _metrosAteMorada(OrderModel order) {
    final a = widget.driverPosition;
    final b = order.destination;
    if (a == null || b == null) return null;
    return const ll.Distance().as(ll.LengthUnit.Meter, a, b);
  }

  /// Shows a 4-digit code dialog before completing the delivery.
  /// Returns `true` if the driver entered the correct code and the order
  /// action succeeded, `false` otherwise (wrong code, cancelled, or failure).
  /// [order] é o pedido DESTA ação — com stacking, validar contra o focusOrder
  /// recusava o código certo do outro pedido empilhado.
  Future<bool> _showDeliveryCodeDialog(
      DriverOrderAction action, OrderModel order) async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    String? errorText;
    // [Paridade 2026-09-21] O OrderStore lê-se AQUI, antes de o diálogo
    // abrir. Dentro do botão "Confirmar" usava-se `context.read` — o
    // `context` deste State — e, quando o painel era reconstruído/desmontado
    // com o diálogo aberto (o Realtime muda o pedido debaixo dos pés),
    // `State.context` lançava "Null check operator used on a null value"
    // (15× em debug_crash_logs, build 602, último 11/09).
    final orderStore = context.read<OrderStore>();
    var falhasCodigo = 0;
    var semCodigo = false;
    // 07/12/2026 (ecrã preto, pedido 9ac9e22c): tudo o que é preciso DEPOIS
    // do diálogo guarda-se agora. O pedido passa a entregue com o diálogo
    // aberto e este painel pode ser desmontado; o fecho do mapa e o aviso
    // "Pedido entregue" não podem depender dele.
    final aposEntregar = widget.onEntregaConcluida;
    final messenger = ScaffoldMessenger.of(context);
    final driverStore = context.read<DriverStore>();

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Código de entrega'),
              content: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Pede ao cliente o código de 4 dígitos para confirmar a entrega.',
                    ),
                    // 30/11/2026: pedido a dinheiro pago em parte online.
                    if (avisoCodigoPagoOnline(order) != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        avisoCodigoPagoOnline(order)!,
                        key: const Key('aviso_codigo_pago_online_dialogo'),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Semantics(
                      identifier: 'fld_codigo_entrega',
                      child: TextFormField(
                        controller: controller,
                        keyboardType: TextInputType.number,
                        maxLength: 4,
                        autofocus: true,
                        decoration: InputDecoration(
                          labelText: 'Código',
                          counterText: '',
                          errorText: errorText,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (_) {
                          if (errorText != null) {
                            setDialogState(() => errorText = null);
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Cancelar'),
                ),
                // Viagem 03/12: o código falhou 2 vezes → entregar sem código
                // com foto da entrega (fica registado no painel).
                if (falhasCodigo >= 2)
                  TextButton(
                    key: const Key('btn_entregar_sem_codigo'),
                    onPressed: () {
                      semCodigo = true;
                      Navigator.of(dialogContext).pop(false);
                    },
                    child: const Text('Entregar sem código'),
                  ),
                ElevatedButton(
                  onPressed: () async {
                    final entered = controller.text.trim();
                    if (entered.length != 4) {
                      setDialogState(() => errorText = 'Escreve os 4 dígitos.');
                      return;
                    }
                    // P6 (2026-08-17) — o SERVIDOR valida o PIN e fecha a
                    // entrega. A app envia; nunca decide localmente.
                    // app-15-11 (varredura 9166, n.º 19): o diálogo pode fechar
                    // enquanto o servidor responde (o pedido muda por tempo
                    // real); escrever nele depois disso deitava a app abaixo.
                    final DeliveryPinResult r;
                    try {
                      r = await orderStore.finishOrderWithPin(order, entered);
                    } catch (e) {
                      debugPrint('[codigo_entrega] falhou: $e');
                      if (ctx.mounted) {
                        setDialogState(() => errorText =
                            'Não foi possível concluir. Tenta de novo.');
                      }
                      return;
                    }
                    if (!ctx.mounted) return;
                    if (r.ok) {
                      if (dialogContext.mounted) {
                        Navigator.of(dialogContext).pop(true);
                      }
                    } else if (r.error == 'wrong_pin') {
                      setDialogState(() {
                        falhasCodigo++;
                        errorText = 'Código incorreto. Tentativas restantes: '
                            '${r.attemptsLeft ?? '-'}.';
                      });
                      controller.clear();
                    } else if (r.error == 'blocked') {
                      setDialogState(() => errorText =
                          'Bloqueado após 5 tentativas. O suporte foi avisado.');
                    } else if (r.error == 'network') {
                      setDialogState(() => errorText =
                          'Sem ligação ao servidor. Tenta de novo.');
                    } else {
                      setDialogState(() => errorText =
                          'Não foi possível concluir (${r.error ?? 'erro'}).');
                    }
                  },
                  child: const Text('Confirmar'),
                ),
              ],
            );
          },
        );
      },
    );

    // O PIN é validado e a entrega fechada pelo servidor dentro do diálogo
    // (finishOrderWithPin). Aqui só reagimos ao resultado — NÃO se chama
    // action.execute() (o servidor já pôs delivered e libertou o estafeta).
    if (semCodigo && mounted) return _entregarSemCodigo(action, order);
    if (confirmed != true) return false;
    // Daqui para baixo NÃO se olha para `mounted` nem para `context`: o
    // painel pode já ter saído (era isso que deixava o ecrã preto).
    messenger.showSnackBar(
      SnackBar(
        content: Text(action.successMessage),
        duration: const Duration(seconds: 2),
      ),
    );
    // Saldo de tokens: o trigger de entrega já correu no servidor.
    unawaited(driverStore.loadTokenBalance());
    // Viagem 03/12: com mais pedidos na viagem, fica no mapa — a paragem
    // seguinte abre sozinha (sem ecrã vazio). Sem nenhum, o ecrã do mapa
    // volta ao ecrã de espera.
    unawaited(ViagemService.recarregar());
    aposEntregar?.call();
    return true;
  }

  /// Viagem 03/12: o código falhou 2 vezes → foto da entrega e
  /// estafeta_entregar_sem_codigo (o servidor confere as 2 falhas e a foto e
  /// regista no painel, como o admin_marcar_entregue_sem_codigo).
  Future<bool> _entregarSemCodigo(
      DriverOrderAction action, OrderModel order) async {
    final messenger = ScaffoldMessenger.of(context);
    // 07/12/2026 (ecrã preto): guardados antes de esperar pelo servidor.
    final aposEntregar = widget.onEntregaConcluida;
    final driverStore = context.read<DriverStore>();
    final temFoto =
        await ProvaDeEntrega.garantirFoto(context, order, obrigatoria: true);
    if (!temFoto || !mounted) return false;
    setState(() => _isLoading = true);
    final r = await ViagemService.entregarSemCodigo(order.id);
    if (mounted) setState(() => _isLoading = false);
    messenger.showSnackBar(SnackBar(
      content: Text(r.ok
          ? '${action.successMessage} (sem código, com foto)'
          : (r.mensagem ?? 'Não foi possível entregar.')),
    ));
    if (r.ok) {
      unawaited(ViagemService.recarregar());
      unawaited(driverStore.loadTokenBalance());
      aposEntregar?.call();
    }
    return r.ok;
  }

  void _showShoppingListSheet(BuildContext context, OrderModel order,
      {String? aviso}) {
    final items = order.items;
    if (items.isEmpty) return;

    // BUG-OPCOES-ESTAFETA (2026-09-20, pedido real 9cba3644 — McDonald's):
    // este map reconstruía o CartItem sem selected_options /
    // selected_options_priced / basePrice — o estafeta nunca via as escolhas
    // do cliente. A cópia completa vive testada em driver_item_options.dart.
    final editableItems = copyOrderItemsForDriverSheet(items);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _ShoppingListSheetContent(
        order: order,
        initialItems: editableItems,
        aviso: aviso,
      ),
    );
  }

  // BUG-STACKING-BOTAO (2026-05-16): per-order action button.
  // Each entry in widget.pendingActions renders one of these. `showVendor`
  // appends " — <vendor>" to the label so the driver can tell apart multiple
  // stacked orders. `_isLoading` is shared across buttons (driver can only
  // execute one action at a time).
  Widget _buildActionButton({
    required ({OrderModel order, DriverOrderAction action}) entry,
    required bool showVendor,
  }) {
    final order = entry.order;
    final action = entry.action;
    final vendor =
        (order.vendorName?.trim().isNotEmpty ?? false)
            ? order.vendorName!.trim()
            : order.serviceType.label;
    final label = showVendor ? '${action.label} — $vendor' : action.label;
    // Semantics identifiers para testes E2E (Maestro): action.label → id.
    const semanticsIds = {
      'Recolher pedido': 'btn_recolher',
      'Iniciar entrega': 'btn_iniciar_entrega',
      'Concluir entrega': 'btn_concluir_entrega',
    };
    final button = ElevatedButton(
      onPressed: _isLoading
          ? null
          : () async {
              final willFinish = order.status == OrderStatus.onTheWay;
              // [ronda 04/10 · #7] "Deixar à porta" / foto obrigatória:
              // a foto vem ANTES do código e do fecho.
              if (willFinish) {
                // Missão maiores-18 (07/10): o documento do cliente vem
                // antes da foto e do PIN. Recusa → volta à lista.
                final idade =
                    await VerificacaoIdade.garantir(context, order);
                if (!mounted) return;
                if (idade == VerificacaoIdadeDecisao.recusado) {
                  Navigator.of(context).popUntil((route) => route.isFirst);
                  return;
                }
                if (idade != VerificacaoIdadeDecisao.seguir) return;
                setState(() => _isLoading = true);
                final podeSeguir =
                    await ProvaDeEntrega.garantirFoto(context, order);
                if (!mounted) return;
                setState(() => _isLoading = false);
                if (!podeSeguir) return;
              }
              // Viagem 03/12: entregar longe da morada DESTE cliente pede
              // confirmação (o caso Bruna/Luís do Boom! Burger).
              final longe = _metrosAteMorada(order);
              final limite = widget.viagem?.avisoLongeM ?? 150;
              if (willFinish && widget.viagem != null && longe != null && longe > limite) {
                final eEste = await confirmarLongeDaMorada(context,
                    nome: order.customerName ?? 'cliente', metros: longe.round());
                if (!eEste || !mounted) return;
              }
              // BUG 33: só o pedido 100% em dinheiro salta o código (o
              // estafeta recebe tudo em mão). 30/11/2026 (pedido 531f02be):
              // pedido a dinheiro com parte paga online (saldo, tokens,
              // crédito de menu, cartão) pede o código como o cartão.
              if (willFinish && order.precisaCodigoEntrega) {
                await _showDeliveryCodeDialog(action, order);
                return;
              }
              final messenger = ScaffoldMessenger.of(context);
              final orderStore = context.read<OrderStore>();
              // 07/12/2026 (ecrã preto): guardado antes de esperar — com a
              // entrega fechada este painel pode já ter saído.
              final aposEntregar = widget.onEntregaConcluida;
              setState(() => _isLoading = true);
              final success = await action.execute();
              // O servidor pediu o código (pedido misto): abre a caixa em vez
              // de deixar o estafeta preso com "não foi possível".
              if (!success &&
                  willFinish &&
                  orderStore.lastUpdateError == 'pin_required') {
                if (mounted) setState(() => _isLoading = false);
                if (!mounted) return;
                await _showDeliveryCodeDialog(action, order);
                return;
              }
              if (success) {
                if (mounted) setState(() => _isLoading = false);
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(action.successMessage),
                    duration: const Duration(seconds: 2),
                  ),
                );
                // BUG 5 — pós Concluir entrega volta para home estafeta em vez
                // de ficar na tela detail vazia. Com stacking ou pedidos na
                // fila (Adenda 1, 14/11/2026) fica no mapa — o seguinte abre
                // aqui. 07/12/2026: quem decide é o ecrã do mapa (sem pedidos
                // → volta ao ecrã de espera), mesmo que este painel já não
                // exista ("mounted" falso deixava o estafeta no ecrã preto).
                if (willFinish) aposEntregar?.call();
              } else {
                if (mounted) setState(() => _isLoading = false);
                // Viagem 03/12: o erro REAL do servidor, em português, com a
                // letra do pedido ("Falta o talão do pedido A").
                messenger.showSnackBar(
                  SnackBar(
                    duration: const Duration(seconds: 6),
                    content: Text(mensagemDoServidor(
                      orderStore.lastUpdateError,
                      letra: widget.viagem?.pedido(order.id)?.letra,
                    )),
                  ),
                );
              }
            },
      style: ElevatedButton.styleFrom(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.symmetric(vertical: 14),
      ),
      child: _isLoading
          ? const SizedBox(
              height: 18,
              width: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
    );
    final semanticsId = semanticsIds[action.label] ??
        (widget.viagem != null ? 'btn_acao_viagem' : null);
    if (semanticsId == null) return button;
    return Semantics(identifier: semanticsId, child: button);
  }

  @override
  Widget build(BuildContext context) {
    final focusOrder = widget.focusOrder;
    final nextStop = widget.nextStop;
    final viagem = widget.viagem;
    final compraNaViagem = viagem?.paragemAtual?.tipo == TipoParagem.compra;
    final eta = widget.routeDurationMinutes != null
        ? '${widget.routeDurationMinutes!.round()} min'
        : null;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
        boxShadow: AppColors.shadowNav,
      ),
      // [botoes-navbar-eta 31/08] Antes era SafeArea(top:false)+16 — mas
      // dentro de sheet/scroll o `MediaQuery.padding` pode chegar consumido e
      // o fim do painel colava na navbar de 3 botões. `viewPadding` nunca é
      // consumido: 16 além do sistema, garantido (mesmo contrato do
      // BoraBottomActionBar).
      child: Builder(
        builder: (context) => Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20,
              16 + MediaQuery.of(context).viewPadding.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Compra guardada (14/11/2026): mais de um pedido ativo (mesma
              // loja) → o estafeta vê qual está aberto e troca com um toque.
              // Viagem 03/12: "Paragem 2 de 5" + letras; tocar abre a lista.
              if (viagem != null) ...[
                ViagemBarra(
                  viagem: viagem,
                  feitas: widget.viagemFeitas,
                  onTap: () => mostrarListaParagens(
                    context,
                    viagem: viagem,
                    feitas: widget.viagemFeitas,
                    onEscolher: ViagemService.escolher,
                  ),
                ),
                const SizedBox(height: 12),
              ] else if (focusOrder != null && widget.orders.length > 1) ...[
                PedidosAtivosSeletor(
                  pedidos: widget.orders,
                  abertoId: focusOrder.id,
                  onEscolher: widget.onEscolherPedido,
                ),
                const SizedBox(height: 12),
              ],
              // Adenda 1 (14/11/2026): os aceites por cima esperam aqui.
              if (viagem == null && widget.emEspera.isNotEmpty) ...[
                FilaEmEsperaContador(emEspera: widget.emEspera),
                const SizedBox(height: 12),
              ],

              // Show order details only if focusOrder is available
              if (focusOrder != null) ...[
                // Status + ETA row
                Row(
                  children: [
                    _StatusBadge(status: focusOrder.status),
                    const Spacer(),
                    if (eta != null) ...[
                      Icon(Icons.access_time_rounded,
                          size: 16, color: Colors.grey.shade600),
                      const SizedBox(width: 4),
                      Text(
                        eta,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),

                // Favor (08/10): o cartão dos passos substitui "recolha →
                // entrega" — nome do sítio, morada, distância e Navegar do
                // passo atual, a foto da receita e o botão da folha.
                if (focusOrder.serviceType == OrderServiceType.errand)
                  FavorPassosCard(
                    order: focusOrder,
                    posicaoEstafeta: widget.driverPosition,
                  )
                else if (viagem?.paragemAtual != null)
                  ParagemAtualCartao(
                    paragem: viagem!.paragemAtual!,
                    pedidosLocais: {for (final o in widget.orders) o.id: o},
                    conferidos: widget.conferidos,
                    onConferir: widget.onConferir,
                    selecionadoId: focusOrder.id,
                    onSelecionar: widget.onEscolherPedido,
                  )
                else if (_isMultiStop)
                  _StopList(
                    stops: widget.allStops,
                    orders: widget.orders,
                    driverPosition: widget.driverPosition,
                  )
                else
                  SingleOrderAddresses(order: focusOrder),

                // Mover talão 04/12/2026 (Fuku Sushi): na viagem com 2+
                // compras, "Este talão é do outro pedido" (como a Glovo).
                if (viagem != null &&
                    focusOrder.serviceType != OrderServiceType.errand)
                  TalaoTrocadoBotao(
                    viagem: viagem,
                    onMovido: (_) => unawaited(ViagemService.recarregar()),
                  ),
                // O talão saiu para outro pedido: falta o talão certo deste.
                for (final o in widget.orders.where(TalaoMoverService.faltaTalao))
                  FaltaTalaoAviso(
                    key: ValueKey('falta_talao_${o.id}'),
                    rotulo: viagem?.pedido(o.id)?.rotulo ??
                        ViagemPedido.primeiroNome(o.customerName ?? ''),
                    onTirar: () => _tirarTalaoCerto(o),
                  ),

                // C7 (29/10/2026): Favor com compra — o que o cliente escolheu
                // para quando faltar algo. Sem escolha não desenha nada.
                if (focusOrder.serviceType == OrderServiceType.errand)
                  SubstituicaoLinhaEstafeta(
                      preferencia: focusOrder.substitutionPreference),

                // M10 09/11/2026: Favor com compra — o NIF para a fatura à vista
                // enquanto vai à loja e compra, até fechar o talão (o servidor
                // decide se aparece; a caixa de resposta está na folha do Favor).
                if (focusOrder.serviceType == OrderServiceType.errand &&
                    focusOrder.errandHasPurchase &&
                    !focusOrder.isPurchaseFinalized) ...[
                  const SizedBox(height: 8),
                  DriverInvoiceNifCard(
                    key: ValueKey('nif_favor_${focusOrder.id}'),
                    orderId: focusOrder.id,
                  ),
                ],

                // M10 09/11/2026 (pendências A): compra em loja NÃO-parceira —
                // o mesmo NIF à vista até fechar o talão (sem caixa aqui).
                NifCompraCartaoPrincipal(
                  key: ValueKey('nif_compra_${focusOrder.id}'),
                  order: focusOrder,
                ),

                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 14),

                // Stats row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    // 15/12/2026 (estafeta-sem-total, decisão do Danilo): o
                    // estafeta não vê quanto o cliente pagou (padrão Uber
                    // Eats/Glovo). Ficam Receber (só dinheiro), Ganhos,
                    // Distância e Tokens. Volta só com o interruptor
                    // `estafeta_ve_total_cliente` do painel.
                    if (estafetaVeTotalCliente())
                      _InfoItem(
                        icon: Icons.receipt_long_outlined,
                        label: 'Pedido',
                        value:
                            eur(focusOrder.finalTotal ?? focusOrder.total),
                      ),
                    // Favor: só no passo da entrega e sem o dinheiro de casa
                    // (as mesmas regras da faixa laranja, abaixo).
                    if (focusOrder.paymentMethod == PaymentMethod.cash &&
                        (focusOrder.serviceType != OrderServiceType.errand ||
                            (passoAtual(focusOrder) == 2 &&
                                !favorComDinheiroDeCasa(focusOrder))))
                      _InfoItem(
                        icon: Icons.payments_outlined,
                        label: 'Receber',
                        value:
                            eur(focusOrder.totalToCollectCash),
                        valueColor: Colors.orange.shade900,
                      ),
                    _InfoItem(
                      icon: Icons.payments_outlined,
                      label: 'Ganhos',
                      value:
                          '+${eur(focusOrder.driverEarnings)}',
                      valueColor: Colors.green.shade700,
                    ),
                    _InfoItem(
                      icon: Icons.route_outlined,
                      label: 'Distância',
                      value: '${focusOrder.distanceKm.toStringAsFixed(1)} km',
                    ),
                    _InfoItem(
                      icon: Icons.monetization_on_outlined,
                      label: 'Tokens',
                      // F3 (2026-08-16, 1º dia real): a promessa dizia +52
                      // (earnings×10 — fórmula que NÃO existe no servidor) e o
                      // trigger creditou +40. A promessa passa a ser a MESMA
                      // regra que o fn_award_tokens_on_delivery paga:
                      // 50 parceiro / 40 não-parceiro.
                      value: '+${focusOrder.isPartnerStore ? 50 : 40}',
                      valueColor: Colors.amber.shade700,
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                // Banner NOVO — só fluxo "parceiro chama estafeta". Antes de
                // recolher, estafeta tem de PAGAR o valor total ao parceiro em
                // dinheiro (cliente paga depois o mesmo ao estafeta → empate).
                if (focusOrder.isPartnerSelfDispatch &&
                    focusOrder.paymentMethod == PaymentMethod.cash &&
                    (focusOrder.status == OrderStatus.callingDriver ||
                        focusOrder.status == OrderStatus.driverAccepted)) ...[
                  _PartnerSelfDispatchPickupBanner(order: focusOrder),
                  const SizedBox(height: 16),
                ],

                // BUG 9 (2026-05-15) — banner "RECEBER €X" para pedidos cash
                // a partir de pickedUp (estafeta já recolheu, está a caminho).
                // Texto diferenciado parceiro/não-parceiro/self-dispatch.
                // Favor: só no passo da entrega — antes do talão o valor é uma
                // estimativa, e a faixa a dizê-lo enganava (pedido 74dd4ecc).
                if (focusOrder.paymentMethod == PaymentMethod.cash &&
                    (focusOrder.status == OrderStatus.pickedUp ||
                        focusOrder.status == OrderStatus.onTheWay) &&
                    (focusOrder.serviceType != OrderServiceType.errand ||
                        (passoAtual(focusOrder) == 2 &&
                            // Com o dinheiro levantado em casa o estafeta
                            // devolve o troco — a conta está no cartão.
                            !favorComDinheiroDeCasa(focusOrder)))) ...[
                  CashCollectBanner(order: focusOrder),
                  const SizedBox(height: 16),
                ],
                // 2026-09-22: a loja parceira acrescentou/tirou produtos.
                DriverOrderEditNotice(order: focusOrder),

                // "Ver compras" button — pickup phase only, if order has items
                if (focusOrder.items.isNotEmpty &&
                    (focusOrder.status == OrderStatus.driverAccepted ||
                        focusOrder.status == OrderStatus.pickedUp)) ...[
                  if (compraNaViagem &&
                      !focusOrder.isPurchaseFinalized &&
                      viagem?.pedido(focusOrder.id) != null) ...[
                    // Viagem 03/12: um pedido de cada vez na caixa, cada um
                    // com o seu talão ("Agora pagar o A").
                    SizedBox(
                      width: double.infinity,
                      child: Semantics(
                        identifier: 'btn_comprar_pedido',
                        child: ElevatedButton.icon(
                          onPressed: () =>
                              _showShoppingListSheet(context, focusOrder),
                          icon: const Icon(Icons.shopping_basket_outlined),
                          label: Text(
                              'Agora pagar o ${viagem!.pedido(focusOrder.id)!.rotulo}'),
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          _showShoppingListSheet(context, focusOrder),
                      icon: Icon(Icons.receipt_long,
                          size: 18, color: Colors.green.shade700),
                      label: Text(
                        'Ver compras (${focusOrder.items.length} ${focusOrder.items.length == 1 ? 'item' : 'itens'})',
                        style: TextStyle(color: Colors.green.shade700),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: Colors.green.shade400),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Action buttons — one per pending order.
                // Single-pending layout = Navegar + Expanded(action) inline
                // (identical to pre-2026-05-16 behaviour). Multi-pending
                // layout = Navegar full-width on top, one labelled button per
                // pending order below. Empty list = Navegar only.
                if (widget.acaoBloqueada != null) ...[
                  // Viagem 03/12: recolha de 2–3 pedidos — só com os vistos todos.
                  SizedBox(
                    width: double.infinity,
                    child: Semantics(
                      identifier: 'btn_recolher_bloqueado',
                      child: ElevatedButton(
                        onPressed: null,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(widget.acaoBloqueada!),
                      ),
                    ),
                  ),
                ] else if (widget.pendingActions.length <= 1) ...[
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: nextStop == null
                            ? null
                            : () => NavigationService.openNavigationOptions(
                                  context,
                                  nextStop.location,
                                ),
                        icon:
                            const Icon(Icons.navigation_outlined, size: 18),
                        label: const Text('Navegar'),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                        ),
                      ),
                      if (widget.pendingActions.isNotEmpty) ...[
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildActionButton(
                            entry: widget.pendingActions.first,
                            showVendor: false,
                          ),
                        ),
                      ],
                    ],
                  ),
                ] else ...[
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: nextStop == null
                          ? null
                          : () => NavigationService.openNavigationOptions(
                                context,
                                nextStop.location,
                              ),
                      icon: const Icon(Icons.navigation_outlined, size: 18),
                      label: const Text('Navegar'),
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  for (final entry in widget.pendingActions) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child:
                          _buildActionButton(entry: entry, showVendor: true),
                    ),
                  ],
                ],
              ] else ...[
                // No order accepted — show empty map message
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Text(
                      'Aceite um pedido para visualizar detalhes.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ],

              // If focusOrder is available: show finalize/chat sections
              if (focusOrder != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Pedido #${focusOrder.id.length >= 6 ? focusOrder.id.substring(0, 6).toUpperCase() : focusOrder.id.toUpperCase()}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
                // BUG-STACKING-FINALIZED (2026-05-16): with 2+ stacked orders
                // the previous `!_isMultiStop` guard hid the FinalizedBanner
                // for non-partner orders entirely — driver lost confirmation
                // that the purchase reconcile had succeeded. Iterate every
                // active non-partner shopping/restaurant order and render
                // its own banner.
                // Viagem 03/12: na viagem, só o do pedido da paragem atual.
                for (final o in widget.orders.where((x) =>
                    (viagem == null || x.id == focusOrder.id) &&
                    !x.isPartnerStore &&
                    (x.serviceType == OrderServiceType.storeShopping ||
                        x.serviceType == OrderServiceType.restaurant) &&
                    (x.status == OrderStatus.driverAccepted ||
                        x.status == OrderStatus.pickedUp ||
                        x.status == OrderStatus.onTheWay) &&
                    x.isPurchaseFinalized &&
                    x.finalTotal != null)) ...[
                  const SizedBox(height: 12),
                  _FinalizedBanner(order: o),
                ],

                // Chat + Call buttons — visible whenever there's a focusOrder.
                // BUG-STACKING-CHAT (2026-05-16): previously gated by
                // `!_isMultiStop` which silently dropped contact buttons as
                // soon as the driver had 2+ stacked orders. Now tied to
                // focusOrder (the order with the next pending action).
                const SizedBox(height: 12),
                // 06/12/2026 (Danilo): até recolher, o estafeta tem de poder
                // ligar à loja (não encontra a loja, pedido atrasado…).
                // Só lojas parceiras (o widget confirma; não-parceira = nada).
                if (LojaContactoEstafeta.mostrarPara(focusOrder))
                  LojaContactoEstafeta(
                    key: ValueKey('loja_contacto_${focusOrder.id}'),
                    order: focusOrder,
                  ),
                // 25/10/2026 (Danilo): nome do cliente em destaque em todas as
                // fases do pedido, para o estafeta o chamar pelo nome.
                ClienteNomeDestaque(
                  nome: focusOrder.customerName,
                  telefone: focusOrder.clientPhone,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      // Parte C: seletor de destinatário — pedido parceiro
                      // abre escolha Cliente/Restaurante; não-parceiro vai
                      // direto ao cliente (a loja não tem interlocutor).
                      child: OutlinedButton.icon(
                        onPressed: () => openDriverChat(context, focusOrder),
                        icon: const Icon(Icons.chat_bubble_outline),
                        // BUG-UI (2026-05-20) — label curto + ellipsis evita
                        // overflow em ecrãs pequenos (esp. multi-stop com
                        // Row partilhada com botão "Ligar").
                        // 16/12/2026: sem Flexible aqui — o OutlinedButton.icon
                        // já põe o label dentro de um Flexible; dois seguidos
                        // dão "Competing ParentDataWidgets" no teste do iPhone.
                        label: const Text(
                          'Chat',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          softWrap: false,
                        ),
                      ),
                    ),
                    // FASE 5: tel: link directo. Twilio masking
                    // post-launch (anotado em todos-pos-launch.md).
                    if (focusOrder.clientPhone != null &&
                        focusOrder.clientPhone!.trim().isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final tel = focusOrder.clientPhone!.trim();
                            final uri = Uri.parse('tel:$tel');
                            try {
                              await launchUrl(uri);
                            } catch (e) {
                              debugPrint('[driver_map] ligar: $e');
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text(
                                        'Não foi possível ligar. Tenta de novo.')),
                              );
                            }
                          },
                          icon: const Icon(Icons.phone_outlined),
                          label: const Text('Ligar'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.green.shade700,
                            side: BorderSide(color: Colors.green.shade300),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                // [ronda 04/10 · #6] Reportar problema (motivos fixos).
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _reportarProblema(focusOrder),
                    icon: const Icon(Icons.report_problem_outlined, size: 18),
                    label: const Text('Reportar problema'),
                    style: TextButton.styleFrom(
                        foregroundColor: Colors.grey.shade700),
                  ),
                ),
                // [ronda 04/10 · #7] "Deixar à porta" visível no pedido.
                FutureBuilder<Map<String, dynamic>?>(
                  future: ProvaDeEntrega.info(focusOrder.id),
                  builder: (ctx, snap) {
                    if (snap.data?['deixar_a_porta'] != true) {
                      return const SizedBox.shrink();
                    }
                    return Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 4),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: AppColors.primary.withValues(alpha: 0.3)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.door_front_door_outlined,
                              color: AppColors.primary),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Deixar à porta — tira uma foto ao entregar.',
                              style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.primary),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],

              // Missão maiores-18 (07/10): o detalhe do pedido avisa que vai
              // ser pedido documento ao cliente.
              if (focusOrder != null &&
                  focusOrder.hasAgeRestricted &&
                  focusOrder.status != OrderStatus.delivered &&
                  focusOrder.status != OrderStatus.cancelled) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.amber.shade300),
                  ),
                  child: Row(children: [
                const Maior18Badge(),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Pede documento de identificação na entrega.'.tr,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ]),
                ),
              ],

              // FAVOR-ESTAFETA (27/09): o texto do favor e o botão da folha
              // vivem agora no FavorPassosCard (topo do painel, 08/10).

              // Customer notes — tied to focusOrder (the order with the next
              // pending action). BUG-STACKING-NOTES (2026-05-16): removed
              // `!_isMultiStop` guard that previously hid the customer note
              // entirely once the driver had 2+ stacked orders.
              if (focusOrder != null &&
                  focusOrder.customerNotes != null &&
                  focusOrder.customerNotes!.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.notes_rounded,
                          size: 16, color: Colors.grey.shade500),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          focusOrder.customerNotes!,
                          style: TextStyle(
                              fontSize: 13, color: Colors.grey.shade700),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Apartment delivery banner — tied to focusOrder.
              // BUG-STACKING-APT (2026-05-16): removed `!_isMultiStop` guard.
              if (focusOrder != null &&
                  focusOrder.apartmentDelivery) ...[
                const SizedBox(height: 12),
                const _ApartmentDeliveryBanner(),
              ],

              // Pedido agendado (30/10/2026): a hora marcada em destaque.
              if (focusOrder != null && focusOrder.scheduledFor != null) ...[
                const SizedBox(height: 12),
                EntregaMarcadaEstafeta(order: focusOrder),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Stop list (multi-order) ──────────────────────────────────────────────────

class _StopList extends StatelessWidget {
  const _StopList({
    required this.stops,
    required this.orders,
    required this.driverPosition,
  });

  final List<RouteStop> stops;
  final List<OrderModel> orders;
  final ll.LatLng? driverPosition;

  OrderModel? _orderFor(RouteStop stop) {
    for (final o in orders) {
      if (o.id == stop.orderId) return o;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < stops.length; i++) ...[
          _StopRow(
            stop: stops[i],
            index: i,
            order: _orderFor(stops[i]),
            driverPosition: driverPosition,
          ),
          if (i < stops.length - 1)
            Padding(
              padding: const EdgeInsets.only(left: 15),
              child: Container(
                height: 14,
                width: 2,
                color: Colors.grey.shade300,
              ),
            ),
        ],
      ],
    );
  }
}

class _StopRow extends StatelessWidget {
  const _StopRow({
    required this.stop,
    required this.index,
    this.order,
    this.driverPosition,
  });

  final RouteStop stop;
  final int index;
  final OrderModel? order;
  final ll.LatLng? driverPosition;

  String? _buildVendorLine() {
    if (!stop.isPickup) return null;
    final vendorName = order?.vendorName;
    if (vendorName == null || vendorName.isEmpty) return null;
    final pickupLoc = order?.pickupLocation;
    if (driverPosition != null && pickupLoc != null) {
      final km = const ll.Distance().as(
        ll.LengthUnit.Kilometer,
        driverPosition!,
        pickupLoc,
      );
      return '$vendorName · ${km.toStringAsFixed(1)} km';
    }
    return vendorName;
  }

  @override
  Widget build(BuildContext context) {
    final isPickup = stop.isPickup;
    final color = isPickup ? Colors.orange.shade600 : const Color(0xFF1C6EF2);
    final icon = isPickup ? Icons.circle : Icons.location_on_rounded;
    final iconSize = isPickup ? 11.0 : 18.0;
    final typeLabel = isPickup ? 'Recolha' : 'Entrega';
    final vendorLine = _buildVendorLine();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Step pill
        Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            '${index + 1}',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
        const SizedBox(width: 8),
        // Type icon
        SizedBox(
          width: 20,
          child: Icon(icon, size: iconSize, color: color),
        ),
        const SizedBox(width: 8),
        // Address
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                typeLabel,
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.grey.shade500,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (vendorLine != null)
                Text(
                  vendorLine,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              AddressText(
                rawAddress: stop.label,
                coords: stop.location,
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─── NIF da fatura no cartão principal (compras NÃO-parceiras) ────────────────

/// M10 09/11/2026 (pendências, bloco A): compra em loja NÃO-parceira
/// (restaurante ou mercado — McDonald's, Burger King, KFC, Continente…) — o
/// NIF para a fatura à vista no cartão principal do mapa, como no Favor, para
/// não passar na caixa. Desde que o estafeta aceita até fechar o talão (o
/// "Recolher pedido" só aparece depois do talão). Só o NIF: a caixa "Dei este
/// NIF na caixa" continua na folha do talão. Se aparece decide-o o servidor
/// (`driver_order_invoice_nif`): desde 10/11/2026 só quando o CLIENTE pediu
/// fatura com NIF (sem NIF do cliente = consumidor final; o NIF da Bora nunca
/// vai na caixa). Público só para o teste de widget.
@visibleForTesting
class NifCompraCartaoPrincipal extends StatelessWidget {
  const NifCompraCartaoPrincipal({super.key, required this.order, this.rpc});

  final OrderModel order;

  /// Só para testes: em vez do Supabase.
  final NifRpc? rpc;

  /// Loja não-parceira, compras ou restaurante, já aceite e ainda sem talão.
  static bool aplica(OrderModel o) =>
      !o.isPartnerStore &&
      (o.serviceType == OrderServiceType.storeShopping ||
          o.serviceType == OrderServiceType.restaurant) &&
      o.status == OrderStatus.driverAccepted &&
      !o.isPurchaseFinalized;

  @override
  Widget build(BuildContext context) {
    if (!aplica(order)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DriverInvoiceNifCard(orderId: order.id, rpc: rpc),
    );
  }
}

// ─── Single-order address rows ────────────────────────────────────────────────

/// 28/10/2026 (Bloco B): como o [_StopRow] e como na Glovo/Uber Eats —
/// "Recolha" + nome da loja a negrito + morada; "Entrega" + nome do cliente +
/// morada. Antes só mostrava as moradas. Público só para o teste de widget.
@visibleForTesting
class SingleOrderAddresses extends StatelessWidget {
  const SingleOrderAddresses({super.key, required this.order});

  final OrderModel order;

  @override
  Widget build(BuildContext context) {
    final loja = order.vendorName?.trim() ?? '';
    final cliente = ClienteNomeDestaque.limpo(order.customerName);
    final etiqueta = TextStyle(
      fontSize: 11,
      color: Colors.grey.shade500,
      fontWeight: FontWeight.w500,
    );
    const nome = TextStyle(fontSize: 14, fontWeight: FontWeight.w700);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _AddressRow(
          icon: Icons.circle,
          iconColor: Colors.orange.shade600,
          iconSize: 11,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Recolha', style: etiqueta),
              if (loja.isNotEmpty)
                Text(
                  loja,
                  style: nome,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              AddressText(
                rawAddress: order.pickupAddress,
                coords: order.pickupLocation,
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 5),
          child: Container(height: 18, width: 2, color: Colors.grey.shade300),
        ),
        _AddressRow(
          icon: Icons.location_on_rounded,
          iconColor: const Color(0xFF1C6EF2),
          iconSize: 18,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Entrega', style: etiqueta),
              if (cliente != null)
                Text(
                  cliente,
                  style: nome,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              AddressText(
                rawAddress: order.dropoffAddress,
                coords: order.destination,
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─── Supporting widgets ───────────────────────────────────────────────────────

class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      elevation: 4,
      shadowColor: const Color(0x33000000),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, size: 22),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final OrderStatus status;

  Color get _color {
    switch (status) {
      case OrderStatus.created:
      case OrderStatus.preparing:
        return Colors.orange;
      case OrderStatus.readyForPickup:
        // Defensivo — driver não deve receber pedido takeaway; mantém cinza
        // para que a UI não rebente se o realtime entregar uma ordem deste
        // tipo por engano.
        return Colors.grey;
      case OrderStatus.callingDriver:
      case OrderStatus.driverAccepted:
        return const Color(0xFF1C6EF2);
      case OrderStatus.pickedUp:
      case OrderStatus.onTheWay:
        return Colors.green;
      case OrderStatus.delivered:
        return Colors.green;
      case OrderStatus.rejected:
      case OrderStatus.cancelled:
        return Colors.red;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: _color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: _color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            status.label,
            style: TextStyle(
              color: _color,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

class _AddressRow extends StatelessWidget {
  const _AddressRow({
    required this.icon,
    required this.iconColor,
    required this.iconSize,
    this.label,
    this.child,
  }) : assert(label != null || child != null,
            '_AddressRow requires either label or child');

  final IconData icon;
  final Color iconColor;
  final double iconSize;
  final String? label;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 22,
          child: Icon(icon, size: iconSize, color: iconColor),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: child ??
              Text(
                label!,
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
        ),
      ],
    );
  }
}

class _InfoItem extends StatelessWidget {
  const _InfoItem({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: Colors.grey.shade500),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 14,
            color: valueColor,
          ),
        ),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
        ),
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.color,
    this.bold = false,
  });

  final String label;
  final double value;
  final Color? color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 13,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
      color: color,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      // 04/12/2026: o rótulo quebra linha em ecrã pequeno / letra grande
      // (antes transbordava por baixo do valor).
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 8),
          Text(eur(value), style: style),
        ],
      ),
    );
  }
}

/// Banner shown after the driver has confirmed the real purchase value.
class _FinalizedBanner extends StatelessWidget {
  const _FinalizedBanner({required this.order});

  final OrderModel order;

  @override
  Widget build(BuildContext context) {
    // 15/12/2026 (estafeta-sem-total): o valor é o que o ESTAFETA pagou na
    // loja (talão, final_purchase_value), nunca o total do cliente
    // (final_total = compra + taxas). Com o interruptor ligado, o de antes.
    final valor = estafetaVeTotalCliente()
        ? order.finalTotal
        : order.finalPurchaseValue;
    final isCash = order.paymentMethod == PaymentMethod.cash;

    if (isCash) {
      // 2026-05-16: banner cash legacy (BUG 32) removido — _CashCollectBanner
      // já cobre esta responsabilidade (parceiro + não-parceiro). Evita duplo
      // "RECEBER €X EM DINHEIRO" no widget tree.
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.green.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.green.shade200),
      ),
      child: Row(
        children: [
          Icon(Icons.check_circle_outline,
              color: Colors.green.shade700, size: 18),
          const SizedBox(width: 8),
          Text(
            valor == null
                ? 'Compra finalizada'.tr
                : 'Compra finalizada: {0}'.trArgs([eur(valor)]),
            key: const Key('estafeta_compra_finalizada'),
            style: TextStyle(
              color: Colors.green.shade700,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

/// BUG 9 (2026-05-15) — banner persistente "RECEBER €X" durante a entrega
/// para qualquer pedido cash. Distinto de _FinalizedBanner (storeShopping V2).
/// pagar-na-loja (10/11/2026): um texto só — "COBRA X € AO CLIENTE" — o mesmo
/// número da faixa do topo do mapa. O antigo texto do parceiro confundia o
/// estafeta: a loja já ficou paga na recolha, não há nada a entregar depois.
/// Instanciado a partir de pickedUp (estafeta já recolheu o pedido).
/// 28/10/2026 (C3): com saldo/tokens leva a "conta curta" por baixo. Público
/// só para o teste de widget.
@visibleForTesting
class CashCollectBanner extends StatelessWidget {
  const CashCollectBanner({super.key, required this.order});

  final OrderModel order;

  @override
  Widget build(BuildContext context) {
    if (order.paymentMethod != PaymentMethod.cash) {
      return const SizedBox.shrink();
    }
    final amount = order.totalToCollectCash;
    final hasDebt = order.hasCashDebt;
    final debtEur = order.debtCollectedCents / 100.0;
    // Parceira, não parceira ou "parceiro chama estafeta": o estafeta cobra ao
    // cliente o total que o servidor diz (totalToCollectCash).
    final String mainText = 'COBRA {0} AO CLIENTE'.trArgs([eur(amount)]);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: AppColors.accent,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          const Text('💵', style: TextStyle(fontSize: 28)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  mainText,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                    letterSpacing: 0.3,
                  ),
                ),
                if (hasDebt) ...[
                  const SizedBox(height: 4),
                  Text(
                    'inclui +${eur(debtEur)} de dívida anterior',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
                // 28/10/2026 (C3): parte já paga com saldo/tokens.
                ContaCurtaDinheiroTexto(
                    order: order, cor: Colors.white, tamanho: 13),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Banner mostrado ao estafeta antes da recolha em pedidos do fluxo
/// "parceiro chama estafeta por conta própria" (ver business_rules.md §2.4.1).
/// O cliente comprou direto com o parceiro; o estafeta paga o valor total ao
/// parceiro na recolha e cobra esse MESMO valor ao cliente na entrega →
/// empate financeiro do estafeta. A Bora paga apenas a corrida (€3,80 + km)
/// no acerto semanal.
class _PartnerSelfDispatchPickupBanner extends StatelessWidget {
  const _PartnerSelfDispatchPickupBanner({required this.order});

  final OrderModel order;

  @override
  Widget build(BuildContext context) {
    final amount = order.totalToCollectCash;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          const Text('🏪', style: TextStyle(fontSize: 28)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'PAGAR ${eur(amount)} AO ESTABELECIMENTO',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'O cliente paga-te depois o mesmo valor em dinheiro. '
                  'Ficas empatado — a Bora paga a tua corrida no fecho semanal.',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ApartmentDeliveryBanner extends StatelessWidget {
  const _ApartmentDeliveryBanner();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final iconColor = Colors.orange.shade600;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.shade200),
      ),
      child: Row(
        children: [
          Icon(Icons.apartment, color: iconColor),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Entrega em apartamento — bónus +1 € para o estafeta',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: Colors.orange.shade800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// rolagem-lista-compras-2026-11-15: a folha da lista de compras abre já na
/// altura máxima (92 % do que sobra entre a barra de cima e o teclado), para a
/// lista ter espaço e a barra do botão ficar sempre dentro do ecrã.
double alturaFolhaListaCompras(MediaQueryData mq) {
  final livre = mq.size.height - mq.viewInsets.bottom - mq.padding.top;
  return (livre * 0.92).clamp(240.0, double.infinity);
}

/// Compra guardada (14/11/2026): a folha da lista de compras, só para o teste
/// de widget "marcar → fechar a app → reabrir → tudo igual".
@visibleForTesting
Widget listaDeComprasParaTeste(OrderModel order) => _ShoppingListSheetContent(
      order: order,
      initialItems: copyOrderItemsForDriverSheet(order.items),
    );

// ────────────────────────────────────────────────────────────────────────────
// Shopping-list bottom-sheet — proper StatefulWidget so that state (bought /
// unavailable marks, added products) survives across rebuilds triggered by
// keyboard show/hide or dialog open/close.
// ────────────────────────────────────────────────────────────────────────────
class _ShoppingListSheetContent extends StatefulWidget {
  final OrderModel order;
  final List<CartItem> initialItems;

  /// Explicação mostrada no topo da lista (ex.: "Falta um produto").
  final String? aviso;

  const _ShoppingListSheetContent({
    required this.order,
    required this.initialItems,
    this.aviso,
  });

  @override
  State<_ShoppingListSheetContent> createState() =>
      _ShoppingListSheetContentState();
}

class _ShoppingListSheetContentState extends State<_ShoppingListSheetContent> {
  late final List<CartItem> _items;
  late int _bagCount;

  /// [ronda 04/10 · #5] Trava de toque duplo do "Confirmar compra" + spinner
  /// durante o envio e o fecho do talão.
  bool _aConfirmar = false;

  /// [ronda 04/10 · #5] Talão já fotografado (e, se chegou a subir, o caminho
  /// no servidor). Se o fecho falhar, a próxima tentativa usa ESTA foto em vez
  /// de obrigar o estafeta a fotografar outra vez o talão.
  /// M1 08/11/2026: a foto vive na fila do telemóvel (TalaoPendenteService),
  /// guardada ANTES de subir e com o mesmo fotoId em todas as tentativas.
  TalaoPendente? _talaoPendente;

  /// M1 08/11/2026: "Talão guardado no servidor ✓" só depois de o servidor
  /// confirmar o ficheiro.
  bool _talaoNoServidor = false;

  /// 28/10/2026: o aviso que trava a compra aparece DENTRO desta folha, por
  /// cima do "Confirmar compra" (por SnackBar ficava escondido atrás dela).
  String? _erroConfirmar;

  /// 28/10/2026: ligação lenta não pode deixar o botão a rodar para sempre.
  static const Duration _limiteEnvioFoto = Duration(seconds: 30);
  static const Duration _limiteFechoTalao = Duration(seconds: 20);
  static const String _avisoLigacaoLenta =
      'A ligação está lenta. A foto ficou guardada: toca em '
      '"Confirmar compra" para tentar de novo.';

  /// B3 (2026-06-11): fotos do catálogo por productId — o estafeta precisa de
  /// VER o produto para comprar o certo. URLs já existentes em products
  /// (zero storage extra); 1 query ao abrir o sheet, best-effort.
  final Map<String, String> _photoUrls = <String, String>{};

  /// 14/12/2026 (estafeta-nao-se-engana): tamanho e outros tamanhos de cada
  /// produto, lidos UMA vez da RPC `estafeta_info_itens`. `null` = ainda não
  /// chegou ou falhou: a linha usa a regra em Dart ([tamanhoDoNome]).
  Map<String, InfoItemEstafeta>? _infoItens;

  /// 14/12/2026 (B2): ordem dos grupos de opções do catálogo por produto
  /// (`product_option_groups.sort_order`), para seguir a ordem do quiosque.
  final Map<String, Map<String, int>> _ordemGrupos =
      <String, Map<String, int>>{};

  /// 14/12/2026 (B5): interruptor `estafeta_codigo_barras_ativo`.
  bool _codigoBarrasAtivo = false;

  /// 14/12/2026 (B3): foto do talão cujo aviso de tamanho já foi respondido
  /// com "Fica assim" (não volta a perguntar na mesma foto).
  String? _tamanhoRespondidoPara;

  /// 31/10/2026 (peso variável): productIds ao quilo (products.variable_weight)
  /// e os ajustes já gravados no servidor (repõe o estado ao reabrir a lista).
  final Set<String> _pesoVariavel = <String>{};
  final Map<String, AjustePesoEstafeta> _ajustesPeso =
      <String, AjustePesoEstafeta>{};

  /// 04/12/2026 (compra-estafeta-legivel, Bloco B): preço de balcão da linha
  /// do prémio do check-in (produto_id → cêntimos), lido pela RPC só de
  /// leitura `estafeta_premios_do_pedido`. No pedido o prémio vale 0 €.
  final Map<String, int> _premiosCusto = <String, int>{};

  /// Compra guardada (14/11/2026, pedido b2b746d7): o valor e a foto do talão
  /// também entram no rascunho do servidor.
  int? _totalTalaoCents;
  String? _fotoTalaoPath;

  /// Toques dados antes de o rascunho do servidor chegar: esse rascunho já não
  /// pode passar por cima deles.
  int _toquesDesdeQueAbriu = 0;

  /// Saco para viagem (20/11/2026, McDonald's/BK/KFC): o estafeta tem de
  /// carregar em "Comprei o saco" antes de confirmar a compra. A marca fica no
  /// telemóvel e no servidor (`estafeta_saco_viagem`).
  bool _sacoComprado = false;
  bool _sacoNoServidor = false;
  bool _sacoAGravar = false;
  int _sacoToques = 0;

  bool get _precisaSaco => precisaSacoViagem(widget.order);

  bool get _guardaProgresso => !_isPartnerStore;

  bool get _isRestaurant =>
      widget.order.serviceType == OrderServiceType.restaurant;

  bool get _isPartnerStore => widget.order.isPartnerStore;

  double get _bagFee {
    if (_isRestaurant) {
      // BUG 4: partner restaurant absorbs the bag (0€), non-partner pays
      // the fixed €0.30 already collected at checkout.
      return _isPartnerStore ? 0 : BRBags.RESTAURANT_BAG_FEE;
    }
    return _bagCount * BRBags.MARKET_BAG_FEE;
  }

  @override
  void initState() {
    super.initState();
    _items = List.of(widget.initialItems);
    _bagCount = widget.order.bagCount > 0
        ? widget.order.bagCount
        : (_isRestaurant ? 1 : 1);
    if (_guardaProgresso) {
      CompraRascunhoService.marcarCompraAberta(widget.order.id);
      // 1.º desenho já com o que está em memória; depois telemóvel/servidor.
      final emMemoria = CompraRascunhoService.emMemoria(widget.order.id);
      if (emMemoria != null) _reporRascunho(emMemoria);
      unawaited(_carregarRascunho());
    }
    _loadProductPhotos();
    unawaited(_loadInfoItens());
    unawaited(_loadOrdemGrupos());
    if (!_isPartnerStore) {
      unawaited(CodigoBarrasService.ativo().then((v) {
        if (mounted && v) setState(() => _codigoBarrasAtivo = true);
      }));
    }
    if (!_isPartnerStore) _loadAjustesPeso();
    if (_precisaSaco) unawaited(_carregarSaco());
    if (_items.any(_ehPremio)) unawaited(_loadPremiosCusto());
  }

  bool _ehPremio(CartItem i) =>
      ehLinhaPremioCheckin(i.name, productId: i.productId);

  Future<void> _loadPremiosCusto() async {
    final custos = await EstafetaPremiosService.custosDoPedido(widget.order.id);
    if (!mounted || custos.isEmpty) return;
    setState(() => _premiosCusto.addAll(custos));
  }

  /// Preço de balcão da linha do prémio em EUR (null enquanto não chegou).
  double? _custoPremio(CartItem i) {
    var c = _premiosCusto[i.productId];
    // Pedidos em que o id da linha não bate com o do vale: um só prémio na
    // lista e um só vale → é esse.
    if (c == null &&
        _premiosCusto.length == 1 &&
        _items.where(_ehPremio).length == 1) {
      c = _premiosCusto.values.first;
    }
    return c == null ? null : c / 100.0;
  }

  /// O que os prémios (não marcados "Não há") somam ao balcão, em EUR.
  double _premioNaCaixa(Iterable<CartItem> items) => items
      .where((i) => i.purchaseStatus != 'unavailable' && _ehPremio(i))
      .fold<double>(0, (s, i) => s + (_custoPremio(i) ?? 0));

  /// Repõe a marca do saco (telemóvel primeiro, depois o servidor) e diz ao
  /// servidor que este pedido pede saco — a partir daí ele recusa fechar a
  /// compra sem a marca.
  Future<void> _carregarSaco() async {
    final id = widget.order.id;
    final local = await SacoViagemService.lerLocal(id);
    if (!mounted || _sacoToques > 0) return;
    if (local != null) setState(() => _sacoComprado = local);
    // Ao abrir nunca se manda "desfazer" (false): só regista, ou repõe a marca
    // que ficou só no telemóvel (revisão 20/11: um false atrasado apagava um
    // "Comprei o saco" dado logo a seguir).
    final s = await SacoViagemService.enviar(id,
        comprado: local == true ? true : null);
    // Um toque dado entretanto manda: esta leitura já é velha. Sem a função
    // no servidor vale só a marca do telemóvel (já reposta acima).
    if (!mounted || s == null || !s.gravadoNoServidor || _sacoToques > 0) {
      return;
    }
    setState(() {
      _sacoComprado = s.marcado;
      _sacoNoServidor = true;
    });
    unawaited(SacoViagemService.gravarLocal(id, s.marcado));
  }

  /// Toque em "Comprei o saco" (ou desfazer): na hora no ecrã e no telemóvel,
  /// depois no servidor. Sem rede fica no telemóvel e volta a ir ao confirmar.
  Future<void> _marcarSaco(bool comprado) async {
    final id = widget.order.id;
    final toque = ++_sacoToques;
    HapticFeedback.mediumImpact();
    setState(() {
      _sacoComprado = comprado;
      _sacoNoServidor = false;
      _sacoAGravar = true;
    });
    await SacoViagemService.gravarLocal(id, comprado);
    final s = await SacoViagemService.enviar(id, comprado: comprado);
    if (!mounted || toque != _sacoToques) return; // houve outro toque
    setState(() {
      _sacoAGravar = false;
      _sacoNoServidor =
          s != null && s.gravadoNoServidor && s.marcado == comprado;
    });
  }

  /// A linha grande do topo: "SACO PARA VIAGEM — pede 1 saco ao balcão".
  Widget _cartaoSacoViagem() {
    const laranja = Color(0xFFF97316);
    const verde = Color(0xFF16A34A);
    final cor = _sacoComprado ? verde : laranja;
    return Container(
      key: const Key('saco_viagem_cartao'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _sacoComprado ? const Color(0xFFF0FDF4) : const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cor, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                _sacoComprado ? Icons.check_circle : Icons.shopping_bag,
                color: cor,
                size: 34,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _sacoComprado
                          ? 'SACO PARA VIAGEM COMPRADO'
                          : 'SACO PARA VIAGEM',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        color: cor,
                        letterSpacing: 0.3,
                      ),
                    ),
                    Text(
                      textoPedirSaco(widget.order.bagCount),
                      key: const Key('saco_viagem_texto'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _sacoComprado
                ? (_sacoNoServidor
                    ? 'Marcado ✓ — guardado no servidor.'
                    : (_sacoAGravar
                        ? 'Marcado ✓ — a guardar…'
                        : 'Marcado ✓ — guardado no telemóvel; vai para o servidor ao confirmar.'))
                : 'O cliente já pagou o saco. Pede-o ao balcão: entra no talão '
                    'e no teu reembolso.',
            style: TextStyle(fontSize: 13, color: Colors.grey.shade800),
          ),
          const SizedBox(height: 10),
          if (!_sacoComprado)
            SizedBox(
              height: 52,
              child: ElevatedButton.icon(
                key: const Key('saco_viagem_comprei'),
                onPressed: () => _marcarSaco(true),
                icon: const Icon(Icons.check, size: 24),
                label: const Text(
                  'Comprei o saco',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: verde,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('saco_viagem_desfazer'),
                onPressed: () => _marcarSaco(false),
                child: const Text('Desfazer (ainda não tenho o saco)'),
              ),
            ),
        ],
      ),
    );
  }

  /// Compra guardada (14/11/2026): repõe o que o estafeta já tinha marcado —
  /// a app mudou de pedido, fechou, rebentou ou reiniciou a meio.
  /// 1.º o telemóvel (instantâneo), depois o servidor (pode demorar): o do
  /// servidor só entra nas linhas em que o estafeta não tocou entretanto.
  Future<void> _carregarRascunho() async {
    final local = await CompraRascunhoService.carregarLocal(widget.order.id);
    if (!mounted) return;
    if (local != null && _toquesDesdeQueAbriu == 0) {
      setState(() => _reporRascunho(local));
    }
    final noEcra = _fotografia();
    final toques = _toquesDesdeQueAbriu;
    final servidor =
        await CompraRascunhoService.carregarServidor(widget.order.id);
    if (!mounted || servidor == null) return;
    setState(() => _fundirDoServidor(servidor, noEcra));
    // Houve toques entretanto: a mistura passa a ser a versão mais nova.
    if (_toquesDesdeQueAbriu != toques) _guardarProgresso();
  }

  RascunhoCompra _fotografia() => rascunhoDoEcra(
        orderId: widget.order.id,
        itens: _items,
        seq: 0,
        sacos: _isRestaurant ? null : _bagCount,
        totalTalaoCents: _totalTalaoCents,
        fotoPath: _fotoTalaoPath,
      );

  /// Junta o rascunho do servidor sem desfazer o que o estafeta tocou desde
  /// [antes] (o que estava no ecrã quando se foi perguntar ao servidor).
  void _fundirDoServidor(RascunhoCompra s, RascunhoCompra antes) {
    final agora = _fotografia();
    final canonicos =
        _items.where((i) => !ehExtraDoEstafeta(i)).toList(growable: false);
    final chaves = chavesDosItens(canonicos);
    for (var k = 0; k < canonicos.length; k++) {
      final ch = chaves[k];
      final tocou = antes.itens[ch]?.estado != agora.itens[ch]?.estado;
      final doServidor = s.itens[ch];
      if (!tocou && doServidor != null) {
        canonicos[k].purchaseStatus = doServidor.estado;
      }
    }
    final extrasTocados = jsonEncode(antes.extras.map((e) => e.toJson()).toList()) !=
        jsonEncode(agora.extras.map((e) => e.toJson()).toList());
    final meusExtras = _items.where(ehExtraDoEstafeta).toList();
    final idsMeus = meusExtras.map((e) => e.productId).toSet();
    final extrasServidor = aplicarRascunho(const [], s);
    _items
      ..clear()
      ..addAll(canonicos)
      ..addAll(extrasTocados ? meusExtras : const <CartItem>[])
      ..addAll(extrasTocados
          ? extrasServidor.where((e) => !idsMeus.contains(e.productId))
          : extrasServidor);
    if (antes.sacos == agora.sacos && s.sacos != null && !_isRestaurant) {
      _bagCount = s.sacos!;
    }
    _totalTalaoCents ??= s.totalTalaoCents;
    _fotoTalaoPath ??= s.fotoPath;
  }

  void _reporRascunho(RascunhoCompra r) {
    final canonicos =
        _items.where((i) => !ehExtraDoEstafeta(i)).toList(growable: false);
    final repostos = aplicarRascunho(canonicos, r);
    _items
      ..clear()
      ..addAll(repostos);
    if (r.sacos != null && !_isRestaurant) _bagCount = r.sacos!;
    _totalTalaoCents = r.totalTalaoCents ?? _totalTalaoCents;
    _fotoTalaoPath = r.fotoPath ?? _fotoTalaoPath;
  }

  /// Cada toque grava: no telemóvel na hora e no servidor (com fila).
  void _guardarProgresso() {
    if (!_guardaProgresso) return;
    _toquesDesdeQueAbriu++;
    unawaited(CompraRascunhoService.guardar(rascunhoDoEcra(
      orderId: widget.order.id,
      itens: _items,
      seq: CompraRascunhoService.proximoSeq(),
      sacos: _isRestaurant ? null : _bagCount,
      totalTalaoCents: _totalTalaoCents,
      fotoPath: _fotoTalaoPath,
    )));
  }

  Future<void> _loadAjustesPeso() async {
    final ajustes =
        await PesoVariavelEstafetaService.ajustesDoPedido(widget.order.id);
    if (!mounted || ajustes.isEmpty) return;
    setState(() => _ajustesPeso.addAll(ajustes));
  }

  bool _temPesoVariavel(CartItem i) =>
      !_isPartnerStore &&
      !_isExtraItem(i) &&
      !ehLinhaPremioCheckin(i.name, productId: i.productId) &&
      _pesoVariavel.contains(i.productId);

  /// Toque no preço de um produto ao quilo: o estafeta escreve o total da
  /// etiqueta da balança; o servidor valida (±30 %) e avisa o cliente.
  Future<void> _abrirPeso(CartItem item, int estimadoCaixaCents) async {
    final atual = _ajustesPeso[item.productId];
    final ajuste = await PesoVariavelSheet.abrir(
      context,
      nomeLinha: '${WeightPortions.displayName(item)} × ${item.quantity}',
      estimadoCaixaCents: atual?.estimadoCaixaCents ?? estimadoCaixaCents,
      valorAtualCents: atual?.realCaixaCents,
      enviar: (cents) => PesoVariavelEstafetaService.ajustar(
        orderId: widget.order.id,
        productId: item.productId,
        realCaixaCents: cents,
      ),
    );
    if (ajuste == null || !mounted) return;
    setState(() {
      _ajustesPeso[item.productId] = ajuste;
      item.purchaseStatus = 'bought';
    });
    _guardarProgresso();
  }

  Future<void> _loadProductPhotos() async {
    final ids = _items
        .map((i) => i.productId)
        .where((id) => id.isNotEmpty && !id.contains(' '))
        .toSet()
        .toList();
    if (ids.isEmpty) return;
    try {
      final rows = await Supabase.instance.client
          .from('products')
          .select('id, photo_url, variable_weight')
          .inFilter('id', ids);
      if (!mounted) return;
      setState(() {
        for (final r in rows as List) {
          final m = Map<String, dynamic>.from(r as Map);
          final url = (m['photo_url'] as String?) ?? '';
          if (url.isNotEmpty) _photoUrls[m['id'] as String] = url;
          if (m['variable_weight'] == true) _pesoVariavel.add(m['id'] as String);
        }
      });
    } catch (e) {
      // Best-effort: sem foto a lista continua funcional.
      debugPrint('[ShoppingList] _loadProductPhotos: $e');
    }
  }

  /// 14/12/2026: tamanho e outros tamanhos (RPC `estafeta_info_itens`).
  Future<void> _loadInfoItens() async {
    final info = await EstafetaInfoItensService.buscar(widget.order.id);
    if (!mounted || info == null) return;
    setState(() {
      _infoItens = info;
      for (final e in info.entries) {
        final foto = e.value.foto ?? '';
        if (foto.isNotEmpty) _photoUrls.putIfAbsent(e.key, () => foto);
      }
    });
  }

  /// 14/12/2026 (B2): a ordem dos grupos do catálogo, lida uma vez.
  Future<void> _loadOrdemGrupos() async {
    final ids = _items
        .where((i) => i.selectedOptions.isNotEmpty ||
            i.selectedOptionsPriced.isNotEmpty)
        .map((i) => i.productId)
        .where((id) => id.isNotEmpty && !id.contains(' '))
        .toSet()
        .toList();
    if (ids.isEmpty) return;
    try {
      final rows = await Supabase.instance.client
          .from('product_option_groups')
          .select('product_id, name, sort_order')
          .inFilter('product_id', ids);
      if (!mounted) return;
      setState(() {
        for (final r in rows as List) {
          final m = Map<String, dynamic>.from(r as Map);
          final pid = m['product_id'] as String? ?? '';
          final nome = m['name'] as String? ?? '';
          if (pid.isEmpty || nome.isEmpty) continue;
          (_ordemGrupos[pid] ??= <String, int>{})
              .putIfAbsent(nome, () => (m['sort_order'] as num?)?.toInt() ?? 0);
        }
      });
    } catch (e) {
      // Sem a ordem do catálogo fica a ordem do checkout.
      debugPrint('[ShoppingList] _loadOrdemGrupos: $e');
    }
  }

  /// O tamanho que a linha mostra (servidor ou regra em Dart).
  String? _tamanhoDe(CartItem item) =>
      tamanhoDaLinha(item, _infoItens?[item.productId]);

  /// 14/12/2026: "Comprado" num produto com tamanho pede confirmação de um
  /// toque ("Pegaste o de 225 ml?"). Produtos ao peso continuam com o lápis.
  Future<void> _marcarComprado(CartItem item) async {
    final tamanho = _tamanhoDe(item);
    if (tamanho != null &&
        !_temPesoVariavel(item) &&
        !_isExtraItem(item) &&
        !_ehPremio(item)) {
      final r = await ConfirmarTamanhoDialogo.perguntar(
        context,
        tamanho: tamanho,
        nome: item.name,
        mostrarLerCodigo: _codigoBarrasAtivo,
      );
      if (!mounted) return;
      if (r == RespostaTamanho.voltar) return;
      if (r == RespostaTamanho.lerCodigo) {
        final certo = await _lerCodigoBarras(item);
        if (!mounted || !certo) return;
      }
    }
    setState(() {
      item.purchaseStatus = 'bought';
    });
    _guardarProgresso();
  }

  /// 14/12/2026 (B5, desligado por defeito): escreve os números do código de
  /// barras; o servidor guarda a leitura e diz se é de outro produto.
  /// Devolve `false` quando o código é de outro produto (não marca).
  Future<bool> _lerCodigoBarras(CartItem item) async {
    final ctrl = TextEditingController();
    final ean = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Ler código de barras'.tr),
        content: TextField(
          key: const Key('ean_campo'),
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 14,
          decoration: InputDecoration(
            hintText: 'Os números por baixo das barras'.tr,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Não, voltar'.tr),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text('Confirmar'.tr),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (!mounted || ean == null || ean.isEmpty) return true;
    if (!CodigoBarrasService.eanValido(ean)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Esse código não é válido. Confirma os números.'.tr)));
      return false;
    }
    final r = await CodigoBarrasService.registar(
        orderId: widget.order.id, productId: item.productId, ean: ean);
    if (!mounted) return false;
    if (r.produtoErrado) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('ean_produto_errado'),
          backgroundColor: const Color(0xFFFEF2F2),
          title: Text('Este não é o produto do pedido'.tr,
              style: const TextStyle(
                  color: Color(0xFF991B1B), fontWeight: FontWeight.w900)),
          content: Text('Esse código é de: {0}'.trArgs([r.outroProduto])),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text('Vou trocar'.tr),
            ),
          ],
        ),
      );
      return false;
    }
    return true;
  }

  /// 14/12/2026 (B3): há algum produto com tamanho com número (não ao peso)?
  /// Só nesse caso vale a pena o robô ler o talão antes de fechar.
  bool get _temTamanhoParaConferir => _items.any((i) {
        if (i.purchaseStatus != 'bought') return false;
        if (_temPesoVariavel(i) || _isExtraItem(i) || _ehPremio(i)) {
          return false;
        }
        final t = _tamanhoDe(i);
        return t != null && RegExp(r'\d').hasMatch(t);
      });

  /// 14/12/2026 (B3): depois de subir a foto e antes de fechar o talão, o
  /// robô compara o tamanho impresso com o do pedido. Devolve `true` para
  /// seguir com o fecho, `false` quando o estafeta vai trocar.
  Future<bool> _conferirTamanhoNoTalao(String storagePath) async {
    if (!_temTamanhoParaConferir) return true;
    if (_tamanhoRespondidoPara == storagePath) return true;
    final alertas = await TalaoTamanhoService.antesDeFechar(
        orderId: widget.order.id, photoPath: storagePath);
    if (!mounted) return false;
    if (alertas.isEmpty) {
      // Repetir o fecho com a mesma foto (ligação lenta) não volta a esperar.
      _tamanhoRespondidoPara = storagePath;
      return true;
    }
    final fica = await AvisoTamanhoTalaoDialogo.perguntar(
      context,
      [for (final a in alertas) (a.item, a.pedido, a.talao)],
    );
    unawaited(TalaoTamanhoService.guardarEscolha(
        orderId: widget.order.id, fica: fica, alertas: alertas));
    if (!mounted) return false;
    if (fica) {
      _tamanhoRespondidoPara = storagePath;
      return true;
    }
    // Vai trocar: a próxima confirmação pede a foto do talão novo.
    setState(() {
      _talaoPendente = null;
      _talaoNoServidor = false;
      _erroConfirmar = 'Troca o produto na caixa e tira foto do talão novo.'.tr;
    });
    return false;
  }

  /// Amplia a foto — o visualizador comum de ecrã inteiro (08/10/2026).
  void _showPhotoZoom(String url, String name) {
    BoraFotoEcraInteiro.abrir(context, urlOrPath: url, titulo: name);
  }

  // ── Add-product dialog ──────────────────────────────────────────────────
  Future<CartItem?> _showAddProductDialog() {
    return showDialog<CartItem>(
      context: context,
      builder: (dialogCtx) {
        final nameCtrl = TextEditingController();
        final priceCtrl = TextEditingController();
        int qty = 1;
        String? nameError;
        String? priceError;

        return StatefulBuilder(
          builder: (_, setDialogState) {
            return AlertDialog(
              title: const Text('Novo produto'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: 'Nome do produto',
                      errorText: nameError,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    textCapitalization: TextCapitalization.sentences,
                    autofocus: true,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: priceCtrl,
                    decoration: InputDecoration(
                      labelText: 'Preço (€)',
                      errorText: priceError,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text('Quantidade:', style: TextStyle(fontSize: 13)),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed:
                            qty > 1 ? () => setDialogState(() => qty--) : null,
                        icon: const Icon(Icons.remove_circle_outline, size: 22),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        color: Colors.green.shade700,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          '$qty',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => setDialogState(() => qty++),
                        icon: const Icon(Icons.add_circle_outline, size: 22),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        color: Colors.green.shade700,
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('Cancelar'),
                ),
                ElevatedButton(
                  onPressed: () {
                    final name = nameCtrl.text.trim();
                    final priceText =
                        priceCtrl.text.trim().replaceAll(',', '.');
                    final price = double.tryParse(priceText) ?? 0;
                    String? nErr;
                    String? pErr;
                    if (name.isEmpty) nErr = 'Nome obrigatório';
                    if (price <= 0) pErr = 'Preço inválido';
                    if (nErr != null || pErr != null) {
                      setDialogState(() {
                        nameError = nErr;
                        priceError = pErr;
                      });
                      return;
                    }
                    Navigator.pop(
                      dialogCtx,
                      CartItem(
                        productId:
                            'extra_${DateTime.now().millisecondsSinceEpoch}',
                        name: name,
                        price: price,
                        quantity: qty,
                        purchaseStatus: 'bought',
                      ),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.shade600,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text('Adicionar'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  bool _isExtraItem(CartItem i) => i.productId.startsWith('extra_');

  // ── Build ───────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    // Canonical items (from orders.items) vs extra items (driver-added).
    final canonicalItems = _items.where((i) => !_isExtraItem(i)).toList();
    final extraItems = _items
        .where((i) => _isExtraItem(i) && i.purchaseStatus == 'bought')
        .toList();

    final boughtCount =
        canonicalItems.where((i) => i.purchaseStatus == 'bought').length;
    final unavailableCount =
        canonicalItems.where((i) => i.purchaseStatus == 'unavailable').length;
    final totalCount = canonicalItems.length;
    final pendingCount = totalCount - boughtCount - unavailableCount;
    final allDecided = pendingCount == 0;

    // B4 (2026-06-12) + F2 (2026-08-16, 1º dia real — pedido 4db5882d): o
    // estafeta paga PREÇO BASE na caixa. O fallback antigo (basePrice ?? price)
    // mostrou €7,09 (preços COM markup) ao Valdemir quando o basePrice não
    // chegou — a caixa real do Auchan cobrou €6,06. Se a base não viajou,
    // REVERTE-SE o markup (round(price÷1,15) recupera a base exata) em vez de
    // mostrar o preço do cliente. Extras: prateleira → sem markup.
    // 14/11/2026 (B.6b): fonte única do preço de balcão (base + price_add das
    // opções escolhidas), igual ao cartão laranja e ao talão.
    double baseOf(CartItem i) =>
        precoBalcaoUnidade(i, parceiro: _isPartnerStore);
    // Total a pagar na caixa pela lista inteira — o mesmo do cartão laranja.
    // Os artigos marcados "não há" não passam na caixa.
    // 04/12/2026 (Bloco B): o prémio do check-in passa no balcão ao custo do
    // vale (no pedido vale 0 €) — só para o que o estafeta vê; o servidor
    // continua a fazer as contas.
    final premioNaCaixa = _premioNaCaixa(canonicalItems);
    final totalNaCaixa = totalBalcao(
            canonicalItems.where((i) => i.purchaseStatus != 'unavailable'),
            parceiro: _isPartnerStore) +
        premioNaCaixa;

    // 31/10/2026 (peso variável): linha ajustada = o total da etiqueta.
    double caixaDaLinha(CartItem i) {
      if (_ehPremio(i)) return _custoPremio(i) ?? 0;
      final a = _temPesoVariavel(i) ? _ajustesPeso[i.productId] : null;
      return a != null ? a.realCaixaCents / 100.0 : baseOf(i) * i.quantity;
    }

    final boughtTotal = canonicalItems
        .where((i) => i.purchaseStatus == 'bought')
        .fold<double>(0, (s, i) => s + caixaDaLinha(i));

    // Diferença do lado do cliente (mesma margem da linha; o servidor aplica-a
    // no talão — aqui é só a previsão da conta a dinheiro).
    final ajustePesoCliente = canonicalItems
            .where((i) => i.purchaseStatus == 'bought' && _temPesoVariavel(i))
            .fold<int>(
                0,
                (s, i) =>
                    s + (_ajustesPeso[i.productId]?.diferencaClienteCents ?? 0)) /
        100.0;

    final addedFinalTotal =
        extraItems.fold<double>(0, (s, i) => s + i.price * i.quantity);

    // Valores do lado do CLIENTE (com markup) — só para a cobrança em
    // dinheiro e para a diferença vs buffer. O servidor é a fonte
    // autoritativa; aqui é preview com a MESMA constante das BR.
    final clientBoughtTotal = canonicalItems
        .where((i) => i.purchaseStatus == 'bought')
        .fold<double>(0, (s, i) => s + i.price * i.quantity);
    final clientAddedTotal = extraItems.fold<double>(
        0,
        (s, i) =>
            s + (i.price * (1 + BRBusiness.NON_PARTNER_MARKUP_RATIO) * i.quantity));
    final clientAdjustedTotal =
        clientBoughtTotal + _bagFee + clientAddedTotal + ajustePesoCliente;

    // F2 (2026-08-16): o saco do Bora NÃO passa na caixa da loja — sai do
    // total do estafeta (fica só na conta do CLIENTE, clientAdjustedTotal).
    // 20/12/2026 (fecho-20-12, bloco 2; talões 9eb40659 e c5a69e82): o total estimado na caixa
    // soma TUDO o que passa no balcão — as opções pagas já vão em `caixaDaLinha`
    // (`selected_options_priced.price_add`), e agora também o saco para viagem do restaurante
    // (passa na caixa) e o depósito Volta (com o acerto do talão). Só ecrã.
    final sacoNaCaixa = _precisaSaco ? _bagFee : 0.0;
    final voltaNaCaixa = (order.depositCents + order.depositAjusteCents) / 100.0;
    final adjustedTotal = boughtTotal +
        addedFinalTotal +
        sacoNaCaixa +
        (voltaNaCaixa > 0 ? voltaNaCaixa : 0.0);
    // 25/10/2026 (Danilo): loja não-parceira = o cliente paga exatamente o
    // preço da app, sem margem. Se a caixa sair mais barata ou mais cara, a
    // diferença é da Bora — o estafeta não vê nada sobre reembolso ao cliente.
    // (A linha "Cliente recebe € de reembolso" comparava só produtos com o
    // total pago, que inclui entrega e taxa: mostrava 6,39 € em vez de 3,90 €.)

    final isCash = order.paymentMethod == PaymentMethod.cash;

    final progress = totalCount > 0 ? boughtCount / totalCount : 0.0;

    // 20/11/2026: sem "Comprei o saco" o botão de seguir fica bloqueado.
    final faltaSaco = _precisaSaco && !_sacoComprado;

    return Padding(
      // [08/10] Teclado OU barra de 3 botões do Android — o "Confirmar
      // compra" ficava por baixo da barra (edge-to-edge do Android 15).
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        BoraBottomActionBar.folgaInferior(context, base: 24),
      ),
      // rolagem-lista-compras-2026-11-15 (Danilo no KFC, pedido 3910a6f8): antes
      // havia uma rolagem dentro de outra — a lista dos produtos rolava sozinha
      // (até 45 % do ecrã) dentro da folha que também rolava. Com o dedo nos
      // produtos só a lista de dentro mexia e, no fim dela, a folha não
      // continuava: para chegar ao "Confirmar compra" eram 3 ou 4 tentativas.
      // Agora, como na Uber/Glovo: a folha abre já na altura máxima, há UMA só
      // rolagem (a lista não rola por si) e o botão fica numa barra fixa em
      // baixo, sempre à vista e carregável sem rolar.
      child: SizedBox(
        height: alturaFolhaListaCompras(MediaQuery.of(context)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
              key: const Key('lista_compras_rolagem'),
              child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Handle ──
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              // ── Title ──
              Text(
                'Lista de compras — ${order.vendorName ?? "Loja"}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              // 20/11/2026 (Danilo): restaurante não-parceiro — o saco para
              // viagem SEMPRE no topo, com "Comprei o saco".
              if (_precisaSaco) _cartaoSacoViagem(),
              // 14/11/2026 (B.6b): o total de balcão logo no topo, igual ao
              // cartão laranja "TENS DE FAZER A COMPRA".
              if (totalNaCaixa > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Total a pagar na caixa: {0}'.trArgs([eur(totalNaCaixa)]),
                    key: const Key('total_a_pagar_na_caixa'),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Colors.orange.shade900,
                    ),
                  ),
                ),
              // 28/10/2026 (Bloco B): a morada da loja, como na Glovo/Uber
              // Eats (há várias lojas com o mesmo nome na mesma cidade).
              if ((order.pickupAddress ?? '').trim().isNotEmpty)
                AddressText(
                  rawAddress: order.pickupAddress,
                  coords: order.pickupLocation,
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                ),
              const SizedBox(height: 8),
              // 06/12/2026 (Danilo): telefone da loja até recolher.
              if (LojaContactoEstafeta.mostrarPara(order))
                LojaContactoEstafeta(
                  key: ValueKey('loja_contacto_lista_${order.id}'),
                  order: order,
                  espacoAbaixo: 6,
                ),
              ClienteNomeDestaque(
                nome: order.customerName,
                telefone: order.clientPhone,
                compacto: true,
              ),
              // 04/12/2026 (compra-estafeta-legivel): as notas do cliente
              // ("SEM TALHERES", "sem picles") no topo da lista — é no balcão
              // que o estafeta precisa delas. Mesma fonte do painel do mapa.
              DriverNotasClienteCartao(notas: order.customerNotes),
              if (widget.aviso != null) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.amber.shade300),
                  ),
                  child: Text(
                    widget.aviso!,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
              // C7 (29/10/2026): o que o cliente escolheu para quando faltar um
              // produto. Sem escolha não desenha nada.
              SubstituicaoLinhaEstafeta(
                  preferencia: order.substitutionPreference),
              // nota-90 B14: é um presente — a quem entregar (o servidor só
              // responde ao estafeta deste pedido, com a entrega em curso).
              PresenteLinhaEstafeta(
                  key: ValueKey('presente_${order.id}'),
                  orderId: order.id,
                  status: order.status),
              // M1 08/11/2026: NIF da fatura para pedir na caixa da loja
              // NÃO-parceira (o que o cliente pediu, ou o da Bora). Esconde-se
              // sozinho num erro; a função recusa a loja parceira.
              if (!_isPartnerStore &&
                  (order.serviceType == OrderServiceType.storeShopping ||
                      order.serviceType == OrderServiceType.restaurant)) ...[
                const SizedBox(height: 8),
                DriverInvoiceNifCard(orderId: order.id),
              ],
              const SizedBox(height: 6),
              // ── Progress text ──
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$boughtCount de $totalCount comprados',
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ),
                  if (_guardaProgresso)
                    EstadoGravacaoCompraTexto(orderId: order.id),
                ],
              ),
              const SizedBox(height: 8),
              // ── Progress bar ──
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  backgroundColor: Colors.grey.shade200,
                  valueColor:
                      AlwaysStoppedAnimation<Color>(Colors.green.shade600),
                  minHeight: 6,
                ),
              ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 4),
              // ── Item list ──
              // rolagem-lista-compras (15/11): sem rolagem própria — rola a
              // folha toda de uma vez (nada a competir pelo dedo).
              SizedBox(
                child: ListView.builder(
                  shrinkWrap: true,
                  primary: false,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _items.length,
                  itemBuilder: (_, index) {
                    final item = _items[index];
                    final isBought = item.purchaseStatus == 'bought';
                    final isUnavailable = item.purchaseStatus == 'unavailable';
                    final isPending = item.purchaseStatus == 'pending';

                    Color bgColor;
                    if (isBought) {
                      bgColor = Colors.green.shade50;
                    } else if (isUnavailable) {
                      bgColor = Colors.grey.shade100;
                    } else {
                      bgColor = Colors.white;
                    }

                    return GestureDetector(
                      onTap: (isBought || isUnavailable)
                          ? () {
                              setState(() {
                                item.purchaseStatus = 'pending';
                              });
                              _guardarProgresso();
                            }
                          : null,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: bgColor,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.grey.shade200,
                            width: 0.5,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              // 04/12/2026: nome em várias linhas — ícone,
                              // foto e preço ficam alinhados ao topo.
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (isBought)
                                  Icon(Icons.check_circle,
                                      color: Colors.green.shade600, size: 20)
                                else if (isUnavailable)
                                  Icon(Icons.cancel,
                                      color: Colors.red.shade400, size: 20)
                                else
                                  Icon(Icons.radio_button_unchecked,
                                      color: Colors.grey.shade400, size: 20),
                                const SizedBox(width: 8),
                                // B3 (2026-06-11): thumbnail do catálogo —
                                // tap amplia (o estafeta compara com a
                                // prateleira para comprar o produto certo).
                                Builder(builder: (_) {
                                  final photoUrl =
                                      _photoUrls[item.productId];
                                  if (photoUrl == null) {
                                    return const SizedBox.shrink();
                                  }
                                  return Padding(
                                    padding:
                                        const EdgeInsets.only(right: 8),
                                    child: GestureDetector(
                                      onTap: () => _showPhotoZoom(
                                          photoUrl, item.name),
                                      child: ClipRRect(
                                        borderRadius:
                                            BorderRadius.circular(8),
                                        // 14/12/2026: 44 → 72 px, para
                                        // comparar com a prateleira.
                                        child: Image.network(
                                          photoUrl,
                                          // 01/01/2027: no restaurante pede-se
                                          // ao balcão — foto menor, mais
                                          // espaço para o texto.
                                          width: _isRestaurant ? 48 : 72,
                                          height: _isRestaurant ? 48 : 72,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              const SizedBox.shrink(),
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      // 04/12/2026 (compra-estafeta-legivel,
                                      // pedido 2266f65e): "1×" à frente e
                                      // grande, o nome INTEIRO (sem corte a 1
                                      // linha), cada extra do nome ("+ Cebola")
                                      // e cada opção escolhida (bebida,
                                      // acompanhamento, molhos, remoções —
                                      // DriverItemOptions) numa linha própria.
                                      // O prémio leva a etiqueta PRÉMIO ao
                                      // lado do nome, sem caixa a tapar nada.
                                      DriverLinhaCompraTexto(
                                        item: item,
                                        riscado: isUnavailable,
                                        info: _infoItens?[item.productId],
                                        ordemGrupos:
                                            _ordemGrupos[item.productId],
                                      ),
                                      // Quantidade × preço unitário de balcão.
                                      if (item.quantity > 1 &&
                                          !_isRestaurant &&
                                          !_ehPremio(item))
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(top: 2),
                                          child: Text(
                                            '${item.quantity} × ${eur(_isExtraItem(item) ? item.price : precoBalcaoUnidade(item, parceiro: _isPartnerStore))}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey.shade600,
                                            ),
                                          ),
                                        ),
                                      if (_temPesoVariavel(item))
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(top: 3),
                                          child: Row(
                                            children: [
                                              Icon(Icons.scale_outlined,
                                                  size: 13,
                                                  color: Colors.green.shade700),
                                              const SizedBox(width: 3),
                                              Flexible(
                                                child: Text(
                                                  _ajustesPeso.containsKey(
                                                          item.productId)
                                                      ? 'ajustado ao peso'
                                                      : 'peso variável · toca no preço',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color:
                                                        Colors.green.shade700,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Builder(builder: (_) {
                                  // B4 (2026-06-12): o estafeta vê o preço
                                  // que paga na CAIXA (base, sem +15%).
                                  // Canónicos: basePrice (pré-B1: price já
                                  // era base). Extras: preço digitado.
                                  final caixa = (_isExtraItem(item)
                                          ? item.price
                                          : precoBalcaoUnidade(item,
                                              parceiro: _isPartnerStore)) *
                                      item.quantity;
                                  final ajuste = _temPesoVariavel(item)
                                      ? _ajustesPeso[item.productId]
                                      : null;
                                  // 04/12/2026 (Bloco B): o prémio mostra o
                                  // preço de balcão que o estafeta paga (o
                                  // custo do vale), nunca "0,00 €".
                                  if (_ehPremio(item)) {
                                    final custo = _custoPremio(item);
                                    return Text(
                                      custo == null ? '—' : eur(custo),
                                      key: Key('premio_preco_${item.productId}'),
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                        color: isUnavailable
                                            ? Colors.grey
                                            : Colors.black87,
                                      ),
                                    );
                                  }
                                  final preco = Text(
                                    eur(ajuste != null ? ajuste.realCaixaCents / 100.0 : caixa),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                      decoration: isUnavailable
                                          ? TextDecoration.lineThrough
                                          : null,
                                      color: isUnavailable
                                          ? Colors.grey
                                          : (ajuste != null
                                              ? Colors.green.shade800
                                              : Colors.black87),
                                    ),
                                  );
                                  if (!_temPesoVariavel(item) || isUnavailable) {
                                    return preco;
                                  }
                                  // 31/10/2026: produto ao quilo — tocar no
                                  // preço abre a folha da balança.
                                  return InkWell(
                                    key: Key('peso_preco_${item.productId}'),
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => _abrirPeso(
                                        item, (caixa * 100).round()),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 4, vertical: 2),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              preco,
                                              const SizedBox(width: 4),
                                              Icon(Icons.edit,
                                                  size: 16,
                                                  color: Colors.green.shade700),
                                            ],
                                          ),
                                          if (ajuste != null)
                                            Text(
                                              eur(ajuste.estimadoCaixaCents / 100.0),
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: Colors.grey.shade600,
                                                decoration:
                                                    TextDecoration.lineThrough,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                                }),
                              ],
                            ),
                            // Partner stores: read-only list (driver only picks up).
                            // 04/12/2026 (compra-estafeta-legivel): os botões
                            // ficam SEMPRE por baixo do texto do produto, numa
                            // linha própria; altura mínima (não fixa) para a
                            // letra grande do sistema não cortar o rótulo.
                            if (!_isPartnerStore && isPending) ...[
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(minHeight: 40),
                                      child: ElevatedButton.icon(
                                        // 14/12/2026: com tamanho pede
                                        // "Pegaste o de 225 ml?" antes.
                                        onPressed: () => _marcarComprado(item),
                                        icon: const Icon(Icons.check, size: 16),
                                        label: const Text('Comprado',
                                            style: TextStyle(fontSize: 13)),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              Colors.green.shade600,
                                          foregroundColor: Colors.white,
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8),
                                        ),
                                      ),
                                    ),
                                  ),
                                  // O prémio não tem "Não há" (mexia no total
                                  // do cliente) — continua escondido.
                                  if (!_ehPremio(item)) ...[
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(minHeight: 40),
                                      child: ElevatedButton.icon(
                                        onPressed: () {
                                          setState(() {
                                            item.purchaseStatus =
                                                'unavailable';
                                          });
                                          _guardarProgresso();
                                        },
                                        icon: const Icon(Icons.close,
                                            size: 16),
                                        label: const Text('Não há',
                                            style: TextStyle(fontSize: 13)),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.red.shade600,
                                          foregroundColor: Colors.white,
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8),
                                        ),
                                      ),
                                    ),
                                  ),
                                  ],
                                ],
                              ),
                            ],
                            // Bloco B: por baixo dos botões, uma linha curta
                            // (sem caixa) — o prémio paga-se no balcão.
                            if (_ehPremio(item) && !_isPartnerStore)
                              DriverPremioRodape(
                                  key: Key('premio_cliente_${item.productId}')),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              const Divider(height: 1),
              const SizedBox(height: 12),
              // ── Add product button (only for non-partner storeShopping) ──
              if (!_isPartnerStore)
                Center(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final newItem = await _showAddProductDialog();
                      if (newItem != null && mounted) {
                        setState(() {
                          _items.add(newItem);
                        });
                        _guardarProgresso();
                      }
                    },
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Adicionar produto'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.green.shade700,
                      side: BorderSide(color: Colors.green.shade700),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                    ),
                  ),
                ),
              // ── Bags section ──
              // BUG 4: partner restaurant absorbs the bag (hide section).
              // Non-partner restaurant: fixed €0.30. storeShopping: per-bag slider.
              if (!(_isRestaurant && _isPartnerStore)) ...[
                const SizedBox(height: 12),
                Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.orange.shade200, width: 0.5),
                ),
                child: _isRestaurant
                    ? Row(
                        children: [
                          const Text('🛍️', style: TextStyle(fontSize: 18)),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Sacos',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  '0,30 € (fixo)',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            eur(BRBags.RESTAURANT_BAG_FEE),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          const Text('🛍️', style: TextStyle(fontSize: 18)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Sacos',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  '(${eur(BRBags.MARKET_BAG_FEE)} por saco)',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: _bagCount > 0
                                ? () {
                                    setState(() => _bagCount--);
                                    _guardarProgresso();
                                  }
                                : null,
                            icon: const Icon(Icons.remove_circle_outline,
                                size: 22),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            color: Colors.orange.shade700,
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              '$_bagCount',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          IconButton(
                            // Cap 5 sacos × €0.10 = €0.50 max (Sessão 3 / 2026-05-04)
                            onPressed: _bagCount < 5
                                ? () {
                                    setState(() => _bagCount++);
                                    _guardarProgresso();
                                  }
                                : null,
                            icon:
                                const Icon(Icons.add_circle_outline, size: 22),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            color: Colors.orange.shade700,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            eur(_bagFee),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
              ),
              ],
              const SizedBox(height: 12),
              // ── Totals breakdown ──
              // F2 (2026-08-16): sem linha "Sacos" aqui. 20/12/2026: o saco para viagem do
              // restaurante e o depósito Volta entram no total estimado (passam na caixa).
              _SummaryRow(
                  label: 'Subtotal comprado', value: boughtTotal),
              if (addedFinalTotal > 0) ...[
                const SizedBox(height: 4),
                _SummaryRow(
                    label: 'Adicionados',
                    value: addedFinalTotal,
                    color: Colors.blue),
              ],
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Expanded(
                    child: Text(
                      // B4+F2: total que o estafeta paga na caixa (preços base,
                      // sem markup e sem o saco do Bora). "Estimado" porque o
                      // preço de prateleira pode divergir do catálogo.
                      'Total estimado na caixa:',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    eur(adjustedTotal),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: Colors.green.shade700,
                    ),
                  ),
                ],
              ),
              // 20/11/2026: o saco para viagem do restaurante PASSA na caixa
              // (ao contrário do saco do mercado) — o valor real vem no talão.
              if (_precisaSaco)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'Já conta o saco para viagem que pedires ao balcão (entra no talão '
                    'e no teu reembolso)',
                    key: const Key('saco_viagem_na_caixa'),
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                ),
              // Depósito Volta (09/11/2026): a loja cobra o depósito das latas
              // e garrafas na caixa; o cliente paga-o numa linha à parte. Os
              // valores são os do servidor (o acerto vem do talão).
              if (order.depositUnits > 0) ...[
                const SizedBox(height: 4),
                Text(
                  'Este pedido tem ${order.depositUnits} '
                  '${order.depositUnits == 1 ? 'embalagem' : 'embalagens'} '
                  'com Volta (${eurCents(order.depositCents)})',
                  key: const Key('estafeta_deposito_volta'),
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                ),
              ],
              if (order.depositAjusteCents != 0) ...[
                const SizedBox(height: 2),
                Text(
                  'Depósito Volta do talão: '
                  '${order.depositAjusteCents > 0 ? '+' : '−'}'
                  '${eurCents(order.depositAjusteCents.abs())}',
                  key: const Key('estafeta_deposito_volta_acerto'),
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                ),
              ],
              const SizedBox(height: 6),
              if (isCash) ...[
                // BUG H (sessão exec 2026-05-12) — breakdown completo em CASH.
                // Estafeta cobra ao cliente TOTAL = produtos + sacos +
                // adicionados + taxa serviço + entrega.
                // F2: a linha "Sacos" vive AQUI (conta do cliente), não na caixa.
                // 15/12/2026 (estafeta-sem-total): a conta do cliente (sacos,
                // taxa de serviço, entrega, o que pagou com saldo/tokens) já
                // não aparece ao estafeta — fica só o que ele RECEBE à porta.
                // Volta com o interruptor `estafeta_ve_total_cliente`.
                if (estafetaVeTotalCliente()) ...[
                  // 23/11/2026: "Embalagem" quando o valor é a da loja (servidor).
                  SacoOuEmbalagem(
                    restaurantId: order.restaurantId,
                    bagFee: _bagFee,
                    builder: (context, embalagem) => _SummaryRow(
                        label: embalagem ? 'Embalagem' : 'Sacos',
                        value: _bagFee),
                  ),
                  if (ajustePesoCliente != 0)
                    _SummaryRow(
                        label: 'Ajuste de peso', value: ajustePesoCliente),
                  // Depósito Volta (09/11/2026): linha à parte, valor do servidor.
                  if (order.depositoVoltaTotal > 0)
                    _SummaryRow(
                        label: 'Depósito Volta',
                        value: order.depositoVoltaTotal),
                  _SummaryRow(
                      label: 'Taxa de serviço', value: order.serviceFee),
                  _SummaryRow(label: 'Entrega', value: order.deliveryFee),
                  // 28/10/2026 (C3): o que o cliente já pagou com saldo/tokens/
                  // crédito de menu sai do que ele paga à porta (antes esta
                  // previsão mostrava o total bruto).
                  if (order.jaPagoSemDinheiro > 0)
                    _SummaryRow(
                        label: 'Já pago com saldo/tokens',
                        value: order.jaPagoSemDinheiro,
                        color: Colors.green.shade700),
                ] else if (order.jaPagoSemDinheiro > 0)
                  Text(
                    'Parte já paga na app'.tr,
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                const Divider(height: 12),
                Builder(builder: (_) {
                  // B4: o cliente paga preços COM markup — usar o total do
                  // lado do cliente, não o total de caixa do estafeta.
                  // 29/10 (auditoria 7.2): a taxa de pedido pequeno também é
                  // do cliente — faltava aqui e a folha dizia 5,78 com a
                  // faixa (servidor) a dizer 7,17.
                  // 09/11/2026: o depósito Volta (do servidor) entra como as
                  // outras linhas, para a lista bater com a faixa laranja.
                  final bruto = clientAdjustedTotal +
                      order.serviceFee +
                      order.deliveryFee +
                      order.smallOrderFee +
                      order.depositoVoltaTotal -
                      order.jaPagoSemDinheiro;
                  // 29/10 (revisor): a dívida anterior soma-se por cima, como
                  // na faixa laranja (totalToCollectCash) — senão a lista
                  // dizia um número e a faixa outro.
                  final cashTotal = (bruto < 0 ? 0.0 : bruto) +
                      order.debtCollectedCents / 100.0;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Expanded(
                        child: Text(
                          'Cliente paga na entrega:',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        eur(cashTotal),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                          color: Colors.green.shade700,
                        ),
                      ),
                    ],
                  );
                }),
              ] else ...[
                // BUG 16+17 fix — pedido MBWay/Stripe: cliente JÁ pagou na app.
                // Mostra só o que a Bora reembolsa ao estafeta (25/10: nada
                // sobre diferenças ou reembolsos ao cliente).
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Flexible(
                      child: Text(
                        'Bora reembolsa-te:',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // 25/10/2026 (Danilo): o reembolso é o valor REAL pago na
                    // caixa (escrito a seguir, com a foto), não o catálogo.
                    // 04/12/2026: quebra linha em ecrã pequeno (transbordava).
                    Expanded(
                      child: Text(
                        'o que pagares na caixa',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: Colors.green.shade700,
                        ),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'Escreves o valor real no passo seguinte. Se pagares menos que o estimado, '
                    'recebes só o que pagaste.',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                ),
              ],
              if (unavailableCount > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '($unavailableCount produto${unavailableCount > 1 ? 's' : ''} indisponível${unavailableCount > 1 ? 'eis' : ''})',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
            ],
          ),
              ),
            ),
            // ── Barra fixa (fora da rolagem): sempre à vista ──
            const Divider(height: 1),
            const SizedBox(height: 8),
              if (_talaoNoServidor)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Talão guardado no servidor ✓',
                    key: const Key('talao_no_servidor'),
                    style: TextStyle(
                      color: Colors.green.shade700,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              if (_erroConfirmar != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _erroConfirmar!,
                    key: const Key('erro_confirmar_compra'),
                    style: TextStyle(
                      color: Colors.red.shade700,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              // ── Confirm button ── (barra fixa)
              SizedBox(
                key: const Key('lista_compras_confirmar'),
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: allDecided && !_aConfirmar && !faltaSaco
                      ? () async {
                          if (_aConfirmar) return;
                          setState(() {
                            _aConfirmar = true;
                            _erroConfirmar = null;
                          });
                          try {
                            await _confirmarCompra(
                                order, extraItems, canonicalItems);
                          } finally {
                            if (mounted) setState(() => _aConfirmar = false);
                          }
                        }
                      : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.shade600,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: Colors.grey.shade300,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: _aConfirmar
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : Text(
                          faltaSaco
                              ? 'Falta marcar o saco'
                              : allDecided
                                  ? 'Confirmar compra'
                                  : 'Marca todos os artigos ($pendingCount em falta)',
                          key: const Key('lista_compras_confirmar_texto'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmarCompra(
    OrderModel order,
    List<CartItem> extraItems,
    List<CartItem> canonicalItems,
  ) async {
                          final orderStore = context.read<OrderStore>();
                          final messenger = ScaffoldMessenger.of(context);
                          final nav = Navigator.of(context);
                          final itemsAdded = extraItems
                              .map((i) => <String, dynamic>{
                                    'name': i.name,
                                    'price_base_cents':
                                        (i.price * 100).round(),
                                    'qty': i.quantity,
                                    'reason': 'driver_added',
                                  })
                              .toList();

                          // BUG 1 — Fork V2 para storeShopping não-parceiro.
                          // Decisão NOVA: foto+valor obrigatórios em TODOS
                          // payment_methods para auditoria admin.
                          //
                          // Bloco C (2026-09-05) — o comprovativo passa a
                          // decidir-se pelo PARCEIRO, não pelo tipo de serviço:
                          // Burger King, McDonald's e KFC são restaurantes
                          // não-parceiros e também precisam de talão. A base
                          // recusa a entrega sem ele (trg_exige_talao_antes_de_
                          // entregar), por isso a app tem de o pedir aqui —
                          // senão o estafeta batia na parede sem saber porquê.
                          // carryGroceries/sendPackage ficam de fora: não há compra.
                          final useV2 = !order.isPartnerStore &&
                              (order.serviceType ==
                                      OrderServiceType.storeShopping ||
                                  order.serviceType ==
                                      OrderServiceType.restaurant);
                          if (useV2) {
                            // 20/11/2026: saco para viagem marcado e gravado
                            // no servidor ANTES do talão (o servidor recusa
                            // fechar sem ele — SACO_VIAGEM_POR_MARCAR).
                            if (_precisaSaco) {
                              if (!_sacoComprado) {
                                setState(() => _erroConfirmar =
                                    'Falta marcar o saco: pede o saco para '
                                    'viagem ao balcão e carrega em "Comprei o saco".');
                                return;
                              }
                              // Manda sempre a marca antes do talão (repetir não faz
                              // mal: o servidor mantém a 1.ª hora).
                              final s = await SacoViagemService.enviar(
                                  order.id, comprado: true);
                              if (!mounted) return;
                              if (s == null || !s.podeSeguir) {
                                setState(() {
                                  _sacoNoServidor = false;
                                  _erroConfirmar =
                                      'O saco ainda não ficou gravado no servidor '
                                      '(ligação fraca?). Toca em "Confirmar '
                                      'compra" outra vez.';
                                });
                                return;
                              }
                              setState(() => _sacoNoServidor =
                                  s.gravadoNoServidor && s.marcado);
                            }
                            // [ronda 04/10 · #5] Tentativa anterior falhou:
                            // usa a foto já tirada (não pede outra).
                            // M1 08/11/2026 ("toda foto de talão ... nunca se
                            // pode perder"): a foto é PRIMEIRO guardada no
                            // telemóvel e só depois sobe, sempre com o mesmo
                            // fotoId (o servidor não duplica nem substitui).
                            // App fechada a meio: ao reabrir o pedido usa-se a
                            // foto guardada, ou tira-se outra, que fica como
                            // extra (a primeira nunca se apaga).
                            var talao = _talaoPendente;
                            if (talao == null) {
                              await TalaoPendenteService.carregar();
                              if (!mounted) return;
                              final anterior =
                                  TalaoPendenteService.ultimoDo(order.id);
                              if (anterior != null) {
                                final usar = await _perguntarTalaoGuardado(
                                    context, anterior);
                                if (!mounted) return;
                                if (usar == null) return; // fechou o aviso
                                if (usar) talao = anterior;
                              }
                            }
                            if (talao == null) {
                              final result = await _captureReceiptForV2(
                                  context, order,
                                  premioBalcao: _premioNaCaixa(canonicalItems));
                              if (!mounted) return;
                              if (result == null) return; // cancelado
                              talao = await TalaoPendenteService.guardar(
                                orderId: order.id,
                                foto: result.$1,
                                totalCents: result.$2,
                              );
                              if (!mounted) return;
                            }
                            _talaoPendente = talao;
                            final totalCents = talao.totalCents;
                            // Compra guardada (14/11): o valor escrito do talão
                            // também fica no rascunho do servidor.
                            if (_totalTalaoCents != totalCents) {
                              _totalTalaoCents = totalCents;
                              _guardarProgresso();
                            }

                            // BUG #1 v2 (sessão exec 2026-05-12 pós-teste) —
                            // Upload via Edge Function `upload-receipt` em vez
                            // de storage.from() directo. Bypass storage rate
                            // limits, validação server-side completa, mensagens
                            // erro PT-PT por código.
                            // M1 08/11/2026: pela fila (TalaoPendenteService).
                            // Falhou → a foto fica no telemóvel, sobe sozinha
                            // e o próximo toque reenvia a MESMA foto.
                            final String storagePath;
                            final jaNoServidor =
                                talao.enviado ? talao.path : null;
                            if (jaNoServidor != null) {
                              storagePath = jaNoServidor;
                            } else {
                              final caminho = await TalaoPendenteService.enviar(
                                talao,
                                limite: _limiteEnvioFoto,
                              );
                              if (!mounted) return;
                              final atual = TalaoPendenteService.porFotoId(
                                      talao.fotoId) ??
                                  talao;
                              if (caminho == null) {
                                if (atual.estado ==
                                    TalaoPendente.estadoSemFicheiro) {
                                  _talaoPendente = null; // pede outra foto
                                }
                                setState(() => _erroConfirmar =
                                    TalaoPendenteService.avisoNaoEnviado(
                                        atual));
                                return;
                              }
                              _talaoPendente = atual;
                              storagePath = caminho;
                            }
                            setState(() => _talaoNoServidor = true);
                            if (_fotoTalaoPath != storagePath) {
                              _fotoTalaoPath = storagePath;
                              _guardarProgresso();
                            }

                            // 14/12/2026 (estafeta-nao-se-engana, B3): o
                            // tamanho do talão contra o do pedido, ANTES de
                            // fechar ("O talão mostra 500 ml e o pedido era
                            // 225 ml"). Só lê e avisa; falhou = segue.
                            final seguir =
                                await _conferirTamanhoNoTalao(storagePath);
                            if (!mounted || !seguir) return;

                            // 2026-09-13 — UMA SÓ função no servidor para TODO
                            // o não-parceiro (mercado, restaurante, loja,
                            // farmácia) e todos os meios de pagamento: talão +
                            // totais + acerto do estafeta + estado onTheWay.
                            // A app deixou de escrever colunas financeiras —
                            // era esse PATCH (403 do servidor, engolido) que
                            // deixava o McDonald's a voltar ao mesmo ecrã.
                            // O saco do restaurante fica o do checkout (€0,30);
                            // o do mercado vai por saco, como sempre.
                            final TalaoResultado resultado;
                            try {
                              resultado =
                                  await TalaoNaoParceiroService.finalizar(
                                orderId: order.id,
                                photoStoragePath: storagePath,
                                driverTypedTotalCents: totalCents,
                                items: canonicalItems,
                                itemsAdded: itemsAdded,
                                bagCount: _isRestaurant ? null : _bagCount,
                              ).timeout(_limiteFechoTalao);
                            } on TimeoutException {
                              // Foto e caminho ficam guardados; a função do
                              // servidor aceita repetir (onTheWay incluído).
                              if (!mounted) return;
                              setState(() => _erroConfirmar = _avisoLigacaoLenta);
                              return;
                            }
                            if (!mounted) return;
                            if (!resultado.ok) {
                              if (resultado.codigo == 'SACO_VIAGEM_POR_MARCAR') {
                                setState(() => _sacoNoServidor = false);
                              }
                              // Erro REAL (texto PT-PT + código), nunca engolido.
                              await _showTalaoErrorDialog(
                                context,
                                resultado.mensagem ??
                                    'Não foi possível fechar o talão.',
                              );
                              return;
                            }
                            _talaoPendente = null;
                            unawaited(CompraRascunhoService.concluir(order.id));
                            unawaited(SacoViagemService.esquecerLocal(order.id));
                            // Estado local imediato; o realtime confirma a seguir.
                            order.isPurchaseFinalized = true;
                            // 28/10/2026 (C3): o valor a cobrar é o que o
                            // servidor acabou de gravar (já sem saldo/tokens/
                            // crédito de menu). Sem ele fica null e o getter
                            // usa final/total − já pago, nunca o bruto.
                            order.cashTotalDue = resultado.cashTotalDueEur;
                            order.status = OrderStatus.onTheWay;
                            orderStore.refresh();
                            nav.pop();
                            // 04/12/2026 (compra-estafeta-legivel, Bloco B): o
                            // que a Bora devolve, tal como o servidor gravou
                            // (cartão/MB Way: o talão inteiro, prémio incluído;
                            // dinheiro: só o prémio). Em número grande.
                            final premioCents = resultado.premioCheckinCents;
                            final devolveCents = await TalaoNaoParceiroService
                                    .reembolsoAReceberCents(order.id) ??
                                (premioCents > 0 ? premioCents : null);
                            messenger.showSnackBar(SnackBar(
                                duration: Duration(
                                    seconds: devolveCents != null ? 8 : 4),
                                content: devolveCents != null
                                    ? AvisoBoraDevolve(cents: devolveCents)
                                    : const Text(
                                        'Talão registado — a seguir para a morada do cliente')));
                            // Viagem 03/12: com mais pedidos, o seguinte é a
                            // próxima paragem da viagem (pode ser outro talão
                            // ou outra recolha) — não se abre a morada do cliente.
                            unawaited(ViagemService.recarregar());
                            if (ViagemService.atual.value.pedidos.length >= 2) {
                              return;
                            }
                            // [ronda 04/10 · #10] A seguir ao talão, o
                            // estafeta escolhe Google Maps ou Waze (antes
                            // abria sempre o Google Maps).
                            final dest = order.destination;
                            final ctxNav = nav.overlay?.context;
                            if (dest != null) {
                              if (ctxNav != null && ctxNav.mounted) {
                                unawaited(NavigationService
                                    .openNavigationOptions(ctxNav, dest));
                              } else {
                                unawaited(
                                    NavigationService.openTurnByTurn(dest));
                              }
                            }
                            return;
                          }

                          // V1 legacy — só lojas PARCEIRAS (a partir do Bloco C,
                          // 2026-09-05, todo o não-parceiro com compra vai por V2).
                          final reason =
                              await orderStore.finalizePurchaseV2(
                            orderId: order.id,
                            items: canonicalItems,
                            itemsAdded: itemsAdded,
                            bagCount: _isRestaurant ? 1 : _bagCount,
                          );
                          if (!mounted) return;
                          if (reason != null) {
                            // A folha continua aberta: o aviso vai para ela.
                            setState(() => _erroConfirmar = reason);
                          } else {
                            nav.pop();
                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text(
                                    'Compra confirmada — segue para a entrega'),
                              ),
                            );
                          }
  }
}

// ─── BUG 1 — Capture receipt photo + typed total (modal bottom sheet) ──────

/// 2026-09-13 — o erro do fecho do talão aparece INTEIRO (texto PT-PT + código
/// do servidor), num diálogo que não desaparece sozinho. Um botão que parece
/// funcionar e não faz nada é pior do que um erro (PADRAO_BORA 1.2).
Future<void> _showTalaoErrorDialog(BuildContext context, String mensagem) async {
  await showDialog<void>(
    context: context,
    builder: (_) => AlertDialog(
      icon: const Icon(Icons.error_outline, color: Colors.red, size: 48),
      title: const Text('Não foi possível fechar o talão'),
      content: SingleChildScrollView(child: SelectableText(mensagem)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fechar'),
        ),
      ],
    ),
  );
}

/// M1 08/11/2026: este pedido já tem uma foto de talão guardada (a app fechou
/// depois da foto, ou a folha foi reaberta). true = usar essa foto; false =
/// tirar outra, que fica como extra (a primeira nunca se apaga); null = fechou.
/// Substitui o diálogo genérico "Falha ao enviar talão" (BUG C, 2026-05-12):
/// uma falha de envio já não perde a foto, mostra o aviso dentro da folha.
Future<bool?> _perguntarTalaoGuardado(
    BuildContext context, TalaoPendente talao) {
  final valor =
      (talao.totalCents / 100).toStringAsFixed(2).replaceAll('.', ',');
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Já tens a foto do talão'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image(
                image: boraLocalImage(talao.localPath),
                height: 140,
                fit: BoxFit.cover,
                errorBuilder: (c, e, s) => const SizedBox.shrink(),
              ),
            ),
            const SizedBox(height: 12),
            Text(talao.enviado
                ? 'A foto do talão deste pedido ($valor €) já está guardada '
                    'no servidor. Queres usar esta foto?'
                : 'A foto do talão deste pedido ($valor €) ficou guardada no '
                    'telemóvel e ainda não subiu. Queres usar esta foto?'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Tirar outra foto'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Usar esta foto'),
        ),
      ],
    ),
  );
}

/// Mostra modal para estafeta tirar foto do talão + digitar valor total.
/// Returns (File, totalCents) ou null se cancelado. Decisão G: só câmara.
Future<(File, int)?> _captureReceiptForV2(
    BuildContext context, OrderModel order,
    {double premioBalcao = 0}) async {
  final isCash = order.paymentMethod == PaymentMethod.cash;
  // Viagem 03/12: de que pedido é este talão, e os outros da mesma loja.
  final viagem = ViagemService.atual.value;
  final pedidoViagem = viagem.pedidos.length >= 2 ? viagem.pedido(order.id) : null;
  final outrosDaLoja = pedidoViagem == null
      ? const <ViagemPedido>[]
      : [
          for (final p in viagem.paragens)
            if (p.tipo == TipoParagem.compra && p.pedidos.any((x) => x.orderId == order.id))
              ...p.pedidos.where((x) => x.orderId != order.id && !x.compraFeita),
        ];
  return showModalBottomSheet<(File, int)>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) {
      // Só chega aqui o não-parceiro (useV2): mostra o NIF da fatura.
      return ReceiptCaptureSheet(
        isCash: isCash,
        orderId: order.id,
        // 14/11/2026 (B.6b): o mesmo número do cartão laranja e da lista.
        // 04/12/2026 (Bloco B): o prémio do check-in passa no balcão ao
        // custo do vale (no pedido vale 0 €).
        valorEstimado: order.items.isEmpty
            ? null
            : totalBalcao(
                    order.items.where((i) => i.purchaseStatus != 'unavailable'),
                    parceiro: order.isPartnerStore) +
                premioBalcao,
        lembrarSaco: precisaSacoViagem(order),
        pedidoViagem: pedidoViagem,
        outrosDaLoja: outrosDaLoja,
      );
    },
  );
}

/// Viagem 03/12: o pedido a que o talão fica ligado — letra, nome e itens.
class _TalaoDoPedido extends StatelessWidget {
  const _TalaoDoPedido({required this.pedido, this.discreto = false});

  final ViagemPedido pedido;
  final bool discreto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: discreto ? Colors.grey.shade100 : pedido.cor.withValues(alpha: 0.08),
        border: Border.all(color: discreto ? Colors.grey.shade300 : pedido.cor, width: discreto ? 1 : 2),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LetraPedido(letra: pedido.letra, cor: pedido.cor, tamanho: discreto ? 24 : 32),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Talão do ${pedido.rotulo}  ${pedido.codigo}',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: discreto ? 13 : 15)),
                if ((pedido.itensResumo ?? '').isNotEmpty)
                  Text(pedido.itensResumo!, style: TextStyle(fontSize: discreto ? 12 : 14)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Folha "Quanto pagaste na caixa?" (foto + valor). Pública só para o teste
/// de widget (28/10/2026): os avisos aparecem DENTRO dela.
@visibleForTesting
class ReceiptCaptureSheet extends StatefulWidget {
  const ReceiptCaptureSheet({
    super.key,
    required this.isCash,
    this.orderId,
    this.nifRpc,
    this.valorEstimado,
    this.lembrarSaco = false,
    this.pedidoViagem,
    this.outrosDaLoja = const [],
  });
  final bool isCash;

  /// Viagem 03/12: o pedido a que o talão vai ficar ligado (letra, nome,
  /// itens) e os outros da mesma loja por pagar — para não trocar talões
  /// (caso Fuku Sushi: o talão do sashimi ficou no pedido do nigiri).
  final ViagemPedido? pedidoViagem;
  final List<ViagemPedido> outrosDaLoja;

  /// 20/11/2026: restaurante não-parceiro — o valor escrito inclui o saco
  /// para viagem comprado ao balcão (é o que a Bora reembolsa).
  final bool lembrarSaco;

  /// 14/11/2026 (B.6b): valor de balcão estimado (base + opções), mostrado
  /// como ajuda por baixo do campo — o estafeta escreve o que pagou de facto.
  final double? valorEstimado;

  /// M1 08/11/2026: com o pedido, mostra o NIF da fatura (loja não-parceira).
  /// Sem ele (teste de widget) não chama o servidor.
  final String? orderId;

  /// Só para testes: lê o NIF sem o Supabase.
  final NifRpc? nifRpc;

  @override
  State<ReceiptCaptureSheet> createState() => _ReceiptCaptureSheetState();
}

class _ReceiptCaptureSheetState extends State<ReceiptCaptureSheet> {
  File? _photo;

  String? get _ajudaValor {
    final partes = [
      if (widget.valorEstimado != null)
        'Valor estimado: {0}'.trArgs([eur(widget.valorEstimado!)]),
      if (widget.lembrarSaco) 'Inclui o saco para viagem',
    ];
    return partes.isEmpty ? null : partes.join(' · ');
  }
  final _totalCtrl = TextEditingController();
  bool _submitting = false;

  /// 28/10/2026: os avisos ficam DENTRO da folha. Por SnackBar iam para o
  /// ecrã de trás, escondidos pela própria folha, e o "Confirmar" parecia
  /// não fazer nada (caso real "7. 88").
  String? _erroValor;
  String? _aviso;

  /// M10 09/11/2026: a caixa "Dei este NIF na caixa" (ou "Não consegui" com
  /// motivo) tem de ter resposta antes do "Confirmar" — só quando o servidor
  /// manda mostrar o NIF; sem rede ou loja parceira não trava nada.
  final _nifCaixa = NifCaixaController();

  @override
  void initState() {
    super.initState();
    // BUG I — rebuild on total text change para enable/disable Confirmar
    _totalCtrl.addListener(_onTotalChanged);
    _nifCaixa.addListener(_onTotalChanged);
    // F4 (2026-08-16, caso real do Valdemir): o Android pode MATAR o processo
    // enquanto a câmara está aberta ("o aplicativo falhou, reiniciou e
    // desligou") — a foto NÃO se perde: o SO devolve-a no arranque seguinte
    // via retrieveLostData e recuperamo-la aqui.
    unawaited(_recoverLostPhoto());
  }

  Future<void> _recoverLostPhoto() async {
    try {
      final lost = await SafeImagePicker.retrieveLostData();
      final f = lost.file;
      if (!lost.isEmpty && f != null && mounted && _photo == null) {
        setState(() => _photo = File(f.path));
        debugPrint('[bora-talao] foto recuperada após morte do processo');
      }
    } catch (e) {
      debugPrint('[bora-talao] retrieveLostData falhou: $e');
    }
  }

  void _onTotalChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _totalCtrl.removeListener(_onTotalChanged);
    _totalCtrl.dispose();
    _nifCaixa.removeListener(_onTotalChanged);
    _nifCaixa.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      !_submitting &&
      _photo != null &&
      _totalCtrl.text.trim().isNotEmpty &&
      !_nifCaixa.porResponder;

  Future<void> _takePhoto() async {
    try {
      final picked = await SafeImagePicker.pickImage(
        source: ImageSource.camera, // Decisão G — só câmara
        preferredCameraDevice: CameraDevice.rear,
        imageQuality: 80,
        maxWidth: 1600,
      );
      if (picked != null && mounted) {
        setState(() {
          _photo = File(picked.path);
          _aviso = null;
        });
      }
    } catch (e) {
      // F4 (2026-08-16): tag estável p/ adb logcat + mensagem com retry.
      debugPrint('[bora-talao] erro na câmara: $e');
      if (mounted) {
        setState(() =>
            _aviso = 'Não foi possível usar a câmara — tenta outra vez.');
      }
    }
  }

  /// Viagem 03/12: com outro pedido da mesma loja por pagar, confirma de
  /// quem é o talão ANTES de gravar. "É do outro" fecha a folha sem gravar.
  Future<void> _confirmarPedidoEEnviar() async {
    final este = widget.pedidoViagem;
    if (este == null || widget.outrosDaLoja.isEmpty) {
      _onSubmit();
      return;
    }
    final eDeste = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Este talão é do ${este.rotulo}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TalaoDoPedido(pedido: este),
            const SizedBox(height: 10),
            const Text('Não confundir com:',
                style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            for (final o in widget.outrosDaLoja) ...[
              _TalaoDoPedido(pedido: o, discreto: true),
              const SizedBox(height: 6),
            ],
          ],
        ),
        actions: [
          TextButton(
            key: const Key('talao_e_de_outro'),
            onPressed: () => Navigator.of(d).pop(false),
            child: const Text('Não, é de outro pedido'),
          ),
          FilledButton(
            key: const Key('talao_e_deste'),
            onPressed: () => Navigator.of(d).pop(true),
            child: Text('Sim, é do ${este.letra}'),
          ),
        ],
      ),
    );
    if (!mounted || eDeste == null) return;
    if (!eDeste) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        duration: Duration(seconds: 6),
        content: Text('Talão não gravado. Abre o separador do pedido certo '
            '(A, B, C) e tira lá a foto deste talão.'),
      ));
      return;
    }
    _onSubmit();
  }

  void _onSubmit() {
    // 28/10/2026: leitura tolerante ("7. 88", "7,88 €") e em cêntimos
    // inteiros — o double.tryParse falhava com o espaço.
    final cents = valorEmCentimos(_totalCtrl.text);
    if (cents == null) {
      setState(() => _erroValor =
          'Valor inválido. Escreve só o valor, por exemplo 7,88.');
      return;
    }
    if (_photo == null) {
      setState(() => _aviso = 'Tira a foto (talão, conta ou saco) primeiro.');
      return;
    }
    if (_nifCaixa.porResponder) {
      setState(() => _aviso = kAvisoNifPorResponder);
      return;
    }
    // M10: a resposta do NIF sobe em segundo plano (3 tentativas); o talão
    // segue já, com ou sem rede.
    final nif = _nifCaixa.resposta;
    if (widget.orderId != null && _nifCaixa.aplica && nif != null) {
      NifCaixaEnvio.emSegundoPlano(widget.orderId!, nif);
    }
    setState(() => _submitting = true);
    Navigator.of(context).pop<(File, int)>((_photo!, cents));
  }

  @override
  Widget build(BuildContext context) {
    // [08/10] O teclado empurra a folha (por fora); a barra de 3 botões do
    // Android fica DENTRO do fundo branco (o "Confirmar" do talão ficava por
    // baixo dela no edge-to-edge do Android 15). Com o teclado aberto a barra
    // está por baixo dele, por isso só se soma o que sobra.
    final mq = MediaQuery.of(context);
    final bottomInset = mq.viewInsets.bottom;
    final barra = mq.viewPadding.bottom > bottomInset
        ? mq.viewPadding.bottom - bottomInset
        : 0.0;
    // 25/10/2026 (Danilo): a Bora devolve o que pagaste DE FACTO na caixa,
    // não o preço do catálogo. Sem talão (ex.: Fuku Sushi), fotografa a
    // conta/o saco e escreve o valor real.
    final hint = widget.isCash
        ? 'Foto guardada para registo Bora (auditoria). Escreve o valor que pagaste de facto.'
        : 'A Bora devolve-te exatamente o valor que escreves: o que pagaste de facto na caixa, '
            'não o preço da app. A loja não deu talão? Fotografa a conta ou o saco e escreve o valor real.';
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + barra),
        // 28/10/2026: rola quando não cabe (teclado aberto, ecrã pequeno,
        // aviso a mais) — o "Confirmar" nunca fica cortado nem fora do toque.
        child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
              margin: const EdgeInsets.only(bottom: 16),
            ),
            if (widget.pedidoViagem != null) ...[
              _TalaoDoPedido(pedido: widget.pedidoViagem!),
              const SizedBox(height: 12),
            ],
            const Text(
              'Quanto pagaste na caixa?',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              hint,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              textAlign: TextAlign.center,
            ),
            if (widget.orderId != null) ...[
              const SizedBox(height: 12),
              DriverInvoiceNifCard(
                orderId: widget.orderId!,
                caixa: _nifCaixa,
                rpc: widget.nifRpc,
              ),
            ],
            const SizedBox(height: 16),
            GestureDetector(
              onTap: _takePhoto,
              child: Container(
                height: 160,
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: _photo == null
                    ? const Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.camera_alt, size: 36),
                            SizedBox(height: 8),
                            Text('Foto do talão (ou da conta / do saco)'),
                          ],
                        ),
                      )
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child:
                            Image(
                                image: boraLocalImage(_photo!.path),
                                fit: BoxFit.cover),
                      ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('fld_valor_talao'),
              controller: _totalCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              // Só dígitos e UM separador (vírgula ou ponto), até 2 casas.
              inputFormatters: const [ValorEmEurosInputFormatter()],
              onChanged: (_) {
                if (_erroValor != null) setState(() => _erroValor = null);
              },
              decoration: InputDecoration(
                labelText: 'Valor que pagaste de facto (€)',
                helperText: _ajudaValor,
                prefixIcon: const Icon(Icons.euro),
                border: const OutlineInputBorder(),
                errorText: _erroValor,
              ),
            ),
            const SizedBox(height: 16),
            if (_aviso != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _aviso!,
                  key: const Key('aviso_talao'),
                  style: TextStyle(
                    color: Colors.red.shade700,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ElevatedButton.icon(
              // BUG I — disabled até foto + valor preenchidos
              onPressed: _canSubmit ? _confirmarPedidoEEnviar : null,
              icon: _submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.check),
              label: Text(_submitting
                  ? 'A enviar...'
                  : (widget.pedidoViagem == null
                      ? 'Confirmar'
                      : 'Este talão é do ${widget.pedidoViagem!.rotulo}'
                          '${(widget.pedidoViagem!.itensResumo ?? '').isEmpty ? '' : ' (${widget.pedidoViagem!.itensResumo})'}')),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green.shade600,
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.grey.shade300,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
            // BUG I — texto helper quando disabled
            if (!_canSubmit && !_submitting)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _photo == null
                      ? 'Tira a foto (talão, conta ou saco) para continuar'
                      : _totalCtrl.text.trim().isEmpty
                          ? 'Escreve o valor que pagaste de facto'
                          : kAvisoNifPorResponder,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey.shade600,
                    fontStyle: FontStyle.italic,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancelar'),
            ),
          ],
        )),
      ),
    );
  }
}
