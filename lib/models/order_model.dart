export 'order_service_type.dart';

import 'package:latlong2/latlong.dart';
import 'package:uuid/uuid.dart';

import 'cart_item.dart';
import 'order_service_type.dart';

// 10% = comissão VISÍVEL paga pelo parceiro (alinhado com
// platform_settings.partner_visible_commission_pct). Usado APENAS como
// fallback defensivo quando orders.platform_commission ainda não foi
// populado pela RPC. NÃO é os 20% totais (10 visível + 5 hidden markup +
// 5 service fee) — esses 20% misturam 3 camadas que não devem aparecer
// como um único valor no settlement do parceiro.
const double _partnerVisibleCommissionFallbackRate = 0.10;

enum OrderStatus {
  created,
  preparing,
  // BR §14.11 — takeaway only. Status do parceiro depois de marcar pronto;
  // cliente apresenta takeaway_pickup_code no balcão. Inserido entre
  // preparing e callingDriver para preservar semântica de comparações
  // `.index <= callingDriver.index` (mantém pedido takeaway como activo
  // até cliente levantar).
  readyForPickup,
  callingDriver,
  driverAccepted,
  pickedUp,
  onTheWay,
  delivered,
  rejected,
  cancelled,
}

enum OrderType {
  partnerRestaurant,
  nonPartnerPurchase,
  // BUG 7 (2026-05-15) — adicionados para cobrir todos os service_types.
  // .name é o que é gravado em orders.order_type (sem CHECK constraint em DB).
  takeaway,
  sendPackage,
  carryGroceries,
  // FAVORES (2026-06-15) — gravado como 'errand' em orders.order_type (matches
  // branch errand de create_order, que escreve order_type='errand').
  errand,
}

enum PaymentMethod {
  card,
  mbway,
  cash,
}

/// Texto do servidor para "valor reservado no cartão, ainda por cobrar".
const String kPaymentStatusReservado = 'authorized';

enum PaymentStatus {
  pending, // awaiting payment confirmation
  paid, // fully settled
  failed, // payment failed
  refundPending, // reconciliation: surplus to return to client
  refunded, // backend processed the refund
  extraRequired, // reconciliation: shortfall to collect from client
}

class OrderModel {
  final String id;
  DateTime? driverOfferExpiresAt;
  final OrderServiceType serviceType;
  final double subtotal;
  final double deliveryFee;
  final double serviceFee;
  final double platformCommission;
  final double driverEarnings;
  final double distanceKm;
  final double deliveryPrice;
  final double total;
  final LatLng? pickupLocation;
  final LatLng? destination;
  final String? vendorName;
  /// orders.restaurant_id — UUID/text do parceiro (restaurant/supermarket).
  /// Use este campo (não vendorName) como subject_id em ratings partner.
  final String? restaurantId;
  /// orders.purchase_flow_version — 1=legacy v1, 2=novo fluxo storeShopping v2.
  /// UI client decide se mostra badges/breakdown novos com base neste campo.
  final int purchaseFlowVersion;
  final String? pickupAddress;
  final String? pickupStreet;
  final String? pickupCity;
  final String? pickupPostalCode;
  final String? dropoffAddress;
  final String? dropoffStreet;
  final String? dropoffCity;
  final String? dropoffPostalCode;
  final String? customerNotes;
  final bool isPartnerStore;

  /// True quando o pedido foi marcado como teste (admin/QA).
  /// Filtrado por defeito do painel admin para nao poluir metricas reais.
  /// Coluna DB: orders.is_test_order (BOOLEAN DEFAULT false).
  final bool isTestOrder;

  /// Missão maiores-18 (07/10/2026): o pedido tem produtos +18 (tabaco ou
  /// álcool) ou é um Favor que os pede. Coluna `orders.has_age_restricted`,
  /// posta ao nascer pelo trigger `trg_orders_maior_18_criacao` — a app só
  /// lê (nunca a envia em [toSupabase]). O estafeta tem de confirmar o
  /// documento (`driver_confirm_age_check`) antes de marcar "entregue".
  final bool hasAgeRestricted;
  final bool apartmentDelivery;
  final bool isDistanceEstimated;
  final bool requiresCar;
  final OrderType orderType;
  final PaymentMethod paymentMethod;
  // Mutable: updated by finalizePurchase reconciliation and processRefund/processExtraCharge.
  PaymentStatus paymentStatus;

  /// Reservar e cobrar depois (30/11/2026): o servidor diz `payment_status =
  /// 'authorized'` quando o cartão só tem o valor RESERVADO (ainda não cobrado;
  /// cobra-se quando o estafeta aceita). Para a app conta como pago — o cliente
  /// já fez a parte dele — por isso [paymentStatus] fica `paid`, e este sinal
  /// serve só para os ecrãs dizerem "reservado" e para o cancelamento saber
  /// que não há nada a devolver (a reserva é libertada).
  final bool cartaoSoReservado;
  String? paymentIntentId;
  final DateTime createdAt;
  final String? clientPhone;

  /// Original total computed at cart checkout — never overwritten after creation.
  final double estimatedTotal;

  /// Actual amount the driver spent at the store (non-partner orders only).
  double? finalPurchaseValue;

  /// Customer-facing total recalculated from [finalPurchaseValue] + fees.
  double? finalTotal;

  /// True once the driver has confirmed the real purchase value.
  bool isPurchaseFinalized;

  /// Estimated total pre-authorised at checkout (estimatedTotal × 1.15 buffer).
  /// Non-partner only — equals [estimatedTotal] for partner orders.
  double paymentBufferTotal;

  /// Positive amount to refund when [finalTotal] < [paymentBufferTotal].
  double? refundAmount;

  /// Refund destination chosen by the cliente at cancellation:
  ///   - 'wallet' → instant credit into client_wallets (free balance + tokens)
  ///   - 'stripe' → async refund via Stripe (5–10 business days)
  /// NULL when no cancellation has happened yet.
  String? refundMethod;

  /// Cents paid from the cliente's saldo Bora (free_balance_cents) at
  /// create_order. Stripe/MBWay charge = price*100 - walletAppliedCents.
  int walletAppliedCents;

  /// §18 v2: cents from a restaurant_menu_credits applied at create_order
  /// (cliente arrived at a previous reservation). Stripe charge subtracts it.
  int menuCreditAppliedCents;

  /// Cents pagos com tokens no create_order (`tokens_applied_value_cents`).
  /// 28/10 (missao-geral, C3): entra na conta do que o estafeta cobra.
  final int tokensAppliedValueCents;

