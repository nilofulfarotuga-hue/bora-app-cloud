import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_colors.dart';
import '../config/bora_tema.dart';
import '../config/app_theme.dart';
import '../config/legal_identity.dart';
import '../models/chat_message.dart';
import '../models/order_model.dart';
import '../services/loja_colunas.dart';
import '../services/wallet_service.dart';
import '../services/weight_portions.dart';
import '../stores/driver_store.dart';
import '../stores/order_store.dart';
import '../widgets/acerto_compra_pedido.dart';
import '../widgets/ajustes_peso_pedido.dart';
import '../widgets/avaliacoes/nota_loja_avaliacoes.dart';
import '../widgets/aviso_estafeta_noutro_pedido.dart';
import '../widgets/bora/bora_bottom_action_bar.dart';
import '../widgets/reportar_problema_pedido.dart';
import '../widgets/order_edit/client_order_edit_banner.dart';
import '../widgets/bora_support_fab.dart';
import '../widgets/errand_budget_banner.dart';
import '../widgets/favor_diferenca_banner.dart';
import '../widgets/foto_prova_entrega.dart';
import '../widgets/deposito_volta_nota.dart';
import '../widgets/fatura_nif_pedido.dart';
import '../widgets/private_bucket_image.dart';
import '../widgets/refund_choice_dialog.dart';
import '../widgets/aviso_cartao_reservado.dart';
import '../widgets/saco_ou_embalagem.dart';
import 'chat_screen.dart';
import 'wallet_history_screen.dart';

import '../l10n/tr.dart';
import '../utils/conta_curta_dinheiro.dart';
import '../utils/euros.dart';

class OrderDetailsScreen extends StatelessWidget {
  const OrderDetailsScreen({super.key, required this.order});

  final OrderModel order;

  /// Short code shown to the client: first 6 chars of UUID, uppercase.
  String get _orderCode =>
      '#${order.id.replaceAll('-', '').substring(0, 6).toUpperCase()}';

  @override
  Widget build(BuildContext context) {
    // Watch live order so status updates in real time.
    final orderStore = context.watch<OrderStore>();
    final liveOrder = orderStore.orders.firstWhere(
      (o) => o.id == order.id,
      orElse: () => order,
    );

    // 24/12/2026 (Danilo): em loja não parceira o estafeta só aparece ao
    // cliente depois da compra finalizada ([OrderModel.clientCanSeeDriver]).
    final hasDriver = liveOrder.clientCanSeeDriver &&
        liveOrder.assignedDriverId != null &&
        liveOrder.status.index >= OrderStatus.driverAccepted.index;

    return Scaffold(
      appBar: AppBar(
        title: Text('Pedido {0}'.trArgs([_orderCode])),
      ),
      floatingActionButton: BoraSupportFab(orderId: order.id),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
            16, 16, 16, BoraBottomActionBar.folgaInferior(context, base: 16)),
        children: [
          // ── Status card ───────────────────────────────────────────────
          _StatusCard(order: liveOrder),

          const SizedBox(height: 16),

          // ── Adenda 1 (14/11): o estafeta está a acabar outro pedido ──
          AvisoEstafetaNoutroPedido(order: liveOrder),

          // ── 8.2 Banner de autorização de orçamento (errand pending) ───
          ErrandBudgetBanner(order: liveOrder),
          FavorDiferencaBanner(order: liveOrder),

          // ── Loja parceira mudou o pedido (acrescentar/em falta) ───────
          ClientOrderEditBanner(order: liveOrder),

          // ── Foto de prova da entrega (adendo 4 · item 2) ──────────────
          FotoProvaEntregaCliente(
              orderId: liveOrder.id, status: liveOrder.status),

          // ── Refund banner (F2 — clareza método de reembolso) ─────────
          if (liveOrder.status == OrderStatus.cancelled)
            _RefundBanner(order: liveOrder),

          // ── Cashback badge (F11 — só se delivered) ────────────────────
          if (liveOrder.status == OrderStatus.delivered)
            _CashbackBadge(orderId: liveOrder.id),

          // ── Driver card (only when assigned) ─────────────────────────
          if (hasDriver) ...[
            _DriverCard(
              order: liveOrder,
              onChat: () => Navigator.push(
                context,
                MaterialPageRoute(
                  // Card do estafeta → par cliente↔estafeta explícito (o
                  // fallback por status caía em client_partner no preparing).
                  builder: (_) => ChatScreen(
                    order: liveOrder,
                    senderType: ChatSenderType.client,
                    chatTarget: ChatTarget.driver,
                    conversationType: resolveConversationType(
                        ChatSenderType.client, liveOrder.status,
                        ChatTarget.driver),
                  ),
                ),
              ),
              onCall: () => _callPhone(context, liveOrder.driverPhone ?? ''),
            ),
            const SizedBox(height: 16),
          ],

          // ── Order info card ───────────────────────────────────────────
          _OrderInfoCard(order: liveOrder),

          // ── D3 — Vendedor + intermediário no recibo (DSA art. 30) ─────
          const SizedBox(height: 16),
          _SellerCard(order: liveOrder),

          // ── 8.3 Talão do favor (errand com compra) ───────────────────
          if (liveOrder.serviceType == OrderServiceType.errand &&
              liveOrder.errandHasPurchase) ...[
            const SizedBox(height: 16),
            _ErrandReceiptCard(order: liveOrder),
          ],

          // ── Items card (only when order has items) ──────────────────
          // BUG #4 (2026-05-12) — esconder em storeShopping V2 porque
          // _PurchaseV2Card abaixo já mostra items definitivos pós-finalize.
          if (liveOrder.items.isNotEmpty && liveOrder.purchaseFlowVersion != 2) ...[
            const SizedBox(height: 16),
            _ItemsCard(order: liveOrder),
          ],

          // ── BLOCO 3.7 close-TODOs — StoreShopping v2 badges/breakdown ─
          if (liveOrder.purchaseFlowVersion == 2) ...[
            const SizedBox(height: 16),
            _PurchaseV2Card(order: liveOrder),
          ],

          // ── Ajustado ao peso (31/10/2026): produtos ao quilo de mercado
          // não-parceiro pesados pelo estafeta. Sem ajustes não desenha nada.
          AjustesPesoPedido(
            orderId: liveOrder.id,
            status: liveOrder.status,
            margem: const EdgeInsets.only(top: 16),
            metodoPagamento: liveOrder.paymentMethod,
            soReservado: liveOrder.cartaoSoReservado,
          ),
          // ── Conta final da compra (07/12/2026): faltas, substituições,
          // acrescentados, peso e sacos numa só conta. Sem conta não desenha nada.
          AcertoCompraPedido(orderId: liveOrder.id, status: liveOrder.status),

          const SizedBox(height: 16),

          // ── Codes card ────────────────────────────────────────────────
          _CodesCard(orderCode: _orderCode, deliveryCode: order.deliveryCode),

          const SizedBox(height: 16),

          // ── Address card ──────────────────────────────────────────────
          _AddressCard(order: liveOrder),

          if (liveOrder.customerNotes != null &&
              liveOrder.customerNotes!.isNotEmpty) ...[
            const SizedBox(height: 16),
            _NotesCard(notes: liveOrder.customerNotes!),
          ],

          // ── Reportar um problema (padrão Uber Eats, 04/10) ────────────
          if (liveOrder.status == OrderStatus.delivered) ...[
            const SizedBox(height: 16),
            ReportarProblemaPedido(order: liveOrder),
          ],

          // ── Cartão só reservado, por cobrar (30/11/2026) ───────────────
          if (mostraAvisoCartaoReservado(liveOrder)) ...[
            const SizedBox(height: 16),
            AvisoCartaoReservado(order: liveOrder),
          ],

          // ── Cancel order (F1 — refund choice) ──────────────────────────
          if (_isCancelable(liveOrder)) ...[
            const SizedBox(height: 16),
            _CancelOrderButton(order: liveOrder),
          ],

          const SizedBox(height: 32),
        ],
      ),
    );
  }

  /// True para tiers `before_dispatch` / `after_accept` / `after_pickup`.
  /// Status terminais (delivered/rejected/cancelled) não são canceláveis.
  bool _isCancelable(OrderModel o) {
    switch (o.status) {
      case OrderStatus.created:
      case OrderStatus.preparing:
      case OrderStatus.callingDriver:
      case OrderStatus.driverAccepted:
      case OrderStatus.pickedUp:
      case OrderStatus.onTheWay:
        return true;
      case OrderStatus.readyForPickup:
        // Takeaway pronto — cliente deve levantar; suporte humano trata
        // cancelamentos excepcionais.
        return false;
      case OrderStatus.delivered:
      case OrderStatus.rejected:
      case OrderStatus.cancelled:
        return false;
    }
  }

  Future<void> _callPhone(BuildContext _ctx, String phone) async {
    if (phone.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (_ctx.mounted) {
      ScaffoldMessenger.of(_ctx).showSnackBar(
        SnackBar(content: Text('Não foi possível iniciar a chamada.'.tr)),
      );
    }
  }
}

