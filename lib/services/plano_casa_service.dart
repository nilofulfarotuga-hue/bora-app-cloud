// nota-90 B37 (06/12/2026) — Casa no automático: a porta para o servidor.
// Só fala com as funções plano_casa_* (security definer) e lê a tabela
// plano_casa_cabazes / plano_casa_utilizadores (RLS: só as linhas do próprio).
// Nada aqui cobra nem compra.

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/plano_casa.dart';

/// Erro com a frase do servidor ("Só pode confirmar na véspera…").
class PlanoCasaErro implements Exception {
  PlanoCasaErro(this.codigo, this.mensagem);
  final String codigo;
  final String mensagem;

  /// "FORA_DE_TEMPO: Só pode confirmar…" → código + frase.
  static PlanoCasaErro deTexto(String texto) {
    final i = texto.indexOf(':');
    if (i > 0 && RegExp(r'^[A-Z_]+$').hasMatch(texto.substring(0, i).trim())) {
      return PlanoCasaErro(
          texto.substring(0, i).trim(), texto.substring(i + 1).trim());
    }
    return PlanoCasaErro('ERRO', texto);
  }

  @override
  String toString() => mensagem;
}

abstract class PlanoCasaApi {
  Future<List<EventoCasa>> calendario({int dias = 14});
  Future<List<CabazCasa>> cabazes();
  Future<bool> resumoLigado();
  Future<void> definirResumo(bool ligado);
  Future<String> criarCabaz(
      {required String orderId, required int diaSemana, String? nome});
  Future<void> mudarDia(String cabazId, int diaSemana);
  Future<void> desligar(String cabazId);

  /// Confirma a entrega desta semana; devolve o pedido antigo a repetir.
  Future<String> confirmar(String cabazId);
  Future<void> saltar(String cabazId);
}

class PlanoCasaSupabase implements PlanoCasaApi {
  PlanoCasaSupabase([SupabaseClient? c]) : _c = c;
  final SupabaseClient? _c;
  SupabaseClient get _sb => _c ?? Supabase.instance.client;
  static const _tempo = Duration(seconds: 15);

  Future<dynamic> _rpc(String fn, [Map<String, dynamic>? params]) async {
    try {
      return await _sb.rpc(fn, params: params).timeout(_tempo);
    } on PostgrestException catch (e) {
      throw PlanoCasaErro.deTexto(e.message);
    }
  }

  @override
  Future<List<EventoCasa>> calendario({int dias = 14}) async =>
      EventoCasa.daLista(await _rpc('plano_casa_calendario', {'p_dias': dias}));

  @override
  Future<List<CabazCasa>> cabazes() async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return const [];
    final rows = await _sb
        .from('plano_casa_cabazes')
        .select(
            'id, nome, order_id, loja, itens, dia_semana, ativo, proxima_entrega, confirmado_para')
        .eq('user_id', uid)
        .eq('ativo', true)
        .order('created_at')
        .timeout(_tempo);
    final out = <CabazCasa>[];
    for (final r in rows) {
      final c = CabazCasa.deMapa(r);
      if (c != null) out.add(c);
    }
    return out;
  }

  @override
  Future<bool> resumoLigado() async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return false;
    final r = await _sb
        .from('plano_casa_utilizadores')
        .select('resumo_domingo')
        .eq('user_id', uid)
        .maybeSingle()
        .timeout(_tempo);
    return r?['resumo_domingo'] == true;
  }

  @override
  Future<void> definirResumo(bool ligado) =>
      _rpc('plano_casa_resumo_definir', {'p_ligado': ligado});

  @override
  Future<String> criarCabaz(
          {required String orderId,
          required int diaSemana,
          String? nome}) async =>
      '${await _rpc('plano_casa_cabaz_criar', {
            'p_order_id': orderId,
            'p_dia': diaSemana,
            'p_nome': nome,
          })}';

  @override
  Future<void> mudarDia(String cabazId, int diaSemana) => _rpc(
      'plano_casa_cabaz_mudar_dia', {'p_id': cabazId, 'p_dia': diaSemana});

  @override
  Future<void> desligar(String cabazId) =>
      _rpc('plano_casa_cabaz_desligar', {'p_id': cabazId});

  @override
  Future<String> confirmar(String cabazId) async {
    final r = await _rpc('plano_casa_cabaz_confirmar', {'p_id': cabazId});
    return r is Map ? '${r['order_id'] ?? ''}' : '';
  }

  @override
  Future<void> saltar(String cabazId) =>
      _rpc('plano_casa_cabaz_saltar', {'p_id': cabazId});
}
