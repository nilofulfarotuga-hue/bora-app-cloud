import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/inicio_vivo.dart';

/// O servidor não respondeu às leituras da página inicial viva. [motivo] é a
/// razão curta para o registo; a página segue sem essa parte.
class FalhaInicioVivo implements Exception {
  const FalhaInicioVivo(this.motivo);

  final String motivo;

  @override
  String toString() => 'FalhaInicioVivo($motivo)';
}

/// Página inicial viva (nota-90-2026-12-05 · B10): fala com as funções
/// `inicio_vivo_estado` (tempo na Guarda e eventos de hoje; pública) e
/// `inicio_vivo_para_ti` (só com sessão; só dados da própria pessoa).
/// O tempo vem SEMPRE do servidor: a app nunca chama um serviço de
/// meteorologia.
class InicioVivoService {
  const InicioVivoService();

  static const Duration _limite = Duration(seconds: 10);

  Future<EstadoInicioVivo> estado() async =>
      EstadoInicioVivo.doServidor(await _chamar('inicio_vivo_estado'));

  Future<ParaTi> paraTi() async => ParaTi.doServidor(
      await _chamar('inicio_vivo_para_ti', {'p_limit': 6}));

  Future<Object?> _chamar(String funcao, [Map<String, dynamic>? params]) async {
    try {
      return await Supabase.instance.client
          .rpc(funcao, params: params)
          .timeout(_limite);
    } on TimeoutException {
      throw const FalhaInicioVivo('tempo_esgotado');
    } catch (e) {
      throw FalhaInicioVivo('$e');
    }
  }
}