// ── Refund banner (F2 — clareza prazo) ────────────────────────────────────────

class _RefundBanner extends StatelessWidget {
  const _RefundBanner({required this.order});
  final OrderModel order;

  @override
  Widget build(BuildContext context) {
    final refundEur = order.refundAmount ?? 0;
    if (refundEur <= 0) return const SizedBox.shrink();

    final method = order.refundMethod ?? 'stripe';
    final isWallet = method == 'wallet';
    final color = isWallet ? Colors.green.shade100 : Colors.amber.shade100;
    final border = isWallet ? context.tema.sucessoVivo : context.tema.ouroTexto;
    final icon = isWallet ? Icons.flash_on : Icons.access_time;
    final text = isWallet
        ? '{0} € disponíveis no Saldo Bora — imediato.'.trArgs([refundEur.toStringAsFixed(2).replaceAll('.', ',')])
        // 30/11/2026: o MB Way volta normalmente na hora; só o cartão demora.
        : order.paymentMethod == PaymentMethod.mbway
            ? 'Reembolso enviado para o teu MB Way. Normalmente chega na hora.'.tr
            : 'Reembolso em curso. Pode demorar 5 a 10 dias úteis a aparecer no cartão.'.tr;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, color: border),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }
}

// ── Cashback badge (F11) ──────────────────────────────────────────────────────

class _CashbackBadge extends StatelessWidget {
  const _CashbackBadge({required this.orderId});
  final String orderId;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: Supabase.instance.client
          .from('wallet_transactions')
          .select('amount_cents')
          .eq('related_order_id', orderId)
          .eq('kind', 'cashback')
          .limit(1)
          .then((r) => (r as List).map((e) => (e as Map).cast<String, dynamic>()).toList()),
      builder: (ctx, snap) {
        final rows = snap.data;
        if (rows == null || rows.isEmpty) return const SizedBox.shrink();
        final cents = (rows.first['amount_cents'] as num?)?.toInt() ?? 0;
        if (cents <= 0) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.tema.sucessoFundo,
            border: Border.all(color: Colors.green.shade300),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.celebration, color: context.tema.sucessoVivo),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Recebeste {0} € de cashback no teu Saldo Bora!'.trArgs([(cents / 100).toStringAsFixed(2).replaceAll('.', ',')]),
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              // T2.4: link directo para o histórico do Saldo Bora.
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  icon: Icon(Icons.account_balance_wallet,
                      size: 16, color: context.tema.sucessoVivo),
                  label: Text('Ver no saldo'.tr,
                      style: TextStyle(color: context.tema.sucessoVivo)),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            WalletHistoryScreen(highlightOrderId: orderId),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ── Cancel order button + dialog (F1 + F3) ────────────────────────────────────

class _CancelOrderButton extends StatefulWidget {
  const _CancelOrderButton({required this.order});
  final OrderModel order;

