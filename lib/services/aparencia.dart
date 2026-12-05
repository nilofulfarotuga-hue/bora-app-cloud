import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/bora_tema.dart';
import 'interruptores_app.dart';

/// O que a pessoa escolhe em Perfil → Aparência.
enum EscolhaAparencia { automatico, claro, escuro }

/// Quem decide o conjunto visual da app (nota-90 · B0.1, 05/12/2026).
///
/// Junta três coisas:
///  · o interruptor `feature_visual_v2` (painel admin): desenho novo;
///  · o interruptor `feature_modo_escuro` (painel admin): deixa a pessoa
///    escolher Automático / Claro / Escuro no Perfil;
///  · a escolha da pessoa, guardada NO APARELHO (SharedPreferences).
///
/// Regra de ouro: com os dois interruptores desligados (é assim que nascem)
/// vale o conjunto v1, sempre claro — a app fica exatamente como era.
/// O modo escuro só existe no desenho v2: com `feature_visual_v2` desligado
/// não há escuro, mesmo que o outro interruptor esteja ligado.
///
/// É um `ChangeNotifier` global (como `BoraLang`): o `MaterialApp` ouve-o e
/// troca `theme` / `darkTheme` / `themeMode`.
class Aparencia extends ChangeNotifier {
  Aparencia._();
  static final Aparencia instance = Aparencia._();

  /// A escolha da pessoa.
  static const chaveEscolha = 'bora_app.aparencia';

  /// Último valor conhecido dos dois interruptores: a app abre já com o
  /// desenho certo, sem piscar do antigo para o novo enquanto o servidor
  /// não responde.
  static const chaveV2 = 'bora_app.aparencia.visual_v2';
  static const chaveEscuro = 'bora_app.aparencia.modo_escuro';

  bool _visualV2 = false;
  bool _modoEscuro = false;
  EscolhaAparencia _escolha = EscolhaAparencia.automatico;

  /// `feature_visual_v2` (último valor conhecido).
  bool get visualV2 => _visualV2;

  /// A pessoa pode escolher claro/escuro? Só com os DOIS interruptores.
  bool get podeEscolher => _visualV2 && _modoEscuro;

  EscolhaAparencia get escolha => _escolha;

  /// Tema claro do `MaterialApp`.
  BoraTema get claro => _visualV2 ? BoraTema.v2Claro : BoraTema.v1;

  /// Tema escuro do `MaterialApp` (`null` = a app não tem escuro agora).
  BoraTema? get escuro => podeEscolher ? BoraTema.v2Escuro : null;

  ThemeMode get modo {
    if (!podeEscolher) return ThemeMode.light;
    switch (_escolha) {
      case EscolhaAparencia.automatico:
        return ThemeMode.system;
      case EscolhaAparencia.claro:
        return ThemeMode.light;
      case EscolhaAparencia.escuro:
        return ThemeMode.dark;
    }
  }

  /// Lê do aparelho a escolha e o último estado dos interruptores. Chamar
  /// antes de `runApp`. Nunca lança: sem preferências fica tudo no v1.
  Future<void> carregarDoAparelho() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _visualV2 = prefs.getBool(chaveV2) ?? false;
      _modoEscuro = prefs.getBool(chaveEscuro) ?? false;
      _escolha = _ler(prefs.getString(chaveEscolha));
    } catch (e) {
      debugPrint('[Aparencia] aparelho sem preferências: $e');
      _visualV2 = false;
      _modoEscuro = false;
      _escolha = EscolhaAparencia.automatico;
    }
    notifyListeners();
  }

  /// Pergunta ao servidor pelos dois interruptores e guarda a resposta no
  /// aparelho. Chamar depois de `runApp` e quando a app volta à frente.
  /// Nunca lança: sem resposta ficam os valores que já havia.
  Future<void> atualizarInterruptores() async {
    final bool v2;
    final bool escuro;
    try {
      v2 = await InterruptoresApp.instance
          .ligado(InterruptoresApp.visualV2)
          .timeout(const Duration(seconds: 12));
      escuro = await InterruptoresApp.instance
          .ligado(InterruptoresApp.modoEscuro)
          .timeout(const Duration(seconds: 12));
    } catch (e) {
      debugPrint('[Aparencia] interruptores sem resposta: $e');
      return;
    }
    if (v2 == _visualV2 && escuro == _modoEscuro) return;
    _visualV2 = v2;
    _modoEscuro = escuro;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(chaveV2, v2);
      await prefs.setBool(chaveEscuro, escuro);
    } catch (e) {
      // Vale para esta sessão mesmo que a gravação falhe.
      debugPrint('[Aparencia] não gravou os interruptores: $e');
    }
  }

  /// Guarda a escolha da pessoa no aparelho e aplica-a já.
  Future<void> escolher(EscolhaAparencia nova) async {
    if (nova == _escolha) return;
    _escolha = nova;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(chaveEscolha, nova.name);
    } catch (e) {
      // A troca vale para esta sessão mesmo que a gravação falhe.
      debugPrint('[Aparencia] não gravou a escolha: $e');
    }
  }

  static EscolhaAparencia _ler(String? v) {
    for (final e in EscolhaAparencia.values) {
      if (e.name == v) return e;
    }
    return EscolhaAparencia.automatico;
  }

  /// Só para testes: fixa o estado sem ir ao servidor nem ao aparelho.
  @visibleForTesting
  void definirParaTeste({
    bool visualV2 = false,
    bool modoEscuro = false,
    EscolhaAparencia escolha = EscolhaAparencia.automatico,
  }) {
    _visualV2 = visualV2;
    _modoEscuro = modoEscuro;
    _escolha = escolha;
    notifyListeners();
  }
}
