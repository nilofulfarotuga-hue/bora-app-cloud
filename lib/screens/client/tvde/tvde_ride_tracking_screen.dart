import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/app_colors.dart';
import '../../../config/app_spacing.dart';
import '../../../config/bora_tema.dart';
import '../../../models/tvde_cancel_quote.dart';
import '../../../models/tvde_dest_change.dart';
import '../../../models/tvde_fare_view.dart';
import '../../../models/tvde_ride.dart';
import '../../../widgets/tvde/recibo_pago.dart';
import '../../../widgets/tvde/recibo_viagem_sheet.dart';
import '../../../widgets/tvde/tvde_cancel_dialog.dart';
import '../../../services/directions_service.dart';
import '../../../services/driver_live_feed.dart';
import '../../../services/payment_service.dart';
import '../../../services/tvde_arriving_notice.dart';
import '../../../services/tvde_eta_display.dart';
import '../../../services/tvde_partilha_service.dart';
import '../../../services/tvde_posicao_ao_vivo.dart';
import '../../../stores/tvde_chat_store.dart';
import '../../../stores/tvde_store.dart';
import '../../../utils/euros.dart';
import '../../../utils/map_utils.dart';
import '../../../utils/marcador_animado.dart';
import '../../../utils/rastreio_interpolacao.dart' show AmostraPosicao;
import '../../../utils/tvde_sinal_motorista.dart';
import '../../../utils/tvde_stops_route.dart';
import '../../../widgets/address_autocomplete_field.dart';
import '../../../widgets/partilhar_localizacao_card.dart';
import '../../../widgets/bora/bora.dart';
import '../../../widgets/private_bucket_image.dart';
import '../../../widgets/tvde/tvde_roundtrip_driver_notice.dart';
import '../../../widgets/tvde/tvde_sos_button.dart';
import '../../shared/tvde_chat_screen.dart';
import 'ride_mbway_waiting_dialog.dart';
import 'tvde_dest_change_sheet.dart';
import 'tvde_queixas_screen.dart';
import 'tvde_rate_screen.dart';

import '../../../l10n/tr.dart';
import '../../../models/ride_kind.dart';
import '../../../utils/ride_kind_context.dart';

/// TVDE — Mapa em tempo real do estado da corrida (reusa google_maps_flutter,
/// o mesmo stack de mapa do delivery). Consome o realtime de tvde_rides
/// produzido pela Fase 2.
///
/// 17/10/2026 (cancelamento tardio): o diálogo de cancelar mostra o valor que
/// o SERVIDOR vai cobrar (`tvde_cancel_quote`, janela grátis contada desde o
/// motorista aceitar) e, depois de cancelar, diz o que foi mesmo cobrado.
class TvdeRideTrackingScreen extends StatefulWidget {
  const TvdeRideTrackingScreen({super.key});

  @override
  State<TvdeRideTrackingScreen> createState() => _TvdeRideTrackingScreenState();
}