  @override
  State<_CancelOrderButton> createState() => _CancelOrderButtonState();
}

class _CancelOrderButtonState extends State<_CancelOrderButton> {
  OrderModel get order => widget.order;

  // Taxas de cancelamento — lidas de platform_settings via RPC get_setting
  // (mesmo padrão do refund_choice_dialog). Os defaults espelham a DB
  // (100c / 250c / ratio 1.0) e servem de fallback se a leitura falhar.
  // Isto é APENAS a estimativa mostrada ao cliente — o débito real é
  // calculado server-side pela Edge Fn cancel-order-with-choice.
  // Adendo2 (2026-08-16): cancelar ANTES de o estafeta aceitar é GRÁTIS
  // (cancel_fee_before_dispatch_cents = 0 em produção, padrão Uber/Glovo).
  // O default espelha a regra nova; a leitura live continua a mandar.
  double _feeBeforeDispatchEur = 0.0;
  double _feeAfterAcceptEur = 2.50;
  double _afterPickupRatio = 1.0;

  @override
  void initState() {
    super.initState();
    _loadCancelFees();
  }

  Future<void> _loadCancelFees() async {
    try {
      final supa = Supabase.instance.client;
      final before = await supa
          .rpc('get_setting', params: {'p_key': 'cancel_fee_before_dispatch_cents'});
      final after = await supa
          .rpc('get_setting', params: {'p_key': 'cancel_fee_after_accept_cents'});
      final ratio = await supa
          .rpc('get_setting', params: {'p_key': 'cancel_fee_after_pickup_ratio'});
      if (!mounted) return;
      setState(() {
        final b = double.tryParse('${before ?? ''}');
        final a = double.tryParse('${after ?? ''}');
        final r = double.tryParse('${ratio ?? ''}');
        if (b != null) _feeBeforeDispatchEur = b / 100.0;
        if (a != null) _feeAfterAcceptEur = a / 100.0;
        if (r != null) _afterPickupRatio = r;
      });
    } catch (_) {/* mantém defaults */}
  }

  /// Reembolso estimado por tier (lê platform_settings; fallback = DB).
  /// before_dispatch=€1 fee, after_accept=€2.50 fee, after_pickup=100% fee.
  double _refundableEur() {
    // finalTotal é autoritativo da DB e já inclui bag_fee para storeShopping.
    // Somar bagFee ao total duplicava o saco (bug 2026-05-22).
    final total = order.finalTotal ?? order.total;
    switch (order.status) {
      case OrderStatus.created:
      case OrderStatus.preparing:
      case OrderStatus.callingDriver:
        return (total - _feeBeforeDispatchEur).clamp(0, double.infinity);
      case OrderStatus.driverAccepted:
        return (total - _feeAfterAcceptEur).clamp(0, double.infinity);
      case OrderStatus.pickedUp:
      case OrderStatus.onTheWay:
        return (total - total * _afterPickupRatio).clamp(0, double.infinity);
      default:
        return 0;
    }
  }

  String _paymentMethodStr() {
    final pm = order.paymentMethod.name;
    return pm; // 'card' | 'mbway' | 'cash'
  }

  /// Cents da taxa de cancelamento (total - refundable). Para cash o cliente
  /// não pagou nada à frente — esta taxa é debitada à wallet (saldo devedor).
  double _cancelFeeEur() {
    final total = order.finalTotal ?? order.total;
    return (total - _refundableEur()).clamp(0, double.infinity);
  }

  @override
  Widget build(BuildContext context) {
    final refundable = _refundableEur();
    final isCash = order.paymentMethod == PaymentMethod.cash;
    return OutlinedButton.icon(
      onPressed: () async {
        if (isCash) {
          // Cash: não há dinheiro digital para reembolsar. Mostrar apenas
          // dialog informativo com a taxa que ficará em dívida na wallet.
          final reason = await _showCashCancelDialog(context, _cancelFeeEur());
          if (reason == null || !context.mounted) return;
          try {
            await WalletService.instance.cancelWithChoice(
              orderId: order.id,
              reason: reason,
              refundMethod: 'wallet',
            );
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  // Adendo2: sem taxa = mensagem limpa, nada de "€0,00".
                  _cancelFeeEur() <= 0.009
                      ? 'Pedido cancelado. Sem qualquer custo.'.tr
                      : 'Pedido cancelado. Taxa de {0} € descontada na próxima compra.'.trArgs([_cancelFeeEur().toStringAsFixed(2).replaceAll('.', ',')]),
                ),
              ),
            );
            await context.read<OrderStore>().loadOrders(force: true);
          } catch (e) {
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Erro ao cancelar: {0}'.trArgs([e]))),
            );
          }
          return;
        }

