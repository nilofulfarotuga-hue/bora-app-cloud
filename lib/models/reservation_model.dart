/// Table reservation (BR §14 + Reservas PRO §50/§51).
///
/// Status canónicos do `reservations` (DB free TEXT, sem CHECK constraint).
/// Aceita os valores actuais usados pelo F2 backend + valores legacy
/// originais (BR §14) para backward-compat com partner/admin screens.
class ReservationStatus {
  // F2 canonical (Reservas PRO §51).
  static const String pending = 'pending';
  static const String pendingPayment = 'pending_payment';
  static const String approved = 'approved';
  static const String confirmed = 'confirmed';
  static const String arrived = 'arrived';
  static const String seated = 'seated';
  static const String rejectedRefunded = 'rejected_refunded';
  static const String cancelledRefunded = 'cancelled_refunded';
  static const String cancelledNoRefund = 'cancelled_no_refund';
  static const String noShow = 'no_show';
  // Cancelamentos com actor explícito (novos statuses backend).
  static const String cancelledByClient = 'cancelled_by_client';
  static const String cancelledByPartner = 'cancelled_by_partner';
  static const String cancelledByAdmin = 'cancelled_by_admin';

  // Legacy (BR §14 original) — DB aceita ambos os conjuntos. Mantido
  // para que partner/admin screens existentes continuem a funcionar.
  static const String accepted = 'accepted';
  static const String suggestedOtherTime = 'suggested_other_time';
  static const String customerArrived = 'customer_arrived';
  static const String rejected = 'rejected';
  static const String cancelled = 'cancelled';
}

class ReservationModel {
  ReservationModel({
    required this.id,
    required this.restaurantId,
    required this.clientUserId,
    required this.clientName,
    required this.clientPhone,
    required this.people,
    required this.reservedFor,
    required this.status,
    this.notes,
    this.prepaymentCents = 0,
    this.prepaymentPi,
    this.decidedAt,
    this.arrivedAt,
    this.cancelledAt,
    this.cancelReason,
    DateTime? createdAt,
    // F1 Reservas PRO — 10 colunas novas.
    this.floorPlanId,
    this.eventType = 'normal',
    this.specialRequests,
    this.occasion,
    this.isWalkIn = false,
    this.seatedAt,
    this.finishedAt,
    this.reminder24hSentAt,
    this.reminder2hSentAt,
    this.confirmationSentAt,
    // Reserva grátis com mesa (02/12/2026).
    this.meal,
    this.isGroupRequest = false,
    this.origem = 'app',
    // Hora sugerida pelo parceiro numa reserva grátis (02/12/2026).
    this.proposedFor,
    this.proposedMeal,
    this.proposalExpiresAt,
    this.proposalOriginalFor,
    this.proposalNote,
    this.proposalOutcome,
    // JOIN restaurants (extras opcionais — populados quando fetch faz JOIN).
    this.restaurantName,
    this.restaurantPhotoUrl,
  }) : createdAt = createdAt ?? DateTime.now();

  // 16 campos base.
  final String id;
  final String restaurantId;
  final String? clientUserId;
  final String clientName;
  final String clientPhone;
  final int people;
  final DateTime reservedFor;
  final String status;
  final String? notes;
  final int prepaymentCents;
  final String? prepaymentPi;
  final DateTime? decidedAt;
  final DateTime? arrivedAt;
  final DateTime? cancelledAt;
  final String? cancelReason;
  final DateTime createdAt;

  // 10 colunas novas (Reservas PRO F1).
  final String? floorPlanId;
  final String eventType;
  final String? specialRequests;
  final String? occasion;
  final bool isWalkIn;
  final DateTime? seatedAt;
  final DateTime? finishedAt;
  final DateTime? reminder24hSentAt;
  final DateTime? reminder2hSentAt;
  final DateTime? confirmationSentAt;

  /// 'lunch' | 'dinner' nas reservas grátis com mesa; null nas antigas.
  final String? meal;