class _TvdeRideTrackingScreenState extends State<TvdeRideTrackingScreen>
    with WidgetsBindingObserver {
  GoogleMapController? _map;
  LatLng? _driverPos;
  String? _driverName;
  double? _driverRating;
  // D1/D — cartão completo do motorista para o passageiro.
  String? _driverPhotoUrl;
  String? _driverCar; // marca/modelo
  String? _driverCarColor;
  String? _driverPlate;
  String? _driverPhone; // E — botão ligar
  int? _driverRatingsCount; // nº de avaliações (vem da RPC do cartão)

  // [Conformidade TVDE · 30/09] Identificação legal no cartão (Lei 45/2018,
  // art. 19.º, versão da Lei 59/2026) — colunas novas de
  // `tvde_ride_driver_card`. Só informação: null → a linha não aparece.
  String? _driverCmtvde; // n.º do certificado de motorista TVDE
  String? _driverVehiclePhoto; // URL http ou caminho no bucket driver-documents
  int? _driverSeats;
  int? _driverYear;
  String? _driverOperador;
  bool _driverFalaPortugues = false;
  Timer? _driverPoll;
  bool _navigatedToRate = false;

  /// [Rastreio em tempo real · 07/10] O carro no mapa: interpolação, rumo e
  /// "nunca para trás" vivem no `MarcadorAnimado` (regra partilhada).
  late final MarcadorAnimado _carro = MarcadorAnimado(onFrame: _onCarroFrame);
  DriverLiveFeed? _feed;
  String? _feedDriverId;

  /// [A2 · 21/10] Carro a deslizar: a posição chega também pelo canal PRIVADO
  /// da corrida (Realtime broadcast, de 2 em 2 s). Só mexe no marcador — o
  /// mapa não se redesenha e a rota não se refaz. Sem canal, o [_feed] e o
  /// poll continuam como sempre (as duas portas dão no mesmo [_carro]).
  late final SincronizadorPosicaoAoVivo _posAoVivo = SincronizadorPosicaoAoVivo(
    onAmostra: (a) {
      if (!mounted) return;
      final r = context.read<TvdeStore>().activeRide;
      if (r == null || r.driverId == null) return;
      _setDriverPosDoCanal(a);
    },
  );
  final FonteDoCarro _fonteCarro = FonteDoCarro();

  /// [Pontinho azul · 07/10] Partilhar a minha posição com o motorista.
  PartilharLocalizacaoController? _partilha;

  // ── [TVDE 05/09 · 1A] Cartão do motorista pela RPC ────────────────────────
  // A RLS de `public.drivers` só deixa ler a própria linha (ou admin) — e bem:
  // essa tabela tem IBAN, NIF, morada e documento de identidade. O SELECT que
  // aqui estava devolvia SEMPRE vazio ao cliente e o erro morria num catch
  // mudo: nem carro no mapa, nem nome, nem matrícula, nem ETA. O cartão
  // PÚBLICO vem agora de `tvde_ride_driver_card` (SECURITY DEFINER), que só
  // responde ao cliente daquela corrida.
  int _driverPollSeconds = 5; // fallback; vem de tvde_driver_card_poll_seconds
  int _driverCardFails = 0;
  bool _driverCardDegraded = false; // ≥3 falhas → dizê-lo ao cliente

  /// Direção de marcha do carro (graus). Preferimos o `heading` do
  /// dispositivo; sem ele (ou parado) cai no `_bearing` calculado entre as
  /// duas últimas posições. Suavizado para o carrinho não tremer no mapa.
  double? _driverHeading;
  double? _driverSpeedKmh;

  // ── [TVDE 05/09 · 2C] Sinal velho tem de se ver ───────────────────────────
  // A RPC já devolvia `location_updated_at` e ninguém a lia: um motorista com
  // o GPS morto ficava igualzinho a um motorista parado no semáforo, e o
  // cliente não tinha como perceber a diferença. Agora: passados
  // `tvde_driver_stale_seconds` a animação pára e o carro esbate-se; passados
  // `tvde_driver_lost_seconds` deixa de se fingir que há posição fiável.
  /// Quando o motorista mandou a última posição (hora do SERVIDOR).
  DateTime? _driverFixAt;
  int _staleSeconds = 45; // fallback; vem de tvde_driver_stale_seconds
  int _lostSeconds = 180; // fallback; vem de tvde_driver_lost_seconds

  /// [PADRAO_BORA 3.13 · 05/09] Guarda LOCAL das acções deste ecrã (cancelar,
  /// pagar de novo, tentar de novo). Substitui o `busy` GLOBAL do `TvdeStore`,
  /// que dezenas de operações mexem — incluindo o poll do cartão do motorista,
  /// que corre de 4 em 4 segundos neste mesmo ecrã.
  bool _accaoEmCurso = false;

  Future<void> _comGuarda(Future<void> Function() accao) async {
    if (_accaoEmCurso) return;
    setState(() => _accaoEmCurso = true);
    try {
      await accao();
    } finally {
      // Reposto também em erro: um botão a rodar para sempre é o mesmo
      // defeito por outra porta.
      if (mounted) setState(() => _accaoEmCurso = false);
    }
  }

  /// Carrinho azul visto de cima (desenhado em código — não há asset).
  /// Null na Web: `BitmapDescriptor.bytes` não existe lá.
  BitmapDescriptor? _carIcon;

  /// [1B · 05/09] Pinos NUMERADOS das paradas, desenhados em código (o
  /// `BitmapDescriptor` da Google não sabe escrever números). Chave:
  /// `'<seq>|<jáAlcançada>'`. Vazio na Web — lá cai no marker nativo.
  final Map<String, BitmapDescriptor> _stopIcons = {};

  // ── [TVDE 05/09 · 2A/2B/2C] ETA ───────────────────────────────────────────
  /// ETA sem rota real (distância a direito ÷ velocidade média). Serve para
  /// mostrar sempre um número, mas não é fiável ao ponto de prometer chegada —
  /// por isso não dispara o aviso do 2C.
  bool _etaIsRough = false;

  /// [Sobreposição 14/09 · Bloco C] Em fila (back-to-back): o ETA vem do
  /// servidor (`tvde_ride_queue_info`) e SOMA o que falta da corrida que o
  /// motorista leva + o caminho do destino dela até à recolha desta. Real
  /// (sem desconto); o desconto de apresentação entra em `_etaShownMinutes`.
  int? _queueEtaMinutes;

  /// Regra do Danilo: o número MOSTRADO é menor que o real. Fallbacks aqui,
  /// verdade em `platform_settings` (categoria `eta`).
  int _etaDiscountPct = kTvdeEtaClientDiscountPct;
  int _etaDiscountMaxMin = kTvdeEtaClientDiscountMaxMin;
  int _etaFloorMin = kTvdeEtaClientFloorMin;
  int _etaArrivingMin = 2; // tvde_eta_arriving_push_min

  /// Marca do aviso "está quase a chegar" — uma vez por corrida.
  String? _arrivingNotifiedRideId;

  /// [Item I] chat da corrida — ouvido para o badge de nao-lidas (lado cliente).
  TvdeChatStore? _chatStore;
  String? _chatRideId;

  /// [botoes-navbar-eta 31/08] Velocidade média do fallback do ETA — vem de
  /// `platform_settings.eta_avg_speed_kmh` (o Danilo afina no admin), nunca
  /// cravada. 28 é só o fallback de arranque/offline.
  int _etaSpeedKmh = 28;

  /// ETA da ROTA do motorista (a mesma polyline desenhada): duração devolvida
  /// pelo Directions + de onde/quando foi pedida. Enquanto fresca é a fonte
  /// do ETA; velha (>45 s ou carro >150 m do ponto do pedido) cai no fallback
  /// distância ÷ velocidade — o número nunca congela.
  double? _driverRouteEtaMin;
  DateTime? _driverRouteEtaAt;
  LatLng? _driverRouteEtaFrom;

  /// [04/10 · corrida 0d979026] Para que FASE foi pedida a rota acima (true =
  /// já em viagem, ao destino). Sem isto, no instante em que o motorista
  /// iniciava a viagem o ecrã lia a duração da rota até à RECOLHA (carro
  /// parado à porta, rota ainda "fresca") como ETA ao destino: "Chegas ao
  /// destino em ~1 min" numa viagem que estava a começar.
  bool? _driverRouteEtaEmViagem;

  // ── B2 — rota real grossa recolha→destino (mesmo DirectionsService/chave). ──
  final DirectionsService _directions = DirectionsService();
  Set<Polyline> _routePolys = <Polyline>{};
  String? _routeKey;

  // ── [Bloco 5, 30/08] rota do MOTORISTA (→recolha antes de embarcar,
  // →destino em viagem), estilo Uber. Refaz-se quando a fase muda, quando
  // entra/sai uma parada [1B · 05/09], ou quando o carro se afasta ≥120 m do
  // ponto onde a rota foi traçada (poupa Directions).
  Set<Polyline> _driverRoutePolys = <Polyline>{};
  LatLng? _driverRouteFrom;
  String _driverRouteKey = '';

  /// [2A · 05/09] Os MESMOS pontos da linha acima, em `latlong2` — é sobre
  /// esta lista que o carro anda (`passosSobreRota`). Guardada à parte para
  /// não andar a desconverter a polilinha da Google a cada leitura de GPS.
  List<ll.LatLng> _driverRouteLL = const [];

  // ── Heading-up (paridade com o mapa do motorista) ─────────────────────────
  // Câmara estilo Waze: segue o carro com zoom/tilt de navegação e RODA
  // (bearing) conforme a direção de marcha, calculada pelo delta de posições
  // do poll (≥5 m para não amplificar ruído de GPS) — mesmo padrão do
  // tvde_driver_home_screen [Item G]. Valores espelham platform_settings
  // (tvde_nav_zoom / tvde_nav_tilt); leitura dinâmica pendente, como no
  // ecrã do motorista.
  static const double _kNavZoom = 17.5;
  static const double _kNavTilt = 45.0;

  // ── [2B · 05/09] Ritmo da animação do carro ───────────────────────────────
  // [07/10] Mudou-se para `InterpoladorDePosicao` (chão 240 ms, 12 passos
  // mínimos a ~80 ms, duração = intervalo real entre amostras, tecto 2× o
  // poll). Aqui fica só o rumo que a câmara heading-up usa.
  double _bearing = 0;
  bool _followCam = true; // gesto do utilizador pausa; botão mira religa
  bool _progCamMove = false;

  // ── [CAMPO-02 · Feature 1] Paradas adicionais ─────────────────────────────
  List<TvdeRideStop> _stops = const [];
  int _maxStops = 2; // fallback; sobrescrito por platform_settings
  int _stopFeeCents = 200; // taxa cliente por parada (fallback)
  int _stopTimerSeconds = 120; // espera gratuita informativa por parada
  int _cancelGraceSeconds = 180; // [F2] janela grátis de cancelamento (fallback)
  int _packageCents = TvdeRoundtripPrice.fallbackCents;
  Timer? _stopsTicker; // 1s: repinta countdowns + recarrega paradas a cada 5s
  int _stopsTick = 0;
  bool _addingStop = false;

  // ── [Mudar destino 30/09] ─────────────────────────────────────────────────
  bool _destChangeEnabled = false; // platform_settings.tvde_dest_change_enabled
  bool _changingDest = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Espelho do servidor logo ao abrir: o objeto em memória pode estar velho
    // (ex.: corrida entretanto cancelada noutro device / pelo cron).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final store = context.read<TvdeStore>();
      // [04/10] Ecrã aberto com o store vazio (app recarregada a meio da
      // corrida, ex.: separador do Safari no iPhone): vai buscar a corrida
      // viva ao servidor em vez de ficar parado em "Sem corrida ativa".
      if (store.activeRide == null) {
        store.loadActiveRide();
      } else {
        store.refreshActiveRide();
      }
    });
    _restartDriverPoll();
    _loadCarIcon();
    _stopsTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _stopsTick++;
      if (_stopsTick % 5 == 0) _loadStops();
      // [2C] Sinal velho: parar a animação (um carro a deslizar com o GPS
      // morto é uma mentira em movimento) e repintar, porque o "há X" conta
      // sozinho — não chega nenhum evento para o atualizar.
      final velho = _sinalVelho;
      if (velho) _carro.pararAnimacao();
      // repinta os countdowns de espera (só quando há paradas alcançadas)
      if (velho || _stops.any((s) => s.reached)) setState(() {});
    });
    _loadStopSettings();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadStops());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Voltar ao foreground → reatar o realtime (o canal pode ter morrido em
    // silêncio no background — a tela da Sandra ficou presa em "à procura" a
    // 30/08) E rebuscar a corrida no servidor. Um estado terminal que chegue
    // por aqui faz a tela sair sozinha (build já trata isCancelled/isFinished).
    if (state == AppLifecycleState.resumed && mounted) {
      final store = context.read<TvdeStore>();
      store.reattachActiveRide();
      // MB Way de pacote pendente? Retomar a ativação em fundo (idempotente).
      unawaited(store.resumePendingRoundtripActivation());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _driverPoll?.cancel();
    _carro.dispose();
    final feed = _feed;
    _feed = null;
    if (feed != null) unawaited(feed.parar());
    unawaited(_posAoVivo.parar());
    _partilha?.dispose();
    _stopsTicker?.cancel();
    _map?.dispose();
    _directions.dispose();
    if (_chatRideId != null) _chatStore?.unlisten(_chatRideId!);
    super.dispose();
  }

  /// [05/09] O intervalo do poll deixa de estar cravado nos 5 s — vem de
  /// `tvde_driver_card_poll_seconds` (4 s hoje). Idempotente: cancela o timer
  /// anterior antes de abrir outro.
  void _restartDriverPoll() {
    _driverPoll?.cancel();
    final s = _driverPollSeconds < 1 ? 1 : _driverPollSeconds;
    _driverPoll = Timer.periodic(Duration(seconds: s), (_) => _pollDriver());
  }

  Future<void> _loadStopSettings() async {
    unawaited(RastreioSettings.carregar());
    final store = context.read<TvdeStore>();
    final max = await store.getSettingInt('tvde_max_stops', 2);
    final destOn = await store.getSettingBool('tvde_dest_change_enabled', false);
    final fee = await store.getSettingInt('tvde_stop_fee_cents', 200);
    final timer = await store.getSettingInt('tvde_stop_timer_seconds', 120);
    final grace = await store.getSettingInt('cancel_grace_seconds', 180);
    final etaSpeed = await store.getSettingInt('eta_avg_speed_kmh', 28);
    // [05/09] cadência do cartão do motorista + regra do ETA mostrado.
    final pollS = await store.getSettingInt(
        'tvde_driver_card_poll_seconds', _driverPollSeconds);
    final etaPct = await store.getSettingInt(
        'tvde_eta_client_discount_pct', kTvdeEtaClientDiscountPct);
    final etaCut = await store.getSettingInt(
        'tvde_eta_client_discount_max_min', kTvdeEtaClientDiscountMaxMin);
    final etaFloor = await store.getSettingInt(
        'tvde_eta_client_floor_min', kTvdeEtaClientFloorMin);
    final arriving =
        await store.getSettingInt('tvde_eta_arriving_push_min', _etaArrivingMin);
    // [2C · 05/09] Idade da posição a partir da qual se avisa o cliente.
    final stale =
        await store.getSettingInt('tvde_driver_stale_seconds', _staleSeconds);
    final lost =
        await store.getSettingInt('tvde_driver_lost_seconds', _lostSeconds);
    final ride = store.activeRide;
    final pkg = ride != null
        ? await TvdeRoundtripPrice.loadForRide(store, ride)
        : TvdeRoundtripPrice.fallbackCents;
    if (mounted) {
      final pollMudou = pollS > 0 && pollS != _driverPollSeconds;
      setState(() {
        _maxStops = max;
        _destChangeEnabled = destOn;
        _stopFeeCents = fee;
        _stopTimerSeconds = timer;
        _cancelGraceSeconds = grace;
        _packageCents = pkg;
        if (etaSpeed > 0) _etaSpeedKmh = etaSpeed;
        if (pollS > 0) _driverPollSeconds = pollS;
        _etaDiscountPct = etaPct;
        _etaDiscountMaxMin = etaCut;
        _etaFloorMin = etaFloor;
        _etaArrivingMin = arriving;
        // "Perdido" tem de ser DEPOIS de "velho": settings trocadas no admin
        // não podem pôr o ecrã a dizer as duas coisas ao mesmo tempo.
        if (stale > 0) _staleSeconds = stale;
        if (lost > _staleSeconds) _lostSeconds = lost;
      });
      if (pollMudou) _restartDriverPoll();
    }
  }

  Future<void> _loadStops() async {
    final ride = context.read<TvdeStore>().activeRide;
    if (ride == null) return;
    final stops = await context.read<TvdeStore>().fetchRideStops(ride.id);
    if (mounted) setState(() => _stops = stops);
    unawaited(_loadStopIcons());
  }

  // ── [TVDE 05/09 · 2C] Idade da posição do motorista ───────────────────────

  /// Segundos desde a última posição do motorista. Null = nunca houve posição
  /// (aí não há carro no mapa e não há nada a dizer sobre a idade dele).
  /// Relógio do telemóvel adiantado em relação ao servidor daria idade
  /// negativa — trava-se em 0 em vez de mostrar disparate.
  /// A conta vive em `lib/utils/tvde_sinal_motorista.dart` — pura, com o
  /// relógio injectável, para poder ser exercitada por um teste directo sem
  /// device nem mapa. Aqui só se lhe passa a hora e os limites das settings.
  int? get _segundosDesdeFix => segundosDesdeFix(_driverFixAt);

  EstadoSinalMotorista get _estadoSinal => estadoDoSinal(
        _driverFixAt,
        staleSeconds: _staleSeconds,
        lostSeconds: _lostSeconds,
      );

  /// Posição velha: pára a animação e esbate o carro.
  bool get _sinalVelho =>
      _estadoSinal == EstadoSinalMotorista.velho ||
      _estadoSinal == EstadoSinalMotorista.perdido;

  /// Posição perdida: já não se finge que o ponto no mapa é o motorista.
  bool get _sinalPerdido => _estadoSinal == EstadoSinalMotorista.perdido;

  /// [1B · 05/09] Gera (uma vez por combinação) o pino numerado de cada parada.
  /// Só o número muda de parada para parada, e só o tom muda quando ela é
  /// alcançada — por isso a chave é `'<seq>|<alcançada>'` e o mapa não cresce.
  Future<void> _loadStopIcons() async {
    if (kIsWeb || !mounted) return;
    var novos = false;
    for (final s in _stops) {
      final chave = '${s.seq}|${s.reached}';
      if (_stopIcons.containsKey(chave)) continue;
      try {
        final bytes = await _createStopIcon(s.seq, alcancada: s.reached);
        _stopIcons[chave] = BitmapDescriptor.bytes(bytes);
        novos = true;
      } catch (_) {/* fallback: marker nativo (ver _markers) */}
    }
    if (novos && mounted) setState(() {});
  }

  /// Cliente adiciona uma parada no meio da corrida (abre pesquisa de morada).
  Future<void> _addStop(TvdeRide ride) async {
    if (_addingStop) return;
    final picked = await showModalBottomSheet<_PickedStop>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.tema.superficie,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const _AddStopSheet(),
    );
    if (picked == null || !mounted) return;

    // Corrida paga no app: os €2 pagam-se NA HORA e a parada só entra depois de
    // o pagamento confirmar. Em dinheiro o motorista cobra tudo no fim.
    if (ride.isPaidOnline) {
      await _addStopPaid(ride, picked);
      return;
    }

    setState(() => _addingStop = true);
    try {
      await context.read<TvdeStore>().addStop(
            ride.id,
            lat: picked.lat,
            lng: picked.lng,
            label: picked.label,
          );
      await _loadStops();
    } catch (e) {
      if (mounted) {
        final msg = e.toString().contains('max_stops_reached')
            ? 'Já atingiste o máximo de {0} paragens.'.trArgs([_maxStops])
            : 'Não foi possível adicionar a paragem.';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(msg)));
      }
    } finally {
      if (mounted) setState(() => _addingStop = false);
    }
  }

  /// Parada numa corrida **paga online** (cartão ou MB Way): confirma o valor,
  /// cobra, e só adiciona a parada quando o pagamento passar.
  Future<void> _addStopPaid(TvdeRide ride, _PickedStop picked) async {
    final method = ride.paymentMethod == 'mbway' ? 'mbway' : 'card';

    // 1. Folha de confirmação (com o número MB Way quando é esse o método).
    final confirmed = await showModalBottomSheet<_StopPayConfirm>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.tema.superficie,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _StopPayConfirmSheet(
        label: picked.label,
        feeCents: _stopFeeCents,
        method: method,
        initialPhone: Supabase.instance.client.auth.currentUser?.phone ?? '',
      ),
    );
    if (confirmed == null || !mounted) return;

    setState(() => _addingStop = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final store = context.read<TvdeStore>();
      final res = await store.chargeStop(
        ride.id,
        method: method,
        lat: picked.lat,
        lng: picked.lng,
        label: picked.label,
        mbwayPhone: method == 'mbway' ? confirmed.phone : null,
      );
      final piId = res['paymentIntentId'] as String?;
      if (piId == null) throw Exception('sem_payment_intent');
      final amountEur = ((res['amountCents'] as num?)?.toInt() ?? _stopFeeCents) / 100;

      Map<String, dynamic>? outcome;
      bool paid = false;

      if (method == 'card') {
        // Cartão: folha da Stripe → uma única confirmação.
        final clientSecret = res['clientSecret'] as String?;
        if (clientSecret == null) throw Exception('sem_client_secret');
        await PaymentService().processPayment(clientSecret);
        outcome = await store.confirmStopPayment(piId);
        paid = outcome?['succeeded'] == true;
      } else {
        // MB Way: sem folha da Stripe — confirma-se na app do banco e nós
        // fazemos poll (3 s até 120 s), igual ao da corrida.
        if (!mounted) return;
        final ok = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => TvdeRideMbwayWaitingDialog.forStop(
            paymentIntentId: piId,
            amountEur: amountEur,
            onResponse: (r) => outcome = r,
          ),
        );
        paid = ok == true;
      }

      await _loadStops();
      if (!mounted) return;

      if (paid) {
        messenger.showSnackBar(
          SnackBar(content: Text('Paragem adicionada.'.tr)),
        );
      } else if (outcome?['refunded'] == true) {
        messenger.showSnackBar(SnackBar(
          content: Text('Pagamento devolvido — não foi possível adicionar a paragem. {0}'.trArgs([_stopErrorPt(outcome?['error']?.toString())])),
        ));
      } else {
        messenger.showSnackBar(SnackBar(
          content: Text('Não recebemos a confirmação do pagamento. A paragem não foi adicionada.'.tr),
        ));
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(_stopErrorPt(e.toString()))),
        );
      }
    } finally {
      if (mounted) setState(() => _addingStop = false);
    }
  }

  /// [Mudar destino 30/09] Escolhe a morada → pede a cotação ao servidor →
  /// mostra destino, km, preço novo e a diferença → só com "Aceitar" pede a
  /// mudança. Cartão/MB Way: cobra primeiro (Edge `tvde-payment`), e o destino
  /// só muda com o pagamento confirmado. Dinheiro: muda já e o motorista cobra
  /// a diferença no fim.
  Future<void> _changeDest(TvdeRide ride) async {
    if (_changingDest) return;
    final picked = await showModalBottomSheet<_PickedStop>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.tema.superficie,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _AddStopSheet(
        title: 'Mudar destino'.tr,
        subtitle: 'Escolhe o destino novo. Vês o preço antes de confirmar.'.tr,
        fieldLabel: 'Destino novo'.tr,
        icon: Icons.edit_location_alt_outlined,
      ),
    );
    if (picked == null || !mounted) return;

    setState(() => _changingDest = true);
    final messenger = ScaffoldMessenger.of(context);
    final store = context.read<TvdeStore>();
    try {
      // Regra 1: os km (feitos desde a recolha + rota do carro ao destino
      // novo) são calculados no SERVIDOR (Edge tvde-dest-change, Google).
      final quote = await store.quoteDestChange(ride.id,
          lat: picked.lat, lng: picked.lng, label: picked.label);
      if (!mounted) return;

      final method = ride.paymentMethod;
      final decision = await showModalBottomSheet<TvdeDestChangeDecision>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: context.tema.superficie,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (_) => TvdeDestChangeSheet(
          quote: quote,
          destLabel: picked.label,
          method: method,
          initialPhone: Supabase.instance.client.auth.currentUser?.phone ?? '',
        ),
      );
      // Sem "Aceitar", nada muda (Lei 45/2018 art. 15.º n.º 4).
      if (decision == null || !mounted) return;

      final res = await store.requestDestChange(ride.id,
          quote: quote, lat: picked.lat, lng: picked.lng, label: picked.label);

      var mudou = res['estado'] == 'aplicada';
      Map<String, dynamic>? outcome;
      if (res['needs_payment'] == true) {
        final changeId = res['change_id']?.toString() ?? '';
        final pmethod = method == 'mbway' ? 'mbway' : 'card';
        try {
          final charge = await store.chargeDestChange(changeId,
              method: pmethod,
              mbwayPhone: pmethod == 'mbway' ? decision.phone : null);
          final piId = charge['paymentIntentId'] as String?;
          if (piId == null) throw Exception('sem_payment_intent');
          final amountEur = ((charge['amountCents'] as num?)?.toInt() ??
                  quote.clientDiffCents) /
              100;
          if (pmethod == 'card') {
            final clientSecret = charge['clientSecret'] as String?;
            if (clientSecret == null) throw Exception('sem_client_secret');
            await PaymentService().processPayment(clientSecret);
            outcome = await store.confirmDestChangePayment(piId);
            mudou = outcome?['succeeded'] == true;
          } else {
            if (!mounted) return;
            final ok = await showDialog<bool>(
              context: context,
              barrierDismissible: false,
              builder: (_) => TvdeRideMbwayWaitingDialog.forDestChange(
                paymentIntentId: piId,
                amountEur: amountEur,
                onResponse: (r) => outcome = r,
              ),
            );
            mudou = ok == true;
          }
        } catch (e) {
          debugPrint('TvdeRideTracking._changeDest pagamento => $e');
          mudou = false;
        }
        // Sem pagamento o destino não muda: a proposta fica recusada.
        if (!mudou && changeId.isNotEmpty) {
          await store.cancelDestChange(changeId);
        }
      }

      if (!mounted) return;
      if (mudou) {
        messenger.showSnackBar(SnackBar(
          content: Text(quote.isFree
              ? 'Destino mudado. O preço fica igual.'.tr
              : 'Destino mudado. Pagas mais {0}.'
                  .trArgs([TvdeDestChangeQuote.eur(quote.clientDiffCents)])),
        ));
      } else if (outcome?['refunded'] == true) {
        messenger.showSnackBar(SnackBar(
          content: Text('Pagamento devolvido — o destino não mudou.'.tr),
        ));
      } else {
        messenger.showSnackBar(SnackBar(
          content: Text(
              'Não recebemos a confirmação do pagamento. O destino não mudou.'.tr),
        ));
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
            SnackBar(content: Text(_destChangeErrorPt(e.toString()))));
      }
    } finally {
      if (mounted) setState(() => _changingDest = false);
    }
  }

  /// Códigos de erro do servidor → PT-PT.
  String _destChangeErrorPt(String raw) {
    if (raw.contains('dest_change_price_changed')) {
      return 'O preço mudou entretanto. Abre outra vez para veres o preço novo.'.tr;
    }
    if (raw.contains('invalid_ride_state_for_dest_change')) {
      return 'A corrida já não permite mudar o destino.'.trK(context.tvdeKind);
    }
    if (raw.contains('dest_change_disabled')) {
      return 'Mudar destino não está disponível de momento.'.tr;
    }
    if (raw.contains('driver_position_stale')) {
      return 'Ainda não temos a posição do carro. Tenta daqui a um minuto.'.tr;
    }
    if (raw.contains('route_failed') || raw.contains('route_not_computed')) {
      return 'Não conseguimos calcular a rota até esse destino. Tenta outra vez.'.tr;
    }
    if (raw.contains('dest_too_far')) {
      return 'Esse destino fica demasiado longe.'.tr;
    }
    if (raw.contains('card_payments_not_enabled')) {
      return 'Os pagamentos no cartão estão desativados de momento.'.tr;
    }
    return 'Não foi possível mudar o destino.'.tr;
  }


  /// Traduz os códigos de erro da Edge Function para PT-PT.
  String _stopErrorPt(String? raw) {
    final e = raw ?? '';
    if (e.contains('max_stops_reached')) {
      return 'Já atingiste o máximo de {0} paragens.'.trArgs([_maxStops]);
    }
    if (e.contains('invalid_ride_state_for_stop')) {
      return 'A corrida já não permite adicionar paragens.'.trK(context.tvdeKind);
    }
    if (e.contains('card_payments_not_enabled')) {
      return 'Os pagamentos no cartão estão desativados de momento.'.tr;
    }
    if (e.contains('below_minimum')) {
      return 'Valor abaixo do mínimo aceite pelo pagamento.'.tr;
    }
    return 'Não foi possível adicionar a paragem.'.tr;
  }

  Future<void> _removeStop(TvdeRide ride, TvdeRideStop stop) async {
    try {
      await context.read<TvdeStore>().removeStop(ride.id, stop.id);
      await _loadStops();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível remover a paragem.'.tr)),
        );
      }
    }
  }

  /// B2 — traça a rota real recolha→destino (grossa). Uma vez por corrida.
  Future<void> _maybeFetchRoute(TvdeRide ride) async {
    // [1B · 05/09] A chave deixa de ser só a corrida: passa a mudar quando
    // entra ou sai uma parada. Sem isto, o cliente pagava €2 por uma paragem e
    // a linha grossa continuava a ir a direito ao destino, a contradizer a
    // linha do motorista — que desde hoje passa lá.
    // [Mudar destino 30/09] o destino entra na chave: mudou → linha nova.
    final chave = '${chaveFaseComStops(ride.id, emViagem: true, stops: _stops, maxStops: _maxStops)}'
        '|${ride.destLat},${ride.destLng}';
    if (_routeKey == chave) return;
    _routeKey = chave;
    try {
      final route = await _directions.fetchRoute(
        origin: ll.LatLng(ride.originLat, ride.originLng),
        destination: ll.LatLng(ride.destLat, ride.destLng),
        waypoints: waypointsDasStops(_stops, maxStops: _maxStops),
      );
      if (!mounted || route == null || route.points.isEmpty) return;
      setState(() {
        _routePolys = {
          Polyline(
            polylineId: const PolylineId('tvde_route'),
            points: route.points.toGMaps(),
            color: context.tema.marca,
            width: 12,
            startCap: Cap.roundCap,
            endCap: Cap.roundCap,
            jointType: JointType.round,
          ),
        };
      });
    } catch (_) {/* sem rota → mapa mantém-se sem a linha (fallback) */}
  }

  /// B5 — botão mira: recentra na posição do motorista (ou no ponto de
  /// recolha) com a câmara de navegação (zoom/tilt/bearing) e religa o follow.
  Future<void> _recenter(TvdeRide ride) async {
    final c = _map;
    if (c == null) return;
    final target = _driverPos ?? LatLng(ride.originLat, ride.originLng);
    _followCam = true;
    _progCamMove = true;
    try {
      await c.animateCamera(CameraUpdate.newCameraPosition(CameraPosition(
        target: target,
        zoom: _kNavZoom,
        tilt: _kNavTilt,
        bearing: _bearing,
      )));
    } finally {
      _progCamMove = false;
    }
  }

  /// Heading-up: a câmara segue o carro e roda com a direção de marcha.
  /// Só quando o follow está ativo — um gesto do utilizador no mapa pausa
  /// (para poder explorar) e a mira religa.
  Future<void> _followDriver(LatLng pos) async {
    final c = _map;
    if (c == null || !_followCam) return;
    _progCamMove = true;
    try {
      await c.animateCamera(CameraUpdate.newCameraPosition(CameraPosition(
        target: pos,
        zoom: _kNavZoom,
        tilt: _kNavTilt,
        bearing: _bearing,
      )));
    } finally {
      _progCamMove = false;
    }
  }

  /// C4 + [2A/2B · 05/09] + [Rastreio em tempo real · 07/10] — o carro deixa
  /// de saltar, de cortar esquinas, de andar PARA TRÁS e de apontar para
  /// norte a andar para sul.
  ///
  /// A regra inteira vive em `InterpoladorDePosicao`/`MarcadorAnimado`
  /// (partilhada com o rastreio da entrega e com o pontinho azul no mapa do
  /// condutor): uma amostra com `location_updated_at` mais antigo do que a
  /// última aceite é ignorada; o rumo vem do `heading` do aparelho e, com
  /// heading nulo/zero a andar, do rumo entre os dois últimos pontos; a
  /// animação dura o intervalo REAL entre amostras (com chão e tecto), e anda
  /// por cima da polilinha quando ela existe (`passosSobreRota`); sem rota,
  /// linha recta. Sinal velho → assenta sem animar.
  void _setDriverPos(AmostraPosicao amostra) {
    // [A2 · 21/10] Com o canal da corrida vivo, o marcador segue SÓ o canal
    // (um relógio de cada vez); a base/poll voltam a mandar quando ele cala.
    final base = _fonteCarro.chegouDaBase(DateTime.now());
    if (base == null) return;
    if (base) _carro.limpar(); // troca de fonte: assenta na posição nova
    _aplicarPosicao(amostra, _driverPollSeconds.clamp(1, 30) * 1000);
  }

  /// [A2 · 21/10] Posição vinda do canal privado da corrida (de 2 em 2 s).
  void _setDriverPosDoCanal(AmostraPosicao amostra) {
    if (_fonteCarro.chegouDoCanal(DateTime.now())) _carro.limpar();
    _aplicarPosicao(
        amostra, RastreioSettings.posAoVivoIntervaloSeconds.clamp(1, 10) * 1000);
  }

  void _aplicarPosicao(AmostraPosicao amostra, int intervaloEsperadoMs) {
    final aceite = _carro.aceitar(
      amostra,
      rota: _driverRouteLL,
      intervaloEsperadoMs: intervaloEsperadoMs,
      animar: !_sinalVelho,
    );
    if (!aceite) return; // mais antiga (ou repetida) do que a última: fora
    _driverSpeedKmh = amostra.velocidadeKmh;
    _driverFixAt = amostra.em;
    _followDriver(
        LatLng(amostra.ponto.latitude, amostra.ponto.longitude));
  }

  /// Um fotograma do carro → um `setState`. A câmara heading-up e o
  /// carrinho rodam com o mesmo rumo.
  void _onCarroFrame() {
    if (!mounted) return;
    final p = _carro.posicao;
    final r = _carro.rumo;
    setState(() {
      if (p != null) _driverPos = LatLng(p.latitude, p.longitude);
      if (r != null) {
        _driverHeading = r;
        _bearing = r;
      }
    });
  }

  /// [Rastreio em tempo real · 07/10] Canal Realtime na linha do condutor em
  /// `driver_locations` (filtro pelo `user_id` dele). O poll do cartão
  /// (`tvde_driver_card_poll_seconds`) fica como reserva — e é dele que vêm
  /// nome, carro e ETA. Enquanto a migração que abre a leitura ao cliente não
  /// estiver no ar, o canal fica mudo e o poll faz o trabalho todo, como hoje.
  void _sincronizarFeed(TvdeRide? ride) {
    // [A2 · 21/10] Abre/fecha o canal da corrida com a fase dela (fecha no fim).
    _posAoVivo.ligado = RastreioSettings.posAoVivoEnabled;
    _posAoVivo.sincronizar(rideId: ride?.id, status: ride?.status);
    final id = ride != null && (ride.isAssigned || ride.isInProgress)
        ? ride.driverId
        : null;
    if (id == _feedDriverId) return;
    final velho = _feed;
    _feed = null;
    _feedDriverId = id;
    if (velho != null) unawaited(velho.parar());
    _carro.limpar();
    if (id == null) return;
    _feed = DriverLiveFeed(
      driverUserId: id,
      onAmostra: (a) {
        if (!mounted) return;
        final r = context.read<TvdeStore>().activeRide;
        if (r == null || r.driverId != id) return;
        _setDriverPos(a);
        _maybeFetchDriverRoute(
            r, LatLng(a.ponto.latitude, a.ponto.longitude));
      },
    )..iniciar();
  }

  /// (d) Tocar no carro: centra e mostra nome, carro e ETA.
  Future<void> _tocarNoCarro(TvdeRide ride) async {
    final pos = _driverPos;
    if (pos == null) return;
    final c = _map;
    if (c != null) {
      try {
        await c.animateCamera(CameraUpdate.newLatLngZoom(pos, _kNavZoom));
      } catch (_) {/* mapa já fechado */}
    }
    if (!mounted) return;
    final eta = _etaShownMinutes(ride);
    final carro = [
      if ((_driverCarColor ?? '').isNotEmpty) _driverCarColor!,
      if ((_driverCar ?? '').isNotEmpty) _driverCar!,
      if ((_driverPlate ?? '').isNotEmpty) _driverPlate!,
    ].join(' · ');
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_driverName ?? 'Motorista'.trK(context.tvdeKind),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
              if (carro.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(carro,
                    style: TextStyle(color: context.tema.textoSecundario)),
              ],
              const SizedBox(height: 8),
              Text(
                eta != null
                    ? (ride.isInProgress
                        ? 'Chegada ao destino em ~{0} min'.trArgs([eta])
                        : 'Chega em ~{0} min'.trArgs([eta]))
                    : 'A calcular o tempo de chegada…'.tr,
                style: TextStyle(
                    fontWeight: FontWeight.w600, color: context.tema.marcaTexto),
              ),
            ],
          ),
        ),
      ),
    );
  }

  double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLng = (lng2 - lng1) * math.pi / 180;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  /// C5 + [botoes-navbar-eta 31/08] — ETA VIVO do motorista: até à recolha
  /// (antes de embarcar) ou ao destino (em viagem). Fonte preferida: a
  /// duração da MESMA rota desenhada no mapa (Directions), enquanto fresca;
  /// fallback: distância restante ÷ `eta_avg_speed_kmh` das settings.
  /// Recalculado a cada poll de posição (5 s) — nunca congela no valor
  /// inicial. Null quando não há posição do motorista.
  int? _etaMinutes(TvdeRide ride) {
    // [Sobreposição 14/09] Em fila o carro vai primeiro a outro sítio: a conta
    // "posição → minha recolha" seria mentira. Usa-se o ETA somado do
    // servidor (rough por natureza — é a média das settings).
    if (ride.isQueued) {
      _etaIsRough = true;
      return _queueEtaMinutes;
    }
    final pos = _driverPos;
    if (pos == null) return null;
    final double tLat;
    final double tLng;
    if (ride.isInProgress) {
      tLat = ride.destLat;
      tLng = ride.destLng;
    } else if (ride.isAssigned) {
      tLat = ride.originLat;
      tLng = ride.originLng;
    } else {
      return null;
    }
    // [1C · 05/09] Tempo PARADO que ainda falta cumprir nas paradas. A rota da
    // Google só conta condução; sem esta parcela o ecrã prometia um destino
    // que o carro não conseguia cumprir — cobrava-se a paragem e escondia-se
    // o tempo dela. Só conta a caminho do DESTINO: as paradas ficam depois da
    // recolha, e somá-las ao ETA do pickup atrasaria o aviso do 2C.
    final paradoMin = ride.isInProgress
        ? minutosParadoPendente(_stops,
            stopTimerSeconds: _stopTimerSeconds, maxStops: _maxStops)
        : 0.0;
    // Rota fresca (pedida há <45 s E o carro ainda perto do ponto do pedido)
    // → a duração dela é a verdade. O refetch por movimento (≥120 m em
    // _maybeFetchDriverRoute) mantém-na viva enquanto o carro anda. Desde
    // 05/09 essa rota já passa PELAS paradas, por isso a condução delas está
    // aqui dentro — falta só o tempo de porta aberta.
    final at = _driverRouteEtaAt;
    final from = _driverRouteEtaFrom;
    final routeMin = _driverRouteEtaMin;
    if (routeMin != null &&
        at != null &&
        from != null &&
        _driverRouteEtaEmViagem == ride.isInProgress) {
      final movedM = Geolocator.distanceBetween(
          from.latitude, from.longitude, pos.latitude, pos.longitude);
      if (DateTime.now().difference(at).inSeconds < 45 && movedM < 150) {
        _etaIsRough = false;
        final mins = (routeMin + paradoMin).ceil();
        return mins < 1 ? 1 : mins;
      }
    }
    // Sem rota fresca: distância a direito ÷ velocidade média. Dá sempre um
    // número (nunca "—"), mas fica marcado como estimativa grosseira. Também
    // aqui o caminho passa pelas paradas — um atalho imaginário pelo destino
    // seria a mesma mentira, só que noutro ramo do código.
    _etaIsRough = true;
    var km = 0.0;
    var pLat = pos.latitude;
    var pLng = pos.longitude;
    if (ride.isInProgress) {
      for (final s in stopsPendentes(_stops, maxStops: _maxStops)) {
        km += _haversineKm(pLat, pLng, s.lat, s.lng);
        pLat = s.lat;
        pLng = s.lng;
      }
    }
    km += _haversineKm(pLat, pLng, tLat, tLng);
    final mins = (km / _etaSpeedKmh * 60 + paradoMin).ceil();
    return mins < 1 ? 1 : mins;
  }

  /// [2B · 05/09] O número que o CLIENTE vê — o real menos o desconto de
  /// apresentação (regra do Danilo, toda em `platform_settings`). O ETA real
  /// nunca sai daqui: quem decide o aviso do 2C é `_etaMinutes`.
  int? _etaShownMinutes(TvdeRide ride) {
    final real = _etaMinutes(ride);
    if (real == null) return null;
    return tvdeEtaShownMinutes(
      real,
      discountPct: _etaDiscountPct,
      discountMaxMin: _etaDiscountMaxMin,
      floorMin: _etaFloorMin,
    );
  }

  /// O carro já está no ponto de recolha? O estado `motorista_chegou` pode
  /// demorar a chegar pelo realtime, e quem tem o carro à porta não pode
  /// continuar a ler "chega em ~1 min".
  bool _motoristaNoPonto(TvdeRide ride) {
    final pos = _driverPos;
    if (pos == null || ride.isInProgress) return false;
    final metros = Geolocator.distanceBetween(
        pos.latitude, pos.longitude, ride.originLat, ride.originLng);
    if (metros < 100) return true;
    // Parado mesmo à porta: o GPS urbano erra uns metros, e um carro travado
    // a 120 m do ponto já ali está.
    final v = _driverSpeedKmh;
    return v != null && v < 3 && metros < 150;
  }

  /// [2C · 05/09] Aviso "está quase a chegar", uma vez por corrida, quando
  /// faltam `tvde_eta_arriving_push_min` minutos de ETA **REAL**.
  ///
  /// Só com rota real: uma estimativa a direito não é firme o suficiente para
  /// mandar alguém descer à rua.
  void _maybeAvisarQuaseAChegar(TvdeRide ride) {
    if (_arrivingNotifiedRideId == ride.id) return;
    // `isAssigned` já inclui `motorista_chegou`: quem chegou não está "quase".
    // E em fila (back-to-back) o motorista ainda nem vem a caminho.
    if (!ride.isAssigned ||
        ride.isInProgress ||
        ride.hasArrived ||
        ride.isQueued) {
      return;
    }
    final real = _etaMinutes(ride);
    if (real == null || _etaIsRough || real > _etaArrivingMin) return;

    _arrivingNotifiedRideId = ride.id; // marca ANTES: nunca sai duas vezes
    final quem = _primeiroNome(_driverName) ?? 'O teu motorista'.trK(context.tvdeKind);
    final carro = <String>[
      if (_driverCar != null && _driverCar!.isNotEmpty) _driverCar!,
      if (_driverCarColor != null && _driverCarColor!.isNotEmpty)
        _driverCarColor!,
      if (_driverPlate != null && _driverPlate!.isNotEmpty)
        _formataMatricula(_driverPlate!),
    ].join(', ');
    unawaited(TvdeArrivingNotice.show(
      rideId: ride.id,
      title: '{0} está quase a chegar'.trArgs([quem]),
      body: carro.isEmpty ? 'Prepara-te para sair.'.tr : carro,
    ));
  }

  Future<void> _pollDriver() async {
    final ride = context.read<TvdeStore>().activeRide;
    // [07/10] O canal Realtime segue o motorista desta corrida (abre, troca
    // ou fecha conforme o `driverId`).
    _sincronizarFeed(ride);
    // Também em viagem (em_andamento): alimenta o ETA ao destino e a animação.
    if (ride == null ||
        ride.driverId == null ||
        !(ride.isAssigned || ride.isInProgress)) {
      return;
    }
    // [Oferta sobreposta 20/09 · Bloco 4] Em fila, o ETA somado do servidor
    // relê-se em CADA poll, antes e independentemente do cartão do motorista:
    // se o cartão falhar (posição em falta, resposta vazia) o número não pode
    // congelar. É o que faz o "chega em ~X min" mexer.
    await _pollQueueEta(ride);
    try {
      // [1A · 05/09] Cartão PÚBLICO do motorista. A RPC recebe o id da
      // CORRIDA (não o do motorista) e é ela que decide se quem pergunta é
      // mesmo o passageiro desta corrida — por isso pode ser SECURITY DEFINER
      // sem abrir a tabela `drivers`, onde vivem IBAN, NIF e documentos.
      final res = await Supabase.instance.client
          .rpc('tvde_ride_driver_card', params: {'p_ride_id': ride.id});
      // `RETURNS TABLE` chega como lista; aceitamos também o mapa único, para
      // a tela não voltar a ficar muda se a assinatura mudar de forma.
      Map<String, dynamic>? bruto;
      if (res is List) {
        if (res.isNotEmpty && res.first is Map) {
          bruto = Map<String, dynamic>.from(res.first as Map);
        }
      } else if (res is Map) {
        bruto = Map<String, dynamic>.from(res);
      }
      if (bruto == null) {
        _notaFalhaCartao('resposta vazia');
        return;
      }
      final row = bruto; // não-nulo: o setState lá abaixo é um closure

      final lat = (row['lat'] as num?)?.toDouble();
      final lng = (row['lng'] as num?)?.toDouble();
      final heading = (row['heading'] as num?)?.toDouble();
      final speed = (row['speed_kmh'] as num?)?.toDouble();
      // [2C · 05/09] A idade da posição — o dado que a RPC sempre devolveu e
      // que ninguém lia. Sem ele, GPS morto e carro parado eram indistinguíveis
      // no ecrã do cliente.
      final fixAt =
          DateTime.tryParse(row['location_updated_at']?.toString() ?? '');
      if (!mounted) return;

      // C4 — anima em vez de saltar. A amostra inteira (posição, heading,
      // velocidade, hora do servidor) vai ao `MarcadorAnimado`, que a aceita
      // ou ignora (mais antiga/repetida do que a última — p.ex. a mesma
      // leitura já entregue pelo Realtime).
      if (lat != null && lng != null) {
        final pos = LatLng(lat, lng);
        _setDriverPos(AmostraPosicao(
          ponto: ll.LatLng(lat, lng),
          em: (fixAt ?? DateTime.now()).toUtc(),
          heading: heading,
          velocidadeKmh: speed,
        ));
        // [Bloco 5] rota viva do motorista (→recolha / →destino).
        _maybeFetchDriverRoute(ride, pos);
      }
      if (!mounted) return;
      setState(() {
        _driverName = (row['name'] as String?)?.trim();
        _driverRating = (row['avg_rating'] as num?)?.toDouble();
        _driverRatingsCount = (row['ratings_count'] as num?)?.toInt();
        _driverPhotoUrl = (row['photo_url'] as String?)?.trim();
        _driverCar = (row['vehicle_make_model'] as String?)?.trim();
        _driverCarColor = (row['vehicle_color'] as String?)?.trim();
        _driverPlate = (row['license_plate'] as String?)?.trim();
        _driverPhone = (row['phone'] as String?)?.trim();
        // Conformidade TVDE — colunas novas (a RPC antiga não as tem: ficam
        // null e o cartão fica igual ao de sempre).
        _driverCmtvde = (row['cmtvde_numero'] as String?)?.trim();
        _driverVehiclePhoto = (row['vehicle_photo_path'] as String?)?.trim();
        _driverSeats = (row['vehicle_seats'] as num?)?.toInt();
        _driverYear = (row['vehicle_year'] as num?)?.toInt();
        _driverOperador = (row['operador'] as String?)?.trim();
        _driverFalaPortugues = row['fala_portugues'] == true;
        // 1B — para onde o carrinho aponta: decidido pelo `MarcadorAnimado`
        // (heading do aparelho a andar; senão o rumo entre pontos; parado
        // mantém — não gira à toa).
        _driverHeading = _carro.rumo ?? _driverHeading;
        _driverCardFails = 0;
        _driverCardDegraded = false;
      });
      // 2C — "está quase a chegar" (usa o ETA REAL, nunca o com desconto).
      _maybeAvisarQuaseAChegar(ride);
    } catch (e) {
      // Nunca mais em silêncio: um catch mudo escondeu este bug durante
      // semanas, com passageiros reais a olhar para um mapa vazio.
      _notaFalhaCartao(e.toString());
    }
  }

  /// [Sobreposição 14/09 · Bloco C] Lê `tvde_ride_queue_info` enquanto a
  /// corrida está em fila atrás de outra: o servidor soma o que falta da
  /// corrida em curso (posição → recolha dela, se ainda não embarcou →
  /// paradas → destino) com o caminho destino → minha recolha, à velocidade
  /// média `eta_avg_speed_kmh`. Fora da fila limpa o valor. Best-effort.
  Future<void> _pollQueueEta(TvdeRide ride) async {
    if (!ride.isQueued) {
      if (_queueEtaMinutes != null && mounted) {
        setState(() => _queueEtaMinutes = null);
      }
      return;
    }
    try {
      final res = await Supabase.instance.client
          .rpc('tvde_ride_queue_info', params: {'p_ride_id': ride.id});
      final m = res is Map ? Map<String, dynamic>.from(res) : null;
      final eta = (m?['eta_minutes'] as num?)?.toInt();
      if (!mounted) return;
      if (eta != _queueEtaMinutes) setState(() => _queueEtaMinutes = eta);
    } catch (e) {
      debugPrint('[TVDE-CLIENTE] tvde_ride_queue_info falhou: $e');
    }
  }

  /// Falha ao ler o cartão do motorista. Regista sempre; ao fim de TRÊS
  /// seguidas assume-se ao cliente que estamos a tentar ligar-nos — um ecrã
  /// que falha calado é pior do que um que se explica.
  void _notaFalhaCartao(String motivo) {
    _driverCardFails++;
    debugPrint('[TVDE-CLIENTE] tvde_ride_driver_card falhou '
        '($_driverCardFails.ª seguida): $motivo');
    if (_driverCardFails >= 3 && !_driverCardDegraded && mounted) {
      setState(() => _driverCardDegraded = true);
    }
  }

  /// [Bloco 5, 30/08] Rota do motorista até ao alvo da fase atual — como o
  /// Uber: o cliente vê o caminho que o carro vai fazer, não só o pontinho.
  Future<void> _maybeFetchDriverRoute(TvdeRide ride, LatLng pos) async {
    // [Sobreposição 14/09] Em fila o motorista ainda vai a outro sítio: uma
    // linha dele até à minha recolha seria falsa. Fica só o carro a mexer-se.
    final phase = ride.isQueued
        ? ''
        : (ride.isInProgress ? 'dest' : (ride.isAssigned ? 'pickup' : ''));
    if (phase.isEmpty) {
      if (_driverRoutePolys.isNotEmpty && mounted) {
        setState(() {
          _driverRoutePolys = <Polyline>{};
          _driverRouteLL = const [];
        });
      }
      return;
    }
    // [1B · 05/09] As paradas por alcançar entram como waypoints — mas SÓ a
    // caminho do destino. A caminho da recolha o passageiro ainda nem está no
    // carro: mandar o motorista passar primeiro pelas paradas seria absurdo.
    final emViagem = phase == 'dest';
    final List<ll.LatLng> waypoints = emViagem
        ? waypointsDasStops(_stops, maxStops: _maxStops)
        : const <ll.LatLng>[];
    // A chave inclui as paradas: acrescentar uma conta como fase nova e a
    // linha refaz-se já, em vez de esperar pelos 120 m de deslocação.
    // [Mudar destino 30/09] o destino entra na chave: mudou → linha nova.
    final chave = '${chaveFaseComStops(ride.id, emViagem: emViagem, stops: _stops, maxStops: _maxStops)}'
        '|${ride.destLat},${ride.destLng}';
    final from = _driverRouteFrom;
    final moved = from == null
        ? double.infinity
        : Geolocator.distanceBetween(
            from.latitude, from.longitude, pos.latitude, pos.longitude);
    if (chave == _driverRouteKey && moved < 120) return;
    _driverRouteKey = chave;
    _driverRouteFrom = pos;
    final target = emViagem
        ? ll.LatLng(ride.destLat, ride.destLng)
        : ll.LatLng(ride.originLat, ride.originLng);
    try {
      final route = await _directions.fetchRoute(
        origin: ll.LatLng(pos.latitude, pos.longitude),
        destination: target,
        waypoints: waypoints,
      );
      if (!mounted || route == null || route.points.isEmpty) return;
      setState(() {
        // [2A] Guardar os pontos crus: é sobre eles que o carro passa a andar.
        _driverRouteLL = route.points;
        // [31/08] a duração desta rota alimenta o ETA vivo (_etaMinutes).
        _driverRouteEtaMin = route.durationMinutes;
        _driverRouteEtaAt = DateTime.now();
        _driverRouteEtaFrom = pos;
        _driverRouteEtaEmViagem = emViagem;
        _driverRoutePolys = {
          Polyline(
            polylineId: const PolylineId('tvde_driver_route'),
            points: route.points.toGMaps(),
            color: context.tema.nota,
            width: 6,
            startCap: Cap.roundCap,
            endCap: Cap.roundCap,
            jointType: JointType.round,
          ),
        };
      });
    } catch (_) {/* sem rota do motorista → fica só a rota grossa (B2) */}
  }

  /// [04/10 · corrida 0d979026] Só `finalizada` por avaliar tira o cliente
  /// deste ecrã (regra em `TvdeRide.aguardaAvaliacaoCliente`). `em_andamento`
  /// NÃO: a viagem começar é o mapa continuar, com o ETA ao destino.
  void _maybeGoToRate(TvdeRide ride) {
    if (_navigatedToRate) return;
    if (ride.aguardaAvaliacaoCliente) {
      _navigatedToRate = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final nav = Navigator.of(context);
        // [04/10] Com o chat, as queixas ou uma folha por cima, o
        // `pushReplacement` trocava ESSE ecrã pela avaliação e deixava este
        // por baixo — ao sair da avaliação o cliente caía em "Sem corrida
        // ativa". A corrida acabou: fecha-se o que está por cima primeiro.
        final rota = ModalRoute.of(context);
        if (rota != null && !rota.isCurrent) {
          nav.popUntil((r) => r == rota);
        }
        nav.pushReplacement(
          MaterialPageRoute(builder: (_) => TvdeRateScreen(ride: ride)),
        );
      });
    }
  }

  /// [1B · 05/09] Carrinho AZUL visto de cima, desenhado em código — não há
  /// asset de carro no projeto. Mesmo padrão da seta verde do ecrã do
  /// motorista: `BitmapDescriptor.bytes` NÃO existe na Web, por isso lá fica o
  /// marker nativo (azul na mesma) em vez de um ecrã partido.
  ///
  /// Azul porque o verde e o laranja são as cores da marca e já estão nos
  /// pinos de recolha e destino — o carro tem de se distinguir deles.
  Future<void> _loadCarIcon() async {
    if (kIsWeb) return;
    try {
      final bytes = await _createCarIcon();
      if (!mounted) return;
      setState(() => _carIcon = BitmapDescriptor.bytes(bytes));
    } catch (_) {/* fallback: marker nativo azul */}
  }

  Future<Uint8List> _createCarIcon() async {
    const size = 72.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // Desenhado a apontar para CIMA (0° = norte). Quem o roda é o
    // `Marker.rotation`, com o heading do motorista.
    final corpo = ui.Path()
      ..moveTo(36, 4) // bico da frente
      ..lineTo(52, 20)
      ..lineTo(52, 62)
      ..quadraticBezierTo(52, 68, 46, 68)
      ..lineTo(26, 68)
      ..quadraticBezierTo(20, 68, 20, 62)
      ..lineTo(20, 20)
      ..close();

    // Halo branco primeiro: sem ele o carro azul desaparece por cima de uma
    // estrada escura do mapa.
    canvas.drawPath(
      corpo,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(corpo, Paint()..color = AppColors.mapDropoff);
    // Tejadilho claro — é o que dá o sentido da marcha num ícone pequeno.
    canvas.drawRRect(
      RRect.fromLTRBR(25, 26, 47, 48, const Radius.circular(5)),
      Paint()..color = Colors.white.withValues(alpha: 0.92),
    );

    final img =
        await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  /// [1B · 05/09] Pino NUMERADO da parada. O cliente paga €2 por cada uma:
  /// tem de ver quantas são e por que ordem o carro lá passa — antes eram
  /// todas o mesmo alfinete azul, indistinguíveis entre si e da cor do carro.
  ///
  /// Escuro (não verde, não laranja, não vermelho, não azul) porque a recolha,
  /// a linha do motorista, o destino e o carro já ocupam essas quatro cores
  /// neste mapa. Alcançada fica cinzenta: já passou, não é para onde se vai.
  Future<Uint8List> _createStopIcon(int numero, {required bool alcancada}) async {
    const size = 64.0;
    const centro = Offset(size / 2, size / 2);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // Halo branco: sem ele o pino escuro desaparece sobre uma estrada escura.
    canvas.drawCircle(centro, 24, Paint()..color = Colors.white);
    canvas.drawCircle(
      centro,
      21,
      Paint()
        ..color = alcancada ? context.tema.textoSuave : context.tema.texto,
    );

    final tp = TextPainter(
      text: TextSpan(
        text: '$numero',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 26,
          fontWeight: FontWeight.w800,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas,
        Offset(centro.dx - tp.width / 2, centro.dy - tp.height / 2));

    final img =
        await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  Set<Marker> _markers(TvdeRide ride) {
    final markers = <Marker>{
      Marker(
        markerId: const MarkerId('pickup'),
        position: LatLng(ride.originLat, ride.originLng),
        infoWindow: InfoWindow(title: 'Recolha'.tr),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
      ),
      Marker(
        markerId: const MarkerId('dest'),
        position: LatLng(ride.destLat, ride.destLng),
        infoWindow: InfoWindow(title: 'Destino'.tr),
      ),
    };
    if (_driverPos != null) {
      // [1B] Carro azul, deitado no mapa e virado para onde segue — em vez do
      // alfinete laranja, que não dizia nada sobre a direção de marcha.
      markers.add(Marker(
        markerId: const MarkerId('driver'),
        position: _driverPos!,
        anchor: const Offset(0.5, 0.5), // roda sobre o próprio centro
        flat: true,
        rotation: _driverHeading ?? _bearing,
        // [2C] Posição velha → carro ESBATIDO. É o sinal visual de que aquele
        // ponto já não é de fiar; sólido a mentir era o que havia antes.
        alpha: _sinalVelho ? 0.4 : 1.0,
        infoWindow: InfoWindow(title: _driverName ?? 'Motorista'.trK(context.tvdeKind)),
        icon: _carIcon ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        // (d) tocar no carro: centra e mostra nome/carro/ETA.
        consumeTapEvents: true,
        onTap: () => unawaited(_tocarNoCarro(ride)),
      ));
    }
    // [Feature 1 + 1B · 05/09] Paradas adicionais, agora com o número À VISTA
    // no mapa e com as já passadas apagadas — e não todas o mesmo alfinete.
    for (final s in _stops) {
      final icone = _stopIcons['${s.seq}|${s.reached}'];
      markers.add(Marker(
        markerId: MarkerId('stop_${s.id}'),
        position: LatLng(s.lat, s.lng),
        anchor: icone != null ? const Offset(0.5, 0.5) : const Offset(0.5, 1),
        // Web (e falha a desenhar): sem bitmap próprio, o alfinete violeta
        // distingue-se da recolha/destino/carro, e o já-passado fica esbatido.
        alpha: icone != null || !s.reached ? 1.0 : 0.5,
        infoWindow:
            InfoWindow(title: 'Paragem {0}'.trArgs([s.seq]), snippet: s.label),
        icon: icone ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueViolet),
      ));
    }
    return markers;
  }

  /// E — ligar ao motorista (tel:), se o número existir.
  Future<void> _call() async {
    final phone = _driverPhone;
    if (phone == null || phone.isEmpty) return;
    final uri = Uri.parse('tel:$phone');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  /// [Item I] garante subscricao ao chat desta corrida (badge de nao-lidas).
  void _ensureChatListen(TvdeRide ride) {
    if (_chatRideId == ride.id) return;
    final chat = context.read<TvdeChatStore>();
    if (_chatRideId != null) chat.unlisten(_chatRideId!);
    _chatStore = chat;
    chat.listen(ride.id);
    _chatRideId = ride.id;
  }

  /// E — abre o chat com o motorista (scoped por corrida).
  void _openChat(TvdeRide ride) {
    // [Item I] abrir marca as recebidas como lidas → badge zera.
    context.read<TvdeChatStore>().markRead(ride.id, 'client');
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TvdeChatScreen(
          rideId: ride.id,
          myRole: 'client',
          title: _driverName ?? 'Motorista'.rk(context.tvdeKind),
          otherPhone: _driverPhone,
        ),
      ),
    );
  }

  /// "Tentar de novo" após `sem_motorista`.
  ///
  /// BUG 6 (2026-08-13) — em dinheiro repete-se aqui mesmo. Paga online, não:
  /// a corrida anterior já não tem pagamento aproveitável, e criar outra sem
  /// cobrar dava uma corrida em **dinheiro** disfarçada (o motorista chegaria a
  /// pedir o valor em mão a quem julgava já ter pago). Nesse caso o
  /// `retryRide` devolve `null` e mandamos o cliente ao ecrã de pedido, que
  /// tem a folha de pagamento.
  Future<void> _retry(TvdeRide ride, TvdeStore store) async {
    // Capturar o messenger ANTES do pop — depois o `context` deste ecrã já não
    // serve para o procurar.
    final messenger = ScaffoldMessenger.of(context);
    final novo = await store.retryRide();
    if (!mounted || novo != null) return;
    if (ride.isPaidOnline) {
      store.clearActiveRide();
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(
        content: Text('Pede a corrida outra vez para escolheres o pagamento — a anterior não chegou a ter motorista e não foi cobrada.'.trK(context.tvdeKind)),
      ));
    }
  }

  Future<void> _cancel(TvdeRide ride) async {
    // Corrida estacionada à espera do pagamento: nunca foi cobrada e nunca
    // chamou motorista, por isso desistir é grátis e imediato — mostrar a
    // janela de taxa aqui seria mentira.
    //
    // 2026-08-13 — `isPaymentSettling` ('processing') fica DE FORA: aí o
    // cliente já confirmou no banco e o dinheiro vai a caminho. Mandá-lo por
    // este atalho (`skipRefund: true`) apagava a corrida e deixava o pagamento
    // órfão na Stripe, sem nada para o devolver. Esse caso segue o caminho
    // normal, que passa pelo refund.
    if (ride.isAwaitingPayment && !ride.isPaymentSettling) {
      final desistir = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Desistir da corrida?'.trK(context.tvdeKind)),
          content: Text(
              'Ainda não foste cobrado e nenhum motorista foi chamado. Podes desistir sem custo.'.trK(context.tvdeKind)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text('Continuar a aguardar'.tr)),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text('Sim, desistir'.tr)),
          ],
        ),
      );
      if (desistir != true || !mounted) return;
      try {
        final store = context.read<TvdeStore>();
        // Guarda 30/08 (corrida 5bac9a76): NUNCA cancelar como não-pago sem
        // perguntar primeiro ao servidor se o PaymentIntent passou entretanto.
        // [04/10] Ida de um pacote ida-e-volta: o pagamento vive no vale, não
        // na corrida. Pergunta-se pelo pacote antes de cancelar.
        final pacote = await store.estadoDoPacotePendente(ride.id);
        if (!mounted) return;
        final res = pacote != null ? null : await store.confirmRidePayment(ride.id);
        if (!mounted) return;
        final st = res?['payment_status'] as String?;
        if (pacote == 'ok' ||
            pacote == 'pending' ||
            (res != null && res['succeeded'] == true) ||
            st == 'processing') {
          await store.refreshActiveRide();
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('Afinal o pagamento já entrou (ou está a ser confirmado) — a corrida segue.'.trK(context.tvdeKind))));
          return;
        }
        await store.cancelRide(ride.id,
            reason: 'payment_failed', skipRefund: true);
        if (!mounted) return;
        // Mesma saída determinística do cancelamento normal (P0-3).
        context.read<TvdeStore>().clearActiveRide();
        Navigator.pop(context);
      } catch (e) {
        _cancelFalhou(e);
      }
      return;
    }

    // [17/10/2026 · cancelamento tardio] O valor do diálogo é o do SERVIDOR
    // (`tvde_cancel_quote`). Antes a app contava a janela grátis desde o
    // PEDIDO (`createdAt`) e calculava o valor sozinha; o servidor conta desde
    // o motorista ACEITAR e decide pelo tipo de corrida — a app podia prometer
    // um valor e cobrar outro. Cotação falhada → aviso neutro, sem números.
    // Ao confirmar há nova cotação: se subiu, o diálogo volta com o valor novo.
    final store = context.read<TvdeStore>();
    final messenger = ScaffoldMessenger.of(context);
    final decisao = await pedirConfirmacaoDeCancelamento(
      context,
      cotar: () => store.cancelQuote(ride.id),
      minutosDaJanela: (_cancelGraceSeconds / 60).round(),
    );
    if (!mounted) return;
    final terminada = decisao.jaTerminou;
    if (terminada != null) {
      // Já acabou/já foi cancelada noutro sítio: é sucesso para o cliente.
      messenger.showSnackBar(
          SnackBar(content: Text(textoJaTerminou(terminada))));
      store.clearActiveRide();
      Navigator.pop(context);
      return;
    }
    if (!decisao.confirmou) return;
    try {
      final cobrada = await store.cancelRide(ride.id);
      if (!mounted) return;
      // P0-3: navegação determinística — limpa o estado e sai já, sem depender
      // do realtime chegar para fechar o ecrã. Reabrir "Bora Motorista" mostra
      // a tela de destino limpa (a corrida cancelada não é retomável).
      store.clearActiveRide();
      Navigator.pop(context);
      // [17/10] O que foi MESMO cobrado (a taxa que o servidor devolveu).
      messenger.showSnackBar(
          SnackBar(content: Text(textoDepoisDeCancelar(cobrada))));
    } catch (e) {
      _cancelFalhou(e);
    }
  }

  /// Falha ao cancelar. Se o servidor responder que a corrida JÁ está num
  /// estado terminal (cancelada noutro device / limpa pelo cron), isso é
  /// sucesso do ponto de vista do cliente — o botão nunca fica "mudo":
  /// confirma por palavras, limpa e sai. Qualquer outra falha ressincroniza
  /// com o servidor (se entretanto ficou terminal, o build sai sozinho).
  void _cancelFalhou(Object e) {
    if (!mounted) return;
    final s = e.toString();
    if (s.contains('ride_already_terminal')) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(s.contains('finalizada')
              ? 'A corrida já tinha terminado.'.trK(context.tvdeKind)
              : 'A corrida já estava cancelada.'.rk(context.tvdeKind))));
      context.read<TvdeStore>().clearActiveRide();
      Navigator.pop(context);
      return;
    }
    context.read<TvdeStore>().refreshActiveRide();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Não foi possível cancelar.'.tr)),
    );
  }

  /// Corrida estacionada em `aguarda pagamento` (cartão): reapresenta a
  /// PaymentSheet com o MESMO PaymentIntent e, se o cliente pagar, pede ao
  /// servidor para revalidar e libertar já — sem depender só do webhook.
  Future<void> _pagarDeNovo(TvdeRide ride) async {
    final store = context.read<TvdeStore>();
    final secret = store.cardClientSecretFor(ride.id);
    if (secret == null) return;
    try {
      await PaymentService().processPayment(secret);
    } catch (_) {
      return; // desistiu outra vez — a tela continua a mostrar o estado real
    }
    if (!mounted) return;
    for (var i = 0; i < 3; i++) {
      final res = await store.confirmRidePayment(ride.id);
      if (!mounted) return;
      if (res != null && res['succeeded'] == true) break;
      if (i < 2) await Future.delayed(const Duration(seconds: 2));
    }
    if (mounted) await store.refreshActiveRide();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<TvdeStore>();
    final ride = store.activeRide;

    if (ride == null) {
      return Scaffold(
        appBar: BoraScreenAppBar(title: 'A tua corrida'.trK(context.tvdeKind)),
        body: Center(child: Text('Sem corrida ativa.'.trK(context.tvdeKind))),
      );
    }

    _maybeGoToRate(ride);
    _ensureChatListen(ride);

    if (ride.isCancelled) {
      return _TerminalView(
        icon: Icons.cancel,
        color: context.tema.erro,
        title: ride.statusLabel,
        onClose: () {
          store.clearActiveRide();
          Navigator.pop(context);
        },
      );
    }

    final center = LatLng(
      (ride.originLat + ride.destLat) / 2,
      (ride.originLng + ride.destLng) / 2,
    );
    // B2 — garante a rota real traçada (idempotente por corrida).
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _maybeFetchRoute(ride));

    // [Bloco 5, 30/08] Com motorista atribuído (ou em viagem), o cartão grande
    // dava lugar ao mapa: fica uma FITINHA em baixo que puxa para cima
    // (DraggableScrollableSheet) para ver o resto. Nos outros estados (à
    // procura, a confirmar pagamento, sem motorista) o cartão completo mantém-se
    // — aí a informação É o ecrã.
    final compact = ride.isAssigned || ride.isInProgress;
    const stripSize = 0.14;
    // [Pontinho azul · 07/10] O dono do envio vive aqui (não no cartão, que
    // está num painel arrastável e desmonta ao recolher). Envia só enquanto
    // o motorista vem a caminho.
    if (_partilha == null || _partilha!.rideId != ride.id) {
      _partilha?.dispose();
      _partilha = PartilharLocalizacaoController(rideId: ride.id);
    }
    _partilha!.aChegar = ride.isOnTheWay;
    // [2A] Chegou = o estado do servidor OU o carro já ali (o realtime pode
    // demorar, e quem vê o carro à porta não pode ler "chega em ~1 min").
    // [Oferta sobreposta 20/09 · Bloco 4] Em FILA o motorista ainda está a
    // terminar outra viagem: estar perto da recolha (o destino da viagem
    // anterior é muitas vezes à porta) não é "chegou". A prova na web mostrou
    // "Estafeta chegou" numa corrida em fila com o carro a 0 m da recolha.
    final chegou =
        ride.hasArrived || (!ride.isQueued && _motoristaNoPonto(ride));
    final panel = _StatusPanel(
      ride: ride,
      busy: _accaoEmCurso,
      driverName: _driverName,
      driverRating: _driverRating,
      driverRatingsCount: _driverRatingsCount,
      driverPhotoUrl: _driverPhotoUrl,
      driverCar: _driverCar,
      driverCarColor: _driverCarColor,
      driverPlate: _driverPlate,
      driverCmtvde: _driverCmtvde,
      driverVehiclePhoto: _driverVehiclePhoto,
      driverSeats: _driverSeats,
      driverYear: _driverYear,
      driverOperador: _driverOperador,
      driverFalaPortugues: _driverFalaPortugues,
      hasPhone: _driverPhone != null && _driverPhone!.isNotEmpty,
      driverArrived: chegou,
      // [2C · 05/09] Posição PERDIDA (>tvde_driver_lost_seconds) diz o mesmo
      // que a leitura falhada: "A ligar-se ao motorista…". É a frase que já
      // existia para isto — não se inventa uma segunda para o mesmo estado.
      driverCardDegraded: _driverCardDegraded || _sinalPerdido,
      // Velha mas ainda não perdida → dizer há quanto tempo é.
      lastFixSeconds:
          _sinalVelho && !_sinalPerdido ? _segundosDesdeFix : null,
      // [2B] O painel recebe o número JÁ com o desconto de apresentação.
      etaMinutes: _etaShownMinutes(ride),
      unreadCount: context.watch<TvdeChatStore>().unreadFor(ride.id, 'client'),
      stops: _stops,
      maxStops: _maxStops,
      stopFeeCents: _stopFeeCents,
      stopTimerSeconds: _stopTimerSeconds,
      packageCents: _packageCents,
      addingStop: _addingStop,
      onAddStop: () => _addStop(ride),
      destChangeEnabled: _destChangeEnabled,
      changingDest: _changingDest,
      onChangeDest: () => _changeDest(ride),
      onRemoveStop: (stop) => _removeStop(ride, stop),
      onChat: () => _openChat(ride),
      onCall: _call,
      // [PADRAO_BORA 3.13 · 05/09] As três acções passam pelo guarda LOCAL.
      // Antes travavam no `busy` GLOBAL do `TvdeStore`, o que aqui era o pior
      // dos dois mundos: o botão podia nascer desligado por causa de um poll
      // qualquer, e ao mesmo tempo o global era largado por outra operação a
      // terminar — deixando "Pagar de novo" e "Cancelar" a descoberto no
      // instante que interessa. O guarda local trava no PRIMEIRO toque e só
      // solta quando esta acção responde.
      onCancel: () => _comGuarda(() => _cancel(ride)),
      onPayAgain: ride.isAwaitingPayment &&
              ride.paymentMethod == 'card' &&
              store.cardClientSecretFor(ride.id) != null
          ? () => _comGuarda(() => _pagarDeNovo(ride))
          : null,
      onRetry: () => _comGuarda(() => _retry(ride, store)),
      onClose: () {
        store.clearActiveRide();
        Navigator.pop(context);
      },
    );

    // [Conformidade TVDE · 30/09] SOS visível enquanto há motorista atribuído,
    // a caminho, chegou ou em viagem (Lei 45/2018, art. 17.º-A n.º 2 e)).
    final mostraSos = ride.isAssigned || ride.hasArrived || ride.isInProgress;

    return Scaffold(
      appBar: BoraScreenAppBar(
        title: 'A tua corrida'.trK(context.tvdeKind),
        actions: [
          IconButton(
            key: const Key('tvde_tracking_queixas'),
            icon: const Icon(Icons.feedback_outlined),
            tooltip: 'Queixas',
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => TvdeQueixasScreen(rideId: ride.id))),
          ),
        ],
      ),
      body: Stack(
        children: [
          GoogleMap(
            initialCameraPosition: CameraPosition(target: center, zoom: 13),
            markers: _markers(ride),
            // B2 (grossa recolha→destino) + Bloco 5 (rota viva do motorista).
            polylines: {..._routePolys, ..._driverRoutePolys},
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            // Com heading-up a bússola deixa o utilizador repor o norte.
            compassEnabled: true,
            mapToolbarEnabled: false,
            onMapCreated: (c) => _map = c,
            onCameraMoveStarted: () {
              // Gesto do utilizador (movimento não-programático) pausa o
              // follow — a mira (_recenter) religa.
              if (!_progCamMove) _followCam = false;
            },
          ),
          // B5 — botão mira (recentra no motorista/recolha). Fica SEMPRE acima
          // da fitinha/painel, em qualquer estado.
          Positioned(
            right: Spacing.md,
            bottom: compact
                ? MediaQuery.of(context).size.height * stripSize + Spacing.md
                : 200,
            child: FloatingActionButton.small(
              heroTag: 'tvde_client_recenter',
              backgroundColor: context.tema.superficie,
              foregroundColor: context.tema.marcaTexto,
              onPressed: () => _recenter(ride),
              child: const Icon(Icons.my_location),
            ),
          ),
          // SOS por cima do mapa, no canto de cima — nunca tapado pela
          // fitinha/painel do fundo.
          if (mostraSos)
            Positioned(
              left: Spacing.md,
              top: Spacing.md,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: context.tema.superficie,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x29000000),
                        blurRadius: 8,
                        offset: Offset(0, 2)),
                  ],
                ),
                child: TvdeSosButton(rideId: ride.id, souCliente: true),
              ),
            ),
          // 04/10: partilhar a viagem em tempo real (Uber/Bolt), ao lado do SOS.
          if (mostraSos)
            Positioned(
              left: Spacing.md,
              top: Spacing.md + 52,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: context.tema.superficie,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x29000000),
                        blurRadius: 8,
                        offset: Offset(0, 2)),
                  ],
                ),
                child: TextButton.icon(
                  key: const Key('tvde_partilhar_viagem'),
                  icon: const Icon(Icons.ios_share, size: 18),
                  label: Text('Partilhar viagem'.trK(context.tvdeKind)),
                  onPressed: () => TvdePartilhaService.partilhar(context, ride.id),
                ),
              ),
            ),
          if (!compact)
            Align(alignment: Alignment.bottomCenter, child: panel)
          else
            DraggableScrollableSheet(
              initialChildSize: stripSize,
              minChildSize: stripSize,
              maxChildSize: 0.82,
              snap: true,
              snapSizes: const [stripSize, 0.82],
              builder: (context, scrollCtrl) => Container(
                decoration: BoxDecoration(
                  color: context.tema.superficie,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(20)),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x29000000),
                        blurRadius: 16,
                        offset: Offset(0, -2)),
                  ],
                ),
                child: ListView(
                  controller: scrollCtrl,
                  padding: EdgeInsets.zero,
                  children: [
                    const SizedBox(height: Spacing.sm),
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: context.tema.divisor,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    _CompactStrip(
                      ride: ride,
                      fare: TvdeFareView.of(ride,
                          packageCents: _packageCents),
                      etaMinutes: _etaShownMinutes(ride),
                      driverFirstName: _primeiroNome(_driverName),
                      driverArrived: chegou,
                    ),
                    if (ride.isOnTheWay && _partilha != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                            Spacing.lg, Spacing.sm, Spacing.lg, 0),
                        child: PartilharLocalizacaoCard(
                          controller: _partilha!,
                          quem: QuemChega.motorista,
                        ),
                      ),
                    panel,
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// [1C · 05/09] Primeiro nome do motorista. "Danilo chega em ~8 min" é uma
/// pessoa a caminho; "Motorista a caminho" é uma abstração. Vazio → null, para
/// o texto cair no genérico em vez de mostrar espaço em branco.
String? _primeiroNome(String? completo) {
  final n = completo?.trim();
  if (n == null || n.isEmpty) return null;
  final primeiro = n.split(RegExp(r'\s+')).first;
  return primeiro.isEmpty ? null : primeiro;
}

/// [1C · 05/09] Matrícula portuguesa em pares: "CH90PX" → "CH-90-PX". É por
/// ela que o passageiro reconhece o carro certo na rua, por isso tem de estar
/// legível. Já com traços — ou com outro número de caracteres — fica como
/// está: nunca se inventa formato em cima do que a base tem.
String _formataMatricula(String bruta) {
  final t = bruta.trim().toUpperCase();
  if (t.contains('-')) return t;
  final limpa = t.replaceAll(RegExp(r'[^A-Z0-9]'), '');
  if (limpa.length != 6) return t;
  return '${limpa.substring(0, 2)}-${limpa.substring(2, 4)}-'
      '${limpa.substring(4, 6)}';
}

/// [Bloco 5, 30/08] A fitinha do fundo — estilo Uber: uma linha com o estado,
/// o ETA e o preço; puxar para cima mostra o painel completo (paradas,
/// mensagem, ligar, cancelar).
class _CompactStrip extends StatelessWidget {
  const _CompactStrip({
    required this.ride,
    required this.fare,
    required this.etaMinutes,
    required this.driverFirstName,
    required this.driverArrived,
  });

  final TvdeRide ride;
  final TvdeFareView fare;

  /// Já com o desconto de apresentação (2B) — nunca o ETA real.
  final int? etaMinutes;
  final String? driverFirstName;
  final bool driverArrived;

  /// [2A · 05/09] Os textos falam do motorista pelo nome e mexem-se com o ETA.
  String get _texto {
    final quem = driverFirstName;
    if (ride.isInProgress) {
      return etaMinutes != null
          ? 'Chegas ao destino em ~{0} min'.trArgs([etaMinutes])
          : 'Viagem em curso'.trK(ride.rideKind);
    }
    if (driverArrived) {
      return quem != null ? '{0} chegou'.trArgs([quem]) : 'O motorista chegou'.trK(ride.rideKind);
    }
    if (ride.isQueued) {
      // [Sobreposição 14/09 → 20/09] em fila: as TRÊS coisas na mesma frase
      // (pedido do Danilo): aceitou · está a terminar outra viagem · chega em
      // ~X min. Sem ETA do servidor, a frase degrada sem o número — nunca
      // "~null min", nunca some.
      if (etaMinutes == null) {
        return quem != null
            ? '{0} aceitou a tua corrida · está a terminar outra viagem'
                .trArgsK(ride.rideKind, [quem])
            : 'O teu motorista aceitou · está a terminar outra viagem'.trK(ride.rideKind);
      }
      return quem != null
          ? '{0} aceitou a tua corrida · está a terminar outra viagem · chega em ~{1} min'
              .trArgsK(ride.rideKind, [quem, etaMinutes])
          : 'O teu motorista aceitou · está a terminar outra viagem · chega em ~{0} min'
              .trArgsK(ride.rideKind, [etaMinutes]);
    }
    if (etaMinutes == null) {
      return quem != null
          ? '{0} está a caminho'.trArgs([quem])
          : 'Motorista a caminho'.trK(ride.rideKind);
    }
    return quem != null
        ? '{0} chega em ~{1} min'.trArgs([quem, etaMinutes])
        : 'Motorista a caminho · chega em ~{0} min'.trArgsK(ride.rideKind, [etaMinutes]);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          Spacing.lg, Spacing.sm, Spacing.lg, Spacing.xs),
      child: Row(
        children: [
          Icon(
            ride.isInProgress ? Icons.navigation : Icons.directions_car,
            size: 20,
            color: context.tema.marcaTexto,
          ),
          const SizedBox(width: Spacing.sm),
          Expanded(
            child: Text(
              _texto,
              // [Oferta sobreposta 20/09 · Bloco 4] Em fila a frase leva as
              // três coisas (aceitou · a terminar outra viagem · chega em
              // ~X min) e numa linha só ficava "está a t…" com o painel
              // recolhido (prova na web, 21/09). Duas linhas para ela.
              maxLines: ride.isQueued ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: context.tema.texto),
            ),
          ),
          Text(
            fare.clientLabel.split(' ').first, // só o valor, o resto no painel
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: context.tema.marcaTexto),
          ),
          const SizedBox(width: 4),
          Icon(Icons.keyboard_arrow_up,
              size: 20, color: context.tema.textoSecundario),
        ],
      ),
    );
  }
}

