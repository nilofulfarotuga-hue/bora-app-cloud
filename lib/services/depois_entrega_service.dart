import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/depois_entrega.dart';

/// Chama uma função da base (trocável nos testes).
typedef ChamarRpcDepoisEntrega = Future<dynamic> Function(
    String funcao, Map<String, dynamic> params);

/// Resultado de uma ação (agradecer, criar ou desligar um cupão).
class ResultadoDepoisEntrega {
  const ResultadoDepoisEntrega(this.ok, {this.motivo, this.destinatarios});
  final bool ok;
  final String? motivo;

  /// Quantos clientes receberam o cupão (só ao criar).
  final int? destinatarios;

  factory ResultadoDepoisEntrega.daResposta(dynamic r) {
    if (r is Map) {
      final n = r['destinatarios'];
      return ResultadoDepoisEntrega(
        r['ok'] == true,
        motivo: r['motivo']?.toString(),
        destinatarios: n is num ? n.toInt() : null,
      );
    }
    return const ResultadoDepoisEntrega(false, motivo: 'resposta');
  }
}

/// Cupões de uma loja e o estado dos interruptores no servidor.
class CupoesDaLoja {
  const CupoesDaLoja({
    this.ok = false,
    this.motivo,
    this.ligado = false,
    this.noPagamento = false,
    this.cupoes = const [],
  });
  final bool ok;
  final String? motivo;
  final bool ligado;

  /// O desconto já é aplicado no pagamento do cliente? (interruptor de
  /// servidor cupoes_loja_desconto_no_pagamento; até lá o cupão é só aviso).
  final bool noPagamento;
  final List<CupaoLoja> cupoes;
}

/// nota-90 B22 (06/12/2026): "Depois da entrega". Fala só com as funções
/// `parceiro_*` da PROPOSTA (nunca escreve direto numa tabela). Sem a
/// migração aplicada, as leituras devolvem listas vazias e nada rebenta.
class DepoisEntregaService {
  DepoisEntregaService({ChamarRpcDepoisEntrega? rpc})
      : _rpc = rpc ?? _rpcSupabase;

  final ChamarRpcDepoisEntrega _rpc;

  static Future<dynamic> _rpcSupabase(
          String funcao, Map<String, dynamic> params) =>
      Supabase.instance.client.rpc(funcao, params: params);

  Future<ResultadoDepoisEntrega> _acao(
      String funcao, Map<String, dynamic> params) async {
    try {
      return ResultadoDepoisEntrega.daResposta(await _rpc(funcao, params));
    } catch (e) {
      debugPrint('[DepoisEntrega] $funcao falhou: $e');
      return const ResultadoDepoisEntrega(false, motivo: 'erro');
    }
  }

  /// Pedidos entregues dos últimos dias, com "já agradecido". Nunca lança.
  Future<List<PedidoParaAgradecer>> pedidosParaAgradecer(
      String restaurantId) async {
    try {
      final r = await _rpc('parceiro_pedidos_para_agradecer',
          {'p_restaurant_id': restaurantId});
      if (r is! Map || r['ok'] != true || r['pedidos'] is! List) return const [];
      return [
        for (final l in r['pedidos'] as List)
          if (l is Map) PedidoParaAgradecer.fromMap(l.cast<String, dynamic>()),
      ];
    } catch (e) {
      debugPrint('[DepoisEntrega] pedidos falhou: $e');
      return const [];
    }
  }

  Future<ResultadoDepoisEntrega> agradecer(String orderId, String texto) {
    if (!textoAgradecimentoValido(texto)) {
      return Future.value(
          const ResultadoDepoisEntrega(false, motivo: 'texto_invalido'));
    }
    return _acao('parceiro_agradecer_cliente',
        {'p_order_id': orderId, 'p_texto': texto.trim()});
  }

  /// Quantos clientes compraram na loja nos últimos [dias] dias.
  Future<int?> clientesPrevistos(String restaurantId, int dias) async {
    try {
      final r = await _rpc('parceiro_cupao_previsto',
          {'p_restaurant_id': restaurantId, 'p_dias': dias});
      if (r is Map && r['ok'] == true && r['clientes'] is num) {
        return (r['clientes'] as num).toInt();
      }
    } catch (e) {
      debugPrint('[DepoisEntrega] previsto falhou: $e');
    }
    return null;
  }

  Future<ResultadoDepoisEntrega> criarCupao({
    required String restaurantId,
    required TipoCupaoLoja tipo,
    int? valorCents,
    int? pct,
    int minPedidoCents = 0,
    required int diasPublico,
    required int validadeDias,
    String? titulo,
  }) {
    final motivo = validarCupaoLoja(
      tipo: tipo,
      valorCents: valorCents,
      pct: pct,
      minPedidoCents: minPedidoCents,
      validadeDias: validadeDias,
      // O servidor confere os máximos do painel; aqui só o teto absoluto.
      maxValorCents: 10000,
      maxPct: 100,
    );
    if (motivo != null) {
      return Future.value(ResultadoDepoisEntrega(false, motivo: motivo));
    }
    return _acao('parceiro_criar_cupao', {
      'p_restaurant_id': restaurantId,
      'p_tipo': tipo.name,
      'p_valor_cents': tipo == TipoCupaoLoja.valor ? valorCents : null,
      'p_pct': tipo == TipoCupaoLoja.pct ? pct : null,
      'p_min_pedido_cents': minPedidoCents,
      'p_dias_publico': diasPublico,
      'p_validade_dias': validadeDias,
      'p_titulo': (titulo == null || titulo.trim().isEmpty) ? null : titulo.trim(),
    });
  }

  Future<CupoesDaLoja> cupoesDaLoja(String restaurantId) async {
    try {
      final r = await _rpc(
          'parceiro_cupoes_da_loja', {'p_restaurant_id': restaurantId});
      if (r is! Map) return const CupoesDaLoja();
      return CupoesDaLoja(
        ok: r['ok'] == true,
        motivo: r['motivo']?.toString(),
        ligado: r['ligado'] == true,
        noPagamento: r['no_pagamento'] == true,
        cupoes: [
          if (r['cupoes'] is List)
            for (final l in r['cupoes'] as List)
              if (l is Map) CupaoLoja.fromMap(l.cast<String, dynamic>()),
        ],
      );
    } catch (e) {
      debugPrint('[DepoisEntrega] cupões falhou: $e');
      return const CupoesDaLoja(motivo: 'erro');
    }
  }

  Future<ResultadoDepoisEntrega> desligarCupao(String cupaoId) =>
      _acao('parceiro_desligar_cupao', {'p_cupao_id': cupaoId});
}