  /// Grupo maior do que a maior mesa: pedido sem mesa presa.
  final bool isGroupRequest;

  /// 'app' | 'whatsapp' | 'admin' | 'telefone'.
  final String origem;

  /// Hora sugerida pelo parceiro (vale enquanto [isSuggestedOtherTime]).
  final DateTime? proposedFor;

  /// 'lunch' | 'dinner' da hora sugerida.
  final String? proposedMeal;

  /// Até quando o cliente pode responder; depois disso a reserva cai.
  final DateTime? proposalExpiresAt;

  /// Hora que o cliente tinha pedido antes da sugestão.
  final DateTime? proposalOriginalFor;

  /// Nota do parceiro com a sugestão (opcional).
  final String? proposalNote;

  /// 'accepted' | 'declined' | 'expired' depois de respondida.
  final String? proposalOutcome;

  /// Reserva sem sinal (loja em modo grátis): não há crédito nem devolução.
  bool get isGratis => prepaymentCents == 0;

  /// O parceiro sugeriu outra hora e o cliente ainda não respondeu.
  bool get isSuggestedOtherTime =>
      status == ReservationStatus.suggestedOtherTime;

  // JOIN restaurants extras (não no schema reservations).
  final String? restaurantName;
  final String? restaurantPhotoUrl;

  factory ReservationModel.fromSupabase(Map<String, dynamic> row) {
    // Extrai JOIN restaurants se presente (Supabase select('*, restaurants(...)')).
    String? restaurantName;
    String? restaurantPhotoUrl;
    final r = row['restaurants'];
    if (r is Map) {
      restaurantName = r['name'] as String?;
      restaurantPhotoUrl =
          (r['photo_url'] as String?) ?? (r['image_url'] as String?);
    }

    DateTime? parseTs(Object? v) =>
        v is String ? DateTime.parse(v) : null;

    return ReservationModel(
      id: row['id'] as String,
      restaurantId: row['restaurant_id'] as String,
      clientUserId: row['client_user_id'] as String?,
      clientName: (row['client_name'] as String?) ?? '',
      clientPhone: (row['client_phone'] as String?) ?? '',
      people: (row['people'] as int?) ?? 2,
      reservedFor: DateTime.parse(row['reserved_for'] as String),
      status: (row['status'] as String?) ?? ReservationStatus.pending,
      notes: row['notes'] as String?,
      prepaymentCents: (row['prepayment_cents'] as int?) ?? 0,
      prepaymentPi: row['prepayment_pi'] as String?,
      decidedAt: parseTs(row['decided_at']),
      arrivedAt: parseTs(row['arrived_at']),
      cancelledAt: parseTs(row['cancelled_at']),
      cancelReason: row['cancel_reason'] as String?,
      createdAt: parseTs(row['created_at']) ?? DateTime.now(),
      floorPlanId: row['floor_plan_id'] as String?,
      eventType: (row['event_type'] as String?) ?? 'normal',
      specialRequests: row['special_requests'] as String?,
      occasion: row['occasion'] as String?,
      isWalkIn: (row['is_walk_in'] as bool?) ?? false,
      seatedAt: parseTs(row['seated_at']),
      finishedAt: parseTs(row['finished_at']),
      reminder24hSentAt: parseTs(row['reminder_24h_sent_at']),
      reminder2hSentAt: parseTs(row['reminder_2h_sent_at']),
      confirmationSentAt: parseTs(row['confirmation_sent_at']),
      meal: row['meal'] as String?,
      isGroupRequest: (row['is_group_request'] as bool?) ?? false,
      origem: (row['origem'] as String?) ?? 'app',
      proposedFor: parseTs(row['proposed_for']),
      proposedMeal: row['proposed_meal'] as String?,
      proposalExpiresAt: parseTs(row['proposal_expires_at']),
      proposalOriginalFor: parseTs(row['proposal_original_for']),
      proposalNote: row['proposal_note'] as String?,
      proposalOutcome: row['proposal_outcome'] as String?,
      restaurantName: restaurantName,
      restaurantPhotoUrl: restaurantPhotoUrl,
    );
  }

