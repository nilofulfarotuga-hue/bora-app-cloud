import 'package:supabase_flutter/supabase_flutter.dart';

/// nota-90 B35 (06/12/2026) — Entrega de vizinhos (lado do cliente).
///
/// O servidor decide tudo (`vizinhos_oferta_checkout`, `vizinhos_meu_pedido`,
/// PROPOSTA_20261206_nota90_b35_parte1_vizinhos_base.sql). Nada aqui sabe
/// quem é o vizinho: as RPCs só devolvem "entra / não entra" e quanto voltou
/// para a carteira deste cliente. Nunca lança: sem resposta = não mostra.
class EntregaVizinhosService {
  EntregaVizinhosService({this.rpc});

  /// Para testes: RPC falsa.
  final Future<Object?> Function(String funcao, Map<String, dynamic> params)? rpc;

  Future<Object?> _chamar(String funcao, Map<String, dynamic> params) =>
      (rpc ?? (f, p) => Supabase.instance.client.rpc(f, params: p))(funcao, params);

  /// No checkout: este pedido entra na entrega de vizinhos?
  ///
  /// Só pela MORADA GUARDADA do cliente (`client_addresses.id`), nunca por
  /// coordenadas soltas: o servidor confere que a morada é dele e limita as
  /// perguntas (10 por hora, 3 moradas diferentes por dia) para ninguém
  /// conseguir descobrir onde mora o vizinho a varrer o mapa.
  Future<bool> elegivelNoCheckout({
    required String restaurantId,
    required String addressId,
    String serviceType = 'restaurant',
  }) async {
    try {
      final r = await _chamar('vizinhos_oferta_checkout', {
        'p_restaurant_id': restaurantId,
        'p_address_id': addressId,
        'p_service_type': serviceType,
      });
      return r is Map && r['ok'] == true && r['elegivel'] == true;
    } catch (_) {
      return false;
    }
  }

  /// No pedido: quanto voltou para a carteira (cêntimos). Null = não está num
  /// par que saiu junto (ou não deu para ler).
  Future<int?> devolvidoNoPedido(String orderId) async {
    try {
      final r = await _chamar('vizinhos_meu_pedido', {'p_order_id': orderId});
      if (r is! Map || r['ok'] != true || r['em_par'] != true || r['estado'] != 'juntos') return null;
      final c = (r['devolvido_cents'] as num?)?.toInt() ?? 0;
      return c > 0 ? c : null;
    } catch (_) {
      return null;
    }
  }
}

/// Metade da taxa de entrega que cada um paga (cêntimos, arredonda para cima
/// o meio cêntimo, igual a `vizinhos_metade_cents` no servidor).
int metadeTaxaVizinhosCents(int taxaCents) => taxaCents <= 0 ? 0 : (taxaCents + 1) ~/ 2;

/// "1,25 €".
String eurosVizinhos(int cents) => '${cents ~/ 100},${(cents.abs() % 100).toString().padLeft(2, '0')} €';
