// Viagem do estafeta (missão viagem-varios-pedidos-2026-12-03, Bloco 2).
//
// A ordem das paragens vem SEMPRE do servidor (public.viagem_do_estafeta →
// _viagem_plano). Aqui só se pede, guarda e avisa:
// - pede a viagem quando os pedidos do estafeta mudam (aceitar, recolher,
//   entregar, cancelar) e quando ele escolhe uma paragem;
// - pede os tempos reais do Google (Edge viagem-tempos) no máximo de 2 em 2 min;
// - diz o que mudou: "Novo pedido C adicionado (paragem 4)" e
//   "O pedido B (Luís) foi cancelado. O resto continua.".
// GÉMEA: public.fila_do_estafeta / lib/services/fila_estafeta.dart (a viagem
// grava o em curso da fila; sem rede, a fila do telemóvel continua a valer).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/viagem_model.dart';

typedef ViagemRpc = Future<dynamic> Function(String funcao, Map<String, dynamic>? params);

class ViagemService {
  ViagemService._();

  /// A viagem atual (vazia sem pedidos ou sem resposta do servidor).
  static final ValueNotifier<Viagem> atual = ValueNotifier(Viagem.vazia);

  /// Avisos curtos para o estafeta (SnackBar no mapa).
  static final StreamController<String> avisos = StreamController<String>.broadcast();

  /// Só para testes: responde no lugar do Supabase.
  @visibleForTesting
  static ViagemRpc? rpcParaTeste;

  static String? _chaveLida;
  static DateTime? _lidaEm;
  static DateTime? _temposEm;
  static bool _aPedir = false;
  static final Set<String> _feitas = {};
  static Map<String, ViagemPedido> _pedidosAntes = {};

  /// Paragens já feitas nesta viagem (para "Paragem 2 de 5").
  static int get paragensFeitas => _feitas.length;

  @visibleForTesting
  static void limparParaTeste() {
    atual.value = Viagem.vazia;
    _chaveLida = null;
    _lidaEm = null;
    _temposEm = null;
    _aPedir = false;
    _feitas.clear();
    _pedidosAntes = {};
  }

  static Future<dynamic> _rpc(String fn, [Map<String, dynamic>? p]) {
    final t = rpcParaTeste;
    if (t != null) return t(fn, p);
    return Supabase.instance.client.rpc(fn, params: p).timeout(const Duration(seconds: 10));
  }

  /// Chamar a cada desenho do mapa com "id:estado" dos pedidos ativos do
  /// estafeta. Só pergunta ao servidor quando algo mudou (ou de minuto a minuto).
  /// [estadoDe] diz se um pedido que saiu da viagem foi cancelado.
  static Future<void> atualizarSeMudou(
    List<String> idsEEstados, {
    bool Function(String orderId)? foiCancelado,
  }) async {
    final chave = ([...idsEEstados]..sort()).join(',');
    final lida = _lidaEm;
    final velho = lida == null || DateTime.now().difference(lida) > const Duration(seconds: 60);
    if (chave == _chaveLida && !velho) {
      await _talvezTempos();
      return;
    }
    if (_aPedir) return;
    _chaveLida = chave;
    if (chave.isEmpty) {
      _aplicar(Viagem.vazia);
      return;
    }
    await recarregar(foiCancelado: foiCancelado);
  }

  /// Pede já a viagem ao servidor.
  static Future<void> recarregar({bool Function(String orderId)? foiCancelado}) async {
    if (_aPedir) return;
    _aPedir = true;
    try {
      final r = await _rpc('viagem_do_estafeta');
      if (r is Map && r['ok'] == true) {
        _aplicar(Viagem.fromJson(Map<String, dynamic>.from(r)), foiCancelado: foiCancelado);
      }
    } catch (e) {
      debugPrint('[Viagem] viagem_do_estafeta: $e');
    } finally {
      // 06/12/2026: marca a hora MESMO com erro. Antes, um erro do servidor
      // deixava _lidaEm vazio e cada desenho do mapa voltava a pedir (2.100
      // pedidos em 25 min, ecrã do PIN preso/preto). Com erro espera 60 s.
      _lidaEm = DateTime.now();
      _aPedir = false;
    }
    await _talvezTempos();
  }

