import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/avaliacao_loja.dart';

/// Resultado de uma ação do cliente (denunciar, votar). [codigo] é o motivo
/// que o servidor deu (`limite_diario`, `propria_avaliacao`…), `tempo` quando
/// a chamada não respondeu a tempo, ou `falha` para tudo o resto.
class ResultadoAvaliacao {
  const ResultadoAvaliacao.ok()
      : ok = true,
        codigo = null;
  const ResultadoAvaliacao.falhou(String this.codigo) : ok = false;

  final bool ok;
  final String? codigo;
}

/// Porta para o servidor das avaliações da loja (nota-90 · B6). Os ecrãs e a
/// store falam com esta porta; os testes trocam-na por uma de brincar.
abstract class AvaliacoesLojaPorta {
  /// Lança se o servidor falhar ou não responder a tempo.
  Future<AvaliacoesLoja> carregar(String restaurantId,
      {int limite = 20, int offset = 0});

  /// Nunca lança.
  Future<ResultadoAvaliacao> denunciar(String ratingId, MotivoDenuncia motivo,
      {String? detalhe});

  /// [voto] `null` retira o voto. Nunca lança.
  Future<ResultadoAvaliacao> votarPrato({
    required String orderId,
    required String productId,
    required VotoPrato? voto,
  });

  /// O bloco dos polegares faz sentido neste pedido? Não, se a loja é farmácia
  /// ou o pedido é de teste (quem decide é o servidor). Nunca lança: sem
  /// resposta devolve `false` e o bloco não aparece.
  Future<bool> polegarAplicavel(String orderId);

  /// Os votos que este cliente já deu nestes pratos. Nunca lança.
  Future<Map<String, VotoPrato>> meusVotos(List<String> productIds);

  /// Os pratos "Mais gostado" da loja (no máximo 3). Nunca lança.
  Future<List<PratoMaisGostado>> maisGostados(String restaurantId);
}

/// A porta a sério: funções do Supabase, todas com limite de tempo.
class AvaliacoesLojaServidor implements AvaliacoesLojaPorta {
  AvaliacoesLojaServidor({SupabaseClient? cliente}) : _cliente = cliente;

  final SupabaseClient? _cliente;
  SupabaseClient get _db => _cliente ?? Supabase.instance.client;

  static const _espera = Duration(seconds: 12);

  @override
  Future<AvaliacoesLoja> carregar(String restaurantId,
      {int limite = 20, int offset = 0}) async {
    final r = await _db.rpc('avaliacoes_loja_cliente', params: {
      'p_restaurant_id': restaurantId,
      'p_limite': limite,
      'p_offset': offset,
    }).timeout(_espera);
    return AvaliacoesLoja.fromMap(r);
  }

  ResultadoAvaliacao _ler(Object? r) {
    if (r is Map && r['ok'] == true) return const ResultadoAvaliacao.ok();
    final erro = r is Map ? r['error']?.toString() : null;
    return ResultadoAvaliacao.falhou(
        (erro == null || erro.isEmpty) ? 'falha' : erro);
  }

  Future<ResultadoAvaliacao> _chamar(
      String funcao, Map<String, dynamic> params) async {
    try {
      return _ler(await _db.rpc(funcao, params: params).timeout(_espera));
    } on TimeoutException {
      return const ResultadoAvaliacao.falhou('tempo');
    } catch (e) {
      debugPrint('[AvaliacoesLoja] $funcao: $e');
      return const ResultadoAvaliacao.falhou('falha');
    }
  }

  @override
  Future<ResultadoAvaliacao> denunciar(String ratingId, MotivoDenuncia motivo,
          {String? detalhe}) =>
      _chamar('denunciar_avaliacao', {
        'p_rating_id': ratingId,
        'p_motivo': motivo.dbName,
        'p_detalhe': (detalhe == null || detalhe.trim().isEmpty)
            ? null
            : detalhe.trim(),
      });

  @override
  Future<ResultadoAvaliacao> votarPrato({
    required String orderId,
    required String productId,
    required VotoPrato? voto,
  }) =>
      _chamar('votar_prato', {
        'p_order_id': orderId,
        'p_product_id': productId,
        'p_voto': voto?.valor ?? 0,
      });

  @override
  Future<bool> polegarAplicavel(String orderId) async {
    try {
      final r = await _db.rpc('polegar_pratos_aplicavel',
          params: {'p_order_id': orderId}).timeout(_espera);
      return r == true;
    } catch (e) {
      debugPrint('[AvaliacoesLoja] polegarAplicavel: $e');
      return false;
    }
  }

  @override
  Future<Map<String, VotoPrato>> meusVotos(List<String> productIds) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null || productIds.isEmpty) return const {};
    try {
      // A regra de leitura da tabela só deixa ver os votos do próprio.
      final linhas = await _db
          .from('product_votes')
          .select('product_id, vote')
          .eq('user_id', uid)
          .inFilter('product_id', productIds)
          .timeout(_espera);
      final out = <String, VotoPrato>{};
      for (final l in (linhas as List)) {
        final voto = VotoPrato.deValor(l['vote']);
        final id = l['product_id']?.toString();
        if (voto != null && id != null) out[id] = voto;
      }
      return out;
    } catch (e) {
      debugPrint('[AvaliacoesLoja] meusVotos: $e');
      return const {};
    }
  }

  @override
  Future<List<PratoMaisGostado>> maisGostados(String restaurantId) async {
    try {
      final r = await _db.rpc('pratos_mais_gostados',
          params: {'p_restaurant_id': restaurantId}).timeout(_espera);
      return [
        for (final p in (r as List?) ?? const [])
          if (p is Map) PratoMaisGostado.fromMap(Map<String, dynamic>.from(p)),
      ];
    } catch (e) {
      debugPrint('[AvaliacoesLoja] maisGostados: $e');
      return const [];
    }
  }
}
