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
import '../services/ajustes_peso_service.dart';

/// Mostra-se este aviso? Só com o cartão reservado e o pedido ainda vivo.
bool mostraAvisoCartaoReservado(OrderModel o) =>
    o.cartaoSoReservado &&
    o.status != OrderStatus.cancelled &&
    o.status != OrderStatus.rejected &&
    o.status != OrderStatus.delivered;

/// É o estafeta que faz a compra (loja não-parceira)? Aí só se cobra depois do
/// talão (31/12/2026, ordem do Danilo), pelo valor certo.
bool estafetaCompra({required bool lojaParceira, required OrderServiceType servico}) =>
    !lojaParceira &&
    (servico == OrderServiceType.storeShopping ||
        servico == OrderServiceType.restaurant);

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
              estafetaCompra(
                      lojaParceira: order.isPartnerStore,
                      servico: order.serviceType)
                  ? 'O valor está seguro no teu cartão, mas ainda não foi cobrado. Só cobramos depois da compra feita, pelo valor certo. Pode dar um pouco mais ou menos, por exemplo nos produtos ao quilo.'
                      .tr
                  : 'Valor reservado no teu cartão. Só é cobrado quando o pedido avançar; se cancelares antes, não pagas nada.'
                      .tr,
              style: const TextStyle(fontSize: 13, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}

/// No pagamento, antes de confirmar: o cliente fica a saber que o cartão só é
/// cobrado depois da compra e que o valor pode mudar um pouco (31/12/2026).
/// Sem confirmação do servidor de que é assim, não mostra nada.
class AvisoCobraDepoisDaCompra extends StatefulWidget {
  const AvisoCobraDepoisDaCompra({super.key, this.ler});

  /// Só para testes.
  final Future<bool> Function()? ler;

  @override
  State<AvisoCobraDepoisDaCompra> createState() =>
      _AvisoCobraDepoisDaCompraState();
}

class _AvisoCobraDepoisDaCompraState extends State<AvisoCobraDepoisDaCompra> {
  bool _mostra = false;

  @override
  void initState() {
    super.initState();
    (widget.ler ?? AjustesPesoService.instance.cobraDepoisDoTalao)().then((v) {
      if (mounted && v) setState(() => _mostra = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_mostra) return const SizedBox.shrink();
    return Container(
      key: const Key('aviso_cobra_depois_da_compra'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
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
              'Agora só seguramos este valor no teu cartão. Cobramos depois de a compra estar feita. O total pode dar um pouco mais ou menos, por exemplo nos produtos ao quilo ou se faltar algum: se for menos, pagas menos; se for mais, cobramos a diferença no mesmo cartão e mostramos-te porquê.'
                  .tr,
              style: const TextStyle(fontSize: 14, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
