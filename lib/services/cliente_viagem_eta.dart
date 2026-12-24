// Hora estimada do cliente com as paragens da viagem do estafeta
// (pedido do Danilo, 04/12/2026 tarde, ponto 3).
//
// Quando o estafeta leva vários pedidos, o servidor (cliente_viagem_do_pedido,
// a mesma conta da viagem do estafeta) sabe quantas paragens faltam antes da
// entrega deste cliente e a hora prevista dessa entrega. A app do cliente lê-a
// no máximo de minuto a minuto e o "Chega em ~X min · às HH:MM" passa a contar
// com essas paragens, como na Uber Eats e na Glovo.
// Sem viagem (um pedido só, ou sem resposta) fica a conta de sempre do
// OrderEtaService.

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/order_model.dart';

typedef ClienteViagemRpc = Future<dynamic> Function(String funcao, Map<String, dynamic> params);

/// O que o servidor diz da viagem em que vai o pedido do cliente.
@immutable
class ViagemDoMeuPedido {
  const ViagemDoMeuPedido({
    required this.paragensAntes,
    required this.entregasAntes,
    this.eta,
    this.estimado = true,
  });

  /// Paragens do estafeta antes da entrega deste cliente (recolhas e entregas).
  final int paragensAntes;
  final int entregasAntes;

  /// Hora prevista da entrega deste cliente, pela viagem.
  final DateTime? eta;

  /// true = ainda sem tempos do Google (estimativa).
  final bool estimado;

  /// A hora da viagem só manda quando há paragens antes desta entrega.
  DateTime? get etaComParagensAntes => paragensAntes > 0 ? eta : null;
}

/// A viagem do estafeta conta para a hora deste pedido: entrega (não Favor)
/// com estafeta atribuído e ainda por entregar.
bool viagemContaParaOPedido(OrderModel o) =>
    // 24/12/2026: não parceiro só depois da compra finalizada.
    o.clientCanSeeDriver &&
    o.serviceType != OrderServiceType.errand &&
    o.scheduledFor == null &&
    (o.status == OrderStatus.driverAccepted ||
        o.status == OrderStatus.pickedUp ||
        o.status == OrderStatus.onTheWay);

/// Lê a resposta de cliente_viagem_do_pedido. null = sem viagem ativa.
ViagemDoMeuPedido? viagemDoMeuPedidoDe(Object? r) {
  if (r is! Map || r['ok'] != true || r['ativo'] != true) return null;
  return ViagemDoMeuPedido(
    paragensAntes: (r['paragens_antes'] as num?)?.toInt() ?? 0,
    entregasAntes: (r['entregas_antes'] as num?)?.toInt() ?? 0,
    eta: DateTime.tryParse('${r['eta'] ?? ''}')?.toLocal(),
    estimado: r['tempo_estimado'] != false,
  );
}

class ClienteViagemEta {
  ClienteViagemEta._();

  /// Última viagem lida por pedido (sem entrada = sem viagem ativa).
  static final ValueNotifier<Map<String, ViagemDoMeuPedido>> porPedido =
      ValueNotifier(const {});

  static final Map<String, DateTime> _lidoEm = {};
  static final Set<String> _aLer = {};

  /// Só para testes: responde no lugar do Supabase.
  @visibleForTesting
  static ClienteViagemRpc? rpcParaTeste;

  @visibleForTesting
  static void limparParaTeste() {
    porPedido.value = const {};
    _lidoEm.clear();
    _aLer.clear();
  }

  static ViagemDoMeuPedido? de(String orderId) => porPedido.value[orderId];

  /// Pergunta ao servidor, no máximo uma vez por minuto por pedido.
  static Future<void> ler(String orderId, {DateTime? agora}) async {
    final t = agora ?? DateTime.now();
    final antes = _lidoEm[orderId];
    if (_aLer.contains(orderId) ||
        (antes != null && t.difference(antes) < const Duration(seconds: 55))) {
      return;
    }
    _aLer.add(orderId);
    _lidoEm[orderId] = t;
    try {
      final params = {'p_order_id': orderId};
      final fn = rpcParaTeste;
      final r = fn != null
          ? await fn('cliente_viagem_do_pedido', params)
          : await Supabase.instance.client
              .rpc('cliente_viagem_do_pedido', params: params)
              .timeout(const Duration(seconds: 10));
      _guardar(orderId, viagemDoMeuPedidoDe(r));
    } catch (e) {
      // Sem rede: fica a última leitura (ou a conta sem viagem).
      debugPrint('[ClienteViagemEta] $orderId: $e');
    } finally {
      _aLer.remove(orderId);
    }
  }

  /// O pedido saiu dos estados com estafeta: esquece a viagem.
  static void esquecer(String orderId) => _guardar(orderId, null);

  static void _guardar(String orderId, ViagemDoMeuPedido? v) {
    final atual = porPedido.value;
    if (v == null && !atual.containsKey(orderId)) return;
    final novo = Map<String, ViagemDoMeuPedido>.from(atual);
    if (v == null) {
      novo.remove(orderId);
    } else {
      novo[orderId] = v;
    }
    porPedido.value = Map.unmodifiable(novo);
  }
}
