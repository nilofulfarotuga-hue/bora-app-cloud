// Missão pedido-seguinte-aparece-2026-12-14.
//
// O caso real (14/12/2026): o Danilo, como estafeta, tinha 2 pedidos — o da
// Isabel (Continente, 8deca616) e o Favor do Divan (30cc811b, atribuído pelo
// admin). Entregou o da Isabel e a app voltou ao "À espera de pedidos": o
// Favor tinha sumido da memória da app. Só apareceu ao fechar e abrir a app.
//
// Regra (adenda de 14/11, fila do estafeta): ao entregar, o seguinte aparece
// sozinho com o aviso "Próximo pedido"; NUNCA "À espera de pedidos" com
// pedidos atribuídos. Esta é a rede de segurança: antes de o mapa fechar por
// "sem entregas" e quando o início fica parado, pergunta-se à BASE se o
// estafeta ainda tem pedidos ativos. Se tiver e a app não os tiver, relê.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/order_model.dart';
import '../stores/order_store.dart';

class AtivosEstafetaService {
  AtivosEstafetaService._();

  /// Os estados em que o pedido é do estafeta e ainda não acabou (os mesmos
  /// de `OrderStore.myOrders`).
  static const List<OrderStatus> estadosAtivos = [
    OrderStatus.driverAccepted,
    OrderStatus.pickedUp,
    OrderStatus.onTheWay,
  ];

  /// Os ids dos pedidos ativos deste estafeta na base. `null` = sem resposta
  /// (sem rede): quem chama fica com o que a app já tem.
  static Future<Set<String>?> idsNaBase(String driverId) async {
    if (driverId.isEmpty || driverId == 'driver-main') return const {};
    try {
      final rows = await Supabase.instance.client
          .from('orders')
          .select('id, status, assigned_driver_id')
          .eq('assigned_driver_id', driverId)
          .inFilter('status', [for (final s in estadosAtivos) s.name])
          .timeout(const Duration(seconds: 8));
      final ativos = {for (final s in estadosAtivos) s.name};
      return {
        for (final r in rows)
          if (r['assigned_driver_id']?.toString() == driverId &&
              ativos.contains(r['status']?.toString()) &&
              r['id'] != null)
            r['id'].toString(),
      };
    } catch (e) {
      debugPrint('[AtivosEstafeta] leitura dos ativos falhou: $e');
      return null;
    }
  }

  /// Confirma na base os pedidos ativos do estafeta. Se a base tem algum que
  /// a app não tem, relê os pedidos. Devolve `store.myOrders` no fim.
  static Future<List<OrderModel>> confirmar(
      OrderStore store, String driverId) async {
    final naBase = await idsNaBase(driverId);
    if (naBase == null || naBase.isEmpty) return store.myOrders;
    final naApp = store.myOrders.map((o) => o.id).toSet();
    if (!naApp.containsAll(naBase)) {
      debugPrint('[AtivosEstafeta] a base tem ativos que a app não tinha: '
          '${naBase.difference(naApp).join(',')} — a reler');
      await store.loadOrders(force: true);
    }
    return store.myOrders;
  }
}
