import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/assistente_parceiro_model.dart';

/// Chama a Edge Function (por defeito `partner-assistente`). Nos testes entra
/// uma função falsa que devolve o mapa que se quer.
typedef ChamarAssistente = Future<Object?> Function(Map<String, dynamic> corpo);

/// nota-90 B23 (06/12/2026) — Assistente do parceiro (só leitura).
///
/// O servidor confirma o interruptor `feature_assistente_parceiro_ia`, que a
/// loja é de quem pergunta e a ração diária; os números vêm de
/// `partner_assistente_contexto` e a resposta do Claude Haiku (ia_gastos).
class AssistenteParceiroService {
  AssistenteParceiroService({ChamarAssistente? chamar})
      : _chamar = chamar ?? _chamarEdge;

  final ChamarAssistente _chamar;

  static Future<Object?> _chamarEdge(Map<String, dynamic> corpo) async {
    final r = await Supabase.instance.client.functions
        .invoke('partner-assistente', body: corpo);
    return r.data;
  }

  Future<RespostaAssistente> perguntar(String restaurantId, String pergunta) async {
    final texto = pergunta.trim();
    if (texto.isEmpty) {
      return RespostaAssistente.fromMap(const {'ok': false, 'reason': 'pergunta_vazia'});
    }
    try {
      final r = await _chamar({'restaurant_id': restaurantId, 'pergunta': texto});
      return RespostaAssistente.fromMap(r);
    } catch (e) {
      debugPrint('[AssistenteParceiro] $e');
      return RespostaAssistente.fromMap(null);
    }
  }
}
