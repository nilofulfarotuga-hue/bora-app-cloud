import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/metas_semana_model.dart';

/// Chama uma RPC do Supabase. Nos testes entra uma função falsa.
typedef ChamarRpcMetas = Future<Object?> Function(String funcao, Map<String, dynamic> params);

/// nota-90 B31 (06/12/2026) — Metas da semana do estafeta.
///
/// O servidor decide tudo: o interruptor `feature_metas_semana`, os degraus e o
/// teto (congelados na semana), quem chegou primeiro e quanto entra no acerto.
/// A app só mostra a barra.
class MetasSemanaService {
  MetasSemanaService({ChamarRpcMetas? chamar}) : _chamar = chamar ?? _rpc;

  final ChamarRpcMetas _chamar;

  static Future<Object?> _rpc(String funcao, Map<String, dynamic> params) =>
      Supabase.instance.client.rpc(funcao, params: params);

  Future<MetasSemana> meuProgresso() async {
    try {
      return MetasSemana.fromMap(await _chamar('metas_semana_meu_progresso', const {}));
    } catch (e) {
      debugPrint('[MetasSemana] progresso: $e');
      return const MetasSemana(erro: 'rede');
    }
  }
}
