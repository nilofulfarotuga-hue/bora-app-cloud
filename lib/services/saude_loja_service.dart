import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/saude_loja.dart';

/// nota-90 B16 (06/12/2026) · leitura da saúde da loja. Só RPCs de leitura
/// (`loja_saude` e `admin_lojas_saude`), que nascem fechadas a `anon` e só
/// deixam ver a própria loja (ou tudo, ao admin).
class SaudeLojaService {
  SaudeLojaService._();

  /// A página da loja nos últimos [dias] dias. `null` = o servidor disse que
  /// não (interruptor desligado ou loja sem dados).
  static Future<SaudeLoja?> ler(String restaurantId,
      {int dias = 7, SupabaseClient? cliente}) async {
    final db = cliente ?? Supabase.instance.client;
    final r = await db.rpc('loja_saude',
        params: {'p_restaurant_id': restaurantId, 'p_dias': dias});
    return SaudeLoja.deJson(r);
  }

  /// Admin: todas as lojas com pedidos, pior primeiro.
  static Future<List<LojaSaudeAdmin>> lojasAdmin(
      {int dias = 7, SupabaseClient? cliente}) async {
    final db = cliente ?? Supabase.instance.client;
    final r = await db.rpc('admin_lojas_saude', params: {'p_dias': dias});
    if (r is! List) return const [];
    return ordenarPiorPrimeiro([
      for (final e in r)
        if (e is Map) LojaSaudeAdmin.deJson(Map<String, dynamic>.from(e)),
    ]);
  }
}
