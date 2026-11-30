/// As taxas de cancelamento que o SERVIDOR cobra, para o ecrã dizer a verdade
/// antes de o cliente confirmar.
///
/// 30/11/2026 (missão cancelar-escolha-reserva): o rastreio mostrava "Taxa de
/// cancelamento: €1,00" fixo no código para um pedido ainda sem estafeta,
/// quando o servidor já não cobra nada nessa fase
/// (`cancel_fee_before_dispatch_cents = 0`). Um cliente com um pedido marcado
/// via "€1,00", não cancelava na app e ia ao suporte. Agora o rastreio lê os
/// mesmos três valores que o ecrã de detalhe já lia.
///
/// Aqui não se decide preço nenhum: só se lê e se mostra.
library;

import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/tr.dart';
import '../models/order_model.dart';

class TaxasCancelamento {
  const TaxasCancelamento({
    this.antesDoEstafetaEur = 0,
    this.depoisDeAceitarEur = 2.50,
    this.depoisDeRecolherRacio = 1,
  });

  /// Pedido ainda sem estafeta (criado, a preparar, a chamar estafeta).
  final double antesDoEstafetaEur;

  /// Um estafeta já aceitou.
  final double depoisDeAceitarEur;

  /// O estafeta já recolheu: parte do total que fica retida (1 = tudo).
  final double depoisDeRecolherRacio;

  /// O que vale quando não se consegue ler o servidor: os valores em vigor a
  /// 30/11/2026 (os mesmos que o ecrã de detalhe usa por defeito).
  static const padrao = TaxasCancelamento();

  /// Lê os três valores de `platform_settings`. Sem rede ou com demora, devolve
  /// [padrao] — nunca trava o cancelamento.
  static Future<TaxasCancelamento> ler({
    Duration limite = const Duration(seconds: 4),
  }) async {
    try {
      final supa = Supabase.instance.client;
      Future<double?> um(String chave) async {
        final v = await supa.rpc('get_setting', params: {'p_key': chave});
        return double.tryParse('${v ?? ''}');
      }

      final lidos = await Future.wait([
        um('cancel_fee_before_dispatch_cents'),
        um('cancel_fee_after_accept_cents'),
        um('cancel_fee_after_pickup_ratio'),
      ]).timeout(limite);
      return TaxasCancelamento(
        antesDoEstafetaEur:
            lidos[0] != null ? lidos[0]! / 100 : padrao.antesDoEstafetaEur,
        depoisDeAceitarEur:
            lidos[1] != null ? lidos[1]! / 100 : padrao.depoisDeAceitarEur,
        depoisDeRecolherRacio: lidos[2] ?? padrao.depoisDeRecolherRacio,
      );
    } catch (_) {
      return padrao;
    }
  }

  /// A taxa, em euros, de cancelar um pedido de [total] no estado [status].
  double taxaEur(OrderStatus status, double total) {
    switch (status) {
      case OrderStatus.created:
      case OrderStatus.preparing:
      case OrderStatus.callingDriver:
        return antesDoEstafetaEur;
      case OrderStatus.driverAccepted:
        return depoisDeAceitarEur;
      case OrderStatus.pickedUp:
      case OrderStatus.onTheWay:
        return total * depoisDeRecolherRacio;
      case OrderStatus.readyForPickup:
      case OrderStatus.delivered:
      case OrderStatus.rejected:
      case OrderStatus.cancelled:
        return 0;
    }
  }

  /// O que o diálogo mostra a seguir a "Taxa de cancelamento:".
  String rotulo(OrderStatus status, double total) {
    switch (status) {
      case OrderStatus.readyForPickup:
      case OrderStatus.delivered:
      case OrderStatus.rejected:
      case OrderStatus.cancelled:
        return '—';
      case OrderStatus.pickedUp:
      case OrderStatus.onTheWay:
        final t = taxaEur(status, total);
        if (t <= 0.004) return 'Grátis'.tr;
        final pct = (depoisDeRecolherRacio * 100).round();
        return '$pct% (${_eur(t)})';
      default:
        final t = taxaEur(status, total);
        return t <= 0.004 ? 'Grátis'.tr : _eur(t);
    }
  }

  static String _eur(double v) => '€${v.toStringAsFixed(2).replaceAll('.', ',')}';
}
