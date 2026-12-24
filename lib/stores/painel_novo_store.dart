// Missão vigias-painel-2026-12-23 (blocos 3 e 4) — fonte de dados do painel de empresa grande.
// Enquanto as funções novas não existem no servidor, cai em modo de reserva (admin_dashboard_metrics_v2), nunca em erro.

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/painel_novo_model.dart';
import '../screens/admin/_admin_rpc_errors.dart' show funcaoAindaNaoInstalada;

abstract class PainelNovoFonte {
  Future<Object?> hoje();
  Future<Object?> metricsV2();
  Future<Object?> casos(String? area, String estado);
  Future<Object?> casoAcao(int id, String acao, String? motivo);
  Future<Object?> fichaEstafeta(String userId);
  Future<Object?> fichaLoja(String restaurantId);
  Future<Object?> roboPerguntar(String agente, String pergunta);
  Future<Object?> roboQuota();
  Future<String> roboIa(String agente, String contexto, String pergunta);
}

class PainelNovoFonteSupabase implements PainelNovoFonte {
  SupabaseClient get _c => Supabase.instance.client;

  @override
  Future<Object?> hoje() => _c.rpc('admin_painel_hoje');
  @override
  Future<Object?> metricsV2() => _c.rpc('admin_dashboard_metrics_v2');
  @override
  Future<Object?> casos(String? area, String estado) => _c.rpc('admin_casos_listar', params: {'p_area': area, 'p_estado': estado, 'p_limite': 200});
  @override
  Future<Object?> casoAcao(int id, String acao, String? motivo) => _c.rpc('admin_caso_acao', params: {'p_id': id, 'p_acao': acao, 'p_motivo': motivo});
  @override
  Future<Object?> fichaEstafeta(String userId) => _c.rpc('admin_ficha_estafeta', params: {'p_user_id': userId});
  @override
  Future<Object?> fichaLoja(String restaurantId) => _c.rpc('admin_ficha_loja', params: {'p_restaurant_id': restaurantId});
  @override
  Future<Object?> roboPerguntar(String agente, String pergunta) => _c.rpc('admin_robo_perguntar', params: {'p_agente': agente, 'p_pergunta': pergunta});
  @override
  Future<Object?> roboQuota() => _c.rpc('admin_robo_conversa_quota');

  /// O Assistente IA do admin que já existe (Edge admin-ai-assistant), com o registo do robô à frente da pergunta.
  @override
  Future<String> roboIa(String agente, String contexto, String pergunta) async {
    final res = await _c.functions.invoke('admin-ai-assistant', body: {
      'session_id': null,
      'messages': [
        {'role': 'user', 'content': 'Responde como o robô "$agente" do painel da Bora, só com base neste registo (se não souber, diz que não sabe):\n$contexto\n\nPergunta: $pergunta'},
      ],
    });
    final data = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : const <String, dynamic>{};
    try {
      await _c.from('admin_audit_log').insert({'action': 'robo_conversa_ia', 'entity_type': 'robo', 'entity_id_text': agente, 'details': {'pergunta': pergunta}});
    } catch (_) {/* a quota é um enfeite: a resposta vale na mesma */}
    return (data['reply']?.toString() ?? '').trim().isEmpty ? 'O assistente não respondeu.' : data['reply'].toString().trim();
  }
}

class PainelNovoStore extends ChangeNotifier {
  PainelNovoStore({PainelNovoFonte? fonte}) : fonte = fonte ?? PainelNovoFonteSupabase();

  final PainelNovoFonte fonte;
  PainelHoje? hoje;
  CasosResposta? casos;
  bool carregando = false;
  Object? erro;
  String? areaCasos;
  String estadoCasos = 'abertos';
  bool _fechado = false;

  /// A primeira leitura do dia pode passar do tempo do servidor (57014) e a segunda já vem da memória: tenta mais uma vez.
  Future<Object?> _hojeComNovaTentativa() async {
    try {
      return await fonte.hoje();
    } on PostgrestException catch (e) {
      if (e.code != '57014') rethrow;
      return fonte.hoje();
    }
  }

  Future<void> carregarHoje() async {
    carregando = true;
    erro = null;
    _avisar();
    try {
      try {
        hoje = PainelHoje.deJson(await _hojeComNovaTentativa());
      } catch (e) {
        if (!funcaoAindaNaoInstalada(e)) rethrow;
        hoje = PainelHoje.deMetricsV2(await fonte.metricsV2());
      }
    } catch (e) {
      erro = e;
    } finally {
      carregando = false;
      _avisar();
    }
  }

  Future<void> carregarCasos({String? area, String? estado, bool manterArea = false}) async {
    if (!manterArea) areaCasos = area;
    if (estado != null) estadoCasos = estado;
    carregando = true;
    erro = null;
    _avisar();
    try {
      casos = CasosResposta.deJson(await fonte.casos(areaCasos, estadoCasos));
    } catch (e) {
      if (funcaoAindaNaoInstalada(e)) {
        casos = const CasosResposta(casos: [], totais: {}, porArea: {});
        erro = null;
      } else {
        erro = e;
      }
    } finally {
      carregando = false;
      _avisar();
    }
  }

  Future<Map<String, dynamic>> acaoCaso(int id, String acao, {String? motivo}) async {
    final r = mapaDe(await fonte.casoAcao(id, acao, motivo));
    await carregarCasos(manterArea: true);
    return r;
  }

  Future<RespostaRobo> perguntarAoRobo(String agente, String pergunta, {String contexto = ''}) async {
    RespostaRobo r;
    try {
      r = RespostaRobo.deJson(await fonte.roboPerguntar(agente, pergunta));
    } catch (e) {
      if (!funcaoAindaNaoInstalada(e)) rethrow;
      r = const RespostaRobo(texto: 'A função do robô ainda não está no servidor.', sabe: false);
    }
    if (r.sabe) return r;
    // Não sabe pelo registo: pergunta à IA, só dentro do limite do dia.
    bool pode = false;
    try {
      pode = mapaDe(await fonte.roboQuota())['pode_ia'] == true;
    } catch (_) {
      pode = false;
    }
    if (!pode) return RespostaRobo(texto: '${r.texto}\n(Hoje já não dá para perguntar à IA: limite diário atingido ou função por instalar.)', sabe: false);
    try {
      final texto = await fonte.roboIa(agente, contexto, pergunta);
      return RespostaRobo(texto: texto, sabe: true, pelaIa: true);
    } catch (e) {
      return RespostaRobo(texto: '${r.texto}\n(A IA não respondeu: $e)', sabe: false);
    }
  }

  void _avisar() {
    if (!_fechado) notifyListeners();
  }

  @override
  void dispose() {
    _fechado = true;
    super.dispose();
  }
}
