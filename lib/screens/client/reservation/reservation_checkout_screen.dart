import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
// `flutter_stripe` exporta `Card` que colide com Material `Card`.
import 'package:flutter_stripe/flutter_stripe.dart' hide Card;
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../config/ios_launch_flags.dart';

import '../../../config/bora_tema.dart';
import '../../../services/folha_cartao.dart';
import '../../../services/stripe_contas.dart';
import '../../../services/payment_service.dart';
import '../../../services/saved_card_checkout.dart';
import '../../../stores/reservation_store.dart';
import '../../../widgets/bora/bora_screen_app_bar.dart';
import '../../../widgets/checkout_legal_notice.dart';
import '../../complete_profile_screen.dart' show garantirContactoDoCliente;
import 'reservation_mbway_waiting_dialog.dart';
import 'reservation_payment_method_sheet.dart';

import '../../../l10n/tr.dart';

/// Reservas PRO F3.B — checkout reserva com pré-pagamento Stripe €3.
/// Cria PaymentIntent via Edge Fn `create-reservation-payment-intent` v3,
/// abre Payment Sheet (padrão canónico BORA APP), confirma RPC F2.
class ReservationCheckoutScreen extends StatefulWidget {
  const ReservationCheckoutScreen({
    super.key,
    required this.restaurantId,
    required this.restaurantName,
    required this.selectedDateTime,
    required this.partySize,
    this.restaurantPhotoUrl,
  });

  final String restaurantId;
  final String restaurantName;
  final String? restaurantPhotoUrl;
  final DateTime selectedDateTime;
  final int partySize;

  @override
  State<ReservationCheckoutScreen> createState() =>
      _ReservationCheckoutScreenState();
}

/// Mapping ocasiao DB key -> label PT-PT.
/// Omite 'first_date' e 'other' — UX simplification (usa campo `notes`).
const Map<String?, String> kOccasionOptions = <String?, String>{
  null: 'Não especificar',
  'birthday': 'Aniversário',
  'romantic': 'Romântico',
  'business': 'Negócios',
  'family': 'Família',
  'celebration': 'Celebração',
};

class _ReservationCheckoutScreenState extends State<ReservationCheckoutScreen> {
  final _notesCtrl = TextEditingController();
  final _specialRequestsCtrl = TextEditingController();
  String? _selectedOccasion;
  bool _processing = false;

  @override
  void dispose() {
    _notesCtrl.dispose();
    _specialRequestsCtrl.dispose();
    super.dispose();
  }

  /// Concatena ocasião + pedidos especiais + notas numa única string `notes`
  /// (Edge Fn não aceita campos separados — F3.B ajuste).
  ///
  /// Os rótulos ficam SEMPRE em português, mesmo com a app em inglês: esta
  /// string não é para o cliente ler — vai gravada no pedido e quem a lê é o
  /// restaurante (PT-PT) e o painel admin (PT-BR).
  String? _buildCombinedNotes() {
    final parts = <String>[];
    if (_selectedOccasion != null) {
      final label = kOccasionOptions[_selectedOccasion];
      if (label != null) parts.add('Ocasião: $label');
    }
    final special = _specialRequestsCtrl.text.trim();
    if (special.isNotEmpty) {
      parts.add('Pedidos especiais: $special');
    }
    final notes = _notesCtrl.text.trim();
    if (notes.isNotEmpty) {
      parts.add('Notas: $notes');
    }
    if (parts.isEmpty) return null;
    return parts.join('\n\n');
  }

  /// Constante hard-coded conservadora — preço default do prepagamento.
  /// Server (Edge Fn) é a fonte de verdade via platform_settings, mas
  /// o bottom sheet é UX-only; o valor real cobrado é o que o servidor decidir.
  static const double _kReservationPrepaymentEur = 3.0;

  Future<void> _onConfirmAndPay() async {
    if (_processing) return;
    // 28/11/2026 (Danilo): sem telemóvel não há reserva — o passo "Falta só
    // isto" antes de escolher o pagamento (o servidor recusa SEM_TELEFONE).
    final contactoOk =
        await garantirContactoDoCliente(context, categoria: 'reserva');
    if (!contactoOk || !mounted) return;

    // 1) Bottom sheet: escolha de método (Card | MBWay), sem Cash.
    final choice = await showModalBottomSheet<ReservationPaymentChoice>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const ReservationPaymentMethodSheet(
        amountEur: _kReservationPrepaymentEur,
      ),
    );
    if (choice == null || !mounted) return;

