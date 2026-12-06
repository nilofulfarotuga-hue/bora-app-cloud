import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/pedido_a_espera_model.dart';

/// Chama uma RPC do Supabase. Nos testes entra uma função falsa.
typedef ChamarRpcPedidos = Future<Object?> Function(String funcao, Map<String, dynamic> params);

/// nota-90 B26 (06/12/2026) — Pedidos à espera.
///
/// O servidor decide tudo: o interruptor `feature_pedidos_a_espera`, quem pode
/// ver (as mesmas regras do despacho), o raio e o TRINCO de "Fico com este"
/// (`estafeta_fico_com_este` tranca a linha do pedido: dois estafetas a carregar
/// ao mesmo tempo, só um fica). A app só mostra e pede.
class PedidosAEsperaService {
  PedidosAEsperaService({ChamarRpcPedidos? chamar}) : _chamar = chamar ?? _rpc;

  final ChamarRpcPedidos _chamar;

  static Future<Object?> _rpc(String funcao, Map<String, dynamic> params) =>
      Supabase.instance.client.rpc(funcao, params: params);

  Future<ListaPedidosAEspera> listar() async {
    try {
      return ListaPedidosAEspera.fromMap(
          await _chamar('estafeta_pedidos_a_espera', const {}));
    } catch (e) {
      debugPrint('[PedidosAEspera] listar: $e');
      return const ListaPedidosAEspera(ok: false, erro: 'rede');
    }
  }

  Future<ResultadoFicoComEste> ficoComEste(String orderId) async {
    try {
      return ResultadoFicoComEste.fromMap(
          await _chamar('estafeta_fico_com_este', {'p_order_id': orderId}));
    } catch (e) {
      debugPrint('[PedidosAEspera] fico_com_este $orderId: $e');
      return const ResultadoFicoComEste(ok: false, erro: 'rede');
    }
  }
}
