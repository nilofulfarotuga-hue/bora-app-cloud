import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/tr.dart';
import '../models/etiquetas_dieta.dart';
import '../models/sugestao_menu_ia.dart';

/// nota-90 B17 (06/12/2026) — IA de menu: a IA (Claude Haiku, Edge Function
/// `descricao-menu-ia`) SUGERE a descrição e as etiquetas de um prato; o
/// parceiro corrige e aprova (`menu_ia_aprovar`) ou deita fora
/// (`menu_ia_rejeitar`). Só o aprovado chega ao cliente.
///
/// As chamadas à rede passam por funções que se podem trocar nos testes.
class MenuIaService {
  MenuIaService({
    Future<Object?> Function(String funcao, Map<String, dynamic> corpo)? invocar,
    Future<Object?> Function(String rpc, Map<String, dynamic> params)? rpc,
    Future<List<Map<String, dynamic>>> Function(String productId)? lerPendente,
  })  : _invocar = invocar ?? _invocarSupabase,
        _rpc = rpc ?? _rpcSupabase,
        _lerPendente = lerPendente ?? _lerPendenteSupabase;

  final Future<Object?> Function(String, Map<String, dynamic>) _invocar;
  final Future<Object?> Function(String, Map<String, dynamic>) _rpc;
  final Future<List<Map<String, dynamic>>> Function(String) _lerPendente;

  static Future<Object?> _invocarSupabase(String f, Map<String, dynamic> corpo) async {
    final r = await Supabase.instance.client.functions.invoke(f, body: corpo);
    return r.data;
  }

  static Future<Object?> _rpcSupabase(String nome, Map<String, dynamic> p) =>
      Supabase.instance.client.rpc(nome, params: p);

  static Future<List<Map<String, dynamic>>> _lerPendenteSupabase(String productId) async {
    final r = await Supabase.instance.client
        .from('menu_ia_sugestoes')
        .select()
        .eq('product_id', productId)
        .eq('estado', 'sugerido')
        .order('criado_em', ascending: false)
        .limit(1);
    return (r as List).cast<Map<String, dynamic>>();
  }

  /// A sugestão pendente deste prato, se houver. Nunca lança.
  Future<SugestaoMenuIa?> pendente(String productId) async {
    try {
      final linhas = await _lerPendente(productId);
      if (linhas.isEmpty) return null;
      return SugestaoMenuIa.fromMap(linhas.first);
    } catch (e) {
      debugPrint('[MenuIaService] pendente: $e');
      return null;
    }
  }

  /// Pede à IA uma sugestão nova. Devolve a sugestão ou a mensagem a mostrar.
  Future<({SugestaoMenuIa? sugestao, String? mensagem})> pedir(
      String productId, String restaurantId) async {
    Object? r;
    try {
      r = await _invocar('descricao-menu-ia', {'product_id': productId});
    } on FunctionException catch (e) {
      // 401/403/404: o functions_client lança em vez de devolver o corpo; o
      // motivo ('nao_e_a_tua_loja', ...) vem em `details`.
      debugPrint('[MenuIaService] pedir: HTTP ${e.status}');
      r = e.details;
    } catch (e) {
      debugPrint('[MenuIaService] pedir: $e');
    }
    return interpretarPedidoMenuIa(r, productId: productId, restaurantId: restaurantId);
  }

  /// Aprova (com o texto e as etiquetas que o parceiro deixou). `null` = ok.
  Future<String?> aprovar(String sugestaoId, String descricao, List<String> etiquetas) async {
    final texto = descricao.trim();
    if (texto.isEmpty) return 'Escreve uma descrição antes de aprovar.'.tr;
    if (texto.length > 600) return 'A descrição tem de ter no máximo 600 letras.'.tr;
    try {
      final r = await _rpc('menu_ia_aprovar', {
        'p_sugestao_id': sugestaoId,
        'p_descricao': texto,
        'p_etiquetas': normalizarEtiquetas(etiquetas),
      });
      return mensagemDecisaoMenuIa(r);
    } catch (e) {
      debugPrint('[MenuIaService] aprovar: $e');
      return 'Não foi possível guardar. Tenta outra vez.'.tr;
    }
  }

