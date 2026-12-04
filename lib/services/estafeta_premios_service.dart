// Prémio do check-in na lista de compras do estafeta (04/12/2026, missão
// compra-estafeta-legivel, Bloco B — pedido real 2266f65e, Burger King).
//
// A linha do prémio vale 0 € ao cliente, por isso a lista mostrava "0,00 €" ao
// lado de "a Bora paga-te este valor". O preço de balcão que o estafeta paga
// (e que a Bora lhe devolve) é o `custo_cents` do vale em
// `checkin_premios_vales`, que a regra de acesso só deixa ler à cliente. A RPC
// só de leitura `estafeta_premios_do_pedido` devolve-o ao estafeta atribuído
// (ou a um admin). Não mexe em nada do que o cliente paga.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/cart_item.dart';
import '../utils/premio_checkin_linha.dart';

class EstafetaPremiosService {
  static const rpc = 'estafeta_premios_do_pedido';

  /// produto_id → custo de balcão da linha em cêntimos (custo × quantidade).
  /// Vazio quando o pedido não tem prémio ou a leitura falha (a lista continua).
  static Future<Map<String, int>> custosDoPedido(String orderId) async {
    try {
      final res = await Supabase.instance.client
          .rpc(rpc, params: {'p_order_id': orderId});
      return custosDasLinhas(res);
    } catch (e) {
      debugPrint('[EstafetaPremiosService] $e');
      return const {};
    }
  }

  /// Soma por produto (dois vales do mesmo prémio no mesmo pedido somam).
  static Map<String, int> custosDasLinhas(Object? res) {
    final out = <String, int>{};
    if (res is! List) return out;
    for (final r in res) {
      if (r is! Map) continue;
      final id = (r['produto_id'] ?? '').toString();
      if (id.isEmpty) continue;
      final custo = r['custo_cents'];
      final qtd = r['quantidade'];
      final c = (custo is num ? custo.toInt() : 0) *
          (qtd is num && qtd > 0 ? qtd.toInt() : 1);
      out[id] = (out[id] ?? 0) + c;
    }
    return out;
  }

  /// 04/12/2026 (pedido do Danilo): o que os prémios do check-in (não
  /// marcados "Não há") somam ao balcão, em EUR — a mesma conta da lista de
  /// compras, para o total "Pagar ao balcão" do cartão da oferta na home.
  /// Linha cujo id não bate com o do vale: um só prémio e um só vale → é esse.
  static double premioNoBalcao(
      Iterable<CartItem> items, Map<String, int> custos) {
    final premios = items
        .where((i) => ehLinhaPremioCheckin(i.name, productId: i.productId))
        .toList();
    var total = 0;
    for (final i in premios) {
      if (i.purchaseStatus == 'unavailable') continue;
      var c = custos[i.productId];
      if (c == null && custos.length == 1 && premios.length == 1) {
        c = custos.values.first;
      }
      total += c ?? 0;
    }
    return total / 100.0;
  }
}
