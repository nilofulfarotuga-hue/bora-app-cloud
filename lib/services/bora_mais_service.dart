import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/tr.dart';
import '../models/bora_mais.dart';
import 'interruptores_app.dart';

/// Chama uma RPC; nos testes entra uma função falsa.
typedef ChamarRpcBoraMais = Future<Object?> Function(
    String funcao, Map<String, dynamic> params);

/// Chama a Edge Function `bora-mais`; nos testes entra uma função falsa.
/// Em recusa lança [BoraMaisErro] com o motivo do servidor.
typedef ChamarEdgeBoraMais = Future<Map<String, dynamic>> Function(
    Map<String, dynamic> corpo);

/// O servidor (ou a rede) disse "não".
class BoraMaisErro implements Exception {
  const BoraMaisErro(this.codigo);

  /// `desligado`, `ja_assinante`, `plano_invalido`, `sem_assinatura`,
  /// `pagamento_em_falta`, `por_conferir`, `rede`…
  final String codigo;

  /// A frase para o cliente (PT-PT).
  String get mensagem {
    switch (codigo) {
      case 'desligado':
        return 'O Bora+ ainda não está disponível.'.tr;
      case 'ja_assinante':
        return 'Já tens o Bora+ ativo.'.tr;
      case 'sem_assinatura':
        return 'Não encontrámos uma assinatura para cancelar.'.tr;
      case 'pagamento_em_falta':
        return 'O último pagamento do Bora+ falhou. Cancela-o no Perfil antes de assinar outra vez.'.tr;
      case 'por_conferir':
        return 'Ainda estamos a confirmar o teu pagamento. Tenta daqui a um minuto.'.tr;
      default:
        return 'Não foi possível falar com o Bora. Tenta outra vez.'.tr;
    }
  }

  @override
  String toString() => 'BoraMaisErro($codigo)';
}

Future<Object?> _rpcSupabase(String funcao, Map<String, dynamic> params) =>
    Supabase.instance.client.rpc(funcao, params: params);

Future<Map<String, dynamic>> _edgeSupabase(Map<String, dynamic> corpo) async {
  try {
    final r = await Supabase.instance.client.functions
        .invoke('bora-mais', body: corpo);
    final d = r.data;
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  } on FunctionException catch (e) {
    final d = e.details;
    if (d is Map && d['error'] != null) {
      throw BoraMaisErro(d['error'].toString());
    }
    throw const BoraMaisErro('rede');
  }
}

/// BORA+ (nota-90 · B32, 06/12/2026) — o lado da app.
///
/// ⚠️ Mexe em dinheiro, mas a app NÃO decide nada: o preço, o mínimo, o mês
/// grátis e a entrega grátis em cada pedido são do servidor.
/// * estado    → função `bora_mais_estado`;
/// * assinar   → Edge `bora-mais` {acao: assinar} devolve o endereço do
///               pagamento seguro da Stripe (cartão);
/// * confirmar → Edge `bora-mais` {acao: confirmar} lê o estado na Stripe;
/// * cancelar  → Edge `bora-mais` {acao: cancelar}: fica até ao fim do
///               período já pago.
/// O interruptor `feature_bora_mais` nasce DESLIGADO.
class BoraMaisService {
  BoraMaisService({
    ChamarRpcBoraMais? rpc,
    ChamarEdgeBoraMais? edge,
    Future<bool> Function()? lerInterruptor,
    this.limite = const Duration(seconds: 20),
  })  : _rpc = rpc ?? _rpcSupabase,
        _edge = edge ?? _edgeSupabase,
        _lerInterruptor = lerInterruptor ??
            (() => InterruptoresApp.instance.ligado(InterruptoresApp.boraMais));

  static final BoraMaisService instance = BoraMaisService();

  final ChamarRpcBoraMais _rpc;
  final ChamarEdgeBoraMais _edge;
  final Future<bool> Function() _lerInterruptor;
  final Duration limite;

  /// O interruptor está ligado? Nunca lança; sem resposta vale desligado.
  Future<bool> ligado() async {
    try {
      return await _lerInterruptor();
    } catch (e) {
      debugPrint('[BoraMais] interruptor não lido: $e');
      return false;
    }
  }

  Future<BoraMaisEstado> estado() async {
    try {
      return BoraMaisEstado.fromMap(
          await _rpc('bora_mais_estado', const {}).timeout(limite));
    } catch (e) {
      debugPrint('[BoraMais] estado: $e');
      throw const BoraMaisErro('rede');
    }
  }

  Future<Map<String, dynamic>> _chamar(Map<String, dynamic> corpo) async {
    try {
      return await _edge(corpo).timeout(limite);
    } on BoraMaisErro {
      rethrow;
    } catch (e) {
      debugPrint('[BoraMais] ${corpo['acao']}: $e');
      throw const BoraMaisErro('rede');
    }
  }

  /// Devolve o endereço do pagamento seguro (Stripe) para abrir no navegador.
  Future<Uri> assinar(String plano) async {
    final r = await _chamar(
        {'acao': 'assinar', 'plano': plano, 'stripe_contas_v2': true});
    final url = Uri.tryParse(r['url']?.toString() ?? '');
    if (url == null || !url.hasScheme) throw const BoraMaisErro('rede');
    return url;
  }

  /// Depois de voltar do pagamento: o servidor lê a Stripe e grava.
  Future<void> confirmar({String? sessionId}) async {
    await _chamar({
      'acao': 'confirmar',
      if (sessionId != null && sessionId.isNotEmpty) 'session_id': sessionId,
    });
  }

  /// Cancela no fim do período pago. Devolve até quando continua ativo.
  Future<DateTime?> cancelar() async {
    final r = await _chamar({'acao': 'cancelar'});
    return DateTime.tryParse(r['fim_periodo']?.toString() ?? '');
  }
}
