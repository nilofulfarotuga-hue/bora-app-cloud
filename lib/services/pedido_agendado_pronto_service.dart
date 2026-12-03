import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Hora de PRONTO de um pedido agendado, perguntada ao servidor
/// (`pedido_agendado_pronto_em`, migração 20261203170000): a mesma função que
/// chama o estafeta. Missão pedido-agendado-pronto-2026-12-03.
///
/// Devolve null se o servidor não responder (sem rede, função ainda não
/// aplicada, sem permissão): quem chama usa a conta local
/// (`horaProntoAgendado`), que é igual.
class PedidoAgendadoProntoService {
  PedidoAgendadoProntoService._();

  static final Map<String, DateTime?> _cache = <String, DateTime?>{};

  /// Os testes trocam a chamada ao servidor por esta.
  @visibleForTesting
  static Future<Object?> Function(String orderId)? rpcParaTestes;

  @visibleForTesting
  static void limparCache() => _cache.clear();

  /// [chave] muda quando a hora marcada ou a hora prometida mudam, para não
  /// mostrar uma hora velha da cache.
  static Future<DateTime?> doServidor(String orderId, {String chave = ''}) async {
    final k = '$orderId|$chave';
    if (_cache.containsKey(k)) return _cache[k];
    DateTime? hora;
    try {
      final r = rpcParaTestes != null
          ? await rpcParaTestes!(orderId)
          : await Supabase.instance.client
              .rpc('pedido_agendado_pronto_em', params: {'p_order_id': orderId});
      hora = r == null ? null : DateTime.tryParse(r.toString())?.toUtc();
    } catch (e) {
      debugPrint('[PedidoAgendadoPronto] $e');
      return null; // não guarda a falha: tenta outra vez no próximo ecrã
    }
    _cache[k] = hora;
    return hora;
  }
}