        // Card / MBWay: dialog completo com opções de reembolso.
        final res = await showRefundChoiceDialog(
          context,
          orderId: order.id,
          refundableEur: refundable,
          originalPaymentMethod: _paymentMethodStr(),
          tokensEur: order.tokensAppliedValueCents / 100.0,
          // 30/11/2026: cartão só reservado → sem escolha; a reserva é libertada.
          reservado: order.cartaoSoReservado,
        );
        if (res != null && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(res.reservaLibertada
                  ? 'Pedido cancelado. A reserva no teu cartão foi libertada: não pagaste nada.'.tr
                  : res.refundMethod == 'wallet'
                  ? 'Cancelado. Saldo disponível imediatamente.'.tr
                  : (order.paymentMethod == PaymentMethod.mbway
                      ? 'Cancelado. Devolução por MB Way, normalmente na hora.'.tr
                      : 'Cancelado. Devolução ao cartão em 5 a 10 dias úteis.'.tr)),
            ),
          );
          // Trigger refresh do OrderStore (realtime channel também actualizará)
          await context.read<OrderStore>().loadOrders(force: true);
        }
      },
      icon: Icon(Icons.cancel_outlined, color: context.tema.erroVivo),
      label: Text(
        'Cancelar pedido'.tr,
        style: TextStyle(color: context.tema.erroVivo),
      ),
      style: OutlinedButton.styleFrom(
        side: BorderSide(color: context.tema.erroVivo),
        padding: const EdgeInsets.symmetric(vertical: 14),
      ),
    );
  }
}

/// Dialog informativo para cancelamento de pedido cash. Retorna o motivo
/// (não-vazio) se o utilizador confirmou, ou null se cancelou.
Future<String?> _showCashCancelDialog(BuildContext context, double feeEur) async {
  final reasonCtrl = TextEditingController();
  String? error;
  bool submitting = false;
  try {
    return await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        return AlertDialog(
          title: Text('Cancelar pedido'.tr),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  // Adendo2 (2026-08-16): janela grátis NUNCA ameaça taxa.
                  feeEur <= 0.009
                      ? 'Pagamento em dinheiro: não há reembolso a fazer.\n\nCancelamento gratuito — ainda nenhum estafeta aceitou o teu pedido.'.tr
                      : 'Pagamento em dinheiro: não há reembolso a fazer.\n\nA tua conta ficará com uma dívida de {0} € (taxa de cancelamento). O valor será descontado automaticamente na tua próxima compra.'.trArgs([feeEur.toStringAsFixed(2).replaceAll('.', ',')]),
                  style: const TextStyle(fontSize: 14),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: 'Motivo do cancelamento'.tr,
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: TextStyle(color: ctx.tema.erroVivo)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(ctx),
              child: Text('Voltar'.tr),
            ),
            FilledButton(
              onPressed: submitting
                  ? null
                  : () {
                      final r = reasonCtrl.text.trim();
                      if (r.length < 3) {
                        setState(() => error =
                            'Indica um motivo (mínimo 3 caracteres)'.tr);
                        return;
                      }
                      setState(() => submitting = true);
                      Navigator.pop(ctx, r);
                    },
              child: submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text('Confirmar cancelamento'.tr),
            ),
          ],
        );
      },
    ),
    );
  } finally {
    reasonCtrl.dispose();
  }
}