    setState(() => _processing = true);
    try {
      if (choice.method == ReservationPaymentMethod.card) {
        await _payWithCard();
      } else {
        await _payWithMbway(choice.mbwayPhone!);
      }
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _payWithCard() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    // Lido ANTES do primeiro await — o gate biometrico e assincrono e o
    // context nao pode ser usado depois dele.
    final reservationStore = context.read<ReservationStore>();
    // Hoisted p/ o catch poder limpar a reserva orfa pending_payment quando o
    // cliente abre a PaymentSheet e volta sem pagar (2026-08-16 — mesmo padrao
    // do reservation_flow_screen; sem isto a orfa ficava na lista do cliente).
    String? reservationId;
    String? paymentIntentId;
    try {
      // Carteira Unica (2026-07-21): resolve o cartao padrao e pede
      // digital/rosto ANTES de criar o PaymentIntent — nada e cobrado se o
      // cliente recusar.
      final auth = await SavedCardCheckout.instance.authorize(
          context: context, amountEur: _kReservationPrepaymentEur);
      if (auth.cancelled) {
        if (!mounted) return;
        messenger.showSnackBar(SnackBar(
            content: Text('Pagamento cancelado. Não foi cobrado nada.'.tr)));
        return;
      }

      // a) Criar PaymentIntent (notes combinado). Edge Fn v9 → payment_method_types: ['card'].
      final pi = await reservationStore.createReservationPaymentIntent(
        restaurantId: widget.restaurantId,
        people: widget.partySize,
        reservedFor: widget.selectedDateTime,
        combinedNotes: _buildCombinedNotes(),
        savedPmId: auth.savedPmId,
      );

      // Edge Fn shape: clientSecret (camel) + reservation_id (snake).
      final clientSecret = pi['clientSecret'] as String?;
      reservationId = pi['reservation_id'] as String?;
      paymentIntentId = pi['paymentIntentId'] as String?;
      if (clientSecret == null || reservationId == null) {
        throw Exception('Resposta inválida do servidor.');
      }

      if (auth.usesSavedCard) {
        // Cartao guardado: o PI ja foi confirmado off_session no servidor. So
        // abrimos o sheet se o banco exigir 3DS (requiresAction).
        final ok = await PaymentService().confirmSavedCardPayment(
          clientSecret: clientSecret,
          requiresAction: (pi['requiresAction'] as bool?) ?? false,
          publishableKey: StripeContas.chaveDaResposta(pi),
        );
        if (!ok) {
          if (!mounted) return;
          messenger.showSnackBar(SnackBar(
              content: Text(
                  'Pagamento com cartão guardado não foi concluído. Tenta de novo.'.tr)));
          return;
        }
      } else {
        // b) Inicializar Payment Sheet — PADRÃO CANÓNICO BORA APP.
        // b+c) Preparar e apresentar — porta única (folha_cartao.dart, 2026-10-03).
        // [04/10/2026] Na web a folha nativa não existe (rebentava antes de
        // cobrar e a reserva ficava órfã em `pending_payment`). Vai pelo
        // checkout web: a reserva já está criada e quem a confirma é o
        // `stripe-webhook`, mesmo que a página morra a meio.
        if (kIsWeb) {
          await PaymentService().processPayment(
            clientSecret,
            vertical: 'reserva_mesa',
            referenciaId: reservationId,
            publishableKey: StripeContas.chaveDaResposta(pi),
          );
        } else {
          await apresentarFolhaCartao(
            publishableKey: StripeContas.chaveDaResposta(pi), // duas contas
            SetupPaymentSheetParameters(
              paymentIntentClientSecret: clientSecret,
              merchantDisplayName: 'BORA APP'.tr,
              style: ThemeMode.system,
              billingDetailsCollectionConfiguration:
                  const BillingDetailsCollectionConfiguration(
                name: CollectionMode.always,
              ),
              applePay: boraApplePay,
              googlePay: const PaymentSheetGooglePay(
                merchantCountryCode: 'PT',
                currencyCode: 'EUR',
                testEnv: false,
              ),
            ),
            vertical: 'reserva_mesa',
            referenciaId: reservationId,
          );
        }
      }

      // d) Sucesso — confirmar via RPC fallback.
      if (!mounted) return;
      await context
          .read<ReservationStore>()
          .confirmReservationPayment(reservationId);

      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Reserva pendente! O parceiro confirma em breve.'.tr),
          backgroundColor: context.tema.sucesso,
        ),
      );
      navigator.popUntil((route) => route.isFirst);
    } on StripeException catch (e) {
      final isCanceled = e.error.code == FailureCode.Canceled;
      if (isCanceled && reservationId != null && paymentIntentId != null) {
        // Cancelamento intencional — limpar a reserva orfa pending_payment
        // (best-effort; o webhook faz cleanup quando o Stripe cancelar o PI).
        try {
          await Supabase.instance.client
              .rpc('cancel_orphan_reservation', params: {
            'p_reservation_id': reservationId,
            'p_payment_intent_id': paymentIntentId,
            'p_reason': 'user_canceled',
          });
        } catch (_) {}
      }
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            isCanceled ? 'Pagamento cancelado' : 'Erro no pagamento. Tenta de novo.',
          ),
          backgroundColor: isCanceled ? context.tema.nota : context.tema.erroVivo,
        ),
      );
    } catch (e) {
      // [04/10] Na web o cancelamento não é uma StripeException: sem isto a
      // reserva ficava órfã em `pending_payment`.
      if (kIsWeb && reservationId != null && paymentIntentId != null) {
        try {
          await Supabase.instance.client
              .rpc('cancel_orphan_reservation', params: {
            'p_reservation_id': reservationId,
            'p_payment_intent_id': paymentIntentId,
            'p_reason': 'user_canceled',
          });
        } catch (_) {}
      }
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      messenger.showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: context.tema.erroVivo),
      );
    }
  }

  Future<void> _payWithMbway(String phone) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      // a) Criar reserva pending_payment + PI MBWay server-confirmed.
      //    Stripe envia push à app MBWay imediatamente.
      final pi = await context
          .read<ReservationStore>()
          .createMbwayReservationPaymentIntent(
            restaurantId: widget.restaurantId,
            people: widget.partySize,
            reservedFor: widget.selectedDateTime,
            mbwayPhone: phone,
            combinedNotes: _buildCombinedNotes(),
          );

      final reservationId = pi['reservation_id'] as String?;
      final amountCents = (pi['amount_cents'] as num?)?.toInt() ?? 300;
      if (reservationId == null) {
        throw Exception('Resposta inválida do servidor.');
      }

      if (!mounted) return;

      // b) Dialog de espera: poll a reservations.status até pending ou timeout.
      final paid = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (_) => ReservationMBWayWaitingDialog(
              reservationId: reservationId,
              amount: amountCents / 100.0,
            ),
          ) ??
          false;

      if (!mounted) return;
      if (!paid) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Pagamento MBWay não confirmado ou expirou.'.tr),
            backgroundColor: context.tema.erroVivo,
          ),
        );
        return;
      }

      // c) RPC fallback idempotente — webhook pode já ter confirmado,
      //    nesse caso a RPC falha mas o pagamento já foi processado.
      try {
        await context
            .read<ReservationStore>()
            .confirmReservationPayment(reservationId);
      } catch (_) {
        // Webhook já confirmou — não é erro para o utilizador.
      }

      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Reserva submetida! O pagamento MB Way está a ser processado.'.tr,
          ),
          backgroundColor: context.tema.sucesso,
        ),
      );
      navigator.popUntil((route) => route.isFirst);
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      messenger.showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: context.tema.erroVivo),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Confirmar reserva'.tr),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildSummaryCard(),
                    const SizedBox(height: 16),
                    _buildOptionsCard(),
                    const SizedBox(height: 16),
                    _buildTermsCard(),
                  ],
                ),
              ),
            ),
            SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // DL 24/2014 (ronda-fecho 2026-09-22): valor numa linha,
                  // aviso legal por baixo (reserva = data certa, art. 17.º) e
                  // o botão diz "obrigação de pagar" (art. 5.º, n.º 2).
                  Text(
                    'Pagar €3 e reservar'.tr,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: context.tema.texto,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const CheckoutLegalNotice(kind: CheckoutLegalKind.marcacao),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: _processing ? null : _onConfirmAndPay,
                    style: FilledButton.styleFrom(
                      backgroundColor: context.tema.acao,
                      foregroundColor: context.tema.sobreAcao,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: _processing
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: context.tema.sobreAcao,
                            ),
                          )
                        : const Icon(Icons.lock),
                    // Duas linhas centradas se não couber a 360 px — nunca
                    // encolher a letra.
                    label: Text(
                      'Encomenda com obrigação de pagar'.tr,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard() {
    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 64,
                height: 64,
                child: (widget.restaurantPhotoUrl != null &&
                        widget.restaurantPhotoUrl!.isNotEmpty)
                    ? Image.network(
                        widget.restaurantPhotoUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _photoFallback(),
                        loadingBuilder: (_, child, prog) =>
                            prog == null ? child : _photoFallback(),
                      )
                    : _photoFallback(),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.restaurantName,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: context.tema.texto,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _formatDateTimePt(widget.selectedDateTime),
                    style: TextStyle(
                      fontSize: 13,
                      color: context.tema.textoSecundario,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.partySize == 1
                        ? '1 pessoa'
                        : '${widget.partySize} pessoas',
                    style: TextStyle(
                      fontSize: 13,
                      color: context.tema.textoSecundario,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _photoFallback() => Container(
        color: context.tema.superficie,
        alignment: Alignment.center,
        child: Icon(
          Icons.restaurant_outlined,
          color: context.tema.marcaTexto,
          size: 28,
        ),
      );

  Widget _buildOptionsCard() {
    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Detalhes (opcionais)'.tr,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: context.tema.texto,
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: _selectedOccasion,
              decoration: InputDecoration(
                labelText: 'Ocasião'.tr,
                border: const OutlineInputBorder(),
              ),
              items: kOccasionOptions.entries
                  .map((e) => DropdownMenuItem<String?>(
                        value: e.key,
                        child: Text(e.value),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _selectedOccasion = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _specialRequestsCtrl,
              maxLength: 200,
              decoration: InputDecoration(
                labelText: 'Pedidos especiais'.tr,
                hintText: 'Mesa silenciosa, cadeira bebé...'.tr,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _notesCtrl,
              maxLines: 3,
              maxLength: 500,
              decoration: InputDecoration(
                labelText: 'Notas'.tr,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTermsCard() {
    return Card(
      elevation: 0,
      color: context.tema.superficie,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Como funciona o pré-pagamento'.tr,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: context.tema.texto,
              ),
            ),
            const SizedBox(height: 8),
            _TermLine(text: '€3 retidos no cartão para garantir reserva.'.tr),
            _TermLine(text: '   • €1 taxa de serviço Bora App.'.tr),
            _TermLine(text: '   • €2 crédito para usar no restaurante.'.tr),
            _TermLine(text: 'Reembolso 100% se cancelares até 2h antes.'.tr),
            _TermLine(
                isWarning: true,
                text:
                    'Após esse limite, €3 não reembolsável (política do restaurante).'.tr),
            _TermLine(
                isWarning: true,
                text: 'Se não apareceres, €3 ficam para o restaurante.'.tr),
          ],
        ),
      ),
    );
  }

  static String _formatDateTimePt(DateTime dt) {
    const weekdays = [
      'Segunda',
      'Terça',
      'Quarta',
      'Quinta',
      'Sexta',
      'Sábado',
      'Domingo',
    ];
    const months = [
      'Janeiro',
      'Fevereiro',
      'Março',
      'Abril',
      'Maio',
      'Junho',
      'Julho',
      'Agosto',
      'Setembro',
      'Outubro',
      'Novembro',
      'Dezembro',
    ];
    final wd = weekdays[(dt.weekday - 1).clamp(0, 6)];
    final mo = months[(dt.month - 1).clamp(0, 11)];
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$wd, ${dt.day} de $mo • $hh:$mm';
  }
}

class _TermLine extends StatelessWidget {
  const _TermLine({required this.text, this.isWarning = false});
  final String text;

  /// Linhas de penalização usam ícone neutro — um visto verde ao lado de
  /// "€3 não reembolsável" comunicava o oposto da política.
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isWarning ? Icons.info_outline : Icons.check_circle,
            size: 16,
            color: isWarning ? context.tema.textoSuave : context.tema.marcaTexto,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                color: context.tema.textoSecundario,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