class _StatusPanel extends StatelessWidget {
  const _StatusPanel({
    required this.ride,
    required this.busy,
    required this.driverName,
    required this.driverRating,
    required this.driverRatingsCount,
    required this.driverPhotoUrl,
    required this.driverCar,
    required this.driverCarColor,
    required this.driverPlate,
    this.driverCmtvde,
    this.driverVehiclePhoto,
    this.driverSeats,
    this.driverYear,
    this.driverOperador,
    this.driverFalaPortugues = false,
    required this.hasPhone,
    required this.driverArrived,
    required this.driverCardDegraded,
    required this.lastFixSeconds,
    required this.etaMinutes,
    required this.unreadCount,
    required this.stops,
    required this.maxStops,
    required this.stopFeeCents,
    required this.stopTimerSeconds,
    required this.packageCents,
    required this.addingStop,
    required this.onAddStop,
    this.destChangeEnabled = false,
    this.changingDest = false,
    this.onChangeDest,
    required this.onRemoveStop,
    required this.onChat,
    required this.onCall,
    required this.onCancel,
    this.onPayAgain,
    required this.onRetry,
    required this.onClose,
  });

  final TvdeRide ride;
  final bool busy;
  final String? driverName;
  final double? driverRating;

  /// [1C] Nº de avaliações — "5,0" sozinho não vale nada se for de uma só.
  final int? driverRatingsCount;
  // D1 — cartão completo do motorista.
  final String? driverPhotoUrl;
  final String? driverCar;
  final String? driverCarColor;
  final String? driverPlate;