// ── Status card ───────────────────────────────────────────────────────────────

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.order});

  final OrderModel order;

  /// Estado que o CLIENTE vê (não parceiro antes da compra = "a preparar").
  OrderStatus get _estado => order.clientVisibleStatus;

  Color get _statusColor {
    switch (_estado) {
      case OrderStatus.created:
      case OrderStatus.preparing:
        return Colors.orange;
      case OrderStatus.readyForPickup:
        return AppTheme.primary;
      case OrderStatus.callingDriver:
        return AppColors.info;
      case OrderStatus.driverAccepted:
      case OrderStatus.pickedUp:
      case OrderStatus.onTheWay:
        return AppTheme.primary;
      case OrderStatus.delivered:
        return AppTheme.primary;
      case OrderStatus.rejected:
      case OrderStatus.cancelled:
        return Colors.red;
    }
  }

  IconData get _statusIcon {
    switch (_estado) {
      case OrderStatus.created:
        return Icons.receipt_long_outlined;
      case OrderStatus.preparing:
        return Icons.soup_kitchen_outlined;
      case OrderStatus.readyForPickup:
        return Icons.storefront_outlined;
      case OrderStatus.callingDriver:
        return Icons.search_outlined;
      case OrderStatus.driverAccepted:
        return Icons.directions_bike_outlined;
      case OrderStatus.pickedUp:
        return Icons.shopping_bag_outlined;
      case OrderStatus.onTheWay:
        return Icons.local_shipping_outlined;
      case OrderStatus.delivered:
        return Icons.check_circle_outline;
      case OrderStatus.rejected:
      case OrderStatus.cancelled:
        return Icons.cancel_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _statusColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        border: Border.all(color: _statusColor.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _statusColor.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(_statusIcon, color: _statusColor, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Estado do pedido'.tr,
                  style: TextStyle(
                    fontSize: 12,
                    color: context.tema.pedra600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _estado.label,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: _statusColor,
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

// ── Driver card ───────────────────────────────────────────────────────────────

class _DriverCard extends StatelessWidget {
  const _DriverCard({
    required this.order,
    required this.onChat,
    required this.onCall,
  });

  final OrderModel order;
  final VoidCallback onChat;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    // Resolve real driver name from DriverStore, fall back to phone on order.
    final driverStore = context.watch<DriverStore>();
    final resolvedDriver = order.assignedDriverId != null
        ? driverStore.getDriverById(order.assignedDriverId!)
        : null;
    final driverName = resolvedDriver?.name ??
        (order.driverPhone != null && order.driverPhone!.isNotEmpty
            ? 'Estafeta {0}'.trArgs([order.driverPhone])
            : 'Estafeta');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 12,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'O teu estafeta'.tr,
            style: TextStyle(
              fontSize: 12,
              color: context.tema.pedra500,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              // Avatar placeholder
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: Colors.green.shade100,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.person,
                  color: context.tema.sucessoTexto,
                  size: 28,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      driverName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if ((order.driverPhone ?? '').isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        order.driverPhone!,
                        style: TextStyle(
                          fontSize: 13,
                          color: context.tema.pedra600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: (order.driverPhone ?? '').isEmpty ? null : onCall,
                  icon: const Icon(Icons.call_outlined, size: 18),
                  label: Text('Ligar'.tr),
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(context.tema.raioMd)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: onChat,
                  icon: const Icon(Icons.chat_bubble_outline, size: 18),
                  label: Text('Chat'.tr),
                  style: ElevatedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(context.tema.raioMd)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Order info card ───────────────────────────────────────────────────────────

class _OrderInfoCard extends StatelessWidget {
  const _OrderInfoCard({required this.order});

  final OrderModel order;

  @override
  Widget build(BuildContext context) {
    // 28/10/2026 (C3): com saldo/tokens, o "Total" é o do pedido e o que se
    // paga em dinheiro à porta vai numa linha à parte.
    final dinheiro = dinheiroDoCliente(order);
    return _Card(
      title: 'Resumo do pedido'.tr,
      child: Column(
        children: [
          _Row(label: 'Serviço'.tr, value: order.serviceType.label),
          // 13/10: com dívida anterior, o cliente vê a linha e o total com a
          // dívida — o mesmo número que o estafeta lhe cobra à porta.
          if (order.debtCollectedCents > 0)
            _Row(
                label: 'Dívida anterior'.tr,
                value:
                    eur((order.debtCollectedCents / 100))),
          _Row(
              label: 'Total'.tr,
              value: order.debtCollectedCents > 0
                  ? eur(order.totalWithDebt)
                  : eur((order.finalTotal ?? order.total)),
              bold: true),
          // 05/11/2026: com tokens, a conta fecha à vista do cliente: total,
          // menos o desconto, igual ao pago.
          if (order.tokensAppliedValueCents > 0)
            _Row(
                key: const Key('linha_desconto_tokens'),
                label: 'Desconto de tokens'.tr,
                value: '-${eur(order.tokensAppliedValueCents / 100)}',
                cor: context.tema.sucesso),
          if (pagoPorCartaoOuMbWay(order) case final pago?)
            _Row(
                key: const Key('linha_pago'),
                // 30/11/2026: reservado no cartão ainda não é "pago".
                label: order.cartaoSoReservado
                    ? 'Reservado no cartão'.tr
                    : 'Pago'.tr,
                value: eur(pago),
                bold: true),
          if (dinheiro != null) ...[
            _Row(
                label: 'Já pago com saldo/tokens'.tr,
                value: eur(dinheiro.jaPago)),
            _Row(
                label: 'Paga em dinheiro'.tr,
                value: eur(dinheiro.emDinheiro),
                bold: true),
          ],
          _Row(
              label: 'Taxa de entrega'.tr,
              value: eur(order.deliveryFee)),
          _Row(
              label: 'Pagamento'.tr,
              // app-15-11: "Cartão", "MB Way", "Dinheiro" — não CARD/MBWAY/CASH.
              // 30/11/2026: "Cartão (reservado)" enquanto o valor não é cobrado.
              value: rotuloPagamentoDoPedido(order)),
          // Fatura com NIF (28/10/2026): só aparece se houver pedido de fatura.
          FaturaNifLinha(orderId: order.id),
          if (order.vendorName != null)
            _Row(label: 'Estabelecimento'.tr, value: order.vendorName!),
          // nota-90 · B6: ler o que os outros clientes dizem desta loja.
          LigacaoAvaliacoesLoja(
            restaurantId: order.restaurantId,
            restaurantName: order.vendorName,
            lojaParceira: order.isPartnerStore,
          ),
        ],
      ),
    );
  }
}

// ── D3 — Vendedor no recibo (DSA art. 30: identidade do comerciante) ─────────
//
// Nos pedidos de loja parceira o vendedor é a loja: nome, NIF e morada vêm de
// `restaurants` (a RLS deixa ler lojas aprovadas). Em TODOS os pedidos aparece
// a linha do intermediário (a Bora), lida de `LegalIdentity` — regra dos
// gémeos: o NIF e a morada da Bora só se escrevem num sítio. A leitura nunca
// bloqueia o ecrã: sem resposta ou com erro, fica o nome da loja que o pedido
// já traz e a linha da Bora.
// [fechar-tudo-2026-11-10 · E1] A sociedade (NIPC e sede), já não o NIF
// pessoal do empresário em nome individual.
const String _kBoraIntermediaryLine =
    'Intermediário: ${LegalIdentity.appName} — ${LegalIdentity.nome}, '
    'NIPC ${LegalIdentity.nipc}, sede ${LegalIdentity.morada}';

class _SellerCard extends StatefulWidget {
  const _SellerCard({required this.order});

  final OrderModel order;

  @override
  State<_SellerCard> createState() => _SellerCardState();
}

class _SellerCardState extends State<_SellerCard> {
  Map<String, dynamic>? _seller;

  bool get _isPartner =>
      widget.order.isPartnerStore || widget.order.isPartnerOrder;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.order.restaurantId;
    if (!_isPartner || id == null || id.isEmpty) return;
    try {
      // fecho-tudo-2026-12-07 C1: nome legal e NIF da loja vêm da função
      // guardada (só quem participa no pedido os recebe).
      final row = await LojaColunas.vendedorDoPedido(
              Supabase.instance.client, widget.order.id)
          .timeout(const Duration(seconds: 8));
      if (!mounted || row == null) return;
      setState(() => _seller = Map<String, dynamic>.from(row));
    } catch (e) {
      debugPrint('OrderDetails _SellerCard: sem dados do vendedor => $e');
    }
  }

  String _campo(String key) => (_seller?[key] as String?)?.trim() ?? '';

  @override
  Widget build(BuildContext context) {
    final nomeLoja = _campo('name').isNotEmpty
        ? _campo('name')
        : (widget.order.vendorName ?? '').trim();
    final nomeLegal = _campo('legal_name');
    final nif = _campo('nif');
    final morada = _campo('address');
    final mostraLoja = _isPartner && nomeLoja.isNotEmpty;
    const linha = TextStyle(fontSize: 13, height: 1.4);
    return _Card(
      title: 'Vendedor',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (mostraLoja) ...[
            Text(
              nomeLoja,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            if (nomeLegal.isNotEmpty && nomeLegal != nomeLoja)
              Text(nomeLegal, style: linha),
            if (nif.isNotEmpty) Text('NIF $nif', style: linha),
            if (morada.isNotEmpty) Text(morada, style: linha),
            const SizedBox(height: 8),
            Divider(height: 1, color: context.tema.pedra200),
            const SizedBox(height: 8),
          ],
          Text(
            _kBoraIntermediaryLine,
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: context.tema.pedra600,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Codes card ────────────────────────────────────────────────────────────────

class _CodesCard extends StatelessWidget {
  const _CodesCard({required this.orderCode, required this.deliveryCode});

  final String orderCode;
  final String deliveryCode;

  @override
  Widget build(BuildContext context) {
    return _Card(
      title: 'Códigos'.tr,
      child: Column(
        children: [
          _CodeRow(
            label: 'Código do pedido'.tr,
            code: orderCode,
            icon: Icons.receipt_outlined,
          ),
          const SizedBox(height: 12),
          _CodeRow(
            label: 'Código de entrega'.tr,
            code: deliveryCode,
            icon: Icons.lock_outline,
            subtitle: 'Mostra este código ao estafeta na entrega'.tr,
          ),
        ],
      ),
    );
  }
}

class _CodeRow extends StatelessWidget {
  const _CodeRow({
    required this.label,
    required this.code,
    required this.icon,
    this.subtitle,
  });

  final String label;
  final String code;
  final IconData icon;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon,
              color: Theme.of(context).colorScheme.primary, size: 20),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(fontSize: 12, color: context.tema.pedra500)),
              Text(code,
                  style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 4)),
              if (subtitle != null)
                Text(subtitle!,
                    style:
                        TextStyle(fontSize: 11, color: context.tema.pedra500)),
            ],
          ),
        ),
        IconButton(
          icon: const Icon(Icons.copy_outlined, size: 18),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: code));
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('{0} copiado'.trArgs([label]))),
            );
          },
          tooltip: 'Copiar'.tr,
        ),
      ],
    );
  }
}

