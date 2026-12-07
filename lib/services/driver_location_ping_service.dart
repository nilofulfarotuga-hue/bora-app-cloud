import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/travao_posicao.dart';

/// Throttled ping helper for the new admin live ops map (B1).
///
/// The driver app already streams GPS via Geolocator.getPositionStream — every
/// fix flows through `DriverStore.updateDriverLocation` (writes to drivers
/// table for the legacy realtime channel). This helper additionally upserts
/// `driver_locations` via the `driver_update_location` RPC at most once per
/// `minIntervalSeconds` (default 10s).
///
/// Foreground only. A real background service requires Android Foreground
/// Service + iOS Background Modes — documented as Grupo E E1.
///
/// [ronda-fecho A10, 23/09/2026] Também chamado pelo `HeartbeatService` a
/// cada tick (30 s) na app nativa, para um estafeta PARADO manter a posição
/// fresca (`dispatch_gps_fresh_seconds`). O limite de 14 s abaixo (era 45 s) é o
/// que evita o duplo ping quando o stream de GPS também escreveu.
class DriverLocationPingService {
  DriverLocationPingService._();
  static final instance = DriverLocationPingService._();

  DateTime? _lastPing;
  LatLng? _ultimoPonto;
  bool _inFlight = false;
  // 14 s (23/09; era 45 s): a posição em driver_locations é o que o matching
  // TVDE/entregas lê no instante do pedido — com 45 s + GPS em fundo parado o
  // motorista saía do matching. ~15 s = compasso do LocalizacaoOnline.
  static const int minIntervalSeconds = 14;

  /// [ronda 04/10 · #8] Chave partilhada com o serviço em segundo plano
  /// (outro isolate): hora (ms) da última posição que chegou ao servidor.
  /// O serviço só manda a sua posição de reserva se esta tiver > ~60 s.
  static const String kUltimaPosicaoTs = 'bora_ultima_posicao_ts';

  /// Segundos desde a última posição enviada com sucesso por esta app
  /// (muito grande se ainda não houve nenhuma).
  int get segundosDesdeUltimoPing {
    final l = _lastPing;
    if (l == null) return 1 << 30;
    return DateTime.now().difference(l).inSeconds;
  }

  /// Best-effort ping. Safe to call on every GPS tick — internally throttled.
  /// Set [isOnline] to false on logout / go-offline so the driver disappears
  /// from the live map within ~5min freshness window.
  ///
  /// [Rastreio em tempo real · 07/10] [intervaloMinimo] deixa o ecrã da
  /// corrida/entrega pedir uma cadência mais curta do que os 14 s (é o que o
  /// cliente vê a mexer no mapa; vem de `tvde_ride_gps_interval_seconds`).
  /// Nunca mais curta do que 1 s. Quem não passa nada fica com os 14 s.
  Future<void> ping({
    required double latitude,
    required double longitude,
    double? heading,
    double? speedKmh,
    bool isOnline = true,
    Duration? intervaloMinimo,
  }) async {
    if (!isOnline) return; // no ping when offline — goOffline() handles final update
    if (_inFlight) return;
    final now = DateTime.now();
    final minimo = intervaloMinimo == null
        ? const Duration(seconds: minIntervalSeconds)
        : (intervaloMinimo < const Duration(seconds: 1)
            ? const Duration(seconds: 1)
            : intervaloMinimo);
    if (_lastPing != null && now.difference(_lastPing!) < minimo) {
      return;
    }
    // [servidor-leve · 07/12/2026] Parado (≤ 15 m) dentro dos 24 s do sinal
    // de vida não vale a pena: o servidor (`driver_update_location`) já a
    // deita fora sem escrever. Assim nem sai o pedido HTTP. O tique de 30 s do
    // HeartbeatService passa sempre (> 24 s) e mantém o estafeta fresco.
    final ponto = LatLng(latitude, longitude);
    if (!TravaoPosicao.deveEnviar(
      ultimaEm: _lastPing,
      ultimoPonto: _ultimoPonto,
      agora: now,
      ponto: ponto,
      intervaloMinimo: minimo,
    )) {
      return;
    }
    _inFlight = true;
    try {
      await Supabase.instance.client.rpc('driver_update_location', params: {
        'p_latitude': latitude,
        'p_longitude': longitude,
        if (heading != null) 'p_heading': heading,
        if (speedKmh != null) 'p_speed_kmh': speedKmh,
        'p_is_online': isOnline,
      });
      _lastPing = now;
      _ultimoPonto = ponto;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(kUltimaPosicaoTs, now.millisecondsSinceEpoch);
      } catch (_) {/* só serve para o serviço não duplicar */}
    } catch (e) {
      debugPrint('[DriverLocationPing] failed: $e');
      // 29/10/2026: com a sessão expirada a RPC devolve 401 (PGRST301) e
      // cada ping repetia o erro. Pede uma renovação da sessão UMA vez; se
      // não der, o próximo ping volta a tentar (sem avalanche: há o travão
      // de 14 s).
      if (e is PostgrestException &&
          (e.code == '401' || e.code == 'PGRST301')) {
        try {
          await Supabase.instance.client.auth.refreshSession();
        } catch (e2) {
          debugPrint('[DriverLocationPing] renovar sessão falhou: $e2');
        }
      }
    } finally {
      _inFlight = false;
    }
  }

  /// Called on logout / go-offline — single ping with is_online=false so the
  /// admin map removes the driver immediately (no waiting for 5min freshness).
  Future<void> goOffline({
    required double latitude,
    required double longitude,
  }) async {
    _lastPing = null; // bypass throttle
    await ping(
      latitude: latitude,
      longitude: longitude,
      isOnline: false,
    );
  }
}
