import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/tr.dart';
import 'fatura_nif_service.dart' show ChamadaRpc;
import 'interruptores_app.dart';

/// Moeda da Guarda (nota-90 B36, 06/12/2026) — os tokens do Bora também ao
/// balcão das lojas parceiras que aderirem.
///
/// Cliente: pede um código que muda (vai no QR) e diz quanto quer descontar.
/// Loja: lê o código, escreve o valor da compra e o servidor faz as contas.
/// Todas as contas de dinheiro estão no servidor (PROPOSTA B36); a app só
/// mostra. O interruptor `feature_moeda_guarda` nasce DESLIGADO.
class MoedaGuardaService {
  MoedaGuardaService({ChamadaRpc? rpc, Future<bool> Function()? ligado})
      : _rpc = rpc ?? _rpcSupabase,
        _ligado = ligado ??
            (() => InterruptoresApp.instance.ligado(InterruptoresApp.moedaGuarda));

  final ChamadaRpc _rpc;
  final Future<bool> Function() _ligado;

  static Future<dynamic> _rpcSupabase(
          String funcao, Map<String, dynamic> parametros) =>
      Supabase.instance.client.rpc(funcao, params: parametros);

  /// A função está ligada no painel? Nunca lança.
  Future<bool> ligada() async {
    try {
      return await _ligado();
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> _chamar(
      String funcao, Map<String, dynamic> parametros) async {
    try {
      final r = await _rpc(funcao, parametros);
      if (r is Map) return Map<String, dynamic>.from(r);
      return const {'ok': false, 'motivo': 'rede'};
    } catch (e) {
      debugPrint('[MoedaGuarda] $funcao: $e');
      return const {'ok': false, 'motivo': 'rede'};
    }
  }

  // ── Cliente ───────────────────────────────────────────────────────────────
  Future<Map<String, dynamic>> meuCodigo({int descontoCents = 0}) =>
      _chamar('moeda_meu_codigo', {'p_desconto_cents': descontoCents});

  Future<Map<String, dynamic>> estadoDoCodigo(String codigoId) =>
      _chamar('moeda_codigo_estado', {'p_codigo_id': codigoId});

  // ── Loja ──────────────────────────────────────────────────────────────────
  Future<Map<String, dynamic>> estadoDaLoja(String restaurantId) =>
      _chamar('moeda_parceiro_estado', {'p_restaurant_id': restaurantId});

  Future<Map<String, dynamic>> aderir(String restaurantId, bool aderir) =>
      _chamar('moeda_parceiro_aderir',
          {'p_restaurant_id': restaurantId, 'p_aderir': aderir});

  Future<Map<String, dynamic>> registarCompra({
    required String restaurantId,
    required String codigo,
    required int valorCents,
    bool usarDesconto = true,
  }) =>
      _chamar('moeda_parceiro_registar', {
        'p_restaurant_id': restaurantId,
        'p_codigo': codigo,
        'p_valor_compra_cents': valorCents,
        'p_usar_desconto': usarDesconto,
      });

  // ── Ajudas puras (testadas) ───────────────────────────────────────────────

  /// "12,50" / "12.5" / "12" → 1250 cêntimos. Null se não for um valor válido.
  static int? centsDoTexto(String texto) {
    final t = texto.trim().replaceAll('€', '').replaceAll(' ', '').replaceAll(',', '.');
    if (t.isEmpty) return null;
    if (!RegExp(r'^\d{1,4}(\.\d{1,2})?$').hasMatch(t)) return null;
    final v = (double.parse(t) * 100).round();
    return v > 0 ? v : null;
  }

  /// O código como a loja o escreve: só letras e números, em maiúsculas.
  static String limparCodigo(String texto) =>
      texto.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  /// "ABCD EFGH" — mais fácil de ler em voz alta ao balcão.
  static String codigoParaMostrar(String codigo) => codigo.length == 8
      ? '${codigo.substring(0, 4)} ${codigo.substring(4)}'
      : codigo;

  /// A frase (PT-PT) para cada recusa do servidor.
  static String mensagem(String? motivo) {
    switch (motivo) {
      case 'desligado':
        return 'A Moeda da Guarda ainda não está disponível.'.tr;
      case 'sem_sessao':
        return 'Entra na tua conta para usar os tokens ao balcão.'.tr;
      case 'sem_permissao':
        return 'Esta conta não tem permissão para isto nesta loja.'.tr;
      case 'so_lojas_parceiras':
        return 'Só as lojas parceiras do Bora podem aderir.'.tr;
      case 'bloqueada_admin':
        return 'A Moeda da Guarda está suspensa nesta loja. Fala com o Bora.'.tr;
      case 'loja_nao_aderiu':
        return 'Esta loja ainda não aderiu à Moeda da Guarda.'.tr;
      case 'codigo_invalido':
        return 'Código errado. Confirma as 8 letras com o cliente.'.tr;
      case 'codigo_ja_usado':
        return 'Este código já foi usado. Pede ao cliente para mostrar o novo.'.tr;
      case 'codigo_expirado':
        return 'O código mudou. Pede ao cliente para mostrar o novo.'.tr;
      case 'conta_da_propria_loja':
        return 'Não dá para registar compras na conta de quem trabalha nesta loja.'.tr;
      case 'valor_invalido':
        return 'Valor da compra inválido.'.tr;
      case 'limite_compras_dia':
        return 'Este cliente já chegou ao limite de compras de hoje nesta loja.'.tr;
      case 'demasiados_codigos_errados':
        return 'Demasiados códigos errados. Tenta de novo daqui a uma hora.'.tr;
      case 'saldo_mudou':
        return 'O saldo do cliente mudou. Pede-lhe um código novo.'.tr;
      default:
        return 'Não foi possível. Tenta de novo.'.tr;
    }
  }
}
