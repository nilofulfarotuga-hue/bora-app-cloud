import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_overlay_window/flutter_overlay_window.dart' as fow;
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'notification_service.dart' show postWakeActivityNotification;
import 'tvde_visibilidade.dart';

/// [GPS parado · 10/11/2026] Marca desta versão do código da posição em fundo.
/// Vai em `driver_posicao_segredo(p_app_build)` e fica em
/// `driver_locations.app_build`: é por ela que a tarefa da ronda sabe que um
/// estafeta já tem a app nova antes de apertar a janela do GPS para 900 s.
const int kGpsParadoVersao = 20261110;

/// O que fazer com a resposta de `driver_posicao_segredo`.
enum ResultadoPosicaoSegredo {
  /// Posição gravada.
  enviada,

  /// O estafeta já não está online no servidor: não insistir.
  desligado,

  /// O servidor recusou o segredo: largá-lo e seguir pelo token, se houver.
  largarSegredo,

  /// Função ainda não publicada, erro de rede ou resposta estranha: tentar o
  /// caminho antigo (token), sem largar o segredo.
  tentarToken,
}

/// Decide pela resposta HTTP de `driver_posicao_segredo` (pura, testada em
/// `test/gps_parado_fundo_test.dart`).
ResultadoPosicaoSegredo resultadoPosicaoComSegredo(int status, String corpo) {
  if (status != 200) return ResultadoPosicaoSegredo.tentarToken;
  try {
    final j = jsonDecode(corpo);
    if (j is! Map) return ResultadoPosicaoSegredo.tentarToken;
    if (j['ok'] == true) return ResultadoPosicaoSegredo.enviada;
    switch (j['error']) {
      case 'offline':
        return ResultadoPosicaoSegredo.desligado;
      case 'forbidden':
        return ResultadoPosicaoSegredo.largarSegredo;
      default:
        return ResultadoPosicaoSegredo.tentarToken;
    }
  } catch (_) {
    return ResultadoPosicaoSegredo.tentarToken;
  }
}

/// Foreground service wrapper para manter driver/parceiro sempre activos
/// em background com notificação persistente (padrão Glovo/Uber Eats).
///
/// Sessão 2026-05-17:
/// - Driver: ao ir Online → notificação "🟢 Bora — Online | À espera de pedidos"
/// - Parceiro: ao abrir loja → notificação "🟢 Bora — Loja aberta"
/// - Android: foreground service real (sobrevive app fechada via swipe).
/// - iOS: usa UIBackgroundModes + APNs priority 10 (não há FS real no iOS).
///
/// Heartbeat 30s continua em [HeartbeatService] no main isolate — a presença
/// do foreground service garante que o processo não é morto pelo OS, pelo que
/// o Timer existente continua a executar.
class BoraForegroundService {
  static const int _serviceId = 1001;
  static const String _channelId = 'bora_service';
  static const String _channelName = 'Bora — Serviço de pedidos';
  static const String _channelDescription =
      'Mantém a app activa para receber pedidos em background.';

  static bool _initialized = false;

  /// Configura o canal Android + opções iOS. Idempotente.
  /// Chamar uma única vez durante o boot da app (ver `main.dart`).
  static Future<void> init() async {
    if (_initialized) return;
    // Persistir credenciais no SharedPreferences para o FGS isolate usar como
    // fallback via getData — necessário porque String.fromEnvironment pode ficar
    // vazio no isolate separado dependendo do build runner.
    const initUrl = String.fromEnvironment('SUPABASE_URL');
    const initKey = String.fromEnvironment('SUPABASE_ANON_KEY');
    if (initUrl.isNotEmpty) {
      await FlutterForegroundTask.saveData(key: 'fgs_supabase_url', value: initUrl);
    }
    if (initKey.isNotEmpty) {
      await FlutterForegroundTask.saveData(key: 'fgs_supabase_key', value: initKey);
    }
    // Guarda também em SharedPreferences standard — o handler de acção de
    // notificação em background não tem acesso ao FlutterForegroundTask.
    final prefs = await SharedPreferences.getInstance();
    if (initUrl.isNotEmpty) await prefs.setString('bora_supabase_url', initUrl);
    if (initKey.isNotEmpty) await prefs.setString('bora_supabase_anon_key', initKey);
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: _channelId,
        channelName: _channelName,
        channelDescription: _channelDescription,
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
        showWhen: false,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        // Exec6.16 (2026-05-25) CAMADA 3 — polling cada 10s (era 30s).
        // Rede de segurança quando realtime WebSocket morre em BG longo.
        // Camada 2 (moveTaskToBack) mantém main isolate vivo para casos
        // rápidos; este polling cobre Doze mode + swipe-away.
        // [Oferta na hora · 23/09] 7,5 s: o batimento sai a cada 2 ticks
        // (~15 s) e a pesquisa de oferta fica mais rápida do que era.
        eventAction: ForegroundTaskEventAction.repeat(7500),
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
    _initialized = true;
    debugPrint('[BoraForegroundService] initialised');
  }

