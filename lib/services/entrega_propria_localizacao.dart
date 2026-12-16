/// ENTREGA PRÓPRIA — posição ao vivo de quem entrega (adendo do Danilo, 16/12/2026 11:13).
///
/// Quando o dono carrega "A caminho" num pedido, o telemóvel (ou o browser do
/// painel) onde carregou passa a enviar a sua posição a cada ~10 s para o
/// servidor (`entrega_propria_posicao` → `orders.driver_lat/driver_lng`), o
/// mesmo campo que o mapa do cliente já lê. Pára ao carregar "Entregue", ao
/// fim de 90 minutos (segurança) ou quando o servidor diz que já não está a
/// caminho. A permissão de localização pede-se só aqui, no primeiro
/// "A caminho" — nunca antes. Nada disto chama estafeta nem mexe em dinheiro.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'location_service.dart';

class EntregaPropriaLocalizacao extends ChangeNotifier {
  EntregaPropriaLocalizacao._();

  static final EntregaPropriaLocalizacao instance = EntregaPropriaLocalizacao._();

  /// Intervalo entre posições e tecto de segurança.
  static const Duration intervalo = Duration(seconds: 10);
  static const Duration tecto = Duration(minutes: 90);

  /// Os testes trocam o GPS e o servidor por estas.
  @visibleForTesting
  static Future<({double lat, double lng})?> Function()? posicaoParaTestes;
  @visibleForTesting
  static Future<Map<String, dynamic>> Function(String orderId, double lat, double lng)? enviarParaTestes;

  final Map<String, _Partilha> _ativas = {};

  /// Pedidos cuja posição está a ser partilhada agora.
  Set<String> get aPartilhar => _ativas.keys.toSet();
  bool partilha(String orderId) => _ativas.containsKey(orderId);

  /// Começa a partilhar para este pedido. Devolve false se não houver
  /// localização (permissão recusada, GPS desligado): a entrega segue na
  /// mesma, só o cliente não vê o mapa a mexer.
  Future<bool> iniciar(String orderId) async {
    if (_ativas.containsKey(orderId)) return true;
    final p = await _posicao();
    if (p == null) return false;
    final partilha = _Partilha(inicio: DateTime.now());
    _ativas[orderId] = partilha;
    notifyListeners();
    await _enviar(orderId, p);
    partilha.timer = Timer.periodic(intervalo, (_) => _tick(orderId));
    return true;
  }

  /// Pára de partilhar (ao carregar "Entregue", ou quando o ecrã fecha).
  void parar(String orderId) {
    final p = _ativas.remove(orderId);
    if (p == null) return;
    p.timer?.cancel();
    notifyListeners();
  }

  void pararTodas() {
    for (final id in _ativas.keys.toList()) {
      parar(id);
    }
  }

  Future<void> _tick(String orderId) async {
    final p = _ativas[orderId];
    if (p == null) return;
    p.amostras++;
    // Tecto de segurança contado por amostras (540 × 10 s = 90 min): não
    // depende do relógio do aparelho e os testes conseguem avançá-lo.
    if (intervalo * p.amostras >= tecto) {
      parar(orderId);
      return;
    }
    if (p.aEnviar) return; // a amostra anterior ainda não acabou
    p.aEnviar = true;
    try {
      final pos = await _posicao();
      if (pos != null) await _enviar(orderId, pos);
    } finally {
      p.aEnviar = false;
    }
  }

  Future<({double lat, double lng})?> _posicao() async {
    if (posicaoParaTestes != null) return posicaoParaTestes!();
    try {
      final l = await LocationService.getCurrentLocation();
      if (l == null) return null;
      return (lat: l.latitude, lng: l.longitude);
    } catch (e) {
      debugPrint('[EntregaPropriaLocalizacao] posição: $e');
      return null;
    }
  }

  Future<void> _enviar(String orderId, ({double lat, double lng}) p) async {
    try {
      final r = enviarParaTestes != null
          ? await enviarParaTestes!(orderId, p.lat, p.lng)
          : await Supabase.instance.client.rpc('entrega_propria_posicao',
              params: {'p_order_id': orderId, 'p_lat': p.lat, 'p_lng': p.lng});
      final m = r is Map ? r : const {};
      // O servidor diz quando já não faz sentido continuar (entregue, 90 min, outro estado).
      if (m['ok'] != true && m['error'] != null && m['error'] != 'posicao_invalida') {
        parar(orderId);
      }
    } catch (e) {
      debugPrint('[EntregaPropriaLocalizacao] enviar: $e');
    }
  }
}

class _Partilha {
  _Partilha({required this.inicio});
  final DateTime inicio;
  Timer? timer;
  bool aEnviar = false;
  int amostras = 0;
}
