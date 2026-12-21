import 'package:flutter/foundation.dart';

import '../l10n/tr.dart';
import '../models/partner_product.dart';
import '../utils/hora_lisboa.dart';

/// Prato do dia (21/12/2026, missão churrasqueira-mileu): um produto com
/// `products.dias_semana` só se pede nesses dias, pela hora de Lisboa.
/// Duas camadas na app:
///   1. o menu do cliente só mostra os pratos de hoje
///      (`RestaurantStore.partnerProductsForRestaurant(onlyAvailable: true)`);
///   2. o `CartStore.addItem` recusa a linha fora do dia, venha de onde vier
///      (lupa, favoritos, pedir de novo, links) — usa [foraDoDia].
/// A loja regista aqui os dias de cada produto quando os carrega.
class PratoDoDia {
  PratoDoDia._();

  static final Map<String, List<int>> _diasPorProduto = <String, List<int>>{};

  /// Guarda os dias de um produto (vazio = todos os dias, sai do registo).
  static void lembrar(String productId, List<int> dias) {
    if (productId.isEmpty) return;
    if (dias.isEmpty) {
      _diasPorProduto.remove(productId);
    } else {
      _diasPorProduto[productId] = List.unmodifiable(dias);
    }
  }

  /// Os dias conhecidos do produto (vazio = todos os dias ou desconhecido).
  static List<int> diasDe(String productId) =>
      _diasPorProduto[productId] ?? const [];

  /// O produto não se pede no dia [dia] (1..7; por defeito, hoje em Lisboa)?
  static bool foraDoDia(String productId, {int? dia}) {
    final dias = _diasPorProduto[productId];
    if (dias == null || dias.isEmpty) return false;
    return !dias.contains(dia ?? paredeLisboa(DateTime.now()).weekday);
  }

  /// Aviso para o cliente (PT-PT, traduzido em EN): "Este prato só se pede
  /// à terça."
  static String mensagem(String productId) {
    final dias = diasDe(productId);
    if (dias.isEmpty) return 'Este prato não está disponível hoje.'.tr;
    final nomes = [for (final d in dias) kDiasSemanaNomes[d - 1].tr];
    if (nomes.length > 1) {
      final lista = '{0} e {1}'.trArgs([
        nomes.sublist(0, nomes.length - 1).join(', '),
        nomes.last,
      ]);
      return 'Este prato só se pede nestes dias: {0}.'.trArgs([lista]);
    }
    return dias.first >= 6
        ? 'Este prato só se pede ao {0}.'.trArgs([nomes.first])
        : 'Este prato só se pede à {0}.'.trArgs([nomes.first]);
  }

  @visibleForTesting
  static void limpar() => _diasPorProduto.clear();
}