  /// [Conformidade TVDE · 30/09] Identificação legal (art. 19.º).
  final String? driverCmtvde;
  final String? driverVehiclePhoto;
  final int? driverSeats;
  final int? driverYear;
  final String? driverOperador;
  final bool driverFalaPortugues;
  final bool hasPhone;

  /// Linha "5 lugares · 2021 · Operador X" — só o que existir.
  String? _linhaLegal() {
    final parts = <String>[
      if (driverSeats != null && driverSeats! > 0) '$driverSeats lugares',
      if (driverYear != null && driverYear! > 0) '$driverYear',
      if (driverOperador != null && driverOperador!.isNotEmpty)
        'Operador: $driverOperador',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// [2A] Chegou (estado do servidor ou carro já no ponto).
  final bool driverArrived;

  /// [1A] Três leituras seguidas falhadas → dizer ao cliente que estamos a
  /// tentar, em vez de o deixar a olhar para um cartão vazio.
  final bool driverCardDegraded;

  /// [2C · 05/09] Há quantos segundos é a última posição do motorista, quando
  /// ela já é VELHA (mas ainda não perdida). Null = posição fresca, ou já
  /// perdida — nesse caso quem fala é o `driverCardDegraded`.
  ///
  /// Dizer "há 3 min" é o que separa um GPS morto de um carro parado no
  /// trânsito. Sem isto, o cliente vê o mesmo ecrã nos dois casos.
  final int? lastFixSeconds;

  /// C5 — "chega em ~X min" (recolha) / "destino em ~X min" (em viagem).
  /// Já com o desconto de apresentação (2B).
  final int? etaMinutes;
  /// [Item I] mensagens por ler (badge no botão Mensagem).
  final int unreadCount;

  /// [Feature 1] paradas adicionais + config.
  final List<TvdeRideStop> stops;
  final int maxStops;
  final int stopFeeCents;
  final int stopTimerSeconds;
  final int packageCents;
  final bool addingStop;
  final VoidCallback onAddStop;
  final void Function(TvdeRideStop) onRemoveStop;

  /// [Mudar destino 30/09] interruptor do servidor + estado do botão.
  final bool destChangeEnabled;
  final bool changingDest;
  final VoidCallback? onChangeDest;

  final VoidCallback onChat;
  final VoidCallback onCall;
  final VoidCallback onCancel;
  final VoidCallback? onPayAgain;
  final VoidCallback onRetry;
  final VoidCallback onClose;

  /// [1C] Linha do carro: "Hyundai Ioniq 5 · Azul". A matrícula saiu daqui de
  /// propósito — é o dado que serve para reconhecer o carro na rua e passou a
  /// ter destaque próprio, não mais uma palavra numa linha comprida.
  String? _carLine() {
    final parts = <String>[
      if (driverCar != null && driverCar!.isNotEmpty) driverCar!,
      if (driverCarColor != null && driverCarColor!.isNotEmpty) driverCarColor!,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// [2A] Linha do ETA, pelo nome do motorista. O número já vem com o
  /// desconto de apresentação — aqui só se escolhe a frase.
  String _etaTexto(int minutos) {
    if (ride.isInProgress) {
      return 'Chegas ao destino em ~{0} min'.trArgs([minutos]);
    }
    final quem = _primeiroNome(driverName);
    // [Sobreposição 14/09 · Bloco C] Em fila: o ETA já soma a corrida que ele
    // está a terminar — diz-se isso para o número fazer sentido.
    if (ride.isQueued) {
      return quem != null
          ? '{0} aceitou a tua corrida · está a terminar outra viagem · chega em ~{1} min'
              .trArgsK(ride.rideKind, [quem, minutos])
          : 'O teu motorista aceitou · está a terminar outra viagem · chega em ~{0} min'
              .trArgsK(ride.rideKind, [minutos]);
    }
    return quem != null
        ? '{0} chega em ~{1} min'.trArgs([quem, minutos])
        : 'O motorista chega em ~{0} min'.trArgsK(ride.rideKind, [minutos]);
  }

  /// [1C] Cabeçalho do cartão: uma pessoa, não uma função.
  String _headline() {
    final quem = _primeiroNome(driverName);
    if (quem == null) return 'Motorista'.trK(ride.rideKind);
    if (ride.isInProgress) return quem;
    if (driverArrived) return '{0} chegou'.trArgs([quem]);
    if (ride.isQueued) return '{0} aceitou a tua corrida'.trArgsK(ride.rideKind, [quem]);
    return '{0} está a caminho'.trArgs([quem]);
  }

  @override
  Widget build(BuildContext context) {
    final fare = TvdeFareView.of(ride, packageCents: packageCents);
    return Container(
      width: double.infinity,
      // [botoes-navbar-eta 31/08] margem inferior soma o viewPadding do
      // sistema: sem isto o "Cancelar corrida" colava na navbar de 3 botões
      // nos estados em que o cartão assenta no fundo do ecrã.
      margin: EdgeInsets.fromLTRB(Spacing.md, Spacing.md, Spacing.md,
          Spacing.md + MediaQuery.of(context).viewPadding.bottom),
      padding: const EdgeInsets.all(Spacing.lg),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        boxShadow: const [
          BoxShadow(color: Color(0x1F000000), blurRadius: 16, offset: Offset(0, -2)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // [22/09] Recibo. Cobrar sem folha E sem recibo foi o que fez o
          // Danilo julgar que a corrida dele tinha sido de graça.
          ReciboPago(ride: ride),
          // [Ficha legal · 23/09] Recibo por viagem com a taxa de
          // intermediação discriminada (Lei 59/2026) — também vai por email.
          if (ride.isFinished)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => abrirReciboViagem(context, ride.id, rideKind: ride.rideKind),
                icon: const Icon(Icons.receipt_long_outlined, size: 18),
                // Conformidade (art. 15.º n.º 8): é um resumo, não uma fatura.
                label: Text('Resumo da viagem'.rk(context.tvdeKind)),
              ),
            ),
          // [1C · 05/09] O cartão vive também EM VIAGEM: antes só aparecia com
          // `isAssigned`, e a linha do ETA ao destino aqui dentro nunca chegava
          // a ser desenhada. Quem já embarcou continua a precisar do contacto.
          if ((ride.isAssigned || ride.isInProgress) &&
              driverName != null &&
              driverName!.isNotEmpty) ...[
            Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: context.tema.marcaVeu,
                  backgroundImage:
                      (driverPhotoUrl != null && driverPhotoUrl!.isNotEmpty)
                          ? NetworkImage(driverPhotoUrl!)
                          : null,
                  child: (driverPhotoUrl == null || driverPhotoUrl!.isEmpty)
                      ? Icon(Icons.person, color: context.tema.marcaTexto)
                      : null,
                ),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_headline(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              color: context.tema.texto)),
                      // [1C] carro: marca/modelo · cor (a matrícula vai à parte).
                      if (_carLine() != null)
                        Text(_carLine()!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12.5,
                                color: context.tema.textoSecundario)),
                      // [Conformidade TVDE · 30/09] lugares · ano · operador.
                      if (_linhaLegal() != null)
                        Text(_linhaLegal()!,
                            key: const Key('tvde_cartao_linha_legal'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12,
                                color: context.tema.textoSecundario)),
                      if (driverCmtvde != null && driverCmtvde!.isNotEmpty)
                        Text('Certificado TVDE n.º $driverCmtvde',
                            key: const Key('tvde_cartao_cmtvde'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12,
                                color: context.tema.textoSecundario)),
                      if (driverFalaPortugues)
                        Row(
                          key: const Key('tvde_cartao_fala_portugues'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.translate,
                                size: 13, color: context.tema.marcaTexto),
                            const SizedBox(width: 3),
                            Text('Fala português',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: context.tema.marcaTexto)),
                          ],
                        ),
                    ],
                  ),
                ),
                if (driverRating != null && driverRating! > 0) ...[
                  Icon(Icons.star, size: 16, color: context.tema.nota),
                  const SizedBox(width: 2),
                  Text(driverRating!.toStringAsFixed(1),
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: context.tema.texto)),
                  // [1C] "5,0" de uma única avaliação não é o mesmo que de 200.
                  if (driverRatingsCount != null && driverRatingsCount! > 0) ...[
                    const SizedBox(width: 3),
                    Text('($driverRatingsCount)',
                        style: TextStyle(
                            fontSize: 12, color: context.tema.textoSuave)),
                  ],
                ],
              ],
            ),
            // [1C] MATRÍCULA — o elemento mais importante do cartão: é por ela
            // que o passageiro reconhece o carro certo na rua, muitas vezes ao
            // longe e com pressa. Grande, espaçada e com moldura própria.
            if (driverPlate != null && driverPlate!.isNotEmpty) ...[
              const SizedBox(height: Spacing.md),
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: Spacing.md, vertical: Spacing.sm),
                decoration: BoxDecoration(
                  color: context.tema.superficie2,
                  borderRadius: BorderRadius.circular(context.tema.raioMd),
                  border: Border.all(color: context.tema.divisorForte, width: 1.5),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.directions_car,
                        size: 20, color: context.tema.textoSecundario),
                    const SizedBox(width: Spacing.sm),
                    Flexible(
                      child: Text(
                        _formataMatricula(driverPlate!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2.5,
                          color: context.tema.texto,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            // [Conformidade TVDE · 30/09] Foto do carro (art. 19.º). URL http
            // direto; caminho do bucket privado `driver-documents` → URL
            // assinado (a RLS deixa o passageiro da corrida lê-lo).
            if (driverVehiclePhoto != null &&
                driverVehiclePhoto!.isNotEmpty) ...[
              const SizedBox(height: Spacing.sm),
              PrivateBucketImage(
                key: const Key('tvde_cartao_foto_carro'),
                urlOrPath: withPrivateBucketPrefix(
                    'driver-documents', driverVehiclePhoto!),
                height: 120,
                width: double.infinity,
                borderRadius: BorderRadius.circular(context.tema.raioMd),
              ),
            ],
            // E — falar com o motorista (chat + ligar).
            const SizedBox(height: Spacing.sm),
            Row(
              children: [
                Expanded(
                  child: Badge(
                    isLabelVisible: unreadCount > 0,
                    label: Text('$unreadCount'),
                    child: OutlinedButton.icon(
                      onPressed: onChat,
                      icon: const Icon(Icons.chat_bubble_outline, size: 18),
                      label: Text('Mensagem'.tr),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: context.tema.marcaTexto,
                        side: BorderSide(color: context.tema.marcaTexto),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(context.tema.raioMd)),
                      ),
                    ),
                  ),
                ),
                if (hasPhone) ...[
                  const SizedBox(width: Spacing.sm),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: onCall,
                      icon: const Icon(Icons.call, size: 18),
                      label: Text('Ligar'.tr),
                      style: FilledButton.styleFrom(
                        backgroundColor: context.tema.acao,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(context.tema.raioMd)),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            // [2A] ETA do motorista (recolha ou destino), pelo nome dele.
            // Chegou → deixa de haver contagem: já ali está.
            if (driverArrived && !ride.isInProgress) ...[
              const SizedBox(height: Spacing.sm),
              Row(
                children: [
                  Icon(Icons.where_to_vote,
                      size: 15, color: context.tema.marcaTexto),
                  const SizedBox(width: 4),
                  // O cabeçalho já diz "{Nome} chegou" — aqui vale a pena o
                  // dado a mais, não repetir a mesma frase duas vezes.
                  Text(
                    'O carro já está no ponto de recolha.'.tr,
                    style: TextStyle(
                        color: context.tema.marcaTexto,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ] else if (etaMinutes != null) ...[
              const SizedBox(height: Spacing.sm),
              Row(
                children: [
                  Icon(Icons.schedule,
                      size: 15, color: context.tema.marcaTexto),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      _etaTexto(etaMinutes!),
                      // [Sobreposição 14/09] em fila a frase é mais longa
                      // ("… a terminar uma corrida aqui perto · chega em ~9
                      // min"); a uma linha o número ficava cortado.
                      maxLines: ride.isQueued ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: context.tema.marcaTexto,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
            const Divider(height: Spacing.lg),
          ],
          Row(
            children: [
              if (ride.isSearching || ride.isAwaitingPayment)
                const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2))
              else
                Icon(_icon(ride), color: context.tema.marcaTexto),
              const SizedBox(width: Spacing.md),
              Expanded(
                // Estado honesto (30/08): enquanto o pagamento online não está
                // `succeeded`, ninguém está a ser chamado — dizer "A confirmar
                // pagamento…" e nunca "À procura de motorista".
                child: Text(
                    ride.isAwaitingPayment
                        ? 'A confirmar pagamento…'.tr
                        : ride.statusLabel,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: context.tema.texto)),
              ),
              if (fare.coveredByPlan && fare.clientTotalCents == 0)
                // [Item B] corrida coberta pelo plano → cliente paga €0.
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: Spacing.sm, vertical: 4),
                  decoration: BoxDecoration(
                    color: context.tema.marcaVeu,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle,
                          size: 14, color: context.tema.marcaTexto),
                      const SizedBox(width: 4),
                      Text('Incluída no plano'.tr,
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: context.tema.marcaTexto)),
                    ],
                  ),
                )
              else
                // Fonte única partilhada com o badge do motorista: numa perna
                // do pacote €8 mostra o preço do PACOTE (nunca a tarifa base),
                // e soma sempre as paradas já adicionadas.
                Flexible(
                  child: Text(fare.clientLabel,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: context.tema.marcaTexto)),
                ),
            ],
          ),
          const SizedBox(height: Spacing.sm),
          Text(
            '${ride.originLabel ?? 'Recolha'} → ${ride.destLabel ?? 'Destino'}',
            style: TextStyle(color: context.tema.textoSecundario, fontSize: 13),
          ),
          // [1A] Não conseguimos ler o cartão do motorista há três tentativas.
          // Dizê-lo baixinho é melhor do que deixar o cliente a olhar para um
          // ecrã parado sem perceber se é dele, se é nosso.
          if (driverCardDegraded) ...[
            const SizedBox(height: Spacing.xs),
            Row(
              children: [
                Icon(Icons.sync_problem,
                    size: 14, color: context.tema.textoSuave),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    'A ligar-se ao motorista…'.trK(context.tvdeKind),
                    style: TextStyle(
                        color: context.tema.textoSuave, fontSize: 11.5),
                  ),
                ),
              ],
            ),
          ]
          // [2C · 05/09] Posição velha mas ainda não perdida: o carro no mapa
          // está esbatido e parado — aqui diz-se PORQUÊ, em vez de deixar o
          // cliente a achar que o motorista é que não anda.
          else if (lastFixSeconds != null) ...[
            const SizedBox(height: Spacing.xs),
            Row(
              children: [
                Icon(Icons.gps_off,
                    size: 14, color: context.tema.textoSuave),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    lastFixSeconds! < 60
                        ? 'Última posição há {0} s'.trArgs([lastFixSeconds!])
                        // O `.trArgs(` tem de ficar COLADO à frase: a varredura
                        // do teste de idioma só apanha o `.tr` que venha logo
                        // a seguir às aspas, e uma quebra ali punha esta frase
                        // fora da rede que garante que ela tem inglês.
                        : 'Última posição há {0} min'.trArgs(
                            [lastFixSeconds! ~/ 60]),
                    style: TextStyle(
                        color: context.tema.textoSuave, fontSize: 11.5),
                  ),
                ),
              ],
            ),
          ],
          // Corrida estacionada à espera do pagamento: NÃO está a chamar
          // motorista nenhum. Dizê-lo por palavras, para o cliente não pensar
          // que já vem alguém a caminho.
          if (ride.isAwaitingPayment) ...[
            const SizedBox(height: Spacing.sm),
            Text(
              ride.paymentMethod == 'mbway'
                  // 2026-08-13 — dizer exactamente onde está a bola. O cliente
                  // que vê "à espera da confirmação do pagamento" sem saber que
                  // é ELE que tem de confirmar no banco, fica à espera do nada.
                  ? 'À espera da confirmação do MB Way. Abre a app do teu banco e confirma o pagamento — só depois começamos a procurar motorista.'.trK(context.tvdeKind)
                  : onPayAgain != null
                      // Sheet aberta e abandonada sem pagar (d947b446): dizer
                      // a verdade e dar a saída, em vez de prometer que
                      // "aparece dentro de momentos".
                      ? 'O pagamento não foi concluído — ainda não começámos a procurar motorista e não foste cobrado. Toca em «Pagar de novo» ou cancela sem custo.'.trK(context.tvdeKind)
                      : 'Ainda não começámos a procurar motorista — estamos à espera da confirmação do pagamento. Se já confirmaste, aparece dentro de momentos.'.trK(context.tvdeKind),
              style: TextStyle(
                  color: context.tema.textoSuave, fontSize: 12),
            ),
            if (onPayAgain != null) ...[
              const SizedBox(height: Spacing.md),
              BoraAccentButton(
                label: 'Pagar de novo'.tr,
                icon: Icons.credit_card,
                loading: busy,
                onPressed: onPayAgain!,
              ),
            ],
          ],
          // Back-to-back — passageiro em fila: contexto claro, sem spinner.
          // [Sobreposição 14/09] A frase é a da Uber: o motorista está a
          // terminar uma corrida aqui perto; fora isso o ecrã é o de sempre.
          if (ride.isQueued && ride.isAssigned) ...[
            const SizedBox(height: Spacing.sm),
            Text(
              'O teu motorista aceitou a tua corrida e está a terminar outra viagem aqui perto. Segue logo para a tua recolha — és o próximo.'.trK(context.tvdeKind),
              style: TextStyle(color: context.tema.textoSuave, fontSize: 12),
            ),
          ],
          _buildStops(context),
          _buildDestChange(),
          const SizedBox(height: Spacing.lg),
          if (ride.isNoDriver) ...[
            Text(
              'De momento não há motoristas disponíveis. Podes tentar novamente.'.trK(context.tvdeKind),
              style: TextStyle(color: context.tema.textoSecundario, fontSize: 13),
            ),
            // 04/10: a procura tem fim (tvde_procura_max_minutos); se a corrida
            // estava paga na app, o reembolso sai sozinho.
            if (ride.isPaidOnline) ...[
              const SizedBox(height: Spacing.xs),
              Text(
                'Como pagaste na app, o valor é devolvido automaticamente.'.tr,
                style: TextStyle(color: context.tema.textoSecundario, fontSize: 13),
              ),
            ],
            const SizedBox(height: Spacing.md),
            BoraAccentButton(
              label: 'Tentar de novo'.tr,
              icon: Icons.refresh,
              loading: busy,
              onPressed: onRetry,
            ),
            const SizedBox(height: Spacing.sm),
            TextButton(onPressed: onClose, child: Text('Fechar'.tr)),
          ] else if (ride.isInProgress) ...[
            Text('Boa viagem! O preço é o que viste ao pedir.'.trK(context.tvdeKind),
                style: TextStyle(color: context.tema.textoSuave, fontSize: 12)),
          ] else ...[
            OutlinedButton.icon(
              onPressed: busy ? null : onCancel,
              icon: const Icon(Icons.close),
              label: Text('Cancelar corrida'.trK(context.tvdeKind)),
            ),
          ],
        ],
      ),
    );
  }

  IconData _icon(TvdeRide ride) {
    if (ride.hasArrived) return Icons.where_to_vote;
    if (ride.isOnTheWay) return Icons.directions_car;
    if (ride.isInProgress) return Icons.navigation;
    return Icons.local_taxi;
  }

  /// [Mudar destino 30/09] Botão "Mudar destino" (motorista a caminho, chegou
  /// ou em viagem) + a linha do que já se pagou a mais. Nunca em corrida de
  /// balcão: aí só o admin muda, com valor combinado.
  Widget _buildDestChange() {
    final canManage = ride.isOnTheWay || ride.hasArrived || ride.isInProgress;
    final pode = destChangeEnabled &&
        canManage &&
        !ride.isCounterRide &&
        ride.agreedFareCents == null &&
        onChangeDest != null;
    final mostraTotal = ride.hasDestChange && ride.destChangeFeeCents > 0;
    if (!pode && !mostraTotal) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Spacing.sm),
        if (mostraTotal)
          Row(
            children: [
              Expanded(
                child: Text('Mudança de destino'.tr,
                    style: const TextStyle(
                        color: AppColors.textSecondary, fontSize: 13)),
              ),
              Text('+${eurCents(ride.destChangeFeeCents)}', // app-15-11
                  key: const Key('tvde_dest_change_total'),
                  style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                      fontSize: 13)),
            ],
          ),
        if (pode) ...[
          const SizedBox(height: Spacing.xs),
          OutlinedButton.icon(
            key: const Key('tvde_dest_change_button'),
            onPressed: changingDest ? null : onChangeDest,
            icon: changingDest
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.edit_location_alt_outlined, size: 18),
            label: Text(changingDest ? 'A calcular…'.tr : 'Mudar destino'.tr),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: const BorderSide(color: AppColors.primary),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Radii.md)),
            ),
          ),
        ],
      ],
    );
  }

  /// [Feature 1] Secção de paradas adicionais — só enquanto o motorista já vem
  /// a caminho / chegou / em viagem (estados em que faz sentido "passa aqui").
  Widget _buildStops(BuildContext context) {
    final canManage = ride.isOnTheWay || ride.hasArrived || ride.isInProgress;
    // Corrida paga no app já não esconde as paradas: a parada é cobrada na hora
    // (cartão/MB Way) e só entra quando o pagamento confirma.
    if (stops.isEmpty && !canManage) {
      return const SizedBox.shrink();
    }

    final feePerStopEur =
        (stops.isNotEmpty ? stops.first.feeCents : stopFeeCents) / 100;
    final canAdd = canManage && stops.length < maxStops;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: Spacing.lg),
        Row(
          children: [
            Icon(Icons.add_location_alt_outlined,
                size: 18, color: context.tema.marcaTexto),
            const SizedBox(width: Spacing.sm),
            Expanded(
              child: Text('Paragens'.tr,
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: context.tema.texto)),
            ),
            Text('${stops.length}/$maxStops',
                style: TextStyle(color: context.tema.textoSecundario, fontSize: 12.5)),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          'Passa por outro sítio a caminho — €{0} por paragem. A paragem não está incluída no plano.{1}'.trArgs([feePerStopEur.toStringAsFixed(2), ride.isPaidOnline ? ' Pagas a paragem na hora.' : ' ${'Pagas ao motorista no fim.'.trK(ride.rideKind)}']),
          style: TextStyle(color: context.tema.textoSuave, fontSize: 11.5),
        ),
        for (final s in stops) ...[
          const SizedBox(height: Spacing.sm),
          _StopRow(
            stop: s,
            timerSeconds: stopTimerSeconds,
            onRemove: () => onRemoveStop(s),
          ),
        ],
        const SizedBox(height: Spacing.sm),
        if (canAdd)
          OutlinedButton.icon(
            onPressed: addingStop ? null : onAddStop,
            icon: addingStop
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.add, size: 18),
            label: Text(addingStop ? 'A adicionar…' : 'Adicionar paragem'),
            style: OutlinedButton.styleFrom(
              foregroundColor: context.tema.marcaTexto,
              side: BorderSide(color: context.tema.marcaTexto),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(context.tema.raioMd)),
            ),
          )
        else if (stops.length >= maxStops)
          Text('Máximo de {0} paragens atingido.'.trArgs([maxStops]),
              style: TextStyle(color: context.tema.textoSuave, fontSize: 12)),
        if (stops.isNotEmpty) ...[
          const SizedBox(height: Spacing.sm),
          Row(
            children: [
              Expanded(
                child: Text('Paragens ({0} × €{1})'.trArgs([stops.length, feePerStopEur.toStringAsFixed(2)]),
                    style: TextStyle(
                        color: context.tema.textoSecundario, fontSize: 13)),
              ),
              Text(eurCents(ride.extraStopsFeeCents), // app-15-11
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: context.tema.texto,
                      fontSize: 13)),
            ],
          ),
        ],
      ],
    );
  }
}

