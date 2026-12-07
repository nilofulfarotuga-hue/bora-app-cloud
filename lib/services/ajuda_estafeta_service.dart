import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/bora_lang.dart';

/// nota-90 B28 (06/12/2026) — Ajuda por IA para estafetas.
///
/// A resposta da Edge Function `ajuda-estafeta` a uma pergunta do estafeta.
@immutable
class AjudaResposta {
  const AjudaResposta({
    required this.ok,
    this.conversaId,
    this.resposta,
    this.tema,
    this.passarHumano = false,
    this.motor,
    this.motivo,
  });

  final bool ok;
  final String? conversaId;
  final String? resposta;
  final String? tema;

  /// A resposta sugere falar com uma pessoa (regra que o pede, robô sem
  /// regra, limite do dia).
  final bool passarHumano;

  /// 'claude' | 'regras' | 'sem_regra' | 'limite'.
  final String? motor;

  /// Porque falhou ('desligado', 'nao_e_estafeta', 'sem_rede', ...).
  final String? motivo;

  factory AjudaResposta.deJson(Object? r) {
    if (r is! Map) return const AjudaResposta(ok: false, motivo: 'resposta_invalida');
    final m = Map<String, dynamic>.from(r);
    if (m['ok'] != true) {
      return AjudaResposta(
          ok: false, motivo: (m['reason'] ?? m['error'] ?? 'erro').toString());
    }
    final texto = (m['resposta'] as String?)?.trim();
    if (texto == null || texto.isEmpty) {
      return const AjudaResposta(ok: false, motivo: 'resposta_vazia');
    }
    return AjudaResposta(
      ok: true,
      conversaId: m['conversa_id'] as String?,
      resposta: texto,
      tema: m['tema'] as String?,
      passarHumano: m['passar_humano'] == true,
      motor: m['motor'] as String?,
    );
  }
}

typedef PerguntarAjudaFn = Future<Object?> Function(
    String pergunta, String? orderId);
typedef PassarHumanoFn = Future<Object?> Function(
    String conversaId, String? detalhe);
typedef AvaliarAjudaFn = Future<Object?> Function(String conversaId, bool util);

/// Fala com o servidor. As três chamadas podem ser trocadas nos testes.
class AjudaEstafetaService {
  AjudaEstafetaService({
    PerguntarAjudaFn? perguntar,
    PassarHumanoFn? passarHumano,
    AvaliarAjudaFn? avaliar,
  })  : _perguntar = perguntar ?? _perguntarServidor,
        _passarHumano = passarHumano ?? _passarHumanoServidor,
        _avaliar = avaliar ?? _avaliarServidor;

  final PerguntarAjudaFn _perguntar;
  final PassarHumanoFn _passarHumano;
  final AvaliarAjudaFn _avaliar;

  static Future<Object?> _perguntarServidor(
      String pergunta, String? orderId) async {
    final r = await Supabase.instance.client.functions
        .invoke('ajuda-estafeta', body: {
      'pergunta': pergunta,
      if (orderId != null) 'order_id': orderId,
      // A app do estafeta também existe em inglês: o robô responde na mesma
      // língua (as regras escritas de recurso ficam em português).
      'lingua': BoraLang.isEnglish ? 'en' : 'pt',
    }).timeout(const Duration(seconds: 25));
    return r.data;
  }

  static Future<Object?> _passarHumanoServidor(
          String conversaId, String? detalhe) =>
      Supabase.instance.client.rpc('ajuda_estafeta_passar_humano', params: {
        'p_conversa': conversaId,
        'p_detalhe': detalhe,
      }).timeout(const Duration(seconds: 10));

  static Future<Object?> _avaliarServidor(String conversaId, bool util) =>
      Supabase.instance.client.rpc('ajuda_estafeta_avaliar', params: {
        'p_conversa': conversaId,
        'p_util': util,
      }).timeout(const Duration(seconds: 10));

  /// Faz a pergunta. Nunca lança: sem rede devolve `motivo: 'sem_rede'`; uma
  /// recusa do servidor devolve o motivo dele (ex.: 'nao_e_estafeta').
  Future<AjudaResposta> perguntar(String pergunta, {String? orderId}) async {
    final p = pergunta.trim();
    if (p.length < 2) {
      return const AjudaResposta(ok: false, motivo: 'pergunta_vazia');
    }
    try {
      return AjudaResposta.deJson(await _perguntar(p, orderId));
    } on FunctionException catch (e) {
      // A Edge Function responde 401/403/400 com corpo ({error: 'nao_e_estafeta'},
      // {error: 'sem_sessao'}, ...): o functions.invoke lança, mas o motivo vem
      // em e.details. Só é 'sem_rede' quando não há resposta nenhuma.
      debugPrint('[AjudaEstafeta] servidor ${e.status}: ${e.details}');
      final d = e.details;
      if (d is Map && (d['error'] ?? d['reason']) != null) {
        return AjudaResposta.deJson(d);
      }
      return const AjudaResposta(ok: false, motivo: 'erro');
    } catch (e) {
      debugPrint('[AjudaEstafeta] perguntar falhou: $e');
      return const AjudaResposta(ok: false, motivo: 'sem_rede');
    }
  }

  /// Passa a conversa a uma pessoa da equipa. Devolve o id da reclamação
  /// aberta, ou null se não deu.
  Future<String?> passarHumano(String conversaId, {String? detalhe}) async {
    try {
      final r = await _passarHumano(conversaId, detalhe);
      if (r is Map && r['ok'] == true) return r['complaint_id']?.toString();
    } catch (e) {
      debugPrint('[AjudaEstafeta] passar a pessoa falhou: $e');
    }
    return null;
  }

  /// "Ajudou?" Nunca lança.
  Future<bool> avaliar(String conversaId, bool util) async {
    try {
      final r = await _avaliar(conversaId, util);
      return r is Map && r['ok'] == true;
    } catch (e) {
      debugPrint('[AjudaEstafeta] avaliar falhou: $e');
      return false;
    }
  }
}