  /// Cents cobrados no cartão/MB Way (`stripe_charge_cents`). Num pedido a
  /// dinheiro só é > 0 quando parte foi paga online (30/11/2026).
  final int stripeChargeCents;

  /// BUG #1 frontend (§54 / 2026-05-12) — cents da dívida prévia da wallet
  /// do cliente que é cobrada via este pedido. Populado pela RPC create_order
  /// quando v_wallet_balance_pre<0. Default 0. Driver UI em CASH cobra:
  /// totalToCollectCash = (cashTotalDue ?? finalTotal ?? total) + debtCollectedCents/100.
  final int debtCollectedCents;

  /// Positive extra charge when [finalTotal] > [paymentBufferTotal].
  double? extraChargeAmount;

  /// Total a cobrar em dinheiro ao cliente (cash + extras como sacos mercado).
  /// NULL = usar [finalTotal] como fallback. Preenchido apenas pela RPC
  /// `finalize_storeshopping_purchase` quando `payment_method=cash` e há extra
  /// (ex.: sacos mercado a €0.10/saco).
  double? cashTotalDue;

  /// pagar-na-loja (10/11/2026, business_rules 2.4.2): o que o estafeta faz na
  /// loja, decidido SÓ pelo servidor (`orders.loja_pagamento_estado`):
  /// `pagar_loja`, `ja_pago`, `fazer_compra`, `parceiro_chamou`, `ir_buscar`.
  /// null = pedido sem loja (favor, levar/enviar) ou ainda sem cálculo.
  /// Nunca se envia para o servidor — o gatilho recalcula.
  String? lojaPagamentoEstado;

  /// Preço de balcão que o estafeta paga à loja parceira na recolha
  /// (`orders.loja_pagar_valor`, só em `pagar_loja`; senão 0). A app só mostra.
  double lojaPagarValor;

  /// Items added by the driver during storeShopping (caso A: cliente
  /// pediu via chat; caso B: substituição de produto faltando). Each entry:
  /// `{name, price_base_cents, price_final_cents, qty, reason, added_at,
  /// added_by}`. `price_final_cents` already includes the +15%
  /// `non_partner_markup_pct`. Populated server-side by RPC
  /// `finalize_storeshopping_purchase`.
  List<Map<String, dynamic>> itemsAdded;

  final String? customerName;
  final String? userId;
  List<CartItem> items;

  /// Client gratuity in EUR cents (BR §4.5). Split 80/20 is handled downstream.
  int tipCents;

  /// BR §14.11 — código alfanumérico 6 chars gerado pelo servidor ao criar
  /// pedido takeaway. Cliente apresenta no balcão. NULL para delivery.
  final String? takeawayPickupCode;

  /// Timestamp quando partner_takeaway_accept foi chamado, dando ETA ao cliente.
  /// = createdAt + takeawayPrepMinutes. NULL para delivery.
  final DateTime? takeawayReadyAt;

  /// Timestamp quando parceiro marcou levantado (status → delivered).
  /// NULL até levantamento.
  final DateTime? takeawayPickedUpAt;

  /// Minutos de preparação anunciados pelo parceiro ao aceitar (3/5/10/15/20/30/45/60).
  /// Default vem de restaurants.takeaway_default_prep_minutes. NULL para delivery.
  final int? takeawayPrepMinutes;

  /// True se cliente vai esperar no carro (curbside). Default false.
  /// Imutável pós payment_status='paid' (D6, UI-only guard).
  final bool takeawayIsCurbside;

  /// Texto livre cliente preencheu para curbside (matrícula/cor/modelo).
  /// Imutável pós payment_status='paid' (D6, UI-only guard).
  final String? takeawayCurbsideInfo;

  /// Festas (2026-08-25): data/hora agendada da encomenda. NULL = imediato.
  /// Escrito server-side (create_order/festas_set_schedule) — nunca pelo app.
  final DateTime? scheduledFor;

  /// Festas: minutos anunciados pela loja no aceite ("fica pronto em X min").
  /// Escrito server-side por festas_accept. NULL até aceitar.
  final int? prepTimeMinutes;

  /// C6 (29/10/2026): "fica pronto às HH:MM" — hora que a loja prometeu num pedido
  /// já aceite (`orders.ready_at_promised`, posta por `partner_set_ready_at`).
  /// NULL = sem promessa (é sempre assim com o modo ocupado desligado).
  final DateTime? readyAtPromised;

  /// FAVORES (errand) — campos do pedido de favor. Todos NULL/default para
  /// service_types diferentes de errand. Backend valida no branch errand de
  /// create_order. Ver business_rules §55.
  final String? errandDescription;
  final String? errandLocation;
  final double? errandLocationLat;
  final double? errandLocationLng;
  final bool errandHomeStop;
  /// 'receita' | 'cartao' | 'dinheiro' | 'outro'
  final String? errandHomeStopReason;
  /// Dinheiro recebido do cliente na paragem em casa (modo dinheiro). Estafeta
  /// regista na recolha. Em cents. NULL se não aplicável.
  final int? errandHomeStopCashCents;
  /// Parte 8 — morada + coords da paragem em casa (antes eram geocodificadas no
  /// form e DESCARTADAS: o estafeta ia para o sítio errado). Primeira paragem.
  final String? errandHomeStopAddress;
  final double? errandHomeStopLat;
  final double? errandHomeStopLng;
  /// Se o favor implica voltar a casa no fim (devolver troco/comprovativo).
  final bool errandReturnLeg;
  final DateTime? errandReturnDoneAt;
  /// LEGADO — nunca foi escrito por nenhuma app (0=por-iniciar, 1=em-casa,
  /// 2=no-favor, 3=de-volta). O passo do favor vive em [errandPasso].
  final int errandLeg;
  /// Passo atual do estafeta no favor (08/10/2026): 0 = casa da cliente,
  /// 1 = tratar do favor, 2 = entrega. Escrito pelo servidor (gatilho
  /// `trg_orders_errand_passo`) a cada botão; NULL em pedidos antigos — aí
  /// deduz-se pelo estado (`lib/utils/favor_passos.dart`).
  final int? errandPasso;
  /// 'normal' | 'express'
  final String? errandSpeed;

  /// Hora em que o estafeta aceitou (orders.driver_assigned_at). Ordena a
  /// fila do estafeta (lib/services/fila_estafeta.dart, 14/11/2026).
  final DateTime? driverAssignedAt;