// ── Address card ──────────────────────────────────────────────────────────────

class _AddressCard extends StatelessWidget {
  const _AddressCard({required this.order});

  final OrderModel order;

  @override
  Widget build(BuildContext context) {
    return _Card(
      title: 'Moradas'.tr,
      child: Column(
        children: [
          if (order.pickupAddress != null && order.pickupAddress!.isNotEmpty)
            _AddressRow(
              icon: Icons.circle,
              iconColor: Colors.orange.shade600,
              label: 'Recolha'.tr,
              address: order.pickupAddress!,
            ),
          if (order.pickupAddress != null &&
              order.pickupAddress!.isNotEmpty &&
              order.dropoffAddress != null &&
              order.dropoffAddress!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 9),
              child:
                  Container(height: 20, width: 2, color: context.tema.pedra300),
            ),
          if (order.dropoffAddress != null && order.dropoffAddress!.isNotEmpty)
            _AddressRow(
              icon: Icons.location_on_rounded,
              iconColor: AppColors.mapDropoff,
              label: 'Entrega'.tr,
              address: order.dropoffAddress!,
            ),
        ],
      ),
    );
  }
}

class _AddressRow extends StatelessWidget {
  const _AddressRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.address,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String address;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, color: iconColor, size: 18),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(fontSize: 11, color: context.tema.pedra500)),
              Text(address,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w500)),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Notes card ────────────────────────────────────────────────────────────────

class _NotesCard extends StatelessWidget {
  const _NotesCard({required this.notes});

  final String notes;

  @override
  Widget build(BuildContext context) {
    return _Card(
      title: 'Notas'.tr,
      child: Row(
        children: [
          Icon(Icons.notes_rounded, color: context.tema.pedra500, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(notes,
                style: TextStyle(fontSize: 14, color: context.tema.pedra700)),
          ),
        ],
      ),
    );
  }
}

