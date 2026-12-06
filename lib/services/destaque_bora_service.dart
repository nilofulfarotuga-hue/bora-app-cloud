// Destaque Bora (nota-90 B18, 06/12/2026): as chamadas ao servidor.
// Tudo passa por RPCs (as tabelas não se leem da app). Ver
// supabase/migrations/PROPOSTA_20261206_nota90_b18_destaque_bora.sql.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/tr.dart';
import '../models/destaque_bora.dart';

/// Fonte dos destaques que o cliente vê (trocável nos testes).
abstract class DestaquesAtivosFonte {
  Future<List<DestaqueAtivo>> ativos(DestaqueLugar lugar, {String? categoria});
  Future<void> registar(String id, String tipo);
}

/// O que o ecrã do parceiro usa (trocável nos testes).
abstract class DestaqueParceiroFonte {
  Future<DestaquePrecos> precos();
  Future<List<String>> fotosDaLoja(String restaurantId);
  Future<List<DestaqueBora>> meus(String restaurantId);
  Future<double> pedir({
    required String restaurantId,
    required DestaqueLugar lugar,
    String? categoria,
    required int dias,
    required DateTime inicio,
    required String fotoUrl,
    String? titulo,
    double? valorVisto,
  });
  Future<void> cancelar(String id);
}

class DestaqueBoraService implements DestaquesAtivosFonte, DestaqueParceiroFonte {
  DestaqueBoraService._();
  static final DestaqueBoraService instance = DestaqueBoraService._();

  SupabaseClient get _sb => Supabase.instance.client;

  /// Erros do servidor em texto para o parceiro (PT-PT; o ecrã traduz).
  static String motivoDoErro(Object e) {
    final s = e.toString();
    if (s.contains('lugar_cheio')) {
      return 'Este lugar já tem o máximo de destaques nessas datas. Escolhe outras datas ou outro lugar.'.tr;
    }
    if (s.contains('ja_tem_destaque_nestas_datas')) {
      return 'Já tens um destaque neste lugar nessas datas.'.tr;
    }
    if (s.contains('foto_nao_e_da_loja')) {
      return 'Escolhe uma das fotos da tua loja.'.tr;
    }
    if (s.contains('destaque_desligado')) {
      return 'O Destaque Bora ainda não está disponível.'.tr;
    }
    if (s.contains('preco_mudou')) {
      return 'O preço mudou entretanto. Vê o novo total e pede outra vez.'.tr;
    }
    if (s.contains('inicio_invalido')) {
      return 'A data de início tem de ser hoje ou nos próximos 60 dias.'.tr;
    }
    return 'Não foi possível enviar o pedido. Tenta outra vez.'.tr;
  }

  @override
  Future<DestaquePrecos> precos() async {
    final r = await _sb.rpc('destaque_precos').timeout(const Duration(seconds: 15));
    if (r is Map) return DestaquePrecos.fromJson(Map<String, dynamic>.from(r));
    return DestaquePrecos.inicial;
  }

  /// As fotos reais da loja (só estas o servidor aceita no destaque).
  @override
  Future<List<String>> fotosDaLoja(String restaurantId) async {
    final r = await _sb
        .from('restaurants')
        .select('photo_url, cover_url, hero_image_url, gallery_urls')
        .eq('id', restaurantId)
        .maybeSingle()
        .timeout(const Duration(seconds: 15));
    if (r == null) return const [];
    final galeria = <String>[];
    final g = r['gallery_urls'];
    if (g is List) {
      for (final e in g) {
        if (e is String) galeria.add(e);
        if (e is Map && e['url'] is String) galeria.add(e['url'] as String);
      }
    }
    return fotosReaisDaLoja(
      photoUrl: r['photo_url'] as String?,
      coverUrl: r['cover_url'] as String?,
      heroImageUrl: r['hero_image_url'] as String?,
      galeria: galeria,
    );
  }

  /// Pede um destaque. Devolve o valor total que o servidor fixou.
  @override
  Future<double> pedir({
    required String restaurantId,
    required DestaqueLugar lugar,
    String? categoria,
    required int dias,
    required DateTime inicio,
    required String fotoUrl,
    String? titulo,
    double? valorVisto,
  }) async {
    final d = '${inicio.year.toString().padLeft(4, '0')}-'
        '${inicio.month.toString().padLeft(2, '0')}-'
        '${inicio.day.toString().padLeft(2, '0')}';
    final r = await _sb.rpc('destaque_pedir', params: {
      'p_restaurant_id': restaurantId,
      'p_lugar': lugar.chave,
      'p_categoria': lugar == DestaqueLugar.categoria ? categoria : null,
      'p_dias': dias,
      'p_inicio': d,
      'p_foto_url': fotoUrl,
      'p_titulo': (titulo == null || titulo.trim().isEmpty) ? null : titulo.trim(),
      // O total que o ecrã mostrou: se o preço mudou entretanto, o servidor recusa ('preco_mudou').
      'p_valor_esperado': valorVisto,
    }).timeout(const Duration(seconds: 20));
    final v = r is Map ? r['valor_total'] : null;
    return v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
  }

  @override
  Future<void> cancelar(String id) =>
      _sb.rpc('destaque_cancelar', params: {'p_id': id}).timeout(const Duration(seconds: 15));

  @override
  Future<List<DestaqueBora>> meus(String restaurantId) async {
    final r = await _sb.rpc('destaque_meus', params: {'p_restaurant_id': restaurantId})
        .timeout(const Duration(seconds: 20));
    return DestaqueBora.lista(r);
  }

  @override
  Future<List<DestaqueAtivo>> ativos(DestaqueLugar lugar, {String? categoria}) async {
    try {
      final r = await _sb.rpc('destaques_ativos', params: {
        'p_lugar': lugar.chave,
        'p_categoria': lugar == DestaqueLugar.categoria ? categoria : null,
      }).timeout(const Duration(seconds: 10));
      if (r is! List) return const [];
      final out = <DestaqueAtivo>[];
      for (final e in r) {
        if (e is! Map) continue;
        final d = DestaqueAtivo.fromJson(Map<String, dynamic>.from(e));
        if (d != null) out.add(d);
      }
      return out;
    } catch (e) {
      debugPrint('[DestaqueBora] ativos falhou: $e');
      return const [];
    }
  }

  /// Vista ou clique. Nunca lança (as métricas não podem partir a página).
  @override
  Future<void> registar(String id, String tipo) async {
    try {
      await _sb.rpc('destaque_registar', params: {'p_id': id, 'p_tipo': tipo})
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('[DestaqueBora] registar $tipo falhou: $e');
    }
  }

  // ── Painel admin ──────────────────────────────────────────────────────
  Future<Map<String, dynamic>> adminLista({String? estado}) async {
    final r = await _sb.rpc('admin_destaques_lista', params: {'p_estado': estado})
        .timeout(const Duration(seconds: 20));
    return r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
  }

  Future<void> adminDecidir(String id, String decisao, {String? motivo}) =>
      _sb.rpc('admin_destaque_decidir', params: {
        'p_id': id,
        'p_decisao': decisao,
        'p_motivo': motivo,
      }).timeout(const Duration(seconds: 20));

  Future<void> adminGravarPrecos({
    required double categoria,
    required double pesquisa,
    required double inicio,
    required int maximo,
    required String motivo,
  }) =>
      _sb.rpc('admin_destaque_precos_gravar', params: {
        'p_categoria': categoria,
        'p_pesquisa': pesquisa,
        'p_inicio': inicio,
        'p_max': maximo,
        'p_motivo': motivo,
      }).timeout(const Duration(seconds: 20));
}
