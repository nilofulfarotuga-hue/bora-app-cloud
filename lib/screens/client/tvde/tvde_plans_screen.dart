import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../config/app_colors.dart';
import '../../../config/app_spacing.dart';
import '../../../config/bora_tema.dart';
import '../../../models/tvde_subscription.dart';
import '../../../services/payment_service.dart';
import '../../../stores/tvde_store.dart';
import '../../../utils/euros.dart';
import '../../../widgets/bora/bora.dart';
import '../reservation/reservation_payment_method_sheet.dart';
import '../../../widgets/checkout_legal_notice.dart';
import 'plan_mbway_waiting_dialog.dart';

import '../../../l10n/tr.dart';

/// TVDE — Planos de assinatura + contador diário. [Item A] o cliente PAGA o
/// plano por cartão (Stripe, Edge Function isolada tvde-plan-payment) e a
/// subscrição ativa-se automaticamente. O admin também pode conceder
/// (admin_grant_subscription) — os dois caminhos coexistem.
class TvdePlansScreen extends StatefulWidget {
  const TvdePlansScreen({super.key});

  @override
  State<TvdePlansScreen> createState() => _TvdePlansScreenState();
}

class _TvdePlansScreenState extends State<TvdePlansScreen> {
  // Planos SEGUNDA A SEXTA (2 corridas/dia útil) — espelha admin_grant_subscription
  // e tvde_activate_paid_subscription no backend. Só o preço vem de lá em runtime;
  // o total de corridas é fixo pela regra do plano (5/10/22 dias úteis × 2).
  static const _ridesTotal = {'semanal': 10, 'quinzenal': 20, 'mensal': 44};
  static const _period = {'semanal': 'semana', 'quinzenal': '15 dias', 'mensal': 'mês'};

  /// plano → preço em cêntimos (via RPC tvde_plan_price_cents). null = a carregar.
  Map<String, int>? _priceCents;

  /// F5 (2026-08-16): retry do preço — fim do "A carregar…" eterno.
  Timer? _priceRetry;

  /// plano → id DESTA compra. Vai como chave de idempotência até à Stripe: se o
  /// pedido se perder na rede e for repetido, volta o MESMO PaymentIntent em vez
  /// de nascer uma segunda cobrança. No MB Way isso seria um segundo pedido no
  /// telemóvel do cliente, e dois aprovados eram dois pagamentos.
  ///
  /// Guardado por plano e não gerado à chamada: uma repetição da MESMA compra
  /// (folha cancelada, voltar atrás e tentar outra vez) tem de levar o MESMO id.
  /// Apaga-se ao concluir, para a compra seguinte do mesmo plano nascer com id
  /// novo. Sair do ecrã também limpa — é a saída natural se um dia o preço mudar
  /// a meio de uma repetição.
  final Map<String, String> _idDaCompra = {};