  /// Pede exclusão da optimização de bateria (Android 6+).
  /// Sem isto o OS pode matar o foreground service em background longo.
  static Future<void> ensureBatteryOptimization() async {
    try {
      if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
        await FlutterForegroundTask.requestIgnoreBatteryOptimization();
      }
    } catch (e) {
      debugPrint('[BoraForegroundService] battery opt error: $e');
    }
  }

  /// Pede permissão POST_NOTIFICATIONS (Android 13+) se ainda não concedida.
  /// Returns `true` quando o utilizador concedeu.
  static Future<bool> ensureNotificationPermission() async {
    try {
      final status = await FlutterForegroundTask.checkNotificationPermission();
      if (status == NotificationPermission.granted) return true;
      final granted =
          await FlutterForegroundTask.requestNotificationPermission();
      return granted == NotificationPermission.granted;
    } catch (e) {
      debugPrint('[BoraForegroundService] permission error: $e');
      return false;
    }
  }

  /// Persiste o driverId para o FGS task poder fazer polling.
  static Future<void> saveDriverId(String driverId) async {
    await FlutterForegroundTask.saveData(key: 'driverId', value: driverId);
    await _ligarTokenDeSessao();
    // Sem await: ficar online nunca espera por esta chamada.
    unawaited(_guardarSegredoDoBatimento());
  }

  /// Limpa o driverId quando driver fica offline (polling pára).
  static Future<void> clearDriverId() async {
    await FlutterForegroundTask.removeData(key: 'driverId');
    await FlutterForegroundTask.removeData(key: _kTokenSessao);
    await FlutterForegroundTask.removeData(key: _kSegredoBatimento);
  }

  static const String _kSegredoBatimento = 'fgs_hb_segredo';

  /// [ronda 04/10 · despacho A6] O batimento em segundo plano corre sem
  /// sessão, com a chave pública da app — por isso o `driver_heartbeat_by_id`
  /// tinha de aceitar qualquer id. Com sessão pede-se aqui o segredo do
  /// próprio estafeta e o serviço passa a bater por `driver_heartbeat_segredo`,
  /// que só aceita quem o tem. Sem segredo (ou se falhar) fica o caminho
  /// antigo, até todas as versões da app usarem este.
  static Future<void> _guardarSegredoDoBatimento() async {
    try {
      final r = await Supabase.instance.client
          .rpc('driver_heartbeat_segredo_obter')
          .timeout(const Duration(seconds: 8));
      if (r is Map && r['ok'] == true && r['segredo'] is String) {
        await FlutterForegroundTask.saveData(
            key: _kSegredoBatimento, value: r['segredo'] as String);
      }
    } catch (e) {
      debugPrint('[BoraForegroundService] segredo do batimento: $e');
    }
  }

  static const String _kTokenSessao = 'fgs_access_token';
  static StreamSubscription<AuthState>? _authSub;

  /// [Oferta na hora · 23/09] O serviço guarda o token de sessão do motorista
  /// (e cada renovação) para, se a app principal morrer (fechada de lado),
  /// continuar a mandar a posição pela RPC autenticada `driver_update_location`
  /// — a mesma de sempre, sem RPC anónima nova que deixasse falsificar a
  /// posição de um motorista. Enquanto a app principal está viva é ela que
  /// manda a posição e o serviço não duplica.
  static Future<void> _ligarTokenDeSessao() async {
    try {
      final auth = Supabase.instance.client.auth;
      final atual = auth.currentSession?.accessToken;
      if (atual != null && atual.isNotEmpty) {
        await FlutterForegroundTask.saveData(key: _kTokenSessao, value: atual);
      }
      _authSub ??= auth.onAuthStateChange.listen((estado) {
        final t = estado.session?.accessToken;
        if (t != null && t.isNotEmpty) {
          unawaited(
              FlutterForegroundTask.saveData(key: _kTokenSessao, value: t));
        } else if (estado.event == AuthChangeEvent.signedOut) {
          unawaited(FlutterForegroundTask.removeData(key: _kTokenSessao));
        }
      });
    } catch (e) {
      debugPrint('[BoraForegroundService] token de sessão: $e');
    }
  }

  /// [24/10/2026] Ao abrir a app com o botão ligado e o serviço morto: religa
  /// SEM pedir nada à pessoa (nem bateria, nem notificações, nem "sobrepor") —
  /// esses pedidos são do momento em que ela liga o botão. Só no Android.
  static Future<bool> religarSemPedidos(String driverId) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    if (driverId.isEmpty) return false;
    try {
      if (await FlutterForegroundTask.isRunningService) return true;
      await saveDriverId(driverId);
      return await _religarSemPedidos(driverId);
    } catch (e) {
      debugPrint('[BoraForegroundService] religarSemPedidos error: $e');
      return false;
    }
  }

  static Future<bool> _religarSemPedidos(String driverId) async {
    await init();
    final result = await FlutterForegroundTask.startService(
      serviceId: _serviceId,
      notificationTitle: '🟢 Bora — estás online',
      notificationText: _textoOnline(),
      callback: boraForegroundCallback,
    );
    final ok = _resultIsSuccess(result);
    debugPrint('[BoraForegroundService] religar ($driverId) => $ok');
    return ok;
  }

  /// Inicia o serviço com a notificação fixa "Bora — estás online".
  /// Idempotente — se já estiver a correr, devolve `true` sem reiniciar.
  static Future<bool> startDriver() async {
    return _start(
      title: '🟢 Bora — estás online',
      text: _textoOnline(),
    );
  }

  /// 26/11/2026 (arquivo-tvde-total): a notificação fixa do estafeta não fala
  /// de corridas com o Bora Motorista fechado (TvdeVisibilidade; fora da app
  /// principal o interruptor fica fechado, que é o seguro).
  static String _textoOnline() => TvdeVisibilidade.aberto
      ? 'Recebes as corridas e os pedidos na hora.'
      : 'Recebes os pedidos na hora.';

  /// Inicia o serviço com a notificação "🟢 Bora — Loja aberta".
  static Future<bool> startPartner() async {
    return _start(
      title: '🟢 Bora — Loja aberta',
      text: 'A receber pedidos...',
    );
  }

  static Future<bool> _start({
    required String title,
    required String text,
  }) async {
    try {
      await ensureBatteryOptimization();
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.updateService(
          notificationTitle: title,
          notificationText: text,
        );
        return true;
      }
      final result = await FlutterForegroundTask.startService(
        serviceId: _serviceId,
        notificationTitle: title,
        notificationText: text,
        callback: boraForegroundCallback,
      );
      final ok = _resultIsSuccess(result);
      debugPrint('[BoraForegroundService] startService($title) => $ok');
      return ok;
    } catch (e) {
      debugPrint('[BoraForegroundService] start error: $e');
      return false;
    }
  }

  /// Pára o serviço. Idempotente.
  static Future<bool> stop() async {
    try {
      if (!await FlutterForegroundTask.isRunningService) return true;
      final result = await FlutterForegroundTask.stopService();
      final ok = _resultIsSuccess(result);
      debugPrint('[BoraForegroundService] stopService => $ok');
      return ok;
    } catch (e) {
      debugPrint('[BoraForegroundService] stop error: $e');
      return false;
    }
  }

  /// [24/10/2026] O plugin (v8) devolve `ServiceRequestSuccess` ou
  /// `ServiceRequestFailure`. Antes lia-se `.success`, que a falha não tem:
  /// a exceção caía no `catch` e uma falha contava como sucesso — o serviço
  /// não arrancava e ninguém sabia.
  @visibleForTesting
  static bool resultIsSuccess(dynamic result) => _resultIsSuccess(result);

  static bool _resultIsSuccess(dynamic result) {
    if (result == null) return true;
    if (result is bool) return result;
    if (result is ServiceRequestSuccess) return true;
    if (result is ServiceRequestFailure) return false;
    return false;
  }

  /// O serviço de fundo está a correr? Em erro (plugin indisponível) diz que
  /// sim, para quem chama não tentar arrancar às cegas.
  static Future<bool> estaACorrer() async {
    try {
      return await FlutterForegroundTask.isRunningService;
    } catch (e) {
      debugPrint('[BoraForegroundService] isRunningService: $e');
      return true;
    }
  }

  /// [24/10/2026] Religa o serviço de fundo de quem ficou LIGADO (botão
  /// ligado) mas cujo serviço morreu — bateria, Samsung a "adormecer" a app.
  /// Chamado ao receber o aviso "ligado sem sinal" (o push de alta prioridade
  /// deixa o Android arrancar o serviço sem abrir a app) e ao abrir a app.
  /// Só no Android. Só se ainda houver `driverId` guardado: o botão "Offline"
  /// apaga-o (clearDriverId), por isso isto nunca liga ninguém que desligou.
  static Future<bool> retomarSeLigado() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      if (await FlutterForegroundTask.isRunningService) return true;
      final driverId =
          await FlutterForegroundTask.getData<String>(key: 'driverId');
      if (driverId == null || driverId.isEmpty) return false;
      return await _religarSemPedidos(driverId);
    } catch (e) {
      debugPrint('[BoraForegroundService] retomarSeLigado error: $e');
      return false;
    }
  }
}