class _TerminalView extends StatelessWidget {
  const _TerminalView({
    required this.icon,
    required this.color,
    required this.title,
    required this.onClose,
  });
  final IconData icon;
  final Color color;
  final String title;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BoraScreenAppBar(title: 'A tua corrida'.trK(context.tvdeKind)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(Spacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 64, color: color),
              const SizedBox(height: Spacing.lg),
              Text(title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: context.tema.texto)),
              const SizedBox(height: Spacing.xl),
              BoraPrimaryButton(
                  label: 'Fechar'.tr, icon: Icons.check, onPressed: onClose),
            ],
          ),
        ),
      ),
    );
  }
}

/// [Feature 1] Uma linha de parada no painel do cliente. Quando o motorista já
/// chegou à parada mostra o countdown da espera gratuita (informativo).
class _StopRow extends StatelessWidget {
  const _StopRow({
    required this.stop,
    required this.timerSeconds,
    required this.onRemove,
  });

  final TvdeRideStop stop;
  final int timerSeconds;
  final VoidCallback onRemove;

  String? _countdown() {
    final r = stop.reachedAt;
    if (r == null) return null;
    final end = r.add(Duration(seconds: timerSeconds));
    final left = end.difference(DateTime.now());
    if (left.isNegative) return null;
    final m = left.inMinutes;
    final s = left.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final reached = stop.reached;
    final cd = _countdown();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.sm, vertical: 8),
      decoration: BoxDecoration(
        color: context.tema.fundo,
        borderRadius: BorderRadius.circular(context.tema.raioMd),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: context.tema.marcaVeu,
            child: Text('${stop.seq}',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: context.tema.marcaTexto)),
          ),
          const SizedBox(width: Spacing.sm),
          Expanded(
            child: Text(
              stop.label ?? 'Paragem ${stop.seq}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 13, color: context.tema.texto),
            ),
          ),
          if (reached) ...[
            Icon(cd != null ? Icons.timer_outlined : Icons.check_circle,
                size: 15, color: context.tema.marcaTexto),
            const SizedBox(width: 4),
            Text(
              cd != null ? 'Espera $cd' : 'Espera concluída',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: context.tema.marcaTexto),
            ),
          ] else
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              onPressed: onRemove,
              icon: Icon(Icons.close, size: 18, color: context.tema.textoSecundario),
              tooltip: 'Remover paragem'.tr,
            ),
        ],
      ),
    );
  }
}