  String _idDaCompraDe(String plan) =>
      _idDaCompra.putIfAbsent(plan, () => const Uuid().v4());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<TvdeStore>().loadSubscription();
      context.read<TvdeStore>().loadPlanRequest();
    });
    _loadPrices();
  }

  @override
  void dispose() {
    _priceRetry?.cancel();
    super.dispose();
  }

  Future<void> _loadPrices() async {
    final store = context.read<TvdeStore>();
    // F5 (2026-08-16): antes, uma RPC a falhar (throw) deixava o ecrã em
    // "A carregar…" para sempre; e uma RPC a devolver null virava preço 0 com
    // o mapa NÃO-null — botão Aderir ATIVO com o label ainda "A carregar…".
    // Agora: qualquer preço em falta/<=0 ⇒ mapa fica null (botão desativado)
    // e tenta de novo sozinho a cada 8s enquanto o ecrã estiver aberto.
    List<int?> results;
    try {
      results = await Future.wait([
        store.planPriceCents('semanal'),
        store.planPriceCents('quinzenal'),
        store.planPriceCents('mensal'),
      ]);
    } catch (e) {
      debugPrint('[TvdePlans] _loadPrices falhou: $e');
      results = const [null, null, null];
    }
    if (!mounted) return;
    final ok = results.every((c) => c != null && c > 0);
    setState(() {
      _priceCents = ok
          ? {
              'semanal': results[0]!,
              'quinzenal': results[1]!,
              'mensal': results[2]!,
            }
          : null;
    });
    if (!ok) {
      _priceRetry?.cancel();
      _priceRetry = Timer(const Duration(seconds: 8), _loadPrices);
    }
  }

  String _priceLabel(String plan) {
    final cents = _priceCents?[plan];
    if (cents == null || cents <= 0) return 'A carregar…'.tr;
    final v = cents / 100;
    // app-15-11: formato de Portugal ("30 €" ou "29,90 €")
    final euros = v == v.roundToDouble() ? '${v.toStringAsFixed(0)} €' : eur(v);
    return '$euros / ${_period[plan]}';
  }

  String _detailLabel(String plan) =>
      '{0} corridas · Segunda a Sexta · 2 por dia útil'.trArgs([_ridesTotal[plan]]);

  /// [Item A] Cliente adere pagando por **cartão OU MB Way** (dinheiro NÃO é
  /// permitido no plano). Reaproveita o MESMO picker das Reservas/Serviços
  /// (`ReservationPaymentMethodSheet`) e, no MB Way, o mesmo padrão server-confirm
  /// + poll. A subscrição ativa-se automaticamente (a Edge Function isolada
  /// `tvde-plan-payment` verifica o PI na Stripe — sem tocar no webhook).
  /// [Pedido duplicado · 04/10] Trava PRÓPRIA do "Aderir" (PADRAO_BORA 3.13):
  /// antes o botão só dependia do `store.busy` global.
  bool _aderindo = false;

  Future<void> _aderir(String plan, String label, double priceEur) async {
    if (_aderindo) return;
    setState(() => _aderindo = true);
    try {
      await _aderirInner(plan, label, priceEur);
    } finally {
      if (mounted) setState(() => _aderindo = false);
    }
  }

  Future<void> _aderirInner(String plan, String label, double priceEur) async {
    if (kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('O pagamento do plano está disponível na app móvel.'.tr)));
      return;
    }

    // Picker cartão/MB Way (sem dinheiro) — reaproveitado das Reservas.
    final choice = await showModalBottomSheet<ReservationPaymentChoice>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ReservationPaymentMethodSheet(
        amountEur: priceEur,
        title: label,
        legalKind: CheckoutLegalKind.servico,
      ),
    );
    if (choice == null || !mounted) return;

    final store = context.read<TvdeStore>();
    final messenger = ScaffoldMessenger.of(context);
    // O id nasce aqui, DEPOIS de o cliente escolher como paga e ANTES de o
    // pedido sair. Se ele repetir a mesma compra, leva o mesmo id.
    final requestId = _idDaCompraDe(plan);

    // ── MB Way ──────────────────────────────────────────────────────────────
    if (choice.method == ReservationPaymentMethod.mbway) {
      final created = await store.createPlanPaymentMbway(
          plan, choice.mbwayPhone!, requestId: requestId);
      if (!mounted) return;
      if (created == null) {
        messenger.showSnackBar(SnackBar(
            content: Text('Não foi possível iniciar o MBWay. Confirma o número e tenta de novo.'.tr)));
        return;
      }
      final ok = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PlanMbwayWaitingDialog(
          plan: plan,
          paymentIntentId: created['paymentIntentId'] as String,
          amount: priceEur,
        ),
      );
      if (!mounted) return;
      // Compra concluída: o id morre aqui, para a próxima compra deste plano
      // nascer com um id novo em vez de reusar o PaymentIntent já pago.
      if (ok == true) _idDaCompra.remove(plan);
      messenger.showSnackBar(SnackBar(
          content: Text(ok == true
              ? 'Plano ativo! Já podes usar as corridas incluídas.'.tr
              : 'Não recebemos a confirmação MBWay. Se pagaste, reabre os Planos; senão tenta de novo.'.tr)));
      return;
    }

    // ── Cartão (Stripe) ─────────────────────────────────────────────────────
    // 1) Cria o PaymentIntent do plano (Edge Function isolada).
    final created = await store.createPlanPayment(plan, requestId: requestId);
    if (!mounted) return;
    if (created == null) {
      messenger.showSnackBar(SnackBar(
          content: Text('Não foi possível iniciar o pagamento. Tenta de novo.'.tr)));
      return;
    }

    // 2) Folha de pagamento Stripe (cartão). Lança em cancelamento/erro.
    try {
      await PaymentService().processPayment(created['clientSecret'] as String);
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
          content: Text('Pagamento não concluído.'.tr)));
      return;
    }

    // 3) Ativa a subscrição — a Edge Function reverifica o PI na Stripe.
    try {
      await store.activatePlan(plan, created['paymentIntentId'] as String);
      if (!mounted) return;
      // Pago e activo: o id morre aqui (ver nota em [_idDaCompra]).
      _idDaCompra.remove(plan);
      messenger.showSnackBar(SnackBar(
          content: Text('Plano ativo! Já podes usar as corridas incluídas.'.tr)));
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
          content: Text('O pagamento foi feito, mas a ativação falhou. Reabre os Planos para confirmar, ou contacta o suporte.'.tr)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<TvdeStore>();
    final sub = store.subscription;
    final pending = store.planRequestStatus == 'pendente';

    return Scaffold(
      appBar: BoraScreenAppBar(title: 'Planos'.tr),
      body: ListView(
        padding: EdgeInsets.fromLTRB(Spacing.lg, Spacing.lg, Spacing.lg,
            BoraBottomActionBar.folgaInferior(context)),
        children: [
          if (sub != null) _ActiveSubscription(sub: sub, dailyUsed: store.dailyUsed),
          if (sub != null) const SizedBox(height: Spacing.lg),
          if (pending) ...[
            _PendingBanner(),
            const SizedBox(height: Spacing.lg),
          ],
          Text('Planos disponíveis'.tr,
              style: TextStyle(
                  fontWeight: FontWeight.w700, color: context.tema.texto)),
          const SizedBox(height: Spacing.sm),
          const _WeekdayNotice(),
          const SizedBox(height: Spacing.sm),
          _PlanCard(
            title: 'Plano Semanal'.tr,
            price: _priceLabel('semanal'),
            detail: _detailLabel('semanal'),
            onAderir: pending || _aderindo || _priceCents == null
                ? null
                : () => _aderir(
                    'semanal', 'Plano Semanal'.tr, _priceCents!['semanal']! / 100),
          ),
          _PlanCard(
            title: 'Plano Quinzenal'.tr,
            price: _priceLabel('quinzenal'),
            detail: _detailLabel('quinzenal'),
            onAderir: pending || _aderindo || _priceCents == null
                ? null
                : () => _aderir('quinzenal', 'Plano Quinzenal'.tr,
                    _priceCents!['quinzenal']! / 100),
          ),
          _PlanCard(
            title: 'Plano Mensal'.tr,
            price: _priceLabel('mensal'),
            detail: _detailLabel('mensal'),
            onAderir: pending || _aderindo || _priceCents == null
                ? null
                : () => _aderir(
                    'mensal', 'Plano Mensal'.tr, _priceCents!['mensal']! / 100),
          ),
        ],
      ),
    );
  }
}