  /// Hora da entrega (orders.delivered_at). Conta o período das entregas do
  /// estafeta (app-15-11): uma entrega pedida domingo às 23:50 e entregue
  /// segunda às 00:20 é da semana nova, como na Uber e na Glovo.
  final DateTime? deliveredAt;
  final bool errandHasPurchase;
  /// Estimativa do cliente em cents. 0 quando errandHasPurchase=false.
  final int errandEstimatedPurchaseCents;

  /// 8.1 — foto opcional "do que comprar" enviada pelo cliente. O estafeta vê-a
  /// no execution sheet. Persiste via RPC client_set_errand_request_photo
  /// (create_order NÃO é tocado). NULL quando não há foto.
  final String? errandRequestPhotoUrl;

  /// 8.2 — estado do pedido de aumento de orçamento (errand com compra):
  /// null|'pending'|'approved'|'rejected'|'disputed'. Escrito no backend
  /// (finalize_errand_purchase + RPCs errand_request/client_respond).
  final String? errandBudgetStatus;

  /// 8.2 — total de compra (cents) que o estafeta pediu para o cliente autorizar.
  final int? errandBudgetRequestedCents;

  String? assignedDriverId;
  String? currentDriverOfferId;
  String? driverPhone;

  /// Number of carrier bags used by the driver.
  int bagCount;

  /// Total bag fee charged (restaurant: fixed €0.30; market: bagCount × €0.10).
  double bagFee;

  /// Taxa de pedido pequeno cobrada ao cliente (2026-08-27). Quem a calcula e
  /// a cobra e o SERVIDOR (`small_order_fee_calc`); aqui so se le, para o
  /// detalhe do pedido a poder mostrar em linha propria. Receita da
  /// plataforma: nao entra no repasse do parceiro nem no ganho do estafeta.
  double smallOrderFee;

  /// Depósito Volta (09/11/2026): embalagens com depósito (lata/garrafa de
  /// plástico até 3 L) e o valor cobrado na criação, em cêntimos. Quem calcula
  /// e cobra é o SERVIDOR (`create_order`); fora do subtotal (sem margem,
  /// comissão, taxa de serviço nem tokens). Aqui só se lê para mostrar.
  int depositUnits;
  int depositCents;

  /// Acertos do depósito depois da criação (produto em falta, talão com mais
  /// ou menos depósito). Cêntimos com sinal.
  int depositAjusteCents;

  /// Soma das linhas de depósito lidas no talão (null = talão ainda não lido).
  int? depositFromReceiptCents;

  /// Depósito final do pedido (cobrado + acertos), em euros.
  double get depositoVoltaTotal =>
      (depositCents + depositAjusteCents).clamp(0, 1 << 30) / 100.0;

  /// DEPRECATED — single source of truth is now
  /// `DriverStore.currentDriver.location`, synced through the `drivers` table
  /// Realtime subscription. These fields are kept only for binary
  /// compatibility with call sites that still reference them; they are no
  /// longer written to, read from Supabase, or serialised back.
  @Deprecated('Use DriverStore.currentDriver.location')
  double? driverLat;
  @Deprecated('Use DriverStore.currentDriver.location')
  double? driverLng;
  final List<String> driverOfferHistory;
  final List<String> triedDriverIds;
  bool pickupWarningIssued;

  /// Tracks client responses to driver substitution proposals.
  /// Key = original product name; value = true (approved) / false (rejected).
  final Map<String, bool> substitutionResponses;

  /// C7 (adendo 5, 29/10/2026): o que o cliente escolheu ANTES de pagar para
  /// quando faltar um produto — `trocar`, `tirar_devolver` ou `ligar`
  /// (`orders.substitution_preference`). NULL = não escolheu. Só leitura aqui:
  /// grava-se pela função `client_set_substitution_preference`, nunca no
  /// `toSupabase` (a coluna só existe depois da migração).
  final String? substitutionPreference;

  OrderStatus status;

  OrderModel({
    required this.total,
    required this.serviceType,
    this.subtotal = 0,
    this.deliveryFee = 0,
    this.serviceFee = 0,
    this.platformCommission = 0,
    this.driverEarnings = 0,
    this.distanceKm = 0,
    this.deliveryPrice = 0,
    this.pickupLocation,
    this.destination,
    this.vendorName,
    this.restaurantId,
    this.purchaseFlowVersion = 1,
    this.pickupAddress,
    this.pickupStreet,
    this.pickupCity,
    this.pickupPostalCode,
    this.dropoffAddress,
    this.dropoffStreet,
    this.dropoffCity,
    this.dropoffPostalCode,
    this.customerNotes,
    this.isPartnerStore = false,
    this.isTestOrder = false,
    this.hasAgeRestricted = false,
    this.apartmentDelivery = false,
    this.isDistanceEstimated = false,
    this.requiresCar = false,
    this.orderType = OrderType.nonPartnerPurchase,
    this.paymentMethod = PaymentMethod.cash,
    this.paymentStatus = PaymentStatus.pending,
    this.cartaoSoReservado = false,
    this.paymentIntentId,
    this.status = OrderStatus.created,
    String? id,
    DateTime? createdAt,
    this.clientPhone,
    this.customerName,
    this.userId,
    List<CartItem>? items,
    this.assignedDriverId,
    this.currentDriverOfferId,
    this.driverPhone,
    this.bagCount = 0,
    this.bagFee = 0,
    this.smallOrderFee = 0,
    this.depositUnits = 0,
    this.depositCents = 0,
    this.depositAjusteCents = 0,
    this.depositFromReceiptCents,
    List<String>? driverOfferHistory,
    List<String>? triedDriverIds,
    this.pickupWarningIssued = false,
    this.driverOfferExpiresAt,
    this.driverLat,
    this.driverLng,
    double? estimatedTotal,
    this.finalPurchaseValue,
    this.finalTotal,
    this.isPurchaseFinalized = false,
    double? paymentBufferTotal,
    this.refundAmount,
    this.refundMethod,
    this.walletAppliedCents = 0,
    this.menuCreditAppliedCents = 0,
    this.tokensAppliedValueCents = 0,
    this.stripeChargeCents = 0,
    this.debtCollectedCents = 0,
    this.extraChargeAmount,
    this.cashTotalDue,
    this.lojaPagamentoEstado,
    this.lojaPagarValor = 0,
    List<Map<String, dynamic>>? itemsAdded,
    this.tipCents = 0,
    this.takeawayPickupCode,
    this.takeawayReadyAt,
    this.takeawayPickedUpAt,
    this.takeawayPrepMinutes,
    this.takeawayIsCurbside = false,
    this.takeawayCurbsideInfo,
    this.scheduledFor,
    this.prepTimeMinutes,
    this.readyAtPromised,
    // FAVORES (errand) — defaults seguros para outros service_types
    this.errandDescription,
    this.errandLocation,
    this.errandLocationLat,
    this.errandLocationLng,
    this.errandHomeStop = false,
    this.errandHomeStopReason,
    this.errandHomeStopCashCents,
    this.errandHomeStopAddress,
    this.errandHomeStopLat,
    this.errandHomeStopLng,
    this.errandReturnLeg = false,
    this.errandReturnDoneAt,
    this.errandLeg = 0,
    this.errandPasso,
    this.errandSpeed,
    this.driverAssignedAt,
    this.deliveredAt,
    this.errandHasPurchase = false,
    this.errandEstimatedPurchaseCents = 0,
    this.errandRequestPhotoUrl,
    this.errandBudgetStatus,
    this.errandBudgetRequestedCents,
    Map<String, bool>? substitutionResponses,
    this.substitutionPreference,
  })  : estimatedTotal = estimatedTotal ?? total,
        paymentBufferTotal = paymentBufferTotal ?? total,
        itemsAdded = itemsAdded ?? <Map<String, dynamic>>[],
        substitutionResponses = substitutionResponses ?? <String, bool>{},
        items = List<CartItem>.unmodifiable(items ?? const <CartItem>[]),
        id = id ?? const Uuid().v4(),
        createdAt = createdAt ?? DateTime.now(),
        driverOfferHistory = driverOfferHistory ?? <String>[],
        triedDriverIds = triedDriverIds ?? <String>[];