/// Resultado da folha de confirmação de parada paga.
class _StopPayConfirm {
  const _StopPayConfirm({required this.phone});

  /// 9 dígitos, só preenchido quando o método é MB Way.
  final String phone;
}

/// Confirmação do pagamento de uma parada extra numa corrida paga online.
/// Cartão → só confirma; MB Way → pede o número (obrigatório, 9 dígitos).
class _StopPayConfirmSheet extends StatefulWidget {
  const _StopPayConfirmSheet({
    required this.label,
    required this.feeCents,
    required this.method,
    required this.initialPhone,
  });

  final String label;
  final int feeCents;
  final String method; // 'card' | 'mbway'
  final String initialPhone;

  @override
  State<_StopPayConfirmSheet> createState() => _StopPayConfirmSheetState();
}

class _StopPayConfirmSheetState extends State<_StopPayConfirmSheet> {
  late final TextEditingController _phone;
  String? _phoneError;

  @override
  void initState() {
    super.initState();
    // Pré-preenche com o telefone do perfil (só os 9 dígitos nacionais).
    final digits = widget.initialPhone.replaceAll(RegExp(r'\D'), '');
    _phone = TextEditingController(
        text: digits.length >= 9 ? digits.substring(digits.length - 9) : '');
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  void _confirm() {
    if (widget.method == 'mbway') {
      final digits = _phone.text.replaceAll(RegExp(r'\D'), '');
      if (digits.length != 9) {
        setState(() => _phoneError = 'Indica um número com 9 dígitos.'.tr);
        return;
      }
      Navigator.pop(context, _StopPayConfirm(phone: digits));
      return;
    }
    Navigator.pop(context, const _StopPayConfirm(phone: ''));
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final inset = media.viewInsets.bottom; // teclado
    final safeBottom = media.padding.bottom; // barra de navegação do sistema
    final eur = eurCents(widget.feeCents); // app-15-11: "2,50 €"
    final isMbway = widget.method == 'mbway';
    // [Ronda 2] Mesmo defeito da folha do pedido: `useSafeArea` só protege o
    // topo (aplica `SafeArea(bottom: false)`) e `viewInsets` só conta o teclado
    // — sem `padding.bottom` o botão fica atrás da barra do sistema.
    return SingleChildScrollView(
      padding: EdgeInsets.only(
          left: Spacing.lg,
          right: Spacing.lg,
          top: Spacing.lg,
          bottom: Spacing.lg + inset + safeBottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.add_location_alt_outlined,
                  color: context.tema.marcaTexto),
              const SizedBox(width: Spacing.sm),
              Expanded(
                child: Text('Paragem extra — {0}'.trArgs([eur]),
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: context.tema.texto)),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: Icon(Icons.close, color: context.tema.textoSecundario),
                tooltip: 'Fechar'.tr,
              ),
            ],
          ),
          const SizedBox(height: Spacing.xs),
          Text(widget.label,
              style: TextStyle(color: context.tema.textoSecundario)),
          const SizedBox(height: Spacing.md),
          Text(
            isMbway
                ? 'Esta corrida foi paga por MB Way. A paragem é cobrada agora — só é adicionada depois de confirmares no MB Way.'.trK(context.tvdeKind)
                : 'Esta corrida foi paga no cartão. A paragem é cobrada agora — só é adicionada depois de o pagamento passar.'.trK(context.tvdeKind),
            style: TextStyle(color: context.tema.textoSecundario),
          ),
          if (isMbway) ...[
            const SizedBox(height: Spacing.md),
            TextField(
              key: const Key('tvde_stop_mbway_phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: 'Número MBWay'.tr,
                hintText: '9XXXXXXXX'.tr,
                prefixText: '+351 ',
                errorText: _phoneError,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
          const SizedBox(height: Spacing.lg),
          BoraAccentButton(
            key: const Key('tvde_stop_pay_confirm'),
            label: 'Pagar {0} e adicionar'.trArgs([eur]),
            onPressed: _confirm,
          ),
        ],
      ),
    );
  }
}