// ── Items card ───────────────────────────────────────────────────────────────

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.order});

  final OrderModel order;

  @override
  Widget build(BuildContext context) {
    return _Card(
      title: 'O que compraste'.tr,
      child: Column(
        children: [
          ...order.items.map((item) {
            final isUnavailable = item.purchaseStatus == 'unavailable';
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${item.quantity}× ${WeightPortions.displayName(item)}',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            decoration: isUnavailable
                                ? TextDecoration.lineThrough
                                : null,
                            color: isUnavailable
                                ? context.tema.pedra400
                                : context.tema.tintaForte,
                          ),
                        ),
                        // T1 (2026-06-11): opções escolhidas com preço cobrado
                        // (selected_options_priced gravado pelo create_order).
                        if (item.displayOptions.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              item.displayOptions
                                  .map((o) => o.resumo)
                                  .join('\n'),
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.3,
                                color: context.tema.pedra600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (isUnavailable)
                    Text(
                      'indisponível'.tr,
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.red.shade400,
                      ),
                    )
                  else
                    Text(
                      eur((item.price * item.quantity)),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
            );
          }),
          if (order.bagFee > 0) ...[
            const Divider(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    // 23/11/2026: "Embalagem" quando é a da loja (servidor).
                    child: SacoOuEmbalagem(
                      restaurantId: order.restaurantId,
                      bagFee: order.bagFee,
                      builder: (context, embalagem) => Text(
                        embalagem
                            ? 'Embalagem'.tr
                            : 'Saco de transporte ({0})'
                                .trArgs([order.bagCount]),
                        style: TextStyle(
                          fontSize: 14,
                          color: context.tema.pedra600,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    eur(order.bagFee),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
          // Taxa de pedido pequeno (2026-08-27) — linha propria, como no
          // carrinho e no checkout. O valor vem gravado do servidor.
          if (order.smallOrderFee > 0) ...[
            const Divider(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Taxa de pedido pequeno'.tr,
                      style: TextStyle(
                        fontSize: 14,
                        color: context.tema.pedra600,
                      ),
                    ),
                  ),
                  Text(
                    eur(order.smallOrderFee),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
          // Depósito Volta (09/11/2026): linha à parte por lei. O valor é o
          // do servidor, já com os acertos (produtos em falta, talão).
          if (order.depositoVoltaTotal > 0) ...[
            const Divider(height: 16),
            Padding(
              key: const Key('pedido_deposito_volta'),
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      // Com acertos o número de embalagens já não bate certo.
                      DepositoVoltaNota.rotulo(order.depositAjusteCents == 0
                          ? order.depositUnits
                          : 0),
                      style: TextStyle(
                        fontSize: 14,
                        color: context.tema.pedra600,
                      ),
                    ),
                  ),
                  Text(
                    eur(order.depositoVoltaTotal),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Shared helpers ────────────────────────────────────────────────────────────

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 12,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: context.tema.pedra500,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.label,
    required this.value,
    this.bold = false,
    this.cor,
  });

  final String label;
  final String value;
  final bool bold;
  final Color? cor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style: TextStyle(fontSize: 14, color: context.tema.pedra600)),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              color: cor,
            ),
          ),
        ],
      ),
    );
  }
}

// ── 8.3 — Talão do favor visível ao cliente (errand). Lê order_receipts_v2
// (RLS owner-scoped) + foto via PrivateBucketImage (bucket privado receipts).
class _ErrandReceiptCard extends StatefulWidget {
  const _ErrandReceiptCard({required this.order});
  final OrderModel order;
  @override
  State<_ErrandReceiptCard> createState() => _ErrandReceiptCardState();
}

class _ErrandReceiptCardState extends State<_ErrandReceiptCard> {
  bool _loading = true;
  String? _photoPath;
  int? _typedCents;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final row = await Supabase.instance.client
          .from('order_receipts_v2')
          .select('photo_url, driver_typed_total_cents')
          .eq('order_id', widget.order.id)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _photoPath = row?['photo_url'] as String?;
        _typedCents = (row?['driver_typed_total_cents'] as num?)?.toInt();
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final estimated = o.errandEstimatedPurchaseCents / 100.0;
    final real =
        _typedCents != null ? _typedCents! / 100.0 : o.finalPurchaseValue;
    final hasReceipt = _photoPath != null && _photoPath!.isNotEmpty;
    final photo = !hasReceipt
        ? null
        : (_photoPath!.startsWith('http') || _photoPath!.contains('/')
            ? _photoPath!
            : 'receipts/${_photoPath!}');

    return _Card(
      title: 'TALÃO DA COMPRA'.tr,
      child: _loading
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Center(
                child: SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (photo != null) ...[
                  PrivateBucketImage(
                    urlOrPath: photo,
                    height: 200,
                    width: double.infinity,
                    borderRadius: BorderRadius.circular(context.tema.raioMd),
                  ),
                  const SizedBox(height: 12),
                ] else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Ainda sem talão. Aparece aqui quando o estafeta concluir a compra.'.tr,
                      style:
                          TextStyle(fontSize: 13, color: context.tema.pedra600),
                    ),
                  ),
                if (estimated > 0)
                  _Row(
                      label: 'Orçado'.tr,
                      value: eur(estimated)),
                if (real != null && real > 0)
                  _Row(
                    label: 'Valor do talão'.tr,
                    value: eur(real),
                    bold: true,
                  ),
              ],
            ),
    );
  }
}

// ── BLOCO 3.7 (close-TODOs 2026-05-11) — StoreShopping v2 badges card ─────
//
// Renderiza items pós-compra com badges semânticos quando
// order.purchaseFlowVersion == 2. Backward compat: pedidos v1 NÃO renderizam
// este widget (gate ao nível da composição parent). PT-PT.

class _PurchaseV2Card extends StatefulWidget {
  const _PurchaseV2Card({required this.order});
  final OrderModel order;

  @override
  State<_PurchaseV2Card> createState() => _PurchaseV2CardState();
}

