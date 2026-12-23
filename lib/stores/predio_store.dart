// Missão predio-bora-2026-12-23 (bloco 3) — Store do ecrã /admin/predio.
//
// Verdade: RPC `admin_predio_estado()` e `admin_predio_caminho(id)` (migração b2). Enquanto não estiverem no servidor,
// cai no modo de reserva: lê agentes_estado, agentes_corridas (7 dias), despacho (30 dias) e maquinas pelas RLS de admin
// e calcula o mesmo no painel (PredioBora.deReserva). Nada rebenta: o ecrã diz que está em modo de reserva.
// Botões: ligar/desligar pela RPC que já existe (admin_ligar_agente, com motivo), dar tarefa = linha no despacho,
// trocar substituto e mandar para estágio = update em agentes_estado (RLS agentes_estado_admin). Nada de dinheiro.

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/predio_bora_model.dart';
import '../screens/admin/_admin_rpc_errors.dart' show funcaoAindaNaoInstalada;

abstract class PredioFonte {
  Future<Object?> estado();
  Future<Object?> caminho(int despachoId);
  Future<List<Map<String, dynamic>>> agentes();
  Future<List<Map<String, dynamic>>> corridas7d();
  Future<List<Map<String, dynamic>>> despachos30d();
  Future<List<Map<String, dynamic>>> maquinas();
  Future<List<Map<String, dynamic>>> despachoComCorridas(int despachoId);
  Future<void> ligar(String agente, bool ligado, String motivo);
  Future<int> darTarefa(String agente, String titulo, String tarefa);
  Future<void> gravarAgente(String agente, Map<String, dynamic> campos);
}

/// Origem das tarefas criadas no painel (a mesma do botão "Correr agora" da Caixa de guardados: o gatilho
/// despacho_origem_guarda só reserva 'claude-ai' e 'danilo-telegram').
const String kPredioOrigemDespacho = 'evento';

class PredioFonteSupabase implements PredioFonte {
  SupabaseClient get _c => Supabase.instance.client;

  @override
  Future<Object?> estado() => _c.rpc('admin_predio_estado');

  @override
  Future<Object?> caminho(int despachoId) => _c.rpc('admin_predio_caminho', params: {'p_despacho': despachoId});

  @override
  Future<List<Map<String, dynamic>>> agentes() async {
    const base = 'agente, ligado, horario_ligado, teto_dia_eur, departamento, papel, computador, ultima_corrida, arquivado, substituto';
    try {
      final r = await _c.from('agentes_estado').select('$base, andar, chefe, nome_visivel, fonte_sinal, sinal_chave, fase');
      return List<Map<String, dynamic>>.from(r);
    } on PostgrestException catch (e) {
      if (!e.message.contains('42703') && !e.message.toLowerCase().contains('does not exist')) rethrow;
      final r = await _c.from('agentes_estado').select(base);
      return List<Map<String, dynamic>>.from(r);
    }
  }

  @override
  Future<List<Map<String, dynamic>>> corridas7d() async {
    final desde = DateTime.now().toUtc().subtract(const Duration(days: 7)).toIso8601String();
    final r = await _c.from('agentes_corridas').select('agente, ok, quando, custo_eur').gte('quando', desde).limit(3000);
    return List<Map<String, dynamic>>.from(r);
  }

  @override
  Future<List<Map<String, dynamic>>> despachos30d() async {
    final desde = DateTime.now().toUtc().subtract(const Duration(days: 30)).toIso8601String();
    final r = await _c
        .from('despacho')
        .select('id, para, origem, titulo, estado, resultado, prova, iniciada_em, terminada_em, created_at, auditada, auditada_em, auditoria_nota')
        .gte('created_at', desde)
        .order('created_at', ascending: false)
        .limit(2000);
    return List<Map<String, dynamic>>.from(r);
  }

  @override
  Future<List<Map<String, dynamic>>> maquinas() async {
    final r = await _c.from('maquinas').select('nome, ultima_vez, nota');
    return List<Map<String, dynamic>>.from(r);
  }

  @override
  Future<List<Map<String, dynamic>>> despachoComCorridas(int despachoId) async {
    final d = await _c.from('despacho').select().eq('id', despachoId).maybeSingle();
    final c = await _c.from('agentes_corridas').select('id, agente, origem, quando, ok, ms, modelo, custo_eur, pedido, resultado, erro').eq('despacho_id', despachoId).order('quando');
    return [if (d != null) Map<String, dynamic>.from(d), ...List<Map<String, dynamic>>.from(c)];
  }

