/// ENTREGA PRÓPRIA no lado do cliente (16/12/2026, Ovos Fulfaro).
///
/// No seguimento do pedido: "Entrega entre as 14h e as 16h" (o horário
/// escolhido), nunca uma hora exata nem "estafeta a caminho". Quando o dono
/// marca "a caminho", o título passa a "O teu pedido saiu para entrega".
/// Na página da loja: a faixa com os horários de entrega.
library;

import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';
import '../models/order_model.dart';
import '../services/entrega_propria.dart';

/// O título do estado no seguimento de um pedido de entrega própria.
String tituloEntregaPropria(OrderModel o) {
  switch (o.status) {
    case OrderStatus.created:
      return 'Pedido recebido'.tr;
    case OrderStatus.preparing:
    case OrderStatus.callingDriver:
    case OrderStatus.driverAccepted:
    case OrderStatus.readyForPickup:
      return 'A loja vai entregar'.tr;
    case OrderStatus.pickedUp:
    case OrderStatus.onTheWay:
      return 'O teu pedido saiu para entrega'.tr;
    case OrderStatus.delivered:
      return 'Entregue'.tr;
    case OrderStatus.cancelled:
    case OrderStatus.rejected:
      return o.status.label;
  }
}

/// Cartão no seguimento: o horário da entrega (e o dia, se não for hoje).
class AvisoEntregaPropria extends StatelessWidget {
  const AvisoEntregaPropria({super.key, required this.order, this.agora});

  final OrderModel order;

  /// Só para testes: um relógio fixo.
  final DateTime? agora;

  @override
  Widget build(BuildContext context) {
    final quando = order.scheduledFor;
    if (quando == null) return const SizedBox.shrink();
    final j = janelaEntregaPropriaDe(quando);
    final l = quando.toUtc().add(const Duration(hours: 0));
    final hoje = (agora ?? DateTime.now());
    final mesmoDia = _diaLisboa(l) == _diaLisboa(hoje);
    final saiu = order.status == OrderStatus.onTheWay ||
        order.status == OrderStatus.pickedUp;
    return Container(
      key: const Key('entrega-propria-aviso'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(saiu ? Icons.local_shipping_outlined : Icons.schedule,
              color: AppColors.primaryDark, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  mesmoDia
                      ? textoEntregaEntre(j)
                      : '{0}, {1}'.trArgs([_diaTexto(l), textoEntregaEntre(j).toLowerCase()]),
                  key: const Key('entrega-propria-texto'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: AppColors.primaryDark,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  saiu
                      ? 'A loja já saiu com o teu pedido.'.tr
                      : 'A própria loja faz a entrega dentro deste horário.'.tr,
                  key: const Key('entrega-propria-nota'),
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static DateTime _diaLisboa(DateTime d) {
    final l = _lisboa(d);
    return DateTime.utc(l.year, l.month, l.day);
  }

  static String _diaTexto(DateTime d) {
    final l = _lisboa(d);
    return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}';
  }

  /// Relógio de Lisboa: hora de inverno = UTC, hora de verão = UTC+1 (último
  /// domingo de março ao último domingo de outubro).
  static DateTime _lisboa(DateTime d) {
    final u = d.toUtc();
    final ano = u.year;
    final inicio = _ultimoDomingo(ano, 3).add(const Duration(hours: 1));
    final fim = _ultimoDomingo(ano, 10).add(const Duration(hours: 1));
    final verao = !u.isBefore(inicio) && u.isBefore(fim);
    return u.add(Duration(hours: verao ? 1 : 0));
  }

  static DateTime _ultimoDomingo(int ano, int mes) {
    var d = DateTime.utc(ano, mes + 1, 0);
    while (d.weekday != DateTime.sunday) {
      d = d.subtract(const Duration(days: 1));
    }
    return d;
  }
}

/// Faixa na página da loja: "Entregas pela própria loja: 10h–12h · 14h–16h ·
/// 18h–20h. Escolhe a hora no carrinho."
class FaixaEntregaPropriaLoja extends StatelessWidget {
  const FaixaEntregaPropriaLoja({super.key, this.janelas = kJanelasEntregaPropria});

  final List<JanelaEntregaPropria> janelas;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('entrega-propria-faixa'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: AppColors.primary.withValues(alpha: 0.08),
      child: Row(
        children: [
          const Icon(Icons.local_shipping_outlined, color: AppColors.primaryDark, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Entregas pela própria loja: {0}. Escolhe a hora no carrinho.'
                  .trArgs([textoHorariosEntregaPropria(janelas)]),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.primaryDark,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
