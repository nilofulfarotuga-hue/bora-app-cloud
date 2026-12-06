// Mover o talão para o pedido certo (missão mover-talao-2026-12-04).
//
// No Fuku Sushi (03/12) o estafeta gravou o talão do sashimi no pedido do
// nigiri. Como a Glovo: na viagem com 2+ compras, o botão "Este talão é do
// outro pedido" passa o talão para o pedido certo. Quem decide e faz as contas
// é SEMPRE o servidor (public.estafeta_mover_talao → finalizar_talao_nao_parceiro,
// a função de sempre); a app só mostra a lista e pede.
// Depois, o pedido de onde saiu o talão fica sem talão: a entrega trava até o
// estafeta tirar a foto do talão certo ("Falta o talão do A").
// GÉMEA no painel: AdminViagensEstafetasScreen (admin_mover_talao).

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/order_model.dart';
import '../models/viagem_model.dart';

typedef TalaoMoverRpc = Future<dynamic> Function(String funcao, Map<String, dynamic>? params);

/// Um pedido para onde o talão pode ir.
class TalaoDestino {
  const TalaoDestino({
    required this.orderId,
    required this.letra,
    required this.cor,
    required this.cliente,
    required this.pode,
    this.loja,
    this.itensResumo,
    this.pontos,
    this.mensagem,
  });

  final String orderId;
  final String letra;
  final Color cor;
  final String cliente;
  final bool pode;
  final String? loja;
  final String? itensResumo;

  /// Semelhança do talão lido com os itens deste pedido (0 a 1), se houve leitura.
  final double? pontos;

  /// Porque não pode (texto do servidor, PT-PT).
  final String? mensagem;

  String get rotulo => '$letra — ${ViagemPedido.primeiroNome(cliente)}';

  factory TalaoDestino.fromJson(Map<String, dynamic> j) => TalaoDestino(
        orderId: '${j['order_id']}',
        letra: (j['letra'] as String?)?.trim().isNotEmpty == true ? j['letra'] as String : '?',
        cor: corDaLetra(j['cor'] as String?),
        cliente: (j['cliente'] as String?) ?? 'Cliente',
        pode: j['pode'] == true,
        loja: j['loja'] as String?,
        itensResumo: j['itens_resumo'] as String?,
        pontos: (j['pontos'] as num?)?.toDouble(),
        mensagem: j['mensagem'] as String?,
      );
}

/// Resposta de estafeta_talao_destinos.
class TalaoDestinos {
  const TalaoDestinos({
    required this.ok,
    this.erro,
    this.talaoCents,
    this.temTalao = false,
    this.pareceDe,
    this.destinos = const [],
  });

  final bool ok;
  final String? erro;
  final int? talaoCents;
  final bool temTalao;

  /// O robô leu o talão e acha que é deste pedido (alerta por resolver).
  final String? pareceDe;
  final List<TalaoDestino> destinos;

  factory TalaoDestinos.fromJson(Map<String, dynamic> j) {
    final origem = (j['origem'] as Map?) ?? const {};
    final alerta = j['alerta'] as Map?;
    return TalaoDestinos(
      ok: j['ok'] == true,
      erro: j['erro'] as String?,
      talaoCents: (origem['talao_cents'] as num?)?.toInt(),
      temTalao: origem['tem_talao'] == true,
      pareceDe: alerta?['parece_de'] as String?,
      destinos: ((j['destinos'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => TalaoDestino.fromJson(Map<String, dynamic>.from(m)))
          .toList(),
    );
  }
}

class TalaoMoverService {
  TalaoMoverService._();

  /// Só para testes: responde no lugar do Supabase.
  @visibleForTesting
  static TalaoMoverRpc? rpcParaTeste;

  static Future<dynamic> _rpc(String fn, Map<String, dynamic> p) {
    final t = rpcParaTeste;
    if (t != null) return t(fn, p);
    return Supabase.instance.client.rpc(fn, params: p).timeout(const Duration(seconds: 20));
  }

  /// Pedidos da viagem cujo talão pode estar trocado: compras já fechadas,
  /// numa viagem com 2 ou mais compras (o caso do Fuku: dois pedidos da mesma
  /// loja). Vazio = não se mostra o botão.
  static List<ViagemPedido> origensPossiveis(Viagem v) {
    final compras = v.pedidos.where((p) => p.compra).toList();
    if (compras.length < 2) return const [];
    return compras.where((p) => p.compraFeita).toList();
  }

  /// O talão deste pedido saiu para outro: a compra está fechada mas falta o
  /// valor pago na loja. A entrega trava até tirar a foto do talão certo.
  static bool faltaTalao(OrderModel o) =>
      !o.isPartnerStore &&
      (o.serviceType == OrderServiceType.storeShopping ||
          o.serviceType == OrderServiceType.restaurant) &&
      (o.status == OrderStatus.driverAccepted ||
          o.status == OrderStatus.pickedUp ||
          o.status == OrderStatus.onTheWay) &&
      o.isPurchaseFinalized &&
      o.finalPurchaseValue == null;

  static Future<TalaoDestinos> destinos(String origem) async {
    try {
      final r = await _rpc('estafeta_talao_destinos', {'p_origem': origem});
      if (r is Map) return TalaoDestinos.fromJson(Map<String, dynamic>.from(r));
    } catch (e) {
      debugPrint('[TalaoMover] estafeta_talao_destinos: $e');
      return const TalaoDestinos(ok: false, erro: 'SEM_LIGACAO');
    }
    return const TalaoDestinos(ok: false, erro: 'RESPOSTA_INVALIDA');
  }

  /// Passa o talão de [origem] para [destino]. ok=false traz a mensagem para mostrar.
  static Future<({bool ok, String? mensagem, int? valorCents})> mover(
      String origem, String destino) async {
    try {
      final r = await _rpc('estafeta_mover_talao', {'p_origem': origem, 'p_destino': destino});
      if (r is Map && r['ok'] == true) {
        return (ok: true, mensagem: null, valorCents: (r['valor_talao_cents'] as num?)?.toInt());
      }
      final erro = r is Map ? '${r['erro'] ?? ''}' : '';
      final msg = r is Map ? r['mensagem'] as String? : null;
      return (ok: false, mensagem: mensagemDoErro(erro, msg), valorCents: null);
    } catch (e) {
      debugPrint('[TalaoMover] estafeta_mover_talao: $e');
      return (ok: false, mensagem: 'Sem ligação. Tenta outra vez.', valorCents: null);
    }
  }

  /// Texto PT-PT para o estafeta. Preferir a mensagem do servidor quando vem.
  static String mensagemDoErro(String codigo, [String? doServidor]) {
    if (doServidor != null && doServidor.trim().isNotEmpty) {
      return doServidor.trim();
    }
    return switch (codigo) {
      'AUTH_REQUIRED' => 'Sessão expirada. Entra outra vez.',
      'PEDIDO_FECHADO' => 'Um dos pedidos já foi entregue ou cancelado. Já não se move o talão.',
      'DESTINO_JA_TEM_TALAO' => 'Esse pedido já tem o seu talão. Fala com o suporte.',
      'DINHEIRO_FECHADO' => 'As contas de um dos pedidos já estão fechadas. Fala com o suporte.',
      'NAO_E_TEU' => 'Este pedido não é teu.',
      _ => 'Não foi possível passar o talão. Tenta outra vez ou fala com o suporte.',
    };
  }

  static String euros(int cents) =>
      '${(cents / 100).toStringAsFixed(2).replaceAll('.', ',')} €';
}