  @override
  Future<void> ligar(String agente, bool ligado, String motivo) =>
      _c.rpc('admin_ligar_agente', params: {'p_agente': agente, 'p_ligado': ligado, 'p_motivo': motivo});

  @override
  Future<int> darTarefa(String agente, String titulo, String tarefa) async {
    final r = await _c.from('despacho').insert({
      'origem': kPredioOrigemDespacho,
      'para': agente,
      'tipo': 'tarefa',
      'titulo': '[painel prédio] $titulo',
      'tarefa': tarefa,
      'prioridade': 50,
    }).select('id').single();
    return int.tryParse('${r['id']}') ?? 0;
  }

  @override
  Future<void> gravarAgente(String agente, Map<String, dynamic> campos) async {
    await _c.from('agentes_estado').update({...campos, 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('agente', agente);
  }
}

class PredioStore extends ChangeNotifier {
  PredioStore({PredioFonte? fonte, DateTime Function()? agora}) : _fonte = fonte ?? PredioFonteSupabase(), _agora = agora ?? DateTime.now;

  final PredioFonte _fonte;
  final DateTime Function() _agora;

  PredioBora? predio;
  bool carregando = false;
  String? erro;
  bool _fechado = false;

  Future<void> carregar() async {
    carregando = true;
    erro = null;
    notifyListeners();
    try {
      try {
        predio = PredioBora.deJson(await _fonte.estado());
      } catch (e) {
        if (!funcaoAindaNaoInstalada(e)) rethrow;
        predio = await _reserva();
      }
    } catch (e) {
      erro = e.toString();
    } finally {
      carregando = false;
      if (!_fechado) notifyListeners();
    }
  }

  Future<PredioBora> _reserva() async {
    final r = await Future.wait([_fonte.agentes(), _fonte.corridas7d(), _fonte.despachos30d(), _fonte.maquinas()]);
    return PredioBora.deReserva(agentes: r[0], corridas: r[1], despachos: r[2], maquinas: r[3], agora: _agora().toUtc());
  }

  /// Caminho de um trabalho (RPC; em reserva, despacho + corridas por despacho_id).
  Future<CaminhoTrabalho> caminho(int despachoId) async {
    try {
      return CaminhoTrabalho.deJson(await _fonte.caminho(despachoId));
    } catch (e) {
      if (!funcaoAindaNaoInstalada(e)) rethrow;
      final linhas = await _fonte.despachoComCorridas(despachoId);
      if (linhas.isEmpty) throw StateError('tarefa $despachoId não existe');
      final d = linhas.first;
      var n = 0;
      return CaminhoTrabalho(
        despacho: {
          'id': d['id'], 'origem': d['origem'], 'para': d['para'], 'titulo': d['titulo'], 'estado': d['estado'], 'criada': d['created_at'],
          'inicio': d['iniciada_em'], 'fim': d['terminada_em'], 'resultado': d['resultado'], 'prova': d['prova'],
          'precisa_auditoria': d['precisa_auditoria'], 'auditada': d['auditada'], 'auditoria_nota': d['auditoria_nota'],
        },
        passos: [for (final c in linhas.skip(1)) {...c, 'n': ++n, 'aberta': c['ok'] == null}],
      );
    }
  }

  Future<void> ligar(LugarPredio l, bool ligado, String motivo) async {
    await _fonte.ligar(l.agente, ligado, motivo);
    await carregar();
  }

  Future<int> darTarefa(LugarPredio l, String titulo, String tarefa) async {
    final id = await _fonte.darTarefa(l.agente, titulo, tarefa);
    await carregar();
    return id;
  }

  Future<void> trocarSubstituto(LugarPredio l, String substituto) async {
    await _fonte.gravarAgente(l.agente, {'substituto': substituto.trim().isEmpty ? null : substituto.trim()});
    await carregar();
  }

  Future<void> mudarFase(LugarPredio l, String fase) async {
    await _fonte.gravarAgente(l.agente, {'fase': fase});
    await carregar();
  }

  @override
  void dispose() {
    _fechado = true;
    super.dispose();
  }
}