/// Entry point top-level requerido pelo flutter_foreground_task.
/// Corre num isolate separado — não dependemos dele para heartbeat
/// (esse fica no main isolate via HeartbeatService).
@pragma('vm:entry-point')
void boraForegroundCallback() {
  FlutterForegroundTask.setTaskHandler(_BoraTaskHandler());
}

class _BoraTaskHandler extends TaskHandler {
  // Compile-time constants — disponíveis em todos os isolates.
  static const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  bool _isPolling = false;
  String? _lastOfferedOrderId;
  // [Oferta na hora · 23/09] Heartbeat a cada 2.º tick (7,5 s × 2 = 15 s; era
  // 30 s). O matching TVDE/entregas lê last_heartbeat_at e a posição no
  // instante do pedido — quanto mais fresco, mais certo entra o motorista.
  int _heartbeatTickCount = 0;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    debugPrint('[BoraTaskHandler] onStart @ $timestamp (starter=$starter)');
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    _heartbeatTickCount++;
    debugPrint('[FGS_POLL] onRepeatEvent tick=$_heartbeatTickCount — isPolling=$_isPolling ts=$timestamp');
    if (_isPolling) return;
    _isPolling = true;
    _poll().whenComplete(() => _isPolling = false);
  }

  Future<void> _poll() async {
    try {
      // ── Bridge SharedPreferences → main ──────────────────────────────────
      // O FCM background handler escreve 'pending_offer' em SharedPreferences
      // (não pode chamar MethodChannels directamente). O FGS lê aqui e
      // reencaminha via sendDataToMain → showDriverOfferOverlay no main isolate.
      try {
        final prefs = await SharedPreferences.getInstance();
        final pending = prefs.getString('pending_offer');
        if (pending != null && pending.isNotEmpty) {
          final data = jsonDecode(pending) as Map<String, dynamic>;
          final offerId = data['orderId']?.toString() ?? '';
          if (offerId.isNotEmpty && offerId != _lastOfferedOrderId) {
            _lastOfferedOrderId = offerId;
            FlutterForegroundTask.sendDataToMain(data);
            debugPrint('[FGS_POLL] pending_offer → sendDataToMain order=$offerId');
          }
          await prefs.remove('pending_offer');
        }
      } catch (e) {
        debugPrint('[FGS_POLL] pending_offer bridge error: $e');
      }

      final driverId = await FlutterForegroundTask.getData<String>(key: 'driverId');
      debugPrint('[FGS_POLL] fired — driverId=${driverId ?? "NULL"}');
      if (driverId == null || driverId.isEmpty) {
        debugPrint('[FGS_POLL] driverId vazio — skipping');
        return;
      }

      // Fallback: se dart-defines não resolveram no isolate FGS, usar os
      // valores guardados no init() via saveData.
      var url = _supabaseUrl;
      var apiKey = _anonKey;
      if (url.isEmpty) {
        url = await FlutterForegroundTask.getData<String>(key: 'fgs_supabase_url') ?? '';
        apiKey = await FlutterForegroundTask.getData<String>(key: 'fgs_supabase_key') ?? '';
        debugPrint('[FGS_POLL] dart-define vazio, fallback getData: url=${url.isEmpty ? "VAZIO!" : "OK"} key=${apiKey.isEmpty ? "VAZIO!" : "OK"}');
      }
      if (url.isEmpty || apiKey.isEmpty) {
        debugPrint('[FGS_POLL] credenciais vazias — skipping');
        return;
      }

      // ── HEARTBEAT (Sessão 2026-05-24, Fix #1 · 2026-06-26 throttle #1) ────
      // [23/09] a cada 2.º tick (~15 s). + posição de reserva se a app
      // principal estiver morta (ver _posicaoDeReserva).
      if (_heartbeatTickCount % 2 == 0) {
        // [ronda 04/10 · #8] posição a cada ~60 s (8 ticks de 7,5 s) mesmo
        // parado — só se ninguém a tiver mandado no último minuto.
        if (_heartbeatTickCount % 8 == 0) {
          unawaited(_posicaoDeReserva(url, apiKey, driverId));
        }
        // [ronda 04/10 · despacho A6] com segredo guardado bate-se pelo
        // caminho que só aceita o próprio estafeta; sem ele, ou se o servidor
        // o recusar, fica o antigo — o sinal nunca se perde por isto.
        final bateuComSegredo = await _batimentoComSegredo(url, apiKey, driverId);
        if (!bateuComSegredo) {
          try {
            final hbUri = Uri.parse('$url/rest/v1/rpc/driver_heartbeat_by_id');
            await http.post(
              hbUri,
              headers: {
                'apikey': apiKey,
                'Authorization': 'Bearer $apiKey',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({'p_driver_id': driverId}),
            ).timeout(const Duration(seconds: 4));
            debugPrint('[FGS_POLL] heartbeat OK driver=$driverId tick=$_heartbeatTickCount');
          } catch (e) {
            debugPrint('[FGS_POLL] heartbeat error: $e');
          }
        }
      }

      final uri = Uri.parse(
        '$url/rest/v1/orders'
        '?status=eq.callingDriver'
        '&current_driver_offer_id=eq.$driverId'
        '&assigned_driver_id=is.null'
        '&select=id,vendor_name,payment_method,distance_km,driver_earnings,driver_offer_expires_at'
        '&limit=1',
      );
      debugPrint('[FGS_POLL] GET $url/rest/v1/orders?driverId=$driverId');
      final response = await http.get(uri, headers: {
        'apikey': apiKey,
        'Authorization': 'Bearer $apiKey',
      }).timeout(const Duration(seconds: 4));

      if (response.statusCode != 200) return;
      final List<dynamic> orders = jsonDecode(response.body) as List<dynamic>;
      if (orders.isEmpty) {
        _lastOfferedOrderId = null; // sem oferta activa — reset dedup
        return;
      }
      final order = orders[0] as Map<String, dynamic>;
      final orderId = order['id']?.toString() ?? '';
      if (orderId.isEmpty || orderId == _lastOfferedOrderId) return;

      // Verificar se oferta não expirou
      final expiresAt = order['driver_offer_expires_at'] as String?;
      if (expiresAt != null) {
        if (DateTime.now().isAfter(DateTime.parse(expiresAt))) return;
      }

      _lastOfferedOrderId = orderId;
      final payload = <String, dynamic>{
        'type': 'new_order_offer',
        'orderId': orderId,
        'vendorName': order['vendor_name']?.toString() ?? 'Pedido',
        // 15/12/2026 (estafeta-sem-total): o total do cliente já não viaja
        // para a oferta; só o meio de pagamento (etiqueta "Dinheiro").
        'paymentMethod': order['payment_method']?.toString() ?? '',
        'distanceKm': (order['distance_km'] ?? 0).toString(),
        'driverEarnings': (order['driver_earnings'] ?? 0).toString(),
        // [ronda 04/10 · #4] o cartão conta até à hora do servidor.
        if (expiresAt != null) 'expiresAt': expiresAt,
      };
      FlutterForegroundTask.sendDataToMain(payload);
      debugPrint('[BoraTaskHandler] offer found order=$orderId → sendDataToMain');
      // Exec6.16 (2026-05-25) CAMADA 3 auto-revive: se main isolate morto,
      // dispara fullScreenIntent local notif para acordar Activity. Quando
      // MainActivity sobe, rehydrate pending_offer SP → gate.present → overlay.
      await _wakeActivityIfMainDead(payload);
    } catch (e) {
      debugPrint('[BoraTaskHandler] poll error: $e');
    }
  }

  /// Batimento pelo caminho com segredo (`driver_heartbeat_segredo`).
  /// `false` = não há segredo guardado, a chamada falhou ou o servidor
  /// recusou — quem chama cai no `driver_heartbeat_by_id`.
  Future<bool> _batimentoComSegredo(
      String url, String apiKey, String driverId) async {
    try {
      final segredo = await FlutterForegroundTask.getData<String>(
          key: BoraForegroundService._kSegredoBatimento);
      if (segredo == null || segredo.isEmpty) return false;
      final res = await http.post(
        Uri.parse('$url/rest/v1/rpc/driver_heartbeat_segredo'),
        headers: {
          'apikey': apiKey,
          'Authorization': 'Bearer $apiKey',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'p_driver_id': driverId, 'p_segredo': segredo}),
      ).timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return false;
      final corpo = jsonDecode(res.body);
      final ok = corpo is Map && corpo['ok'] == true;
      // Segredo que o servidor já não aceita: larga-se, para não gastar duas
      // chamadas em cada batimento até o estafeta voltar a ficar online.
      if (!ok && corpo is Map && corpo['error'] == 'forbidden') {
        await FlutterForegroundTask.removeData(
            key: BoraForegroundService._kSegredoBatimento);
      }
      debugPrint('[FGS_POLL] heartbeat com segredo ok=$ok driver=$driverId');
      return ok;
    } catch (e) {
      debugPrint('[FGS_POLL] heartbeat com segredo error: $e');
      return false;
    }
  }

  bool _posicaoEmVoo = false;

  /// [Oferta na hora · 23/09] GPS de RESERVA. Com a app principal viva, é o
  /// stream dela (serviço de localização do geolocator) que manda a posição —
  /// aqui não se faz nada. Se a app principal morreu (fechada de lado, Android
  /// matou a Activity), o GPS dela morreu com ela: sem isto o motorista
  /// continuava "online" com a posição a envelhecer até sair do matching.
  /// Precisa da localização "Permitir sempre" (pedida uma vez ao ficar
  /// online); sem ela o Android não dá posição e isto sai calado.
  ///
  /// [GPS parado · 10/11/2026] O token de sessão guardado dura 1 hora: com a
  /// app em fundo mais do que isso, a posição ia por 401 e parava (Valdemir,
  /// 10/11: batimento de agora, posição de há 4 h 23 min). Agora vai PRIMEIRO
  /// pelo segredo do batimento (`driver_posicao_segredo`, que não caduca e
  /// passa pela mesma `driver_update_location`); o token fica só de reserva
  /// para quem ainda não tem segredo guardado.
  Future<void> _posicaoDeReserva(
      String url, String apiKey, String driverId) async {
    if (_posicaoEmVoo) return;
    _posicaoEmVoo = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      // [ronda 04/10 · #8] Antes só mandava com a app principal MORTA. Com a
      // app viva mas sem o ecrã do estafeta aberto (serviço religado pelo
      // arranque do telemóvel, ecrã fechado), ninguém mandava a posição e o
      // estafeta parado ficava com a posição de há um dia (Valdemir, 04/10:
      // batimento de há 22 s, posição de há 24 h). Agora decide pela ÚLTIMA
      // POSIÇÃO ENVIADA (seja por quem for): se tiver menos de 55 s, não
      // duplica; senão manda esta.
      final ultima = prefs.getInt('bora_ultima_posicao_ts') ?? 0;
      final idade = DateTime.now().millisecondsSinceEpoch - ultima;
      if (idade < 55000) return;
      final segredo = await FlutterForegroundTask.getData<String>(
          key: BoraForegroundService._kSegredoBatimento);
      final token =
          await FlutterForegroundTask.getData<String>(key: 'fgs_access_token');
      final temSegredo = segredo != null && segredo.isNotEmpty;
      final temToken = token != null && token.isNotEmpty;
      if (!temSegredo && !temToken) return;
      final perm = await Geolocator.checkPermission();
      if (perm != LocationPermission.always) return;
      // Bateria: a última posição conhecida serve se tiver < 2 min (o
      // telemóvel parado não precisa de ligar o GPS a cada minuto).
      Position? pos;
      try {
        final ultimaConhecida = await Geolocator.getLastKnownPosition()
            .timeout(const Duration(seconds: 3));
        if (ultimaConhecida != null &&
            DateTime.now().difference(ultimaConhecida.timestamp).abs() <
                const Duration(minutes: 2)) {
          pos = ultimaConhecida;
        }
      } catch (_) {/* pede uma nova abaixo */}
      pos ??= await Geolocator.getCurrentPosition(
        locationSettings:
            const LocationSettings(accuracy: LocationAccuracy.medium),
      ).timeout(const Duration(seconds: 6));
      final corpoPosicao = <String, dynamic>{
        'p_latitude': pos.latitude,
        'p_longitude': pos.longitude,
        if (pos.heading.isFinite) 'p_heading': pos.heading,
        if (pos.speed.isFinite) 'p_speed_kmh': pos.speed * 3.6,
      };
      if (temSegredo) {
        final r = await http.post(
          Uri.parse('$url/rest/v1/rpc/driver_posicao_segredo'),
          headers: {
            'apikey': apiKey,
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            ...corpoPosicao,
            'p_driver_id': driverId,
            'p_segredo': segredo,
            'p_app_build': kGpsParadoVersao,
            'p_permissao': perm.name,
          }),
        ).timeout(const Duration(seconds: 5));
        final caminho = resultadoPosicaoComSegredo(r.statusCode, r.body);
        debugPrint('[FGS_POLL] posição com segredo → ${r.statusCode} $caminho');
        if (caminho == ResultadoPosicaoSegredo.enviada) {
          await prefs.setInt(
              'bora_ultima_posicao_ts', DateTime.now().millisecondsSinceEpoch);
          return;
        }
        if (caminho == ResultadoPosicaoSegredo.desligado) return;
        if (caminho == ResultadoPosicaoSegredo.largarSegredo) {
          await FlutterForegroundTask.removeData(
              key: BoraForegroundService._kSegredoBatimento);
        }
        // tentarToken / largarSegredo: segue pelo caminho antigo, se houver.
      }
      if (!temToken) return;
      final res = await http.post(
        Uri.parse('$url/rest/v1/rpc/driver_update_location'),
        headers: {
          'apikey': apiKey,
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'p_latitude': pos.latitude,
          'p_longitude': pos.longitude,
          if (pos.heading.isFinite) 'p_heading': pos.heading,
          if (pos.speed.isFinite) 'p_speed_kmh': pos.speed * 3.6,
          'p_is_online': true,
        }),
      ).timeout(const Duration(seconds: 5));
      debugPrint('[FGS_POLL] posição de reserva → ${res.statusCode}');
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await prefs.setInt(
            'bora_ultima_posicao_ts', DateTime.now().millisecondsSinceEpoch);
      } else if (res.statusCode == 401) {
        // 29/10/2026: sessão expirada (o token guardado dura 1 h). Sem isto o
        // serviço insistia de minuto a minuto com o mesmo token morto
        // (1.956 respostas 401 em 3 dias, 26-29/10). Tira o token: volta a
        // mandar quando a app principal guardar um novo (onAuthStateChange).
        await FlutterForegroundTask.removeData(key: 'fgs_access_token');
        debugPrint('[FGS_POLL] token expirado — paro até a app renovar');
      }
    } catch (e) {
      debugPrint('[FGS_POLL] posição de reserva falhou: $e');
    } finally {
      _posicaoEmVoo = false;
    }
  }

  /// Verifica bora_main_alive_ts SP. Se age > 5s → main isolate morto →
  /// dispara postWakeActivityNotification (fullScreenIntent acorda Activity).
  /// Threshold 5s pq main isolate escreve a cada 3s; 5s = 1 batida + 2s grace.
  Future<void> _wakeActivityIfMainDead(Map<String, dynamic> payload) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final mainAliveTs = prefs.getInt('bora_main_alive_ts') ?? 0;
      final age = DateTime.now().millisecondsSinceEpoch - mainAliveTs;
      debugPrint('[FGS_AUTO_REVIVE] main_alive_age=${age}ms');
      if (age <= 5000) {
        debugPrint('[FGS_AUTO_REVIVE] main isolate vivo (age=${age}ms) — skip wake');
        return;
      }
      // Persist pending_offer para rehydrate consumir quando Activity sobe.
      // [10/10] o prazo da oferta segue com o nome que o rehydrate lê.
      final prazo = (payload['offerExpiresAt'] ?? payload['expiresAt'])?.toString();
      await prefs.setString('pending_offer', jsonEncode({
        ...payload,
        if (prazo != null && prazo.isNotEmpty) 'offerExpiresAt': prazo,
        'ts': DateTime.now().millisecondsSinceEpoch,
      }));
      debugPrint('[FGS_AUTO_REVIVE] main isolate MORTO (age=${age}ms) — postWakeActivity');
      await postWakeActivityNotification(
        orderId: payload['orderId']?.toString() ?? '',
        vendorName: payload['vendorName']?.toString() ?? 'Novo pedido',
        distanceKm: payload['distanceKm']?.toString() ?? '0',
        driverEarnings: payload['driverEarnings']?.toString() ?? '0.00',
        // pagar-na-loja (10/11/2026): frase do dinheiro pronta do servidor.
        lojaLinha: payload['lojaLinha']?.toString() ?? '',
        offerExpiresAt: prazo,
      );
    } catch (e) {
      debugPrint('[FGS_AUTO_REVIVE] error: $e');
    }
  }

  @override
  Future<void> onDestroy(DateTime timestamp) async {
    debugPrint('[BoraTaskHandler] onDestroy @ $timestamp');
  }

  /// Sessão 2026-05-22 (bridge FCM→FGS→main): o
  /// `_firebaseMessagingBackgroundHandler` envia aqui o payload de
  /// `new_order_offer` via `sendDataToTask`. Reencaminhamos imediatamente ao
  /// main isolate via `sendDataToMain`, onde `NotificationService` consegue
  /// desenhar o overlay (impossível a partir deste isolate de service em
  /// Android 14+).
  @override
  void onReceiveData(Object data) {
    debugPrint('[FGS_BRIDGE] [BoraTaskHandler.onReceiveData] ENTRY data=$data');
    try {
      FlutterForegroundTask.sendDataToMain(data);
      debugPrint('[FGS_BRIDGE] [BoraTaskHandler.onReceiveData] sendDataToMain OK');
    } catch (e, st) {
      debugPrint('[FGS_BRIDGE] sendDataToMain EXCEPTION: $e');
      debugPrint('[FGS_BRIDGE] stack: ${st.toString().split("\n").take(3).join(" | ")}');
    }
    // Exec6.18 S2 — tentar shareData directamente do FGS task isolate.
    // Overlay já em standby (driver_home_screen initDriverStandbyOverlay).
    // Se plugin registado neste isolate, overlay aparece sem depender do main.
    if (data is Map) {
      final m = Map<String, dynamic>.from(data);
      _tryShareDataToOverlay(m);
      _wakeActivityIfMainDead(m);
    }
  }

  Future<void> _tryShareDataToOverlay(Map<String, dynamic> payload) async {
    try {
      final granted = await fow.FlutterOverlayWindow.isPermissionGranted();
      if (!granted) {
        debugPrint('[FGS_OVERLAY] sem permissão SYSTEM_ALERT_WINDOW');
        return;
      }
      final active = await fow.FlutterOverlayWindow.isActive();
      if (!active) {
        debugPrint('[FGS_OVERLAY] overlay NOT active — standby ausente');
        return;
      }
      await fow.FlutterOverlayWindow.shareData(<String, dynamic>{
        'orderId': payload['orderId']?.toString() ?? '',
        'vendorName': payload['vendorName']?.toString() ?? 'Novo pedido',
        // 15/12/2026 (estafeta-sem-total): sem o total do cliente; só o meio
        // de pagamento, para a etiqueta "Dinheiro".
        'distanceKm': payload['distanceKm']?.toString() ?? '0',
        'driverEarnings': payload['driverEarnings']?.toString() ?? '0.00',
        'paymentMethod': payload['paymentMethod']?.toString() ?? '',
        if (payload['expiresAt'] != null)
          'expiresAt': payload['expiresAt'].toString(),
        if (payload['timeoutSeconds'] != null)
          'timeoutSeconds': payload['timeoutSeconds'].toString(),
      });
      debugPrint('[FGS_OVERLAY] shareData OK order=${payload['orderId']}');
    } catch (e) {
      debugPrint('[FGS_OVERLAY] shareData FAILED: $e');
    }
  }

  @override
  void onNotificationButtonPressed(String id) {}

  @override
  void onNotificationPressed() {
    FlutterForegroundTask.launchApp('/');
  }

  @override
  void onNotificationDismissed() {}
}
