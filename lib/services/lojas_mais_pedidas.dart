import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Lugar de cada loja em pedidos entregues (1 = a mais pedida), para a ordem
/// "Mais pedidos" das listas (nota-90-2026-12-05, bloco B7).
///
/// Vem da função `lojas_mais_pedidas` do servidor, que só devolve o lugar de
/// cada loja: nem a contagem, nem clientes, nem valores. A função está fechada
/// a quem não tem sessão; sem resposta devolve-se um mapa vazio e a opção
/// "Mais pedidos" simplesmente não aparece.
class LojasMaisPedidas {
  LojasMaisPedidas._();

  static Map<String, int> _cache = const <String, int>{};
  static DateTime? _lidoEm;

  /// Só para testes: esquece o que foi lido.
  @visibleForTesting
  static void esquecer() {
    _cache = const <String, int>{};
    _lidoEm = null;
  }

  /// `{id da loja: lugar}`. Guarda a resposta 10 minutos. Nunca lança.
  static Future<Map<String, int>> carregar() async {
    final lido = _lidoEm;
    if (lido != null && DateTime.now().difference(lido).inMinutes < 10) {
      return _cache;
    }
    try {
      final bruto = await Supabase.instance.client
          .rpc('lojas_mais_pedidas')
          .timeout(const Duration(seconds: 8));
      final mapa = lerLinhas(bruto);
      // Só conta como lido se veio alguma coisa: vazio pode ser falta de
      // sessão, e depois de entrar volta-se a tentar.
      if (mapa.isNotEmpty) {
        _cache = mapa;
        _lidoEm = DateTime.now();
      }
      return mapa;
    } catch (e) {
      debugPrint('[LojasMaisPedidas] sem contagem de pedidos: $e');
      return const <String, int>{};
    }
  }

  /// Lê as linhas `{restaurant_id, posicao}` da função. Linhas estragadas
  /// ficam de fora.
  static Map<String, int> lerLinhas(Object? bruto) {
    if (bruto is! List) return const <String, int>{};
    final out = <String, int>{};
    for (final linha in bruto) {
      if (linha is! Map) continue;
      final id = linha['restaurant_id']?.toString().trim() ?? '';
      final p = linha['posicao'];
      final posicao = p is num ? p.toInt() : int.tryParse(p?.toString() ?? '');
      if (id.isEmpty || posicao == null || posicao < 1) continue;
      out[id] = posicao;
    }
    return out;
  }
}
