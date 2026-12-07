import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/equipa_loja.dart';

/// Chama uma função da base (trocável nos testes).
typedef ChamarRpcEquipa = Future<dynamic> Function(
    String funcao, Map<String, dynamic> params);

/// Lê as linhas da equipa de uma loja (trocável nos testes).
typedef LerEquipa = Future<dynamic> Function(String restaurantId);

/// Resultado de uma ação (convidar, aceitar, retirar, atualizar).
class ResultadoEquipa {
  const ResultadoEquipa(this.ok, [this.motivo]);
  final bool ok;
  final String? motivo;

  factory ResultadoEquipa.daResposta(dynamic r) {
    if (r is Map) {
      return ResultadoEquipa(r['ok'] == true, r['motivo']?.toString());
    }
    return const ResultadoEquipa(false, 'resposta');
  }
}

/// nota-90 B20 (06/12/2026): equipa da loja e várias lojas. Fala só com as
/// funções `equipa_*` da PROPOSTA (nunca escreve direto na tabela). Sem a
/// migração aplicada, as leituras devolvem listas vazias e a app fica como era.
class EquipaService {
  EquipaService({ChamarRpcEquipa? rpc, LerEquipa? lerEquipa})
      : _rpc = rpc ?? _rpcSupabase,
        _lerEquipa = lerEquipa ?? _lerEquipaSupabase;

  final ChamarRpcEquipa _rpc;
  final LerEquipa _lerEquipa;

  static Future<dynamic> _lerEquipaSupabase(String restaurantId) =>
      Supabase.instance.client
          .from('restaurant_members')
          .select()
          .eq('restaurant_id', restaurantId)
          .neq('estado', 'retirado')
          .order('criado_em');

  static Future<dynamic> _rpcSupabase(
          String funcao, Map<String, dynamic> params) =>
      Supabase.instance.client.rpc(funcao, params: params);

  List<Map<String, dynamic>> _linhas(dynamic r) => [
        if (r is List)
          for (final l in r)
            if (l is Map) l.cast<String, dynamic>(),
      ];

  /// Lojas que posso abrir: as minhas (pelas duas colunas de dono) e as da
  /// equipa onde estou ativo. Nunca lança.
  Future<List<LojaAcessivel>> minhasLojas() async {
    try {
      final r = await _rpc('equipa_minhas_lojas', const {});
      return _linhas(r).map(LojaAcessivel.fromMap).toList();
    } catch (e) {
      debugPrint('[EquipaService] minhasLojas: $e');
      return const [];
    }
  }

  /// Convites pendentes para o meu email. Nunca lança.
  Future<List<ConviteEquipa>> meusConvites() async {
    try {
      final r = await _rpc('equipa_meus_convites', const {});
      return _linhas(r).map(ConviteEquipa.fromMap).toList();
    } catch (e) {
      debugPrint('[EquipaService] meusConvites: $e');
      return const [];
    }
  }

  /// Equipa de uma loja (a RLS só devolve linhas ao dono e ao admin; ao
  /// funcionário devolve só a dele). Lança se a tabela não existir.
  Future<List<MembroEquipa>> equipaDaLoja(String restaurantId) async {
    final r = await _lerEquipa(restaurantId);
    return _linhas(r).map(MembroEquipa.fromMap).toList();
  }

  Future<ResultadoEquipa> _acao(
      String funcao, Map<String, dynamic> params) async {
    try {
      return ResultadoEquipa.daResposta(await _rpc(funcao, params));
    } catch (e) {
      debugPrint('[EquipaService] $funcao: $e');
      return const ResultadoEquipa(false, 'rede');
    }
  }

  Future<ResultadoEquipa> convidar(
    String restaurantId,
    String email,
    PermissoesEquipa p,
  ) {
    final limpo = email.trim().toLowerCase();
    if (!emailConviteValido(limpo)) {
      return Future.value(const ResultadoEquipa(false, 'email_invalido'));
    }
    return _acao('equipa_convidar', {
      'p_restaurant_id': restaurantId,
      'p_email': limpo,
      'p_pode_pedidos': p.pedidos,
      'p_pode_menu': p.menu,
      'p_pode_dinheiro': p.dinheiro,
    });
  }

  Future<ResultadoEquipa> atualizar(String membroId, PermissoesEquipa p) =>
      _acao('equipa_atualizar', {
        'p_membro_id': membroId,
        'p_pode_pedidos': p.pedidos,
        'p_pode_menu': p.menu,
        'p_pode_dinheiro': p.dinheiro,
      });

  Future<ResultadoEquipa> retirar(String membroId) =>
      _acao('equipa_retirar', {'p_membro_id': membroId});

  Future<ResultadoEquipa> aceitar(String membroId) =>
      _acao('equipa_aceitar', {'p_membro_id': membroId});
}

/// A frase (PT-PT, chave do dicionário) para cada motivo de recusa.
String fraseMotivoEquipa(String? motivo) {
  switch (motivo) {
    case 'desligado':
      return 'A equipa está desligada de momento.';
    case 'sem_permissao':
      return 'Só o dono da loja pode fazer isto.';
    case 'email_invalido':
      return 'Esse email não parece certo.';
    case 'e_o_dono':
      return 'Esse é o email do dono da loja.';
    case 'equipa_cheia':
      return 'A equipa já está cheia.';
    case 'retirado':
      return 'Este convite foi retirado pelo dono da loja.';
    case 'nao_existe':
      return 'Este convite já não existe.';
    default:
      return 'Não foi possível concluir. Verifica a ligação e tenta de novo.';
  }
}
