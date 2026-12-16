import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../models/order_model.dart';
import '../../utils/conta_curta_dinheiro.dart';
import '../../utils/estafeta_ve_total.dart';

/// 28/10/2026 (missao-geral, C3): a linha "Total · já pago com saldo/tokens ·
/// RECEBER" por baixo do valor a cobrar, nos cartões e painéis do estafeta.
/// Some sozinha quando não há nada pago antes ou não é dinheiro.
/// 15/12/2026 (estafeta-sem-total): sem o total do cliente — "Parte já paga
/// na app · RECEBER X €", salvo com o interruptor `estafeta_ve_total_cliente`.
class ContaCurtaDinheiroTexto extends StatelessWidget {
  const ContaCurtaDinheiroTexto({
    super.key,
    required this.order,
    this.cor,
    this.tamanho = 12.5,
  });

  final OrderModel order;

  /// Cor do texto (ex.: branco por cima da faixa laranja).
  final Color? cor;
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    final texto =
        contaCurtaDinheiro(order, comTotal: estafetaVeTotalCliente());
    // 30/11/2026: pedido misto pede o código — dito por baixo da conta.
    final aviso = avisoCodigoPagoOnline(order);
    if (texto == null && aviso == null) return const SizedBox.shrink();
    final estilo = TextStyle(
      fontSize: tamanho,
      fontWeight: FontWeight.w600,
      height: 1.3,
      color: cor ?? AppColors.textSecondary,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (texto != null)
            Text(texto, key: const Key('conta_curta_dinheiro'), style: estilo),
          if (aviso != null)
            Padding(
              padding: EdgeInsets.only(top: texto != null ? 2 : 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.pin_outlined,
                      size: tamanho + 3, color: cor ?? AppColors.primary),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      aviso,
                      key: const Key('aviso_codigo_pago_online'),
                      style: estilo.copyWith(color: cor ?? AppColors.primary),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