  Map<String, dynamic> toInsert() => {
        'restaurant_id': restaurantId,
        if (clientUserId != null) 'client_user_id': clientUserId,
        'client_name': clientName,
        'client_phone': clientPhone,
        'people': people,
        'reserved_for': reservedFor.toUtc().toIso8601String(),
        if (notes != null) 'notes': notes,
        'status': status,
        'prepayment_cents': prepaymentCents,
      };

  /// 2026-05-14 — preserva metadata do restaurant (name/photo) ao reconstruir
  /// a reserva a partir de um stream realtime. .stream() do Supabase nao
  /// suporta JOIN, por isso o ReservationStore usa este helper para anexar
  /// os campos vindos da fetch inicial (que faz JOIN).
  ReservationModel copyWithRestaurantInfo({String? name, String? photoUrl}) =>
      ReservationModel(
        id: id,
        restaurantId: restaurantId,
        clientUserId: clientUserId,
        clientName: clientName,
        clientPhone: clientPhone,
        people: people,
        reservedFor: reservedFor,
        status: status,
        notes: notes,
        prepaymentCents: prepaymentCents,
        prepaymentPi: prepaymentPi,
        decidedAt: decidedAt,
        arrivedAt: arrivedAt,
        cancelledAt: cancelledAt,
        cancelReason: cancelReason,
        createdAt: createdAt,
        floorPlanId: floorPlanId,
        eventType: eventType,
        specialRequests: specialRequests,
        occasion: occasion,
        isWalkIn: isWalkIn,
        seatedAt: seatedAt,
        finishedAt: finishedAt,
        reminder24hSentAt: reminder24hSentAt,
        reminder2hSentAt: reminder2hSentAt,
        confirmationSentAt: confirmationSentAt,
        meal: meal,
        isGroupRequest: isGroupRequest,
        origem: origem,
        proposedFor: proposedFor,
        proposedMeal: proposedMeal,
        proposalExpiresAt: proposalExpiresAt,
        proposalOriginalFor: proposalOriginalFor,
        proposalNote: proposalNote,
        proposalOutcome: proposalOutcome,
        restaurantName: name ?? restaurantName,
        restaurantPhotoUrl: photoUrl ?? restaurantPhotoUrl,
      );

  // ─── Helpers de estado (consumidos por screens cliente) ───────────────────

  bool get isPending =>
      status == ReservationStatus.pending ||
      status == ReservationStatus.pendingPayment;

  bool get isApproved =>
      status == ReservationStatus.approved ||
      status == ReservationStatus.confirmed ||
      status == ReservationStatus.seated ||
      status == ReservationStatus.accepted; // legacy

  bool get isArrived =>
      status == ReservationStatus.arrived ||
      status == ReservationStatus.customerArrived || // legacy
      arrivedAt != null;

  bool get isCancelled =>
      status == ReservationStatus.rejectedRefunded ||
      status == ReservationStatus.cancelledRefunded ||
      status == ReservationStatus.cancelledNoRefund ||
      status == ReservationStatus.cancelledByClient ||
      status == ReservationStatus.cancelledByPartner ||
      status == ReservationStatus.cancelledByAdmin ||
      status == ReservationStatus.cancelled || // legacy
      status == ReservationStatus.rejected || // legacy
      cancelledAt != null; // fallback: cancelled_at preenchido

  bool get isNoShow => status == ReservationStatus.noShow;

  bool get isFinished => finishedAt != null;

  bool get isUpcoming =>
      !isCancelled &&
      !isNoShow &&
      !isFinished &&
      (isPending || isSuggestedOtherTime || isApproved || isArrived) &&
      reservedFor.isAfter(DateTime.now());

  bool get isPast =>
      !isCancelled &&
      (isFinished || isNoShow || reservedFor.isBefore(DateTime.now()));
}
