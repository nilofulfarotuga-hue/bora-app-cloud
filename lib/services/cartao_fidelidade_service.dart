import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/cartao_fidelidade.dart';

/// Cartão de fidelidade da loja (missão parceiros-fidelidade-relatorio-2026-12-05).
/// Só fala com RPCs fechadas a `anon` (o servidor decide quem pode o quê).
/// Leitura com erro ou sem rede = "desligado": o ecrã fica como antes, nunca parte.
class CartaoFidelidadeService {
  CartaoFidelidadeService({SupabaseClient? client}) : _client = client;

  static final CartaoFidelidadeService instance = CartaoFidelidadeService();

  final SupabaseClient? _client;
  SupabaseClient get _sb => _client ?? Supabase.instance.client;

  Map<String, dynamic>? _mapa(Object? r) =>
      r is Map ? Map<String, dynamic>.from(r) : null;

  /// A regra da loja (dono ou admin). null = erro (o cartão não aparece).
  Future<RegraCartaoFidelidade?> regraDaLoja(String restaurantId) async {
    try {
      final r = await _sb.rpc('cartao_fidelidade_da_loja',
          params: {'p_restaurant_id': restaurantId});
      final m = _mapa(r);
      return m == null ? null : RegraCartaoFidelidade.fromJson(m);
    } catch (_) {
      return null;
    }
  }

  /// Guarda a regra (liga/desliga). Devolve null se correu bem, ou o código
  /// de erro do servidor (ex.: `compras_entre_5_e_10`).
  Future<String?> guardar(String restaurantId, RegraCartaoFidelidade regra) async {
    try {
      final r = await _sb.rpc('cartao_fidelidade_guardar', params: {
        'p_restaurant_id': restaurantId,
        'p_ligado': regra.ligado,
        'p_compras': regra.comprasNecessarias,
        'p_premio_tipo': regra.premioTipo.valor,
        'p_premio_valor_cents': regra.premioValorCents,
        'p_premio_pct': regra.premioPct,
      });
      final m = _mapa(r);
      if (m?['ok'] == true) return null;
      return (m?['error'] ?? 'erro').toString();
    } catch (e) {
      return e.toString();
    }
  }

  /// O progresso do cliente com sessão nesta loja. Sem sessão, erro ou loja
  /// sem cartão = inativo (não se mostra nada).
  Future<ProgressoCartao> progresso(String restaurantId) async {
    try {
      if (_sb.auth.currentUser == null) return ProgressoCartao.inativo;
      final r = await _sb.rpc('cartao_fidelidade_progresso',
          params: {'p_restaurant_id': restaurantId});
      return ProgressoCartao.fromJson(_mapa(r));
    } catch (_) {
      return ProgressoCartao.inativo;
    }
  }

  /// O prémio que o cliente deste pedido tem para receber (vista da loja).
  Future<PremioDoPedido> premioDoPedido(String orderId) async {
    try {
      final r = await _sb.rpc('cartao_fidelidade_premio_do_pedido',
          params: {'p_order_id': orderId});
      return PremioDoPedido.fromJson(_mapa(r));
    } catch (_) {
      return PremioDoPedido.nenhum;
    }
  }

  /// A loja diz que já ofereceu o prémio neste pedido.
  Future<bool> marcarOferecido(String premioId, String orderId) async {
    try {
      final r = await _sb.rpc('cartao_fidelidade_marcar_oferecido',
          params: {'p_premio_id': premioId, 'p_order_id': orderId});
      return _mapa(r)?['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  // ── Painel admin ──────────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> adminLojas() async {
    final r = await _sb.rpc('admin_cartao_fidelidade_lojas');
    final m = _mapa(r);
    final lista = m?['lojas'] ?? r;
    return [
      for (final x in (lista is List ? lista : const []))
        if (x is Map) Map<String, dynamic>.from(x),
    ];
  }

  Future<Map<String, dynamic>> adminPremios(String restaurantId) async {
    final r = await _sb.rpc('admin_cartao_fidelidade_premios',
        params: {'p_restaurant_id': restaurantId});
    return _mapa(r) ?? const {};
  }
}