  /// Tempos do Google (Edge viagem-tempos), no máximo de 2 em 2 min.
  static Future<void> _talvezTempos() async {
    final v = atual.value;
    if (v.semParagens || !v.paragens.any((p) => p.tempoEstimado)) return;
    final antes = _temposEm;
    if (antes != null && DateTime.now().difference(antes) < const Duration(minutes: 2)) return;
    _temposEm = DateTime.now();
    if (rpcParaTeste != null) return;
    try {
      final res = await Supabase.instance.client.functions
          .invoke('viagem-tempos')
          .timeout(const Duration(seconds: 20));
      final d = res.data;
      if (d is Map && d['ok'] == true) {
        _aplicar(Viagem.fromJson(Map<String, dynamic>.from(d)));
      }
    } catch (e) {
      debugPrint('[Viagem] viagem-tempos: $e');
    }
  }

  /// O estafeta tocou numa paragem e disse "Ir primeiro aqui". null = feito;
  /// senão, a mensagem do servidor para mostrar.
  static Future<String?> escolher(String chave) async {
    try {
      final r = await _rpc('viagem_escolher_paragem', {'p_paragem': chave});
      if (r is Map && r['ok'] == true) {
        _aplicar(Viagem.fromJson(Map<String, dynamic>.from(r)));
        return null;
      }
      if (r is Map && r['mensagem'] != null) return '${r['mensagem']}';
      return 'Não foi possível mudar a paragem. Tenta outra vez.';
    } catch (e) {
      debugPrint('[Viagem] viagem_escolher_paragem: $e');
      return 'Sem ligação. Tenta outra vez.';
    }
  }

  /// O código falhou 2 vezes: entrega sem código (com a foto já registada).
  static Future<({bool ok, String? mensagem})> entregarSemCodigo(String orderId) async {
    try {
      final r = await _rpc('estafeta_entregar_sem_codigo', {'p_order_id': orderId});
      if (r is Map && r['ok'] == true) return (ok: true, mensagem: null);
      return (
        ok: false,
        mensagem: r is Map && r['mensagem'] != null
            ? '${r['mensagem']}'
            : 'Não foi possível entregar sem código (${r is Map ? r['erro'] ?? r['error'] : r}).',
      );
    } catch (e) {
      return (ok: false, mensagem: 'Sem ligação. Tenta outra vez.');
    }
  }

  /// O talão lido parece de outro pedido da viagem? Devolve o outro pedido
  /// (letra, cliente, itens) ou null.
  static Future<Map<String, dynamic>?> talaoPareceDeOutro(
      String orderId, List<String> linhas) async {
    if (linhas.isEmpty) return null;
    try {
      final r = await _rpc('viagem_talao_comparar', {'p_order_id': orderId, 'p_linhas': linhas});
      if (r is Map && r['ok'] == true && r['parece_de_outro'] == true && r['melhor'] is Map) {
        return Map<String, dynamic>.from(r['melhor'] as Map);
      }
    } catch (e) {
      debugPrint('[Viagem] viagem_talao_comparar: $e');
    }
    return null;
  }

  static void _aplicar(Viagem v, {bool Function(String orderId)? foiCancelado}) {
    final antes = atual.value;
    if (v.semParagens) {
      _feitas.clear();
      _pedidosAntes = {};
      atual.value = v;
      return;
    }
    // Paragens que saíram = feitas (ou de um pedido cancelado).
    final agora = v.paragens.map((p) => p.chave).toSet();
    final novosIds = {for (final p in v.pedidos) p.orderId: p};
    for (final p in antes.paragens) {
      if (agora.contains(p.chave)) continue;
      final cancelada = p.pedidos.every((x) => !novosIds.containsKey(x.orderId)) &&
          p.pedidos.any((x) => foiCancelado?.call(x.orderId) ?? false);
      if (!cancelada) _feitas.add(p.chave);
    }
    if (_pedidosAntes.isNotEmpty) {
      for (final p in v.pedidos) {
        if (_pedidosAntes.containsKey(p.orderId)) continue;
        final primeira = v.paragens.where((s) => s.pedidos.any((x) => x.orderId == p.orderId)).firstOrNull;
        final n = primeira == null ? null : _feitas.length + primeira.ordem;
        avisos.add('Novo pedido ${p.letra} adicionado${n == null ? '' : ' (paragem $n)'}');
      }
      for (final p in _pedidosAntes.values) {
        if (novosIds.containsKey(p.orderId)) continue;
        if (foiCancelado?.call(p.orderId) ?? false) {
          avisos.add('O pedido ${p.letra} (${ViagemPedido.primeiroNome(p.cliente)}) foi cancelado. O resto continua.');
        }
      }
    }
    _pedidosAntes = novosIds;
    atual.value = v;
  }
}
