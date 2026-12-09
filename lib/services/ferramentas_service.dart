// lib/services/ferramentas_service.dart
//
// Ferramentas Bora (missão ferramentas-bora-2026-12-08): Professora Bora, Tradutor Bora e Em Dia.
// As duas primeiras são apps web (bora-professor / bora-tradutor .pages.dev) que só funcionam com conta
// Bora. Daqui abre-se o link com um bilhete de uso único (ferramentas_criar_bilhete, 5 min): a página
// entra sozinha na conta, sem o cliente escrever nada. O "código de 6 números" serve para entrar
// noutro aparelho (computador, outro telemóvel).
//
// Microfone: abre-se num separador do navegador DENTRO da app (Chrome Custom Tab no Android,
// SFSafariViewController no iPhone). Os dois deixam a página pedir o microfone; a WebView da app não.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

enum Ferramenta { professora, tradutor, emDia }

class FerramentasEstado {
  const FerramentasEstado({
    required this.professoraLigada,
    required this.tradutorLigado,
    required this.emDiaLigado,
    this.semSessao = false,
    this.professoraRestanteMin,
    this.tradutorRestanteMin,
  });

  final bool professoraLigada;
  final bool tradutorLigado;
  final bool emDiaLigado;
  final bool semSessao;
  final int? professoraRestanteMin;
  final int? tradutorRestanteMin;

  /// Sem rede ou sem função: as três aparecem (a página web diz se algo está desligado).
  static const porOmissao = FerramentasEstado(professoraLigada: true, tradutorLigado: true, emDiaLigado: true);

  bool get algumaLigada => professoraLigada || tradutorLigado || emDiaLigado;

  static int? _restante(Object? m) {
    if (m is! Map) return null;
    final hoje = (m['segundos_hoje'] as num?)?.toInt();
    final lim = (m['limite_segundos'] as num?)?.toInt();
    if (hoje == null || lim == null) return null;
    final r = lim - hoje;
    return r <= 0 ? 0 : (r / 60).ceil();
  }

  factory FerramentasEstado.deJson(Map<String, dynamic> j) {
    final prof = j['professora'];
    final trad = j['tradutor_premium'];
    return FerramentasEstado(
      professoraLigada: prof is Map ? prof['ligada'] != false : true,
      tradutorLigado: trad is Map ? trad['ligado'] != false : true,
      emDiaLigado: j['emdia_ligado'] != false,
      semSessao: j['sem_sessao'] == true,
      professoraRestanteMin: _restante(prof),
      tradutorRestanteMin: _restante(trad),
    );
  }
}

class FerramentasService {
  FerramentasService({SupabaseClient? cliente, this.abrirUrl}) : _cliente = cliente;

  final SupabaseClient? _cliente;
  SupabaseClient get _sb => _cliente ?? Supabase.instance.client;

  /// Para testes: substitui o url_launcher.
  final Future<bool> Function(Uri uri, LaunchMode modo)? abrirUrl;

  static const urlProfessora = 'https://bora-professor.pages.dev/';
  static const urlTradutor = 'https://bora-tradutor.pages.dev/';
  static const urlEmDia = 'https://emdia.boraguarda.com/baixar';

  bool get temSessao => _sb.auth.currentSession != null;

  Future<FerramentasEstado> estado() async {
    try {
      final r = await _sb.rpc('ferramentas_meu_uso');
      if (r is Map) return FerramentasEstado.deJson(Map<String, dynamic>.from(r));
    } catch (e) {
      debugPrint('[Ferramentas] estado falhou ($e)');
    }
    return FerramentasEstado.porOmissao;
  }

  /// Bilhete de uso único (tipo 'link', 32 hex, 5 min) ou código para outro aparelho ('codigo', 6 números, 10 min).
  Future<String?> criarBilhete(String tipo) async {
    if (!temSessao) return null;
    try {
      final r = await _sb.rpc('ferramentas_criar_bilhete', params: {'p_tipo': tipo});
      if (r is Map && r['ok'] == true) return r['bilhete']?.toString();
    } catch (e) {
      debugPrint('[Ferramentas] bilhete falhou ($e)');
    }
    return null;
  }

  /// Endereço a abrir: com sessão leva o bilhete (?b=…) e a página entra sozinha.
  Future<Uri> enderecoDe(Ferramenta f) async {
    if (f == Ferramenta.emDia) return Uri.parse(urlEmDia);
    final base = f == Ferramenta.professora ? urlProfessora : urlTradutor;
    final b = await criarBilhete('link');
    return Uri.parse(b == null ? base : '$base?b=$b');
  }

  static LaunchMode modoPara(Ferramenta f) {
    if (kIsWeb) return LaunchMode.platformDefault;
    // Em Dia é outra app: vai para o navegador/loja de fora.
    if (f == Ferramenta.emDia) return LaunchMode.externalApplication;
    return LaunchMode.inAppBrowserView;
  }

  Future<bool> abrir(Ferramenta f) async {
    final uri = await enderecoDe(f);
    final modo = modoPara(f);
    final abre = abrirUrl ?? (Uri u, LaunchMode m) => launchUrl(u, mode: m, webOnlyWindowName: '_blank');
    try {
      if (await abre(uri, modo)) return true;
      // sem separador dentro da app (navegador sem Custom Tabs): navegador de fora
      return await abre(uri, LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('[Ferramentas] abrir falhou ($e)');
      return false;
    }
  }
}