class _PendingBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        color: context.tema.marcaLavada,
        borderRadius: BorderRadius.circular(context.tema.raioMd + 2),
      ),
      child: Row(
        children: [
          Icon(Icons.hourglass_top, color: context.tema.marcaTexto),
          const SizedBox(width: Spacing.md),
          Expanded(
            child: Text(
              'Pedido de adesão enviado. A equipa Bora vai ativar o teu plano em breve.'.tr,
              style: TextStyle(color: context.tema.textoSecundario, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

/// Aviso fixo: os planos só cobrem Segunda a Sexta (2 corridas/dia útil).
/// Fim de semana fica de fora — nesses dias o cliente paga a tarifa normal.
class _WeekdayNotice extends StatelessWidget {
  const _WeekdayNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        color: context.tema.marcaLavada,
        borderRadius: BorderRadius.circular(context.tema.raioMd + 2),
      ),
      child: Row(
        children: [
          Icon(Icons.event_available, color: context.tema.marcaTexto),
          const SizedBox(width: Spacing.md),
          Expanded(
            child: Text(
              'Válido Segunda a Sexta. Aos fins de semana (sábado e domingo) as corridas não são cobertas pelo plano — paga-se a tarifa normal.'.tr,
              style: TextStyle(color: context.tema.textoSecundario, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveSubscription extends StatelessWidget {
  const _ActiveSubscription({required this.sub, required this.dailyUsed});
  final TvdeSubscription sub;
  final int dailyUsed;

  @override
  Widget build(BuildContext context) {
    final remainingToday = (sub.dailyIncluded - dailyUsed).clamp(0, sub.dailyIncluded);
    return Container(
      padding: const EdgeInsets.all(Spacing.lg),
      decoration: BoxDecoration(
        gradient: AppColors.headerGradient,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.card_membership, color: context.tema.sobreMarca),
              const SizedBox(width: Spacing.sm),
              Text(sub.planLabel,
                  style: TextStyle(
                      color: context.tema.sobreMarca,
                      fontSize: 18,
                      fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 2),
          Text('Segunda a Sexta · fim de semana não incluído'.tr,
              style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
          const SizedBox(height: Spacing.md),
          _row('Hoje'.tr, '{0} de {1} corridas restantes'.trArgs([remainingToday, sub.dailyIncluded])),
          const SizedBox(height: 4),
          _row('Plano'.tr, '{0} de {1} corridas restantes'.trArgs([sub.ridesLeft, sub.ridesTotal])),
        ],
      ),
    );
  }

  Widget _row(String k, String v) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(k, style: const TextStyle(color: Colors.white70)),
          Text(v,
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w600)),
        ],
      );
}

class _PlanCard extends StatelessWidget {
  const _PlanCard(
      {required this.title,
      required this.price,
      required this.detail,
      this.onAderir});
  final String title;
  final String price;
  final String detail;
  final VoidCallback? onAderir;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: Spacing.sm),
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioMd + 2),
        border: Border.all(color: context.tema.divisor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title,
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: context.tema.texto)),
              Text(price,
                  style: TextStyle(
                      fontWeight: FontWeight.w700, color: context.tema.marcaTexto)),
            ],
          ),
          const SizedBox(height: 4),
          Text(detail,
              style: TextStyle(fontSize: 12, color: context.tema.textoSuave)),
          const SizedBox(height: Spacing.sm),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onAderir,
              icon: const Icon(Icons.add_card, size: 18),
              label: Text('Quero aderir'.tr),
              style: OutlinedButton.styleFrom(
                foregroundColor: context.tema.marcaTexto,
                side: BorderSide(color: context.tema.marcaTexto),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(context.tema.raioMd)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