/// Resultado da folha de pesquisa de parada.
class _PickedStop {
  const _PickedStop({required this.label, required this.lat, required this.lng});
  final String label;
  final double lat;
  final double lng;
}

/// [Feature 1] Folha para o cliente escolher a morada da nova parada (reusa o
/// mesmo AddressAutocompleteField do ecrã de pedido).
class _AddStopSheet extends StatefulWidget {
  const _AddStopSheet({this.title, this.subtitle, this.fieldLabel, this.icon});

  /// [Mudar destino 30/09] a mesma folha serve para o destino novo.
  final String? title;
  final String? subtitle;
  final String? fieldLabel;
  final IconData? icon;

  @override
  State<_AddStopSheet> createState() => _AddStopSheetState();
}

class _AddStopSheetState extends State<_AddStopSheet> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bottomInset = media.viewInsets.bottom;
    // O overlay de sugestões do AddressAutocompleteField abre SEMPRE para baixo
    // (maxHeight 260) e o "campo sobe ao focar" depende de Scrollable.ensureVisible
    // — que é NO-OP sem um Scrollable ancestral. Antes, esta folha usava
    // Column(mainAxisSize.min) sem scroll: o ensureVisible não engatava, o campo
    // ficava colado ao teclado e a lista saía cortada/não-clicável. Fix igual ao
    // ecrã de pedido: folha com altura fixa generosa + SingleChildScrollView, para
    // o campo poder subir ao topo e deixar os 260px da lista acima do teclado.
    // O 0.7 fixo cortava a lista em ecrãs pequenos/teclados altos (0.7*h + teclado
    // > h); preencher exatamente o espaço acima do teclado garante que os 260px
    // da lista ficam SEMPRE visíveis/clicáveis.
    final maxSheet = media.size.height - bottomInset - media.padding.top;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: maxSheet,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Spacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(widget.icon ?? Icons.add_location_alt_outlined,
                      color: context.tema.marcaTexto),
                  const SizedBox(width: Spacing.sm),
                  Expanded(
                    child: Text(widget.title ?? 'Adicionar paragem'.tr,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: context.tema.texto)),
                  ),
                  IconButton(
                    tooltip: 'Fechar'.tr,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: Spacing.xs),
              Text(
                  widget.subtitle ??
                      'Escolhe onde o motorista deve passar a caminho do destino.'.trK(context.tvdeKind),
                  style:
                      TextStyle(color: context.tema.textoSecundario, fontSize: 13)),
              const SizedBox(height: Spacing.md),
              AddressAutocompleteField(
                controller: _controller,
                labelText: widget.fieldLabel ?? 'Morada da paragem'.tr,
                // Escolher aqui fecha a folha e cobra/acrescenta a paragem:
                // só por toque numa sugestão, nunca ao sair do campo.
                confirmarAoSair: false,
                onSelected: (address, coords) {
                  if (coords == null) return;
                  Navigator.pop(
                    context,
                    _PickedStop(
                        label: address,
                        lat: coords.latitude,
                        lng: coords.longitude),
                  );
                },
              ),
              // Espaço abaixo do campo: dá extensão de scroll para o ensureVisible
              // puxar o campo ao topo e deixar os 260px da lista visíveis.
              const SizedBox(height: 280),
            ],
          ),
        ),
      ),
    );
  }
}
