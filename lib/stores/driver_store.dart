import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../dispatch/driver_capacity_service.dart';
import '../models/driver_model.dart';
import '../models/falha_de_acao.dart' show kAcaoTimeout;
import '../models/online_resultado.dart';
import '../models/order_model.dart';
import '../services/fcm_token_helper.dart';
import '../services/floating_bubble_service.dart';
import '../services/foreground_service.dart';
import '../services/offer_presentation_gate.dart';
import '../services/porta_online_service.dart';
import '../services/push_token_service.dart';
import '../services/web_presence.dart';
import '../utils/constants.dart';
import '../utils/mensagem_online_recusado.dart' show CodigoOnline;
import '../utils/reconexao_canal_ofertas.dart';
import '../utils/travao_posicao.dart';

/// Grava `drivers.is_online` da linha do próprio (por `user_id`) e devolve a
/// linha como ficou no servidor (`null` = nenhuma linha). Troca-se nos testes.
typedef GravarOnline = Future<Map<String, dynamic>?> Function(
    String userId, bool online);

class DriverStore extends ChangeNotifier {
  String _primaryDriverId = 'driver-main';
  static const int _locationAnimationSteps = 12;
  static const Duration _locationAnimationStepDuration =
      Duration(milliseconds: 80);

  /// Exec6.16 CAMADA 4 — referência singleton para o lifecycle observer
  /// em main.dart chamar forceResubscribeIfStale() on resumed sem precisar
  /// de context (Provider). Provider já garante única instância via app tree.
  static DriverStore? instance;

  /// [ligarAoServidor] = false e [gravarOnline] só servem os testes (sem
  /// canais em tempo real nem escuta da sessão; gravação falsa).
  DriverStore({
    DriverCapacityService? capacityService,
    GravarOnline? gravarOnline,
    bool ligarAoServidor = true,
  })  : _capacityService = capacityService ?? DriverCapacityService(),
        _gravarOnlineTeste = gravarOnline {
    instance = this;
    if (!ligarAoServidor) return;
    _initialiseRealtimeDriverTracking();
    _listenAuthChanges();
  }

  final DriverCapacityService _capacityService;
  final GravarOnline? _gravarOnlineTeste;
  final List<DriverModel> _drivers = [];
  // `late`: só se vai buscar ao primeiro uso (o construtor de teste, com
  // ligarAoServidor=false, já não toca no Supabase).
  late final SupabaseClient _client = Supabase.instance.client;

  // _trackingTimer / _trackedOrderId are kept for API compatibility with
  // OrderStore callers (startTracking / stopTracking / updateTrackingTarget),
  // but _tickTracking no longer simulates movement — real GPS from
  // DriverHomeScreen._startIdleLocationTracking and
  // DriverMapScreen._listenToDriverLocation owns the driver position.
  Timer? _trackingTimer;
  String? _trackedOrderId;
  RealtimeChannel? _driverLocationChannel;
  // Sessão 2026-05-24 (Fix #2 — híbrido Uber): canal realtime que ouve o
  // broadcast `driver-offer:{driverId}` emitido pelo notify-driver v29.
  // Caminho mais rápido do híbrido (<1s) — vence quase sempre o FCM (1-5s).
  // Dedup cross-path em NotificationService.showDriverOfferOverlay.
  RealtimeChannel? _driverOfferChannel;
  final Map<String, Timer> _locationAnimations = <String, Timer>{};
  StreamSubscription<AuthState>? _authSubscription;
  StreamSubscription<String>? _fcmTokenRefreshSubscription;

  DriverModel? get currentDriver => getDriverById(_primaryDriverId);

  VehicleType get currentVehicleType =>
      currentDriver?.vehicleType ?? VehicleType.motorcycle;

  String get currentDriverId => _primaryDriverId;

  List<DriverModel> get drivers => List.unmodifiable(_drivers);

  List<DriverModel> get onlineDrivers =>
      _drivers.where((driver) => driver.isOnline).toList(growable: false);

  DriverCapacityService get capacityService => _capacityService;

  // ── Token balance ──────────────────────────────────────────────────────────
  int _tokenBalance = 0;
  int get tokenBalance => _tokenBalance;

