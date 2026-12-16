/// ENTREGA PRÓPRIA (16/12/2026, missão ovos-entrega-propria) — lojas que
/// entregam elas próprias (Ovos Fulfaro): nunca se chama estafeta e a entrega
/// é feita DENTRO de um horário (manhã 10h–12h, tarde 14h–16h, noite 18h–20h).
///
/// Regras puras, sem rede nem widgets: os ecrãs do cliente, do parceiro e do
/// painel traduzem isto em texto. O servidor tem a mesma tabela de horários
/// (`entrega_propria_janelas`) e é ele que avisa a loja 30 min antes.
library;

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/tr.dart';
import '../utils/hora_lisboa_ext.dart';

/// Um horário de entrega: "Tarde", das 14h às 16h (horas de Lisboa).
class JanelaEntregaPropria {
  const JanelaEntregaPropria(this.nome, this.inicioHora, this.fimHora);

  final String nome;
  final int inicioHora;
  final int fimHora;

  /// "14h–16h"
  String get horas => '${inicioHora}h–${fimHora}h';

  /// A hora de Lisboa [h] cai neste horário?
  bool contem(int h) => h >= inicioHora && h < fimHora;

  @override
  bool operator ==(Object other) =>
      other is JanelaEntregaPropria &&
      other.nome == nome &&
      other.inicioHora == inicioHora &&
      other.fimHora == fimHora;

  @override
  int get hashCode => Object.hash(nome, inicioHora, fimHora);

  @override
  String toString() => 'JanelaEntregaPropria($nome $horas)';
}

/// Os três horários dos Ovos Fulfaro (os mesmos que o servidor tem cadastrados).
const List<JanelaEntregaPropria> kJanelasEntregaPropria = [
  JanelaEntregaPropria('Manhã', 10, 12),
  JanelaEntregaPropria('Tarde', 14, 16),
  JanelaEntregaPropria('Noite', 18, 20),
];

/// O horário em que cai a hora marcada do pedido. Fora de qualquer horário,
/// a hora cheia até duas horas depois (nunca se mostra uma hora exata).
JanelaEntregaPropria janelaEntregaPropriaDe(
  DateTime scheduledFor, {
  List<JanelaEntregaPropria> janelas = kJanelasEntregaPropria,
}) {
  final h = scheduledFor.toLisboa().hour;
  for (final j in janelas) {
    if (j.contem(h)) return j;
  }
  return JanelaEntregaPropria('', h, h + 2);
}

/// "Entrega entre as 14h e as 16h" — o que o cliente vê, nunca uma hora exata.
String textoEntregaEntre(JanelaEntregaPropria j) =>
    'Entrega entre as {0}h e as {1}h'.trArgs([j.inicioHora, j.fimHora]);

/// "10h–12h · 14h–16h · 18h–20h" — a lista dos horários da loja.
String textoHorariosEntregaPropria(
        [List<JanelaEntregaPropria> janelas = kJanelasEntregaPropria]) =>
    janelas.map((j) => j.horas).join(' · ');

/// O servidor sabe se uma loja entrega ela própria (`restaurants.entrega_propria`).
/// Fica em cache por loja; sem rede devolve false (o ecrã mostra o de sempre).
class EntregaPropriaService {
  EntregaPropriaService._();

  static final Map<String, bool> _cache = <String, bool>{};

  /// Os testes trocam a leitura ao servidor por esta.
  @visibleForTesting
  static Future<bool?> Function(String restaurantId)? leituraParaTestes;

  @visibleForTesting
  static void limparCache() => _cache.clear();

  static Future<bool> ehEntregaPropria(String? restaurantId) async {
    if (restaurantId == null || restaurantId.isEmpty) return false;
    final c = _cache[restaurantId];
    if (c != null) return c;
    bool? v;
    try {
      if (leituraParaTestes != null) {
        v = await leituraParaTestes!(restaurantId);
      } else {
        final r = await Supabase.instance.client
            .from('restaurants')
            .select('entrega_propria')
            .eq('id', restaurantId)
            .maybeSingle();
        v = r?['entrega_propria'] == true;
      }
    } catch (e) {
      debugPrint('[EntregaPropria] $e');
      return false; // não guarda a falha: tenta outra vez no próximo ecrã
    }
    _cache[restaurantId] = v ?? false;
    return v ?? false;
  }
}