  // BUG #1 frontend (§54 / 2026-05-12) — Driver UI helpers em CASH
  /// Total a cobrar do cliente em dinheiro: o que falta pagar + dívida
  /// prévia (se houver), em EUR.
  ///
  /// É A conta do "Cobrar ao cliente" — a faixa laranja, os cartões do
  /// estafeta e o passo da entrega do favor usam todos esta.
  ///
  /// 28/10 (missao-geral, C3): o valor vem SEMPRE do servidor
  /// (`cash_total_due`), que já desconta o saldo, os tokens e o crédito de
  /// menu — também nos Favores depois do talão (o finalize grava-o). Sem ele
  /// (ex.: limpo localmente depois do talão), é o total (`final_total` ou
  /// `price`) menos o que o cliente já pagou, nunca o total bruto: a 28/10
  /// um pedido de 14,35 € pago quase todo com saldo saiu a cobrar 14,35 € em
  /// vez de 3,31 €. A dívida antiga continua a somar-se por cima, como no
  /// create_order.
  ///
  /// Depois da compra (talão/Favor) o servidor grava exatamente
  /// final_total − já pago; um valor maior só pode ser a cópia local de
  /// antes da compra (Favor 08/10: ficava o price). Nesse caso manda o
  /// final_total − já pago — nunca se cobra a mais.
  double get totalToCollectCash {
    final semServidor = (finalTotal ?? total) - jaPagoSemDinheiro;
    final restante = semServidor < 0 ? 0.0 : semServidor;
    var due = cashTotalDue ?? restante;
    // 29/10 (revisor): o teto só vale quando o final_total já foi
    // recalculado pelo servidor (difere do price). Se ainda for igual ao
    // price, é a cópia local de antes da compra e o cash_total_due acabado
    // de chegar do talão (itens a mais incluídos) é o número certo.
    if (isPurchaseFinalized &&
        finalTotal != null &&
        finalTotal != total &&
        due > restante) {
      due = restante;
    }
    return due + debtCollectedCents / 100.0;
  }

  /// O que o cliente já pagou antes da porta: saldo Bora, tokens e crédito
  /// de menu (EUR).
  double get jaPagoSemDinheiro =>
      (walletAppliedCents + tokensAppliedValueCents + menuCreditAppliedCents) /
      100.0;

  /// 30/11/2026 (pedido 531f02be): a entrega só fecha com o código do
  /// cliente se QUALQUER parte foi paga online — saldo, tokens, crédito de
  /// menu ou cartão/MB Way. Só o pedido 100% em dinheiro fecha sem código.
  /// Mesma regra do servidor (`order_precisa_codigo`).
  bool get precisaCodigoEntrega => precisaCodigoEntregaRegra(
        paymentMethod: paymentMethod,
        saldoCents: walletAppliedCents,
        tokensCents: tokensAppliedValueCents,
        menuCents: menuCreditAppliedCents,
        cartaoCents: stripeChargeCents,
      );

  /// Pedido a dinheiro com parte já paga online: o estafeta cobra só o
  /// resto e tem de pedir o código.
  bool get pagoEmParteOnline =>
      paymentMethod == PaymentMethod.cash && precisaCodigoEntrega;

  /// True se este pedido inclui cobrança de dívida prévia da wallet do cliente.
  bool get hasCashDebt => debtCollectedCents > 0;

  /// Regra do Danilo (18/12/2026): a loja só vê, ouve e aceita o pedido DEPOIS de a Stripe aprovar o pagamento.
  /// A dinheiro continua como estava; MB WAY/cartão só com `paid` ('authorized' = cartão reservado, já conta
  /// como pago em [fromSupabase]). Espelha `_loja_pode_ser_avisada` (SQL) e `lojaPodeSerAvisada` (Edge).
  bool get lojaPodeVer =>
      paymentMethod == PaymentMethod.cash ||
      paymentStatus == PaymentStatus.paid;

  /// Pedido novo ainda por pagar: o admin vê-o com o selo "À espera de pagamento"; a loja não.
  bool get aguardaPagamentoParaLoja =>
      status == OrderStatus.created && !lojaPodeVer;