  Future<int> fetchTokenBalance() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return 0;
    try {
      final response = await _client.rpc(
        'get_user_tokens',
        params: {'p_user_id': userId},
      );
      return (response as num?)?.toInt() ?? 0;
    } catch (e) {
      debugPrint('[DriverStore] fetchTokenBalance error: $e');
      return 0;
    }
  }

  Future<void> loadTokenBalance() async {
    _tokenBalance = await fetchTokenBalance();
    notifyListeners();
  }

  /// [Web 16/09] O botão "Ativar notificações" da PWA chama isto DEPOIS de
  /// um toque do estafeta — o navegador só pede permissão a partir de um
  /// gesto do utilizador, nunca no arranque.
  Future<void> registarPushAposToque() => _saveFcmToken();

  Future<void> _saveFcmToken() async {
    final driverId = _primaryDriverId;
    if (driverId.isEmpty || driverId == 'driver-main') return;
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;

      // Fallback multi-device: garante driver_push_tokens mesmo que o UPDATE
      // em drivers.fcm_token falhe por RLS (driver não aprovado).
      PushTokenService.registerForRole('driver').ignore();

      // [iPhone 2026-09-21] No iOS o helper espera pelo token APNs antes de
      // pedir o FCM (senão lança apns-token-not-set). Android/web: igual.
      final token = await FcmTokenHelper.getToken(
        messaging,
        // Web: o FCM só dá token com a chave VAPID do projecto Firebase
        // (lida de web/firebase-config.js, a mesma fonte do service worker).
        vapidKey: kIsWeb ? WebPresence.instance.firebaseVapidKey : null,
      );
      if (token != null) {
        // IDENTIDADE DO ESTAFETA (16/08, 16/09): driverId é o auth uid =
        // drivers.user_id. Por `id` dava 0 linhas em quem tem id ≠ user_id
        // (foi assim que o Ney ficou sem token e sem online a 16/09).
        await _client
            .from('drivers')
            .update({'fcm_token': token}).eq('user_id', driverId);
        debugPrint('[DriverStore] FCM token saved for driver=$driverId: ${token.substring(0, 20)}...');
      }

      _fcmTokenRefreshSubscription?.cancel();
      _fcmTokenRefreshSubscription =
          messaging.onTokenRefresh.listen((newToken) async {
        PushTokenService.registerForRole('driver').ignore();
        await _client
            .from('drivers')
            .update({'fcm_token': newToken}).eq('user_id', _primaryDriverId);
        debugPrint(
            '[DriverStore] FCM token refreshed for driver=$_primaryDriverId');
      });
    } catch (e) {
      debugPrint('[DriverStore] _saveFcmToken error: $e');
    }
  }

  void _listenAuthChanges() {
    _authSubscription = _client.auth.onAuthStateChange.listen((authState) {
      final user = authState.session?.user;

      if (user == null) {
        // Logout — clear all driver state so the next login starts clean.
        // Without this, the previous driver's data leaks into the next session.
        _drivers.clear();
        _primaryDriverId = 'driver-main';
        // [B4 · 01/11] a resposta "pode ficar online" era do estafeta que saiu.
        PortaOnline.esquecer();
        // [ronda 04/10 #1] o canal de ofertas do estafeta que saiu fecha-se
        // também (antes ficava aberto e a reconectar sozinho).
        _lastSubscribedDriverId = null;
        _reconnectTimer?.cancel();
        unawaited(_unsubscribeDriverOfferChannel());
        notifyListeners();
        debugPrint('DriverStore: session ended — driver state cleared.');
        _restartLocationChannel();
        return;
      }

      final meta = user.userMetadata ?? {};
      final role = meta['bora_role'] as String?;
      if (role != 'driver') return;
      syncDriverWithAuth(user.id);
    });
  }

  Future<void> syncDriverWithAuth(String uid) async {
    if (uid.isEmpty) return;
    if (_primaryDriverId == uid && getDriverById(uid) != null) return;

    final oldId = _primaryDriverId;
    if (oldId != uid) {
      // Remove the old placeholder or previous driver slot.
      _drivers.removeWhere((d) => d.id == oldId);
      _primaryDriverId = uid;
    }

    final existing = getDriverById(uid);
    if (existing != null) {
      notifyListeners();
      return;
    }

    try {
      // Chave correta = user_id (= auth.uid()). Nos motoristas reais id <> user_id;
      // por id a query não achava a linha → currentDriver ficava null → o toggle
      // online (getDriverById) era bloqueado e o GPS/ping nunca arrancava.
      final rows =
          await _client.from('drivers').select().eq('user_id', uid).limit(1);

      if (rows.isNotEmpty) {
        final row = rows.first;
        final lat = row['lat'] as num?;
        final lng = row['lng'] as num?;
        final rawVehicle = row['vehicle_type'] as String?;

        final driver = DriverModel(
          id: uid,
          name: row['name'] as String? ?? uid,
          location: (lat != null && lng != null)
              ? LatLng(lat.toDouble(), lng.toDouble())
              : const LatLng(40.5321, -7.2671),
          vehicleType: VehicleTypeDb.fromDb(rawVehicle),
          phone: row['phone'] as String? ?? '',
          isOnline: row['is_online'] as bool? ?? false,
          avgRating: (row['avg_rating'] as num?)?.toDouble(),
          ratingsCount: (row['ratings_count'] as num?)?.toInt() ?? 0,
        );
        _drivers.add(driver);
        debugPrint(
            '[DriverStore] syncDriverWithAuth: loaded "$uid" from DB (is_online=${driver.isOnline})');
      } else {
        // Sem linha em `drivers`: fica só o modelo em memória. NÃO se cria a
        // linha aqui (02/10/2026) — criava-se, e bastava alguém sem ficha de
        // estafeta abrir este ecrã (p.ex. uma profissional de limpeza a ver
        // "em análise") para ganhar uma candidatura de estafeta pendente, sem
        // veículo nem documentos. Quem cria a linha é a candidatura
        // (`driver_register_or_update`), e só ela.
        debugPrint(
            '[DriverStore] syncDriverWithAuth: no row for "$uid" — sem ficha de estafeta');
        _drivers.add(DriverModel(
          id: uid,
          name: uid,
          location: kGuardaCenter,
          vehicleType: VehicleType.motorcycle,
          isOnline: false,
        ));
      }
    } catch (e) {
      debugPrint('DriverStore.syncDriverWithAuth: error => $e');
    }

    notifyListeners();
    // Load token balance in background after driver row is ready.
    unawaited(loadTokenBalance());
    // Save FCM token now that _primaryDriverId is a valid auth UID.
    unawaited(_saveFcmToken());
  }

  /// Marca de "esta sessão não tem estafeta": o resto da app (pedidos, avisos,
  /// batimento) já a trata como "não é um estafeta a sério".
  static const String semEstafeta = 'driver-main';

  /// O id do estafeta desta sessão: o que foi dado, senão o da sessão aberta.
  ///
  /// fechar-app-15-11 (Bloco 3b): sem um nem outro NÃO se inventa id. Antes
  /// fazia-se `driver-<telefone>` e, quando o telemóvel perdia a sessão (a
  /// 14/11 saiu das duas contas guardadas), a app ficava a pedir ofertas e
  /// pedidos por um id que não existe em lado nenhum: o `user_id` é que manda
  /// em tudo o que o estafeta vê (`assigned_driver_id`,
  /// `current_driver_offer_id`), e um id inventado nunca bate com ele.
  @visibleForTesting
  static String resolverIdDoEstafeta({String? driverId, String? authUid}) {
    if (driverId != null && driverId.isNotEmpty) return driverId;
    if (authUid != null && authUid.isNotEmpty) return authUid;
    return semEstafeta;
  }

  void configurePrimaryDriver({
    required String name,
    required String phone,
    required VehicleType vehicleType,
    String? licensePlate,
    String? driverId,
  }) {
    final resolvedId = resolverIdDoEstafeta(
      driverId: driverId,
      authUid: _client.auth.currentUser?.id,
    );

    if (_primaryDriverId != resolvedId) {
      _drivers.removeWhere((d) => d.id == _primaryDriverId);
      _primaryDriverId = resolvedId;
    }

    var driver = getDriverById(_primaryDriverId);
    if (driver == null) {
      driver = DriverModel(
        id: _primaryDriverId,
        name: name,
        location: kGuardaCenter,
        vehicleType: vehicleType,
        phone: phone,
        isOnline: false,
      );
      _drivers.add(driver);
      debugPrint(
          '[DriverStore] configurePrimaryDriver: new driver id=$_primaryDriverId');
    } else {
      driver
        ..name = name
        ..phone = phone
        ..vehicleType = vehicleType
        ..licensePlate = licensePlate;
    }
    notifyListeners();

    // Trigger a full DB sync to pick up persisted fields (location, vehicle, etc.).
    syncDriverWithAuth(_primaryDriverId);
  }

  DriverModel? getDriverById(String id) {
    try {
      return _drivers.firstWhere((driver) => driver.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Há um "ficar online" a meio (pergunta + gravação no servidor).
  bool _aLigar = false;

  /// Assinatura antiga (`bool`), mantida porque o `OrderStore` (zona
  /// protegida, não se mexe) ainda a chama em `toggleDriverAvailability`.
  ///
  /// OFFLINE: igual a [alternarOnline] (muda já e devolve true; false com
  /// pedidos em curso). ONLINE: [B4 · 01/11/2026] já NÃO liga o botão antes
  /// do servidor — arranca o [alternarOnline] e devolve `false` ("ainda não
  /// está online"); o botão fica verde sozinho quando o servidor confirmar.
  /// Os ecrãs chamam [alternarOnline] para ter o motivo de uma recusa.
  bool toggleAvailability(String driverId, bool value) {
    final driver = getDriverById(driverId);
    if (driver == null) return false;
    if (!value && driver.activeAssignments.isNotEmpty) return false;
    if (driver.isOnline == value) return true;
    if (!value) {
      // Sem awaits antes de mudar o estado: o efeito é imediato.
      unawaited(alternarOnline(driverId, false));
      return true;
    }
    unawaited(alternarOnline(driverId, true));
    return false;
  }

  /// [B4 · 01/11/2026] Liga/desliga o botão Online.
  ///
  /// OFFLINE: muda já no telemóvel (é a vontade dele) e grava em segundo plano.
  ///
  /// ONLINE: 1) pergunta ao servidor (`prestador_pode_ficar_online`) ANTES de
  /// mexer no estado local — conta por aprovar, recusada ou bloqueada não
  /// liga; 2) grava `is_online=true` e lê a linha devolvida (o gatilho
  /// `trg_online_so_aprovado` ainda pode recusar); 3) só com o servidor a
  /// confirmar o botão fica verde e o serviço de fundo arranca. Antes o botão
  /// ficava verde primeiro e a gravação engolia o erro — o estafeta via
  /// "Online" e nunca recebia nada.
  Future<OnlineResultado> alternarOnline(String driverId, bool value) async {
    final driver = getDriverById(driverId);
    if (driver == null) {
      return OnlineResultado.recusado(CodigoOnline.semConta);
    }
    if (!value && driver.activeAssignments.isNotEmpty) {
      return OnlineResultado.recusado(CodigoOnline.pedidosAtivos);
    }
    if (driver.isOnline == value) return const OnlineResultado.ok();

    if (!value) {
      driver.isOnline = false;
      notifyListeners();
      unawaited(updateDriverOnlineStatus(driverId, false));
      // Sessão 2026-05-17 — foreground service: pára a notificação
      // persistente e o processo ativo ao ficar Offline.
      unawaited(_syncForegroundService(false, driverId));
      return const OnlineResultado.ok();
    }

    if (_aLigar) return OnlineResultado.recusado(CodigoOnline.emCurso);
    _aLigar = true;
    try {
      // 1) Pode? (falha aberta em erro de rede — o gatilho é o travão final)
      final porta = await PortaOnline.verificar();
      if (!porta.ok) {
        debugPrint('[DriverStore] online recusado pelo servidor: ${porta.codigo}');
        return porta;
      }
      // 2) Grava e confirma pela linha devolvida.
      final gravado = await updateDriverOnlineStatus(driverId, true);
      if (!gravado.ok) return gravado;
      // 3) Confirmado: agora sim, o botão fica verde.
      final atual = getDriverById(driverId);
      // Saiu da conta entretanto: não se arranca o serviço de fundo.
      if (atual == null) {
        return OnlineResultado.recusado(CodigoOnline.semConta);
      }
      if (!atual.isOnline) {
        atual.isOnline = true;
        notifyListeners();
      }
      // Sessão 2026-05-17 — foreground service: notificação persistente +
      // processo activo enquanto driver está Online (padrão Glovo/Uber).
      unawaited(_syncForegroundService(true, driverId));
      return const OnlineResultado.ok();
    } finally {
      _aLigar = false;
    }
  }

  /// [24/10/2026] Ao abrir a app (ou voltar a ela) com o botão LIGADO: se o
  /// serviço de fundo morreu entretanto, arranca-o outra vez. Antes só o
  /// toque no botão o ligava — o Valdemir ficou de 20/10 em diante "ligado"
  /// sem sinal porque o telemóvel matou o serviço e abrir a app não o religava.
  /// Nunca liga ninguém: só age se o botão já está ligado.
  /// Silencioso: não pede autorizações (isso é do toque no botão). Só Android.
  Future<void> garantirServicoDeFundo() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final driver = currentDriver;
    if (driver == null || !driver.isOnline) return;
    if (await BoraForegroundService.estaACorrer()) return;
    final authId = _client.auth.currentUser?.id ?? '';
    final id = (driver.id.isEmpty || driver.id == 'driver-main') ? authId : driver.id;
    if (id.isEmpty || id == 'driver-main') return;
    debugPrint('[DriverStore] serviço de fundo parado com o botão ligado — religar');
    await BoraForegroundService.religarSemPedidos(id);
  }

  /// Liga o foreground service quando driver vai Online; pára quando offline.
  /// Pede POST_NOTIFICATIONS (Android 13+) se ainda não concedido.
  /// Sessão 2026-05-19 — também activa a floating bubble (Sistema B).
  Future<void> _syncForegroundService(bool online, String driverId) async {
    try {
      if (online) {
        final granted =
            await BoraForegroundService.ensureNotificationPermission();
        if (!granted) {
          debugPrint(
              '[DriverStore] foreground notif perm denied — service não iniciado');
          return;
        }
        // Resolver ID: 'driver-main' é um placeholder inválido para polling.
        // Usar sempre o auth UID como source-of-truth; se ainda não disponível,
        // abortar (o driver não devia estar a ir Online sem sessão auth válida).
        final authId = _client.auth.currentUser?.id ?? '';
        final resolvedId =
            (driverId.isEmpty || driverId == 'driver-main') ? authId : driverId;
        if (resolvedId.isEmpty || resolvedId == 'driver-main') {
          debugPrint(
              '[DriverStore] FGS abortado — driverId não resolvido (raw=$driverId authId=$authId)');
          return;
        }
        // Salvar driverId ANTES de startDriver para que o primeiro onRepeatEvent
        // já encontre o ID disponível via getData (evita early return por null).
        await BoraForegroundService.saveDriverId(resolvedId);
        debugPrint('[DriverStore] FGS saveDriverId OK: $resolvedId');
        // Persiste também para SharedPreferences padrão — usado pelo handler de
        // acção de notificação em background (sem acesso ao FGS).
        SharedPreferences.getInstance().then(
          (prefs) => prefs.setString('bora_driver_id', resolvedId),
        );
        await BoraForegroundService.startDriver();
        // Bolinha estilo Uber/Glovo — pede SYSTEM_ALERT_WINDOW se ainda não
        // concedido. Se utilizador recusar, foreground service continua a
        // funcionar; só a bolinha não aparece.
        unawaited(BoraBubbleService.ensureOverlayPermission()
            .then((_) => BoraBubbleService.setDriverOnline(true)));
        // Fix #2 (2026-05-24) — Híbrido Uber completo: ouvir broadcast
        // realtime `driver-offer:{driverId}` que o notify-driver v29 emite
        // em paralelo com o FCM data-only. Caminho mais rápido (<1s).
        _subscribeDriverOfferChannel(resolvedId);
      } else {
        await BoraForegroundService.clearDriverId();
        await BoraForegroundService.stop();
        await BoraBubbleService.setDriverOnline(false);
        // Offline: nenhum reconnect pendente nem canal para reatar.
        _reconnectTimer?.cancel();
        _lastSubscribedDriverId = null;
        await _unsubscribeDriverOfferChannel();
      }
    } catch (e) {
      debugPrint('[DriverStore] _syncForegroundService error: $e');
    }
  }

  // ── Realtime driver-offer broadcast (Fix #2, 2026-05-24) ────────────────
  //
  // O notify-driver v29 publica em `driver-offer:{driverId}` o evento
  // `new_order_offer` em paralelo com o FCM data-only. Como o broadcast
  // chega ao app em <1s (vs 1-5s do FCM) é normalmente o primeiro a
  // disparar o overlay. Dedup cross-path em
  // NotificationService.showDriverOfferOverlay garante zero duplicação.
  //
  // Sobrevive a navegação entre ecrãs (DriverStore é singleton via Provider)
  // mas NÃO sobrevive a app em background — para isso continuamos a
  // depender do FCM + FGS bridge. É exactamente o desenho do Uber:
  // realtime ganha em foreground, push ganha em background.
  // Exec6.16 (2026-05-25) CAMADA 4 — reconnect agressivo p/ WebSocket Samsung.
  // Driver id sticky para forceResubscribe sem precisar de re-call do callsite.
  String? _lastSubscribedDriverId;
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  static const _maxReconnectDelaySeconds = 30;
  // 29/10/2026 (auditoria no emulador): só o canal atual, e só quando o fecho
  // não foi pedido por nós, pode reagendar — senão o `closed` do nosso próprio
  // removeChannel entrava em ciclo de 3 em 3 s.
  final _reconexao = ReconexaoCanalOfertas();

  void _subscribeDriverOfferChannel(String driverId) {
    if (_driverOfferChannel != null) return;
    _lastSubscribedDriverId = driverId;
    _reconnectAttempt = 0;
    _attachOfferChannel(driverId);
  }

  void _attachOfferChannel(String driverId) {
    try {
      final ch = _client.channel('driver-offer:$driverId')
        ..onBroadcast(
          event: 'new_order_offer',
          callback: (Map<String, dynamic> payload) {
            try {
              final inner = (payload['payload'] is Map)
                  ? Map<String, dynamic>.from(payload['payload'] as Map)
                  : payload;
              final orderId = inner['orderId']?.toString() ?? '';
              if (orderId.isEmpty) return;
              debugPrint('[Realtime] driver-offer broadcast order=$orderId');
              debugPrint('[BORA-OFFER] driver_store realtime BROADCAST → gate.present order=$orderId');
              OfferPresentationGate.present(
                orderId: orderId,
                vendorName: inner['vendorName']?.toString() ?? 'Novo pedido',
                total: inner['total']?.toString() ?? '0.00',
                distanceKm: inner['distanceKm']?.toString() ?? '0',
                driverEarnings:
                    inner['driverEarnings']?.toString() ?? '0.00',
                dropoffAddress: inner['dropoffAddress']?.toString() ?? '',
                offerExpiresAt: (inner['offerExpiresAt'] ??
                        inner['expiresAt'])
                    ?.toString(),
              );
            } catch (e) {
              debugPrint('[Realtime] broadcast callback error: $e');
            }
          },
        );
      // CAMADA 4 — subscribe com onError → backoff reconnect.
      ch.subscribe((status, error) {
        debugPrint('[DriverStore] driver-offer status=$status err=$error');
        if (status == RealtimeSubscribeStatus.subscribed) {
          _reconnectAttempt = 0; // reset
        } else if (status == RealtimeSubscribeStatus.channelError ||
            status == RealtimeSubscribeStatus.closed ||
            status == RealtimeSubscribeStatus.timedOut) {
          if (_reconexao.deveReagendar(canal: ch, estadoDeFalha: true)) {
            _scheduleReconnect();
          } else {
            debugPrint(
                '[DriverStore] driver-offer $status ignorado (fecho pedido por mim ou canal antigo)');
          }
        }
      });
      _driverOfferChannel = ch;
      _reconexao.canalLigado(ch);
      debugPrint('[DriverStore] subscribed realtime driver-offer:$driverId');
    } catch (e) {
      debugPrint('[DriverStore] _attachOfferChannel error: $e');
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    final id = _lastSubscribedDriverId;
    if (id == null || id.isEmpty) return;
    _reconnectAttempt++;
    final delay =
        (_reconnectAttempt * 3).clamp(3, _maxReconnectDelaySeconds);
    debugPrint(
        '[DriverStore] CAMADA 4 reconnect agendado em ${delay}s (attempt=$_reconnectAttempt)');
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: delay), () async {
      await _unsubscribeDriverOfferChannel();
      // Entretanto ficou offline (id limpo) ou mudou de estafeta: não religar.
      if (_lastSubscribedDriverId != id) return;
      _attachOfferChannel(id);
    });
  }

  /// Chamado pelo lifecycle observer no resumed — força re-subscribe se canal
  /// estiver fechado/com erro (WebSocket Samsung pode ter morrido em BG).
  Future<void> forceResubscribeIfStale() async {
    final id = _lastSubscribedDriverId;
    if (id == null || id.isEmpty) return;
    debugPrint('[DriverStore] CAMADA 4 forceResubscribeIfStale driverId=$id');
    await _unsubscribeDriverOfferChannel();
    if (_lastSubscribedDriverId != id) return; // ficou offline entretanto
    _reconnectAttempt = 0;
    _attachOfferChannel(id);
  }

  Future<void> _unsubscribeDriverOfferChannel() async {
    final ch = _driverOfferChannel;
    if (ch == null) return;
    _reconexao.vouFechar();
    try {
      await _client.removeChannel(ch);
      debugPrint('[DriverStore] unsubscribed realtime driver-offer');
    } catch (e) {
      debugPrint('[DriverStore] _unsubscribeDriverOfferChannel error: $e');
    } finally {
      _driverOfferChannel = null;
      _reconexao.fechoConcluido();
    }
  }

  /// Grava `drivers.is_online` e confirma pela linha devolvida.
  ///
  /// [B4 · 01/11/2026] Já não engole o erro: o gatilho
  /// `trg_online_so_aprovado` levanta `"CONTA_NAO_APROVADA: …"` (e afins)
  /// quando a conta não pode ficar online, ou deixa a linha com
  /// `is_online=false`. Se, ao ligar, o servidor não confirmar, o estado local
  /// volta a offline e devolve-se o motivo.
  Future<OnlineResultado> updateDriverOnlineStatus(
      String driverId, bool isOnline) async {
    // IDENTIDADE (16/09): user_id manda. Por `id` o PATCH devolvia 200 com
    // 0 linhas e o estafeta nunca ficava online no servidor. 'driver-main' é
    // um marcador local: resolve-se para o auth uid (como o serviço de fundo).
    final userId = (driverId.isEmpty || driverId == 'driver-main')
        ? (_client.auth.currentUser?.id ?? '')
        : driverId;
    if (userId.isEmpty) {
      if (isOnline) _reverterOnlineLocal(driverId);
      return OnlineResultado.recusado(CodigoOnline.semConta);
    }
    try {
      final gravar = _gravarOnlineTeste ?? _gravarOnlineNoServidor;
      final linha = await gravar(userId, isOnline).timeout(kAcaoTimeout);
      if (linha == null) {
        // 0 linhas: não há ficha de estafeta para este utilizador.
        debugPrint('[DriverStore] updateDriverOnlineStatus: 0 linhas ($userId)');
        if (isOnline) _reverterOnlineLocal(driverId);
        return OnlineResultado.recusado(CodigoOnline.semConta);
      }
      if (linha['is_online'] != isOnline) {
        // O servidor ficou com outro valor (o gatilho pôs offline).
        debugPrint('[DriverStore] updateDriverOnlineStatus: servidor ficou '
            'is_online=${linha['is_online']} (pedido $isOnline)');
        if (isOnline) _reverterOnlineLocal(driverId);
        return OnlineResultado.recusado(CodigoOnline.naoConfirmado);
      }
      // Trigger dispatch imediato para pedidos pendentes sem driver.
      if (isOnline) unawaited(_chamarDispatchParaPendentes());
      return const OnlineResultado.ok();
    } on PostgrestException catch (e) {
      debugPrint('DriverStore: updateDriverOnlineStatus recusado => ${e.message}');
      if (isOnline) _reverterOnlineLocal(driverId);
      return OnlineResultado.doErro(e.message);
    } catch (e) {
      debugPrint('DriverStore: updateDriverOnlineStatus error => $e');
      if (isOnline) _reverterOnlineLocal(driverId);
      // O gatilho também pode chegar por outro tipo de erro com o código no
      // texto; sem código é falta de ligação (não se fica online às escuras).
      final r = OnlineResultado.doErro(e);
      return r.codigo == CodigoOnline.naoConfirmado
          ? OnlineResultado.recusado(CodigoOnline.semLigacao)
          : r;
    }
  }

  Future<Map<String, dynamic>?> _gravarOnlineNoServidor(
      String userId, bool online) async {
    final linha = await _client
        .from('drivers')
        .update({'is_online': online})
        .eq('user_id', userId)
        .select('is_online')
        .maybeSingle();
    return linha;
  }

  /// O servidor não confirmou o "online": o botão volta a offline e o
  /// serviço de fundo (se arrancou) pára.
  void _reverterOnlineLocal(String driverId) {
    final driver = getDriverById(driverId);
    if (driver == null || !driver.isOnline) return;
    driver.isOnline = false;
    notifyListeners();
    unawaited(_syncForegroundService(false, driverId));
  }

  Future<void> _chamarDispatchParaPendentes() async {
    try {
      final pendingOrders = await _client
          .from('orders')
          .select('id')
          .eq('status', 'callingDriver')
          .isFilter('assigned_driver_id', null)
          .isFilter('current_driver_offer_id', null);
      for (final order in List<Map<String, dynamic>>.from(pendingOrders)) {
        await _client.functions.invoke(
          'dispatch-engine',
          body: {'orderId': order['id'] as String},
        );
      }
    } catch (e) {
      debugPrint('[DriverStore] dispatch trigger on online error: $e');
    }
  }

  bool registerOrderForDriver(String driverId, OrderModel order) {
    final driver = getDriverById(driverId);
    if (driver == null) return false;
    if (!driver.supportsService(order.serviceType,
        requiresCar: order.requiresCar)) {
      return false;
    }
    if (driver.activeAssignments.any((info) => info.orderId == order.id)) {
      return true;
    }
    driver.activeAssignments.add(
      DriverAssignmentInfo(
        orderId: order.id,
        serviceType: order.serviceType,
        isPartnerOrder: order.isPartnerOrder,
        vendorName: order.vendorName,
        pickupLocation: order.pickupLocation ?? order.destination,
        pickupStreet: order.pickupStreet ?? order.pickupAddress,
      ),
    );
    order.driverPhone = driver.phone;
    notifyListeners();
    return true;
  }

  bool releaseOrderForDriver(String driverId, String orderId) {
    final driver = getDriverById(driverId);
    if (driver == null) return false;
    final before = driver.activeAssignments.length;
    driver.activeAssignments.removeWhere((info) => info.orderId == orderId);
    final removed = before != driver.activeAssignments.length;
    if (removed) notifyListeners();
    return removed;
  }

  List<DriverAssignmentInfo> assignmentsFor(String driverId) {
    final driver = getDriverById(driverId);
    if (driver == null) return const <DriverAssignmentInfo>[];
    return List.unmodifiable(driver.activeAssignments);
  }

  bool hasActiveOrders(String driverId) {
    final driver = getDriverById(driverId);
    if (driver == null) return false;
    return driver.activeAssignments.isNotEmpty;
  }

  bool canAcceptOrder(String driverId, OrderModel order) {
    final driver = getDriverById(driverId);
    if (driver == null) return false;
    if (!driver.supportsService(order.serviceType,
        requiresCar: order.requiresCar)) {
      return false;
    }
    return _capacityService.canAssignOrder(driver, order);
  }

  // BUG 4 — orders.driver_lat/lng com travão (ver `_travaoPedido`).

  // Throttle do upsert de posição a `drivers` (ver updateDriverLocation).
  LatLng? _lastDriverUpsertLocation;
  // [servidor-leve · 07/12/2026] 5 s + 15 m + sinal de vida 24 s.
  final TravaoPosicao _travaoDrivers = TravaoPosicao();
  final TravaoPosicao _travaoPedido = TravaoPosicao();

  double _distanceMeters(LatLng a, LatLng b) =>
      const Distance().as(LengthUnit.Meter, a, b);

  void updateDriverLocation(String driverId, LatLng location) {
    final driver = getDriverById(driverId);
    if (driver == null) return;
    driver.location = location;
    notifyListeners();

    // Envio por lotes (padrão Uber/Glovo): a UI local actualiza a cada tick,
    // mas o envio à rede respeita um intervalo mínimo — em corrida o stream
    // emite a cada 1s e sem isto o rádio nunca dorme. 5s alinha com o
    // throttle que o cliente já vê em orders.driver_lat. Um salto grande
    // (>30m) fura o throttle para o dispatch nunca ver posição velha.
    //
    // [servidor-leve · 07/12/2026] Parado (≤ 15 m) não volta a escrever a
    // mesma posição de 5 em 5 s: só a cada 24 s como sinal de vida
    // (`TravaoPosicao`). Cada escrita aqui passa pelo gatilho
    // `trg_sync_drivers_to_driver_locations` e pelo tempo real.
    final saltoGrande = _lastDriverUpsertLocation != null &&
        _distanceMeters(_lastDriverUpsertLocation!, location) > 30;
    if (!saltoGrande && !_travaoDrivers.pode(location)) {
      return; // orders.driver_lat abaixo tem o seu próprio travão
    }
    _travaoDrivers.marcarEnviada(location);
    _lastDriverUpsertLocation = location;

    // F5.1 (2026-08-16): era um UPSERT por `id` — se o id da app fosse o
    // user_id, criava um motorista FANTASMA; e é um 3º escritor de presença
    // fora da RPC canónica. Passa a UPDATE (nunca cria) tolerante às duas
    // chaves (doença id≠user_id, caso Valdemir/Erika).
    unawaited(_client
        .from('drivers')
        .update({
          'lat': location.latitude,
          'lng': location.longitude,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .or('id.eq.$driverId,user_id.eq.$driverId')
        .then((_) {})
        .catchError((Object e) {
      debugPrint('[DriverStore] drivers.lat update err: $e');
    }));

    // BUG 4 — também actualiza orders.driver_lat/lng quando há pedido activo
    // em fase em que cliente vê estafeta no mapa. Throttle 5s.
    final trackedId = _trackedOrderId;
    if (trackedId == null || trackedId.isEmpty) return;
    final now = DateTime.now();
    // [servidor-leve · 07/12] Mesmo travão: parado não reescreve o pedido.
    if (!_travaoPedido.pode(location, agora: now)) {
      return;
    }
    _travaoPedido.marcarEnviada(location, agora: now);
    unawaited(
      _client
          .from('orders')
          .update({
            'driver_lat': location.latitude,
            'driver_lng': location.longitude,
          })
          .eq('id', trackedId)
          .inFilter('status',
              ['driverAccepted', 'pickedUp', 'onTheWay']).catchError((e) {
        debugPrint('[DriverStore] orders.driver_lat update err: $e');
        return <Map<String, dynamic>>[];
      }),
    );
  }

  /// Marks this order as the currently tracked one and starts the periodic
  /// timer. The timer NO LONGER simulates movement — real GPS handles position.
  /// It only exists to detect when the order reaches `delivered` and stop.
  void startTracking(OrderModel order) {
    if (order.destination == null && order.pickupLocation == null) return;
    if (_trackedOrderId != order.id) _travaoPedido.esquecer();
    _trackedOrderId = order.id;
    _trackingTimer?.cancel();
    _trackingTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _tickTracking(order);
    });
  }

  void updateTrackingTarget(OrderModel order) {
    if (_trackedOrderId != order.id) return;
    if (order.status == OrderStatus.delivered) {
      stopTracking(order.id);
    }
  }

  void stopTracking(String orderId) {
    if (_trackedOrderId != orderId) return;
    _trackedOrderId = null;
    _trackingTimer?.cancel();
    _trackingTimer = null;
  }

  /// FIX: No longer simulates movement. Real GPS position comes from
  /// DriverHomeScreen._startIdleLocationTracking (idle) and
  /// DriverMapScreen._listenToDriverLocation (active delivery).
  /// This method only stops tracking once the order is delivered.
  void _tickTracking(OrderModel order) {
    if (_trackedOrderId != order.id) return;
    // Stop tracking when order is done — no position simulation.
    final target = _resolveTrackingTarget(order);
    if (target == null) {
      stopTracking(order.id);
    }
  }

  LatLng? _resolveTrackingTarget(OrderModel order) {
    if (order.status.index <= OrderStatus.driverAccepted.index) {
      return order.pickupLocation ?? order.destination;
    }
    if (order.status.index < OrderStatus.delivered.index) {
      return order.destination ?? order.pickupLocation;
    }
    return null;
  }

  void _restartLocationChannel() {
    _driverLocationChannel?.unsubscribe();
    _driverLocationChannel = null;
    _initialiseRealtimeDriverTracking();
    debugPrint('[DriverStore] location channel restarted');
  }

  void _initialiseRealtimeDriverTracking() {
    Future.microtask(_loadInitialDriverLocations);

    _driverLocationChannel = _client.channel('drivers_channel')
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'drivers',
        callback: (payload) => _handleRealtimeDriverRecord(payload.newRecord),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.update,
        schema: 'public',
        table: 'drivers',
        callback: (payload) => _handleRealtimeDriverRecord(payload.newRecord),
      )
      ..subscribe();
  }

  Future<void> _loadInitialDriverLocations() async {
    try {
      final response = await _client
          .from('drivers')
          .select('id, lat, lng, is_online, name, vehicle_type, phone');

      var updated = false;
      for (final item in response) {
        final id = item['id'];
        final lat = item['lat'];
        final lng = item['lng'];
        if (id is! String || lat is! num || lng is! num) continue;

        final location = LatLng(lat.toDouble(), lng.toDouble());
        var driver = getDriverById(id);
        if (driver == null) {
          final rawName = item['name'];
          final rawVehicle = item['vehicle_type'];
          driver = DriverModel(
            id: id,
            name: rawName is String && rawName.isNotEmpty ? rawName : id,
            location: location,
            vehicleType: VehicleTypeDb.fromDb(rawVehicle as String?),
            phone: item['phone'] as String? ?? '',
            isOnline: item['is_online'] as bool? ?? false,
          );
          _drivers.add(driver);
        } else {
          driver.location = location;
          driver.isOnline = item['is_online'] as bool? ?? false;
        }
        updated = true;
      }

      final authUser = _client.auth.currentUser;
      if (authUser != null) {
        final meta = authUser.userMetadata ?? {};
        if (meta['bora_role'] == 'driver') {
          final uid = authUser.id;
          // Only auto-sync when _primaryDriverId is still the initial
          // placeholder. If it was already updated by _listenAuthChanges or
          // configurePrimaryDriver, leave it alone — overwriting it here
          // would re-introduce the multi-login data leak.
          if (_primaryDriverId == 'driver-main' && getDriverById(uid) != null) {
            _drivers.removeWhere((d) => d.id == 'driver-main');
            _primaryDriverId = uid;
            updated = true;
            debugPrint(
                'DriverStore: auto-synced primaryDriverId to auth uid "$uid"');
          }
        }
      }

      if (updated) notifyListeners();
    } catch (error) {
      debugPrint('DriverStore: Failed to bootstrap driver locations => $error');
    }
  }

  void _handleRealtimeDriverRecord(Map<String, dynamic>? record) {
    if (record == null) return;
    final id = record['id'];
    final lat = record['lat'];
    final lng = record['lng'];
    if (id is! String || lat is! num || lng is! num) return;

    final target = LatLng(lat.toDouble(), lng.toDouble());
    var driver = getDriverById(id);
    if (driver == null) {
      final rawName = record['name'];
      driver = DriverModel(
        id: id,
        name: rawName is String && rawName.isNotEmpty ? rawName : id,
        location: target,
        vehicleType: VehicleType.motorcycle,
        isOnline: record['is_online'] as bool? ?? false,
      );
      _drivers.add(driver);
      notifyListeners();
      return;
    }
    final isOnlineRaw = record['is_online'] as bool?;
    if (isOnlineRaw != null) driver.isOnline = isOnlineRaw;

    // [Perf] O próprio motorista NÃO se anima a si mesmo.
    //
    // Ele escreve a sua posição em `drivers` (updateDriverLocation) e o realtime
    // devolve-lhe o seu próprio UPDATE. Animar isso disparava um
    // Timer.periodic(80ms) × 12 com notifyListeners() a cada passo — ~12
    // rebuilds/segundo de toda a árvore, com dois GoogleMap montados. Era a
    // causa dominante do mapa a travar ao aceitar corrida.
    //
    // A interpolação suave existe para o mapa do CLIENTE ver o carro dos
    // OUTROS deslizar; para o próprio, o GPS local já é a fonte melhor e mais
    // fresca — aqui basta assentar a posição sem animação.
    if (id == _primaryDriverId) {
      driver.location = target;
      _locationAnimations.remove(driver.id)?.cancel();
      notifyListeners();
      return;
    }

    _animateDriverTowards(driver, target);
  }

  void _animateDriverTowards(DriverModel driver, LatLng target) {
    final current = driver.location;
    if ((current.latitude - target.latitude).abs() < 1e-6 &&
        (current.longitude - target.longitude).abs() < 1e-6) {
      return;
    }

    _locationAnimations.remove(driver.id)?.cancel();

    final distanceKm = const Distance().as(
      LengthUnit.Kilometer,
      current,
      target,
    );

    if (!distanceKm.isFinite || distanceKm < 0.01) {
      driver.location = target;
      notifyListeners();
      return;
    }

    var step = 0;
    _locationAnimations[driver.id] = Timer.periodic(
      _locationAnimationStepDuration,
      (timer) {
        step++;
        final progress = step / _locationAnimationSteps;
        final nextLat =
            current.latitude + (target.latitude - current.latitude) * progress;
        final nextLng = current.longitude +
            (target.longitude - current.longitude) * progress;
        driver.location = LatLng(nextLat, nextLng);
        notifyListeners();

        if (step >= _locationAnimationSteps) {
          timer.cancel();
          _locationAnimations.remove(driver.id);
          driver.location = target;
          notifyListeners();
        }
      },
    );
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _fcmTokenRefreshSubscription?.cancel();
    _trackingTimer?.cancel();
    for (final timer in _locationAnimations.values) {
      timer.cancel();
    }
    _locationAnimations.clear();
    if (_driverLocationChannel != null) {
      unawaited(_driverLocationChannel!.unsubscribe());
    }
    _driverLocationChannel = null;
    super.dispose();
  }
}