  /// Deita fora a sugestão. `null` = ok.
  Future<String?> rejeitar(String sugestaoId) async {
    try {
      final r = await _rpc('menu_ia_rejeitar', {'p_sugestao_id': sugestaoId});
      return mensagemDecisaoMenuIa(r);
    } catch (e) {
      debugPrint('[MenuIaService] rejeitar: $e');
      return 'Não foi possível guardar. Tenta outra vez.'.tr;
    }
  }
}

/// O que a Edge Function `descricao-menu-ia` respondeu, em palavras que o
/// parceiro lê. Função pura (testada sem rede).
({SugestaoMenuIa? sugestao, String? mensagem}) interpretarPedidoMenuIa(
  Object? r, {
  required String productId,
  required String restaurantId,
}) {
  if (r is Map && r['ok'] == true && r['sugestao'] is Map) {
    final s = (r['sugestao'] as Map).cast<String, dynamic>();
    final texto = (s['descricao'] ?? '').toString().trim();
    if (texto.isNotEmpty) {
      return (
        sugestao: SugestaoMenuIa(
          id: s['id'].toString(),
          productId: productId,
          restaurantId: restaurantId,
          descricaoSugerida: texto,
          etiquetasSugeridas: etiquetasDeLinha(s['etiquetas']),
          estado: EstadoSugestaoMenuIa.sugerido,
        ),
        mensagem: null,
      );
    }
  }
  final motivo = r is Map ? (r['reason'] ?? r['error'])?.toString() : null;
  switch (motivo) {
    case 'desligado':
      return (sugestao: null, mensagem: 'A descrição por IA está desligada.'.tr);
    case 'racao_esgotada':
      return (sugestao: null, mensagem: 'Chegaste ao limite de sugestões de hoje. Amanhã há mais.'.tr);
    case 'nao_e_a_tua_loja':
      return (sugestao: null, mensagem: 'Este prato não é da tua loja.'.tr);
    case 'sem_nome':
      return (sugestao: null, mensagem: 'Guarda primeiro o nome do prato.'.tr);
    case 'ia_indisponivel':
    case 'ia_sem_texto':
      return (sugestao: null, mensagem: 'A IA não respondeu. Tenta outra vez daqui a pouco.'.tr);
  }
  return (sugestao: null, mensagem: 'Não foi possível pedir a sugestão. Tenta outra vez.'.tr);
}

/// Resposta de `menu_ia_aprovar` / `menu_ia_rejeitar`: `null` = correu bem.
String? mensagemDecisaoMenuIa(Object? r) {
  if (r is Map && r['ok'] == true) return null;
  final motivo = r is Map ? r['motivo']?.toString() : null;
  switch (motivo) {
    case 'ja_decidida':
      return 'Esta sugestão já foi decidida.'.tr;
    case 'nao_e_a_tua_loja':
      return 'Este prato não é da tua loja.'.tr;
    case 'texto_invalido':
      return 'A descrição tem de ter entre 1 e 600 letras.'.tr;
  }
  return 'Não foi possível guardar. Tenta outra vez.'.tr;
}

/// Exportação do painel admin (CSV separado por ";", com cabeçalho).
String csvSugestoesMenuIa(List<SugestaoMenuIa> lista) {
  String c(Object? v) {
    final s = (v ?? '').toString().replaceAll('"', '""').replaceAll('\n', ' ');
    return '"$s"';
  }

  final b = StringBuffer(
      'criado_em;loja;produto_id;produto;estado;descricao_sugerida;etiquetas_sugeridas;descricao_final;etiquetas_finais;motor\n');
  for (final s in lista) {
    b.writeln([
      c(s.criadoEm?.toIso8601String()),
      c(s.restaurantId),
      c(s.productId),
      c(s.nomeProduto),
      c(s.estado.name),
      c(s.descricaoSugerida),
      c(s.etiquetasSugeridas.join(',')),
      c(s.descricaoFinal),
      c(s.etiquetasFinais?.join(',')),
      c(s.motor),
    ].join(';'));
  }
  return b.toString();
}
