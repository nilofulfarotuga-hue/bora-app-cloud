import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/ordem_lojas.dart';

/// A ordem das listas de lojas que o cliente escolheu, guardada no aparelho
/// (nota-90-2026-12-05, bloco B7). Uma só escolha vale para restaurantes,
/// mercados, lojas e farmácias. Nunca lança: sem leitura, não há escolha.
class OrdemLojasGuardada {
  OrdemLojasGuardada._();

  static const chave = 'ordem_lojas_v1';

  static Future<OrdemLojas?> ler() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return OrdemLojas.daChave(prefs.getString(chave));
    } catch (e) {
      debugPrint('[OrdemLojasGuardada] ler: $e');
      return null;
    }
  }

  static Future<void> guardar(OrdemLojas ordem) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(chave, ordem.chave);
    } catch (e) {
      debugPrint('[OrdemLojasGuardada] guardar: $e');
    }
  }
}