  /// Total com a dívida anterior incluída, para os ecrãs do cliente e do
  /// painel quando [debtCollectedCents] > 0 (13/10). Só leitura — não muda o
  /// que se cobra.
  ///
  /// 28/10/2026 (missao-geral, C3): é sempre o TOTAL do pedido (talão quando
  /// há) + a dívida. Em dinheiro sem nada pago antes continua a ser o mesmo
  /// número que o estafeta cobra ([totalToCollectCash], o servidor manda);
  /// com saldo/tokens/crédito de menu o cliente vê este total e, à parte,
  /// quanto paga em dinheiro (antes via só o valor já descontado como
  /// "Total").
  double get totalWithDebt {
    if (paymentMethod == PaymentMethod.cash && jaPagoSemDinheiro <= 0) {
      return totalToCollectCash;
    }
    return (finalTotal ?? total) + debtCollectedCents / 100.0;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // FIX (CRITICAL): Previously fromSupabase hardcoded
  //   serviceType: OrderServiceType.storeShopping
  //   status: OrderStatus.created
  // regardless of what was in the DB row. This meant that every Realtime
  // UPDATE event received by other devices was deserialized with the WRONG
  // status, making it look like nothing had changed. Fixed by mapping every
  // persisted column back to its correct Dart type.
  // ─────────────────────────────────────────────────────────────────────────
  static bool _semEstafetaACaminho(Map<String, dynamic> data) =>
      data['status'] == 'onTheWay' &&
      data['assigned_driver_id'] == null &&
      data['driver_id'] == null;

  factory OrderModel.fromSupabase(Map<String, dynamic> data) {
    final statusStr = data['status'] as String? ?? 'created';
    final status = OrderStatus.values.firstWhere(
      (e) => e.name == statusStr,
      orElse: () => OrderStatus.created,
    );

    final serviceTypeStr = data['service_type'] as String? ?? 'storeShopping';
    final serviceType = OrderServiceType.values.firstWhere(
      (e) => e.name == serviceTypeStr,
      orElse: () => OrderServiceType.storeShopping,
    );

    final orderTypeStr = data['order_type'] as String? ?? 'nonPartnerPurchase';
    final orderType = OrderType.values.firstWhere(
      (e) => e.name == orderTypeStr,
      orElse: () => OrderType.nonPartnerPurchase,
    );

    final paymentStr = data['payment_method'] as String? ?? 'cash';
    final paymentMethod = PaymentMethod.values.firstWhere(
      (e) => e.name == paymentStr,
      orElse: () => PaymentMethod.cash,
    );

    final paymentStatusStr = data['payment_status'] as String? ?? 'pending';
    // 'authorized' = valor reservado no cartão, por cobrar: conta como pago.
    final cartaoSoReservado = paymentStatusStr == kPaymentStatusReservado;
    final paymentStatus = cartaoSoReservado
        ? PaymentStatus.paid
        : PaymentStatus.values.firstWhere(
            (e) => e.name == paymentStatusStr,
            orElse: () => PaymentStatus.pending,
          );

    DateTime? driverOfferExpiresAt;
    final expiresRaw = data['driver_offer_expires_at'];
    if (expiresRaw != null) {
      driverOfferExpiresAt = DateTime.tryParse(expiresRaw.toString());
    }

    LatLng? pickupLocation;
    final pickupLat = data['pickup_lat'];
    final pickupLng = data['pickup_lng'];
    if (pickupLat != null && pickupLng != null) {
      pickupLocation =
          LatLng((pickupLat as num).toDouble(), (pickupLng as num).toDouble());
    }
    // FAVORES (errand): para o estafeta, a "recolha" é o LOCAL DO FAVOR. O
    // create_order grava-o em errand_location_*; quando pickup_* vem vazio,
    // usamos o local do favor para que markers, rota e cartões de morada
    // (que leem pickupLocation) funcionem — paridade com storeShopping.
    if (pickupLocation == null && serviceType == OrderServiceType.errand) {
      final eLat = data['errand_location_lat'];
      final eLng = data['errand_location_lng'];
      if (eLat != null && eLng != null) {
        pickupLocation =
            LatLng((eLat as num).toDouble(), (eLng as num).toDouble());
      }
    }

    LatLng? destination;
    final dropLat = data['dropoff_lat'];
    final dropLng = data['dropoff_lng'];
    if (dropLat != null && dropLng != null) {
      destination =
          LatLng((dropLat as num).toDouble(), (dropLng as num).toDouble());
    }

    final historyRaw = data['driver_offer_history'];
    final offerHistory =
        historyRaw is List ? List<String>.from(historyRaw) : <String>[];

    final triedRaw = data['tried_driver_ids'];
    final triedDriverIds =
        triedRaw is List ? List<String>.from(triedRaw) : <String>[];

    final rawItems = data['items'] as List?;
    final parsedItems = rawItems
        ?.map((e) => CartItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();

    final rawItemsAdded = data['items_added'] as List?;
    final parsedItemsAdded = rawItemsAdded
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ??
        <Map<String, dynamic>>[];

    return OrderModel(
      id: data['id'] as String,
      total: (data['price'] as num? ?? 0).toDouble(),
      subtotal: (data['subtotal'] as num? ?? 0).toDouble(),
      deliveryFee: (data['delivery_fee'] as num? ?? 0).toDouble(),
      serviceFee: (data['service_fee'] as num? ?? 0).toDouble(),
      platformCommission: (data['platform_commission'] as num? ?? 0).toDouble(),
      driverEarnings: (data['driver_earnings'] as num? ?? 0).toDouble(),
      distanceKm: (data['distance_km'] as num? ?? 0).toDouble(),
      deliveryPrice: (data['delivery_price'] as num? ?? 0).toDouble(),
      serviceType: serviceType,
      status: status,
      orderType: orderType,
      paymentMethod: paymentMethod,
      isPartnerStore: data['is_partner_store'] as bool? ?? false,
      isTestOrder: data['is_test_order'] as bool? ?? false,
      hasAgeRestricted: data['has_age_restricted'] as bool? ?? false,
      apartmentDelivery: data['apartment_delivery'] as bool? ?? false,
      isDistanceEstimated: data['is_distance_estimated'] as bool? ?? false,
      requiresCar: data['requires_car'] as bool? ?? false,
      vendorName: data['vendor_name'] as String?,
      restaurantId: data['restaurant_id'] as String?,
      purchaseFlowVersion: (data['purchase_flow_version'] as num?)?.toInt() ?? 1,
      pickupAddress: data['pickup_address'] as String? ??
          (serviceType == OrderServiceType.errand
              ? data['errand_location'] as String?
              : null),
      pickupStreet: data['pickup_street'] as String?,
      pickupCity: data['pickup_city'] as String?,
      pickupPostalCode: data['pickup_postal_code'] as String?,
      dropoffAddress: data['dropoff_address'] as String?,
      dropoffStreet: data['dropoff_street'] as String?,
      dropoffCity: data['dropoff_city'] as String?,
      dropoffPostalCode: data['dropoff_postal_code'] as String?,
      customerNotes: data['customer_notes'] as String?,
      clientPhone: data['client_phone'] as String?,
      customerName: data['customer_name'] as String?,
      userId: data['user_id'] as String?,
      assignedDriverId: data['assigned_driver_id'] as String?,
      currentDriverOfferId: data['current_driver_offer_id'] as String?,
      driverPhone: data['driver_phone'] as String?,
      bagCount: data['bag_count'] as int? ?? 0,
      bagFee: (data['bag_fee'] as num? ?? 0).toDouble(),
      smallOrderFee: (data['small_order_fee'] as num? ?? 0).toDouble(),
      depositUnits: (data['deposit_units'] as num?)?.toInt() ?? 0,
      depositCents: (data['deposit_cents'] as num?)?.toInt() ?? 0,
      depositAjusteCents: (data['deposit_ajuste_cents'] as num?)?.toInt() ?? 0,
      depositFromReceiptCents: (data['deposit_from_receipt_cents'] as num?)?.toInt(),
      pickupLocation: pickupLocation,
      destination: destination,
      createdAt: data['created_at'] != null
          ? DateTime.tryParse(data['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      driverOfferExpiresAt: driverOfferExpiresAt,
      driverOfferHistory: offerHistory,
      triedDriverIds: triedDriverIds,
      paymentStatus: paymentStatus,
      cartaoSoReservado: cartaoSoReservado,
      paymentIntentId: data['payment_intent_id'] as String?,
      estimatedTotal: (data['estimated_total'] as num?)?.toDouble(),
      finalPurchaseValue: (data['final_purchase_value'] as num?)?.toDouble(),
      finalTotal: (data['final_total'] as num?)?.toDouble(),
      isPurchaseFinalized: data['is_purchase_finalized'] as bool? ?? false,
      paymentBufferTotal: (data['payment_buffer_total'] as num?)?.toDouble(),
      refundAmount: (data['refund_amount'] as num?)?.toDouble(),
      refundMethod: data['refund_method'] as String?,
      walletAppliedCents: (data['wallet_applied_cents'] as num?)?.toInt() ?? 0,
      menuCreditAppliedCents:
          (data['menu_credit_applied_cents'] as num?)?.toInt() ?? 0,
      tokensAppliedValueCents:
          (data['tokens_applied_value_cents'] as num?)?.toInt() ?? 0,
      stripeChargeCents: (data['stripe_charge_cents'] as num?)?.toInt() ?? 0,
      debtCollectedCents:
          (data['debt_collected_cents'] as num?)?.toInt() ?? 0,
      extraChargeAmount: (data['extra_charge_amount'] as num?)?.toDouble(),
      cashTotalDue: (data['cash_total_due'] as num?)?.toDouble(),
      lojaPagamentoEstado: data['loja_pagamento_estado'] as String?,
      lojaPagarValor: (data['loja_pagar_valor'] is String)
          ? double.tryParse(data['loja_pagar_valor'] as String) ?? 0
          : (data['loja_pagar_valor'] as num?)?.toDouble() ?? 0,
      itemsAdded: parsedItemsAdded,
      tipCents: (data['tip_amount_cents'] as num?)?.toInt() ?? 0,
      takeawayPickupCode: data['takeaway_pickup_code'] as String?,
      takeawayReadyAt: data['takeaway_ready_at'] != null
          ? DateTime.tryParse(data['takeaway_ready_at'].toString())
          : null,
      takeawayPickedUpAt: data['takeaway_picked_up_at'] != null
          ? DateTime.tryParse(data['takeaway_picked_up_at'].toString())
          : null,
      takeawayPrepMinutes: (data['takeaway_prep_minutes'] as num?)?.toInt(),
      takeawayIsCurbside: data['takeaway_is_curbside'] as bool? ?? false,
      takeawayCurbsideInfo: data['takeaway_curbside_info'] as String?,
      scheduledFor: data['scheduled_for'] != null
          ? DateTime.tryParse(data['scheduled_for'].toString())?.toLocal()
          : null,
      prepTimeMinutes: (data['prep_time_minutes'] as num?)?.toInt(),
      readyAtPromised: data['ready_at_promised'] != null
          ? DateTime.tryParse(data['ready_at_promised'].toString())?.toLocal()
          : null,
      errandDescription: data['errand_description'] as String?,
      errandLocation: data['errand_location'] as String?,
      errandLocationLat: (data['errand_location_lat'] as num?)?.toDouble(),
      errandLocationLng: (data['errand_location_lng'] as num?)?.toDouble(),
      errandHomeStop: data['errand_home_stop'] as bool? ?? false,
      errandHomeStopReason: data['errand_home_stop_reason'] as String?,
      errandHomeStopCashCents:
          (data['errand_home_stop_cash_cents'] as num?)?.toInt(),
      errandHomeStopAddress: data['errand_home_stop_address'] as String?,
      errandHomeStopLat: (data['errand_home_stop_lat'] as num?)?.toDouble(),
      errandHomeStopLng: (data['errand_home_stop_lng'] as num?)?.toDouble(),
      errandReturnLeg: data['errand_return_leg'] as bool? ?? false,
      errandReturnDoneAt: data['errand_return_done_at'] != null
          ? DateTime.tryParse(data['errand_return_done_at'].toString())
          : null,
      errandLeg: (data['errand_leg'] as num?)?.toInt() ?? 0,
      errandPasso: (data['errand_passo'] as num?)?.toInt(),
      errandSpeed: data['errand_speed'] as String?,
      driverAssignedAt: data['driver_assigned_at'] != null
          ? DateTime.tryParse(data['driver_assigned_at'].toString())
          : null,
      deliveredAt: data['delivered_at'] != null
          ? DateTime.tryParse(data['delivered_at'].toString())
          : null,
      errandHasPurchase: data['errand_has_purchase'] as bool? ?? false,
      errandEstimatedPurchaseCents:
          (data['errand_estimated_purchase_cents'] as num?)?.toInt() ?? 0,
      errandRequestPhotoUrl: data['errand_request_photo_url'] as String?,
      errandBudgetStatus: data['errand_budget_status'] as String?,
      errandBudgetRequestedCents:
          (data['errand_budget_requested_cents'] as num?)?.toInt(),
      // driver_lat / driver_lng: com estafeta a fonte é sempre o canal dele
      // (`driver_locations`), por isso não se leem. Exceção (30/12/2026, Ovos
      // Fulfaro): na entrega própria não há estafeta e a posição de quem
      // entrega só existe nesta linha — sem isto o cliente nunca via o mapa.
      driverLat: _semEstafetaACaminho(data)
          ? (data['driver_lat'] as num?)?.toDouble()
          : null,
      driverLng: _semEstafetaACaminho(data)
          ? (data['driver_lng'] as num?)?.toDouble()
          : null,
      items: parsedItems,
      substitutionResponses:
          (data['substitution_responses'] as Map<String, dynamic>?)
              ?.map((k, v) => MapEntry(k, v == true)),
      substitutionPreference: data['substitution_preference'] as String?,
    );
  }

  /// Serialises ALL fields that the backend persists — used in INSERT and UPDATE.
  Map<String, dynamic> toSupabase() {
    return {
      'id': id,
      'created_at': createdAt.toIso8601String(),
      'status': status.name,
      'service_type': serviceType.name,
      'order_type': orderType.name,
      'payment_method': paymentMethod.name,
      'price': total,
      'subtotal': subtotal,
      'delivery_fee': deliveryFee,
      'service_fee': serviceFee,
      'platform_commission': platformCommission,
      'driver_earnings': driverEarnings,
      'distance_km': distanceKm,
      'delivery_price': deliveryPrice,
      'is_partner_store': isPartnerStore,
      // Apenas serializa quando true (rows existentes assumem default false).
      if (isTestOrder) 'is_test_order': isTestOrder,
      'apartment_delivery': apartmentDelivery,
      'is_distance_estimated': isDistanceEstimated,
      'requires_car': requiresCar,
      'vendor_name': vendorName,
      if (restaurantId != null) 'restaurant_id': restaurantId,
      'pickup_address': pickupAddress,
      'pickup_street': pickupStreet,
      'pickup_city': pickupCity,
      'pickup_postal_code': pickupPostalCode,
      'dropoff_address': dropoffAddress,
      'dropoff_street': dropoffStreet,
      'dropoff_city': dropoffCity,
      'dropoff_postal_code': dropoffPostalCode,
      'customer_notes': customerNotes,
      'client_phone': clientPhone,
      'customer_name': customerName,
      if (userId != null) 'user_id': userId,
      'assigned_driver_id': assignedDriverId,
      'current_driver_offer_id': currentDriverOfferId,
      'driver_phone': driverPhone,
      'driver_offer_expires_at': driverOfferExpiresAt?.toIso8601String(),
      'driver_offer_history': driverOfferHistory,
      // O texto do servidor não se perde quando o pedido é relido a partir
      // deste mapa (fusão com o que chega em tempo real).
      'payment_status': cartaoSoReservado && paymentStatus == PaymentStatus.paid
          ? kPaymentStatusReservado
          : paymentStatus.name,
      'estimated_total': estimatedTotal,
      'payment_buffer_total': paymentBufferTotal,
      'is_purchase_finalized': isPurchaseFinalized,
      if (refundAmount != null) 'refund_amount': refundAmount,
      if (refundMethod != null) 'refund_method': refundMethod,
      if (walletAppliedCents > 0) 'wallet_applied_cents': walletAppliedCents,
      if (menuCreditAppliedCents > 0)
        'menu_credit_applied_cents': menuCreditAppliedCents,
      if (tokensAppliedValueCents > 0)
        'tokens_applied_value_cents': tokensAppliedValueCents,
      if (stripeChargeCents > 0) 'stripe_charge_cents': stripeChargeCents,
      if (debtCollectedCents > 0) 'debt_collected_cents': debtCollectedCents,
      if (extraChargeAmount != null) 'extra_charge_amount': extraChargeAmount,
      if (cashTotalDue != null) 'cash_total_due': cashTotalDue,
      if (itemsAdded.isNotEmpty) 'items_added': itemsAdded,
      // BR §4.5 — canonical tip column is `tip_amount_cents` (not `tip_cents`).
      // rating_screen.dart also writes to this column + sets tip_added_at.
      'tip_amount_cents': tipCents,
      if (tipCents > 0) 'tip_added_at': DateTime.now().toUtc().toIso8601String(),
      // Coluna `is_takeaway` foi APAGADA do servidor (2026-05-13).
      // Fonte de verdade: service_type='takeaway'. Curbside é cliente-input
      // gravado pelo RPC create_order — UPSERT directo aqui inclui apenas
      // estes 2 campos.
      if (takeawayIsCurbside) 'takeaway_is_curbside': true,
      if (takeawayCurbsideInfo != null && takeawayCurbsideInfo!.isNotEmpty)
        'takeaway_curbside_info': takeawayCurbsideInfo,
      // FAVORES — só serializar quando aplicável (defaults seguros para outros tipos)
      if (serviceType == OrderServiceType.errand) ...{
        if (errandDescription != null) 'errand_description': errandDescription,
        if (errandLocation != null) 'errand_location': errandLocation,
        if (errandLocationLat != null) 'errand_location_lat': errandLocationLat,
        if (errandLocationLng != null) 'errand_location_lng': errandLocationLng,
        'errand_home_stop': errandHomeStop,
        if (errandHomeStopReason != null) 'errand_home_stop_reason': errandHomeStopReason,
        if (errandHomeStopCashCents != null)
          'errand_home_stop_cash_cents': errandHomeStopCashCents,
        if (errandHomeStopAddress != null)
          'errand_home_stop_address': errandHomeStopAddress,
        if (errandHomeStopLat != null) 'errand_home_stop_lat': errandHomeStopLat,
        if (errandHomeStopLng != null) 'errand_home_stop_lng': errandHomeStopLng,
        'errand_return_leg': errandReturnLeg,
        if (errandReturnDoneAt != null)
          'errand_return_done_at': errandReturnDoneAt!.toIso8601String(),
        'errand_leg': errandLeg,
        if (errandSpeed != null) 'errand_speed': errandSpeed,
        'errand_has_purchase': errandHasPurchase,
        if (errandEstimatedPurchaseCents > 0)
          'errand_estimated_purchase_cents': errandEstimatedPurchaseCents,
      },
      if (paymentIntentId != null) 'payment_intent_id': paymentIntentId,
      if (finalPurchaseValue != null)
        'final_purchase_value': finalPurchaseValue,
      if (finalTotal != null) 'final_total': finalTotal,
      if (substitutionResponses.isNotEmpty)
        'substitution_responses': substitutionResponses,
      'items': items.map((i) => i.toJson()).toList(),
      if (bagCount > 0) 'bag_count': bagCount,
      if (bagFee > 0) 'bag_fee': bagFee,
      if (pickupLocation != null) 'pickup_lat': pickupLocation!.latitude,
      if (pickupLocation != null) 'pickup_lng': pickupLocation!.longitude,
      if (destination != null) 'dropoff_lat': destination!.latitude,
      if (destination != null) 'dropoff_lng': destination!.longitude,
      // driver_lat / driver_lng intentionally NOT serialised — single source
      // of truth is DriverStore.currentDriver.location (drivers table).
    };
  }
}

extension OrderModelX on OrderModel {
  bool get isPartnerOrder => orderType == OrderType.partnerRestaurant;

  /// BR §14.11 — getter compatível com call sites antigos. Substitui o
  /// campo bool `isTakeaway` removido. Fonte de verdade: serviceType.
  bool get isTakeaway => serviceType == OrderServiceType.takeaway;

  /// True quando é o ESTAFETA que faz a compra para o cliente: loja NÃO
  /// parceira de restaurante ou mercado/loja (`storeShopping`). Favores
  /// (`errand`, `carryGroceries`, `sendPackage`), takeaway e parceiros ficam
  /// de fora.
  bool get driverBuysForClient =>
      !isPartnerStore &&
      (serviceType == OrderServiceType.restaurant ||
          serviceType == OrderServiceType.storeShopping);

  /// Regra única (Danilo, 24/12/2026): em loja não parceira o cliente só
  /// acompanha o estafeta depois de a compra estar finalizada
  /// (`is_purchase_finalized`). Até lá, mesmo com o estafeta aceite, o cliente
  /// vê sempre "Em preparação": sem marcador, rota, câmara, canal de posição,
  /// hora de chegada do estafeta, nem avisos "estafeta a caminho". O chat com
  /// o estafeta continua disponível (produto em falta). O painel admin não usa
  /// esta regra: vê o estafeta sempre.
  ///
  /// Só se esconde na fase `driverAccepted` (estafeta aceite, compra por
  /// fazer). Em `pickedUp`/`onTheWay` o estafeta já leva o pedido: mesmo que
  /// a bandeira da compra falhe num pedido antigo, o cliente nunca fica sem
  /// ver quem vem a caminho de casa.
  bool get clientCanSeeDriver => !(driverBuysForClient &&
      !isPurchaseFinalized &&
      status == OrderStatus.driverAccepted);

  /// Estado que o CLIENTE vê: enquanto o estafeta está escondido pela regra
  /// acima, `driverAccepted` apresenta-se como `preparing`. Os outros estados
  /// passam tal e qual.
  OrderStatus get clientVisibleStatus =>
      (!clientCanSeeDriver && status == OrderStatus.driverAccepted)
          ? OrderStatus.preparing
          : status;

  /// Human-readable order reference derived from the order UUID (e.g. `#A1B2C3`).
  /// Deterministic — no DB column needed.
  String get orderCode =>
      '#${id.replaceAll('-', '').substring(0, 6).toUpperCase()}';

  /// 4-digit delivery confirmation code derived from the order UUID (e.g. `4521`).
  /// Deterministic — no DB column needed.
  String get deliveryCode {
    final hex = id.replaceAll('-', '').substring(0, 4);
    final val = int.parse(hex, radix: 16) % 9000 + 1000;
    return val.toString();
  }
}

extension OrderFinancials on OrderModel {
  /// Valor da comissão VISÍVEL paga pelo parceiro à Bora.
  /// Prioriza o valor calculado server-side (orders.platform_commission).
  /// Fallback defensivo: 10% do subtotal (não do total). Antes era 20% do total,
  /// que inflava o cálculo porque misturava as 3 camadas (10% visível + 5%
  /// markup escondido + 5% taxa serviço) num só valor — só os 10% são pagos
  /// pelo parceiro.
  double get platformCommissionAmount {
    if (platformCommission > 0) {
      return platformCommission;
    }
    final base = subtotal > 0 ? subtotal : total;
    return base * _partnerVisibleCommissionFallbackRate;
  }

  double get restaurantEarningsAmount => total - platformCommissionAmount;

  /// True quando o pedido foi criado pelo fluxo "parceiro chama estafeta por
  /// conta própria" (botão "chamar estafeta" no painel do parceiro). Cliente
  /// comprou direto com o parceiro (telefone/WhatsApp) — não há userId real
  /// porque não passou pela app cliente. Comissão = 15% (10% visível + 5%
  /// taxa serviço, sem markup escondido). Cliente paga TUDO em dinheiro ao
  /// estafeta. Ver business_rules.md §2.4.1.
  bool get isPartnerSelfDispatch {
    if (!isPartnerStore) return false;
    if (orderType != OrderType.partnerRestaurant) return false;
    final uid = userId;
    return uid == null || uid.isEmpty;
  }
}

extension OrderStatusLabel on OrderStatus {
  String get label {
    switch (this) {
      case OrderStatus.created:
        return 'Pedido criado';
      case OrderStatus.preparing:
        return 'A preparar o pedido'; // app-15-11: PT-PT (era "preparando")
      case OrderStatus.readyForPickup:
        return 'Pronto para levantar';
      case OrderStatus.callingDriver:
        return 'À procura de estafeta'; // app-15-11: PT-PT (era "Aguardando")
      case OrderStatus.driverAccepted:
        return 'Estafeta a caminho';
      case OrderStatus.pickedUp:
        return 'Encomenda recolhida';
      case OrderStatus.onTheWay:
        return 'Em entrega';
      case OrderStatus.delivered:
        return 'Entregue';
      case OrderStatus.rejected:
        return 'Pedido rejeitado';
      case OrderStatus.cancelled:
        return 'Pedido cancelado';
    }
  }
}

extension PaymentMethodLabel on PaymentMethod {
  String get label {
    switch (this) {
      case PaymentMethod.card:
        return 'Cartão';
      case PaymentMethod.mbway:
        return 'MBWay';
      case PaymentMethod.cash:
        return 'Dinheiro';
    }
  }
}

/// 30/11/2026 — regra "pede código ou não", igual a
/// `public.order_precisa_codigo_regra` no servidor: pede sempre que o
/// pagamento não é dinheiro OU que alguma parte foi paga online (saldo Bora,
/// tokens, crédito de menu, cartão/MB Way). Sem contas de dinheiro: só olha
/// para o que o servidor gravou no pedido.
bool precisaCodigoEntregaRegra({
  required PaymentMethod paymentMethod,
  int saldoCents = 0,
  int tokensCents = 0,
  int menuCents = 0,
  int cartaoCents = 0,
}) {
  if (paymentMethod != PaymentMethod.cash) return true;
  return saldoCents + tokensCents + menuCents + cartaoCents > 0;
}
