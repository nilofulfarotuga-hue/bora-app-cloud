import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/preferencias_notificacoes.dart';

/// O servidor não deixou ler ou gravar as preferências de notificações.
/// [motivo] é a razão técnica curta (para o registo); o ecrã mostra a sua
/// própria frase.
class FalhaPreferenciasNotificacoes implements Exception {
  const FalhaPreferenciasNotificacoes(this.motivo);

  final String motivo;

  @override
  String toString() => 'FalhaPreferenciasNotificacoes($motivo)';
}

/// Notificações à escolha (nota-90-2026-12-05 · B12): fala com as funções
/// `minhas_preferencias_notificacoes` e `definir_preferencia_notificacao`.
class PreferenciasNotificacoesService {
  const PreferenciasNotificacoesService();

  static const Duration _limite = Duration(seconds: 12);

  Future<PreferenciasNotificacoes> ler() async {
    final res = await _chamar('minhas_preferencias_notificacoes');
    return interpretar(res);
  }

  /// Grava na hora e devolve o estado inteiro, tal como ficou no servidor.
  Future<PreferenciasNotificacoes> definir(
      CategoriaNotificacao categoria, bool ligado) async {
    final res = await _chamar('definir_preferencia_notificacao', {
      'p_categoria': categoria.chave,
      'p_ligado': ligado,
    });
    return interpretar(res);
  }

  Future<Object?> _chamar(String funcao, [Map<String, dynamic>? params]) async {
    try {
      return await Supabase.instance.client
          .rpc(funcao, params: params)
          .timeout(_limite);
    } on TimeoutException {
      throw const FalhaPreferenciasNotificacoes('tempo_esgotado');
    } catch (e) {
      throw FalhaPreferenciasNotificacoes('$e');
    }
  }

  /// Resposta do servidor → preferências. `ok` diferente de `true` (sem
  /// sessão, função desligada, categoria inválida) é sempre uma falha: nunca
  /// se mostra um estado que o servidor não confirmou.
  static PreferenciasNotificacoes interpretar(Object? res) {
    if (res is! Map || res['ok'] != true) {
      final motivo = res is Map
          ? '${res['reason'] ?? 'resposta_inesperada'}'
          : 'resposta_inesperada';
      throw FalhaPreferenciasNotificacoes(motivo);
    }
    return PreferenciasNotificacoes.doServidor(res);
  }
}
