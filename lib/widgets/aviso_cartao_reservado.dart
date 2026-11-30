/// CARTÃO RESERVADO, POR COBRAR (30/11/2026, missão cancelar-escolha-reserva).
///
/// Quando o servidor diz `payment_status = 'authorized'`, o cartão do cliente
/// só tem o valor RESERVADO: a Bora cobra quando o pedido avança (o
/// restaurante parceiro aceita, ou o estafeta aceita). Este aviso diz isso ao
/// cliente no seguimento e no detalhe do pedido, para ele saber que, se
/// cancelar antes, não paga nada. Some sozinho quando o pedido é cobrado (o
/// servidor passa a dizer `paid`) ou quando o pedido acaba.
library;

import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';
import '../models/order_model.dart';

/// Mostra-se este aviso? Só com o cartão reservado e o pedido ainda vivo.
bool mostraAvisoCartaoReservado(OrderModel o) =>
    o.cartaoSoReservado &&
    o.status != OrderStatus.cancelled &&
    o.status != OrderStatus.rejected &&
    o.status != OrderStatus.delivered;

/// "Cartão" → "Cartão (reservado)" na linha "Pagamento" do pedido.
String rotuloPagamentoDoPedido(OrderModel o) => o.cartaoSoReservado
    ? '{0} (reservado)'.trArgs([o.paymentMethod.label])
    : o.paymentMethod.label;

class AvisoCartaoReservado extends StatelessWidget {
  const AvisoCartaoReservado({super.key, required this.order});

  final OrderModel order;

  @override
  Widget build(BuildContext context) {
    if (!mostraAvisoCartaoReservado(order)) return const SizedBox.shrink();
    return Container(
      key: const Key('aviso_cartao_reservado'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.lock_clock_outlined,
              size: 20, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Valor reservado no teu cartão. Só é cobrado quando o pedido avançar; se cancelares antes, não pagas nada.'
                  .tr,
              style: const TextStyle(fontSize: 13, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}