class _PurchaseV2CardState extends State<_PurchaseV2Card> {
  List<Map<String, dynamic>>? _items;
  Map<String, dynamic>? _receipt;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final orderId = widget.order.id;
      final results = await Future.wait<dynamic>([
        Supabase.instance.client
            .from('order_purchase_items_v2')
            .select('id, original_name, original_price_cents, original_qty, status, actual_name, actual_price_cents, actual_qty')
            .eq('order_id', orderId)
            .order('created_at', ascending: true),
        Supabase.instance.client
            .from('order_receipts_v2')
            .select('driver_typed_total_cents, reimbursement_status')
            .eq('order_id', orderId)
            .maybeSingle(),
      ]);
      if (mounted) {
        setState(() {
          _items = List<Map<String, dynamic>>.from(results[0] as List);
          _receipt = results[1] as Map<String, dynamic>?;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  int _unavailableCreditCents() {
    if (_items == null) return 0;
    var sum = 0;
    for (final it in _items!) {
      if (it['status'] == 'unavailable') {
        final p = (it['original_price_cents'] as int?) ?? 0;
        final q = (it['original_qty'] as int?) ?? 1;
        sum += p * q;
      }
    }
    return sum;
  }

  // BUG #3 (2026-05-13) — soma real dos itens efectivamente comprados
  // (status purchased/replaced). Distingue do `driver_typed_total_cents` que
  // é o valor digitado pelo estafeta (auditoria).
  int _purchasedItemsTotalCents() {
    if (_items == null) return 0;
    var sum = 0;
    for (final it in _items!) {
      final status = it['status'] as String?;
      if (status != 'purchased' && status != 'replaced') continue;
      final price = (it['actual_price_cents'] as int?) ??
          (it['original_price_cents'] as int? ?? 0);
      final qty = (it['actual_qty'] as int?) ??
          (it['original_qty'] as int? ?? 0);
      sum += price * qty;
    }
    return sum;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Card(
        color: AppTheme.cardBg,
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    final items = _items ?? const <Map<String, dynamic>>[];
    final creditCents = _unavailableCreditCents();

    return Card(
      color: AppTheme.cardBg,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.shopping_basket, color: AppTheme.secondary),
                const SizedBox(width: 8),
                Text(
                  'Compra detalhada'.tr,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (items.isEmpty)
              Text(
                'À espera que o estafeta conclua a compra na loja…'.tr,
                style: TextStyle(color: context.tema.pedra600),
              )
            else
              ...items.map(_itemRow),
            // BUG B (2026-05-13) — mostrar saco como linha na lista quando
            // bagCount > 0. Usa bagFee/bagCount para preco unitario (mercado
            // €0.10 cada; restaurante €0.30 fixo logo bagCount=1).
            if (widget.order.bagCount > 0 && widget.order.bagFee > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.shopping_bag_outlined,
                        color: AppTheme.secondary, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      // 23/11/2026: a embalagem da loja tem nome próprio.
                      child: SacoOuEmbalagem(
                        restaurantId: widget.order.restaurantId,
                        bagFee: widget.order.bagFee,
                        builder: (context, embalagem) => Text(
                          embalagem
                              ? 'Embalagem'.tr
                              : '🛍️ Saco plástico — {0}× {1} €'.trArgs([widget.order.bagCount, (widget.order.bagFee / widget.order.bagCount).toStringAsFixed(2).replaceAll('.', ',')]),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    Text(
                      eur(widget.order.bagFee),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            if (creditCents > 0) ...[
              const Divider(height: 24),
              Row(
                children: [
                  const Icon(Icons.account_balance_wallet,
                      size: 18, color: AppTheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Crédito por items indisponíveis'.tr,
                      style: TextStyle(color: context.tema.pedra700),
                    ),
                  ),
                  Text(
                    // app-15-11: formato de Portugal ("+1,20 €")
                    '+${eurCents(creditCents)}',
                    style: const TextStyle(
                      color: AppTheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Foi adicionado ao seu saldo livre (Carteira).'.tr,
                style: TextStyle(fontSize: 12, color: context.tema.pedra600),
              ),
            ],
            if (_receipt != null) ...[
              const Divider(height: 24),
              // BUG C (2026-05-13) — "Total digitado pelo estafeta" foi
              // removido daqui (era exposto ao cliente por engano). Mantem-se
              // apenas no ecra do estafeta (auditoria interna).
              Row(
                children: [
                  Icon(Icons.shopping_basket,
                      size: 18, color: context.tema.pedra700),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Soma dos itens'.tr,
                      style: TextStyle(color: context.tema.pedra700),
                    ),
                  ),
                  Text(
                    eur((_purchasedItemsTotalCents() / 100)),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _itemRow(Map<String, dynamic> it) {
    final status = (it['status'] as String?) ?? 'pending';
    final name = (it['original_name'] as String?) ?? '';
    final actualName = it['actual_name'] as String?;
    final actualPriceCents = it['actual_price_cents'] as int?;
    final originalPriceCents = (it['original_price_cents'] as int?) ?? 0;
    final qty = (it['original_qty'] as int?) ?? 1;
    // app-15-11: já vem formatado como em Portugal ("2,35 €")
    final priceEur = eurCents(originalPriceCents);
    final actualEur =
        actualPriceCents != null ? eurCents(actualPriceCents) : null;

    final (icon, color, label, subtitle) = _statusMeta(
      status: status,
      actualName: actualName,
      actualEur: actualEur,
      originalEur: priceEur,
      qty: qty,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  status == 'added' && actualName != null ? actualName : name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 13,
                      color: status == 'unavailable'
                          ? context.tema.pedra700
                          : color,
                    ),
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(context.tema.raioMd),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  (IconData, Color, String, String) _statusMeta({
    required String status,
    required String? actualName,
    required String? actualEur,
    required String originalEur,
    required int qty,
  }) {
    switch (status) {
      case 'purchased':
        return (
          Icons.check_circle,
          AppColors.primary,
          'COMPRADO',
          '${qty}× · $originalEur',
        );
      case 'unavailable':
        return (
          Icons.cancel,
          const Color(0xFFC62828),
          'INDISPONÍVEL'.tr,
          'Não disponível — {0} creditados ao saldo'.trArgs([originalEur]),
        );
      case 'replaced':
        final byPart = actualName != null ? ' por "$actualName"' : '';
        final priceEur = actualEur ?? originalEur;
        return (
          Icons.swap_horiz,
          AppColors.info,
          'SUBSTITUÍDO'.tr,
          'Substituído{0} · {1}'.trArgs([byPart, priceEur]),
        );
      case 'added':
        return (
          Icons.add_circle,
          AppColors.accent,
          'ADICIONADO',
          'Adicionado pelo estafeta · {0}'.trArgs([actualEur ?? "?"]),
        );
      default:
        return (
          Icons.radio_button_unchecked,
          Colors.grey.shade600,
          'PENDENTE',
          '${qty}× · $originalEur',
        );
    }
  }
}
