import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// MODELO INTERMEDIÁRIO (missão recibo-ao-cliente-2026-12-21): em Casa, Limpeza e Lavagem a Bora só
/// pode cobrar em nome do prestador se ele a AUTORIZAR (AT, processo 30780, pontos 23 a 27). O
/// servidor guarda quem autorizou, a versão do texto, a data e a hora (`prestador_autorizacoes`).
/// Com o interruptor do painel ligado, sem autorização não recebe trabalhos novos; os já aceites e os
/// pagamentos seguem normalmente.
class PrestadorAutorizacaoEstado {
  const PrestadorAutorizacaoEstado({
    required this.mostrar,
    required this.versao,
    required this.textoCompleto,
    this.exigir = false,
    this.autorizado = false,
    this.aceiteEm,
  });

  /// true = prestador aprovado que ainda não autorizou a versão atual (com ou sem o interruptor ligado).
  final bool mostrar;

  /// true = o interruptor do painel está ligado: sem autorizar, não recebe trabalhos novos.
  final bool exigir;
  final String versao;
  final String textoCompleto;
  final bool autorizado;
  final DateTime? aceiteEm;

  factory PrestadorAutorizacaoEstado.fromJson(Map<String, dynamic> j) =>
      PrestadorAutorizacaoEstado(
        mostrar: j['mostrar'] == true,
        versao: (j['versao'] ?? '').toString(),
        textoCompleto: (j['texto_completo'] ?? '').toString(),
        exigir: j['exigir'] == true,
        autorizado: j['autorizado'] == true,
        aceiteEm: j['aceite_em'] == null
            ? null
            : DateTime.tryParse(j['aceite_em'].toString())?.toLocal(),
      );
}

class PrestadorAutorizacaoService {
  PrestadorAutorizacaoService._();

  /// Estado do servidor. Sem sessão, sem rede ou servidor sem as funções (migração por aplicar) →
  /// null, e a app segue como antes (nunca prende o prestador por falha nossa).
  static Future<PrestadorAutorizacaoEstado?> estado() async {
    try {
      final sb = Supabase.instance.client;
      if (sb.auth.currentUser == null) return null;
      final res = await sb
          .rpc('prestador_autorizacao_estado')
          .timeout(const Duration(seconds: 10));
      if (res is! Map) return null;
      return PrestadorAutorizacaoEstado.fromJson(res.cast<String, dynamic>());
    } catch (e) {
      debugPrint('PrestadorAutorizacaoService.estado => $e');
      return null;
    }
  }

  static String plataforma() {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'ios',
      TargetPlatform.android => 'android',
      _ => 'outra',
    };
  }

  /// Grava a autorização da versão que a pessoa leu. Lança em erro (o ecrã mostra a mensagem).
  static Future<void> aceitar(String versao) async {
    await Supabase.instance.client.rpc('prestador_autorizacao_aceitar', params: {
      'p_versao': versao,
      'p_plataforma': plataforma(),
    }).timeout(const Duration(seconds: 10));
  }

  static String mensagemDoErro(Object e) {
    final t = e.toString();
    if (t.contains('versao_desatualizada')) {
      return 'O texto mudou entretanto. Fecha e abre a app para leres a versão nova.';
    }
    if (t.contains('sem_sessao')) return 'A tua sessão terminou. Entra outra vez na app.';
    return 'Não foi possível gravar. Verifica a internet e tenta outra vez.';
  }
}
