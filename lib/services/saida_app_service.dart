import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/io_compat.dart';

/// Missão app-leve-sem-fechar (03/12/2026), Bloco 1 — saber sempre porque a
/// app fechou.
///
/// PORQUÊ: quando o Android mata a app por falta de memória não há erro do
/// Dart, e por isso `debug_crash_logs` não via nada (a Isabel, num Galaxy
/// A20e, dizia que a app fechava a toda a hora e a tabela só mostrava fotos).
///
/// - Android 11+ (API 30): o próprio sistema guarda as últimas saídas
///   (`ApplicationExitInfo`). No arranque lê-se a lista pela ponte nativa e
///   regista-se UMA linha por saída anormal (falta de memória, crash, crash
///   nativo, ANR, morta por sinal). A ponte só devolve cada saída uma vez.
/// - iPhone e Android antigos: marca "app à frente" quando a app está no
///   ecrã e limpa-a quando sai do ecrã. Se ao abrir a marca ainda lá está, a
///   app morreu à frente da pessoa → "fecho inesperado".
class SaidaAppService {
  SaidaAppService._();

  static const MethodChannel _ponte = MethodChannel('pt.boraapp.bora/native');
  static const String _chaveMarca = 'saida_app_a_frente_desde';

  static bool _iniciado = false;
  static bool _usaMarca = false;
  static SharedPreferences? _prefs;

  /// Chama no arranque. [registar] grava uma linha em `debug_crash_logs`
  /// (o `extra` vai para a coluna jsonb do mesmo nome).
  static Future<void> iniciar(
    void Function(String motivo, Map<String, dynamic> extra) registar,
  ) async {
    if (_iniciado || kIsWeb) return;
    _iniciado = true;
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (_) {/* sem preferências: só a via nativa */}

    var temSaidasDoSistema = false;
    if (Platform.isAndroid) {
      try {
        final res = await _ponte
            .invokeMethod<Map<dynamic, dynamic>>('getUnreportedExitInfo');
        if (res != null && res['supported'] == true) {
          temSaidasDoSistema = true;
          final lista = (res['exits'] as List?) ?? const [];
          for (final item in lista) {
            final m = Map<String, dynamic>.from(item as Map);
            registar((m['reason'] ?? 'OUTRO').toString(), m);
          }
        }
      } catch (e) {
        debugPrint('[SaidaApp] ponte indisponível: $e');
      }
    }

    // Sem a lista do sistema (iPhone, Android < 11, app antiga sem ponte):
    // a marca "à frente".
    _usaMarca = !temSaidasDoSistema && _prefs != null;
    if (_usaMarca) {
      final desde = _prefs!.getString(_chaveMarca);
      if (desde != null) {
        registar('FECHO_INESPERADO', {
          'reason': 'FECHO_INESPERADO',
          'a_frente_desde': desde,
          'description':
              'A app estava no ecrã e voltou a abrir do zero (sem passar por segundo plano).',
        });
      }
      _marcar(true);
    }
  }

  /// Chama em cada mudança de ciclo de vida (o `_MyAppState` já observa).
  static void mudouCicloDeVida(AppLifecycleState estado) {
    if (!_usaMarca) return;
    _marcar(estado == AppLifecycleState.resumed);
  }

  static void _marcar(bool aFrente) {
    final p = _prefs;
    if (p == null) return;
    if (aFrente) {
      unawaited(p.setString(_chaveMarca, DateTime.now().toUtc().toIso8601String()));
    } else {
      unawaited(p.remove(_chaveMarca));
    }
  }
}
