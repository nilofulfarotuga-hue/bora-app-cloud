// LIMPEZA — modelos da vertical de limpeza doméstica (2026-07-05).
// Model → Store → Screen. Todos os valores monetários em cents (int),
// calculados SEMPRE server-side (RPC cleaning_quote / create_cleaning_booking).

import '../l10n/tr.dart';
import '../utils/hora_lisboa.dart';

/// Estado da reserva de limpeza (espelha o CHECK de cleaning_bookings.status).
enum CleaningStatus {
  scheduled,
  accepted,
  onTheWay,
  inProgress,
  done,
  completed,
  cancelledClient,
  cancelledCleaner,
  cancelledNoCleaner;

  static CleaningStatus fromDb(String? raw) {
    switch (raw) {
      case 'accepted':
        return CleaningStatus.accepted;
      case 'on_the_way':
        return CleaningStatus.onTheWay;
      case 'in_progress':
        return CleaningStatus.inProgress;
      case 'done':
        return CleaningStatus.done;
      case 'completed':
        return CleaningStatus.completed;
      case 'cancelled_client':
        return CleaningStatus.cancelledClient;
      case 'cancelled_cleaner':
        return CleaningStatus.cancelledCleaner;
      case 'cancelled_no_cleaner':
        return CleaningStatus.cancelledNoCleaner;
      default:
        return CleaningStatus.scheduled;
    }
  }

  String get labelPt {
    switch (this) {
      case CleaningStatus.scheduled:
        return 'Agendada';
      case CleaningStatus.accepted:
        return 'Confirmada';
      case CleaningStatus.onTheWay:
        return 'A caminho';
      case CleaningStatus.inProgress:
        return 'Em curso';
      case CleaningStatus.done:
        return 'Concluída — confirma';
      case CleaningStatus.completed:
        return 'Concluída';
      case CleaningStatus.cancelledClient:
        return 'Cancelada';
      case CleaningStatus.cancelledCleaner:
        return 'Cancelada pela profissional';
      case CleaningStatus.cancelledNoCleaner:
        return 'Cancelada — sem profissional';
    }
  }

  bool get isCancelled =>
      this == CleaningStatus.cancelledClient ||
      this == CleaningStatus.cancelledCleaner ||
      this == CleaningStatus.cancelledNoCleaner;

  bool get isActive => !isCancelled && this != CleaningStatus.completed;
}

/// Labels PT-PT partilhadas pelo wizard e pelos ecrãs de acompanhamento.
class CleaningLabels {
  static const types = {
    'standard': 'Standard',
    'deep': 'Profunda',
    'post_works': 'Pós-obras',
  };
  static const sizes = {
    't0_t1': 'T0/T1',
    't2': 'T2',
    't3': 'T3',
    't4plus': 'T4+',
  };
  static const recurrences = {
    'single': 'Única',
    'weekly': 'Semanal',
    'biweekly': 'Quinzenal',
  };

  static String euro(int cents) =>
      '€${(cents / 100).toStringAsFixed(2).replaceAll('.', ',')}';

  /// "28,6" — km como o servidor os devolve (uma casa decimal, vírgula).
  /// Sem casa decimal quando é redondo ("32").
  static String km(double km) {
    final t = km == km.roundToDouble()
        ? km.toStringAsFixed(0)
        : km.toStringAsFixed(1);
    return t.replaceAll('.', ',');
  }

  /// Linha da taxa de deslocação: "Taxa de deslocação (28,6 km de estrada)".
  static String travelFeeLabel(double? km) => km == null
      ? 'Taxa de deslocação'.tr
      : 'Taxa de deslocação ({0} km de estrada)'.trArgs([CleaningLabels.km(km)]);

  /// "Ainda não fazemos limpezas a mais de 32 km da Guarda." — o número vem
  /// SEMPRE do servidor (`max_distance_km`); sem ele, frase sem número.
  static String outOfAreaMessage(double? maxKm) => maxKm == null
      ? 'Ainda não fazemos limpezas tão longe da Guarda.'.tr
      : 'Ainda não fazemos limpezas a mais de {0} km da Guarda.'
          .trArgs([CleaningLabels.km(maxKm)]);

  /// "08/11 10:00" — dia/mês e hora de LISBOA de um instante (nunca o fuso
  /// do telemóvel). Para as linhas curtas da série ("próxima: …").
  static String diaHoraLisboa(DateTime instante) {
    final d = paredeLisboa(instante);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
  }
}

/// Estado de uma série de limpezas recorrentes (S1, 01/11/2026).
///
/// [parada]: o cliente parou a série (`cleaning_recurrence_stops`).
/// [proxima]: a próxima limpeza que o servidor vai gerar
/// (`cleaning_series_next_at`; null se a série não for recorrente).
/// Sem leitura (erro, sem rede) vale [desconhecido]: "não parada, sem data" —
/// nunca se diz ao cliente que a série parou sem o servidor o dizer.
class SerieEstado {
  const SerieEstado({this.parada = false, this.proxima});

  static const desconhecido = SerieEstado();

  final bool parada;
  final DateTime? proxima;
}

/// Uma limpeza que o "Parar a série toda" vai cancelar (`cleaning_series_preview`).
class SerieLimpezaACancelar {
  const SerieLimpezaACancelar({
    required this.id,
    required this.paymentMethod,
    required this.pago,
    required this.devolveCents,
  });

  final String id;
  final String paymentMethod;
  final bool pago;
  final int devolveCents;

  factory SerieLimpezaACancelar.fromJson(Map<String, dynamic> j) =>
      SerieLimpezaACancelar(
        id: (j['id'] ?? '').toString(),
        paymentMethod: (j['payment_method'] ?? '').toString(),
        pago: j['pago'] == true,
        devolveCents: (j['devolve_cents'] as num?)?.toInt() ?? 0,
      );
}

/// O que "Parar a série toda" vai fazer (02/11/2026, zerar B2): as limpezas
/// fora das 24 h são canceladas como uma limpeza só, e as já pagas voltam
/// (total menos a taxa, que fora das 24 h é zero) à CARTEIRA BORA — desde
/// 09/11/2026 (M10 b2, ordem do Danilo de 08/11); antes era ao cartão/MB Way.
/// Sem leitura vale [vazia] — o ecrã não promete valores que não leu.
class SeriePrevisao {
  const SeriePrevisao({this.limpezas = const [], this.devolveCents = 0});

  static const vazia = SeriePrevisao();

  final List<SerieLimpezaACancelar> limpezas;
  final int devolveCents;

  factory SeriePrevisao.fromJson(Map<String, dynamic> j) {
    final lista = (j['limpezas'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => SerieLimpezaACancelar.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    return SeriePrevisao(
      limpezas: lista,
      devolveCents: (j['devolve_cents'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Reserva de limpeza (linha de cleaning_bookings).
class CleaningBooking {
  final String id;
  final String clientUserId;
  final String? cleanerId;

  /// A profissional que o cliente escolheu ao marcar (favorita / "marcar de
  /// novo"). A série repete-a (`generate_recurring_bookings`).
  final String? requestedCleanerId;
  final String? recurrenceGroupId;
  final String recurrence;
  final String cleaningType;
  final String pricingMode;
  final String? homeSize;
  final int? hours;
  final DateTime scheduledAt;
  final int durationMin;
  final String addressStreet;
  final String addressCity;
  final String addressPostal;
  final String notes;
  final String productsBy;
  final CleaningStatus status;
  final String paymentMethod;
  final String paymentStatus;
  final int baseCents;
  final int typeSurchargeCents;
  final int recurringDiscountCents;
  final int productsFeeCents;
  final int totalCents;
  final int cleanerEarningsCents;
  final int boraFeeCents;
  final int cancelFeeCents;

  /// Deslocação que a profissional recebe quando o cliente cancela com ela
  /// a caminho (24/11/2026): a taxa do cliente menos a parte da Bora. Entra
  /// no acerto da semana. 0 nos outros cancelamentos.
  final int cleanerCompensationCents;

  /// Quando a profissional começou a limpeza (null enquanto não começou).
  final DateTime? startedAt;

  /// Taxa de deslocação (19/11/2026): já está DENTRO de [totalCents] e vai
  /// inteira para a profissional. 0 a menos de 10 km de estrada da Guarda.
  final int travelFeeCents;

  /// Km de ESTRADA desde o centro da Guarda, calculados no servidor.
  final double? travelDistanceKm;

  /// Coordenadas da morada da limpeza.
  final double? lat;
  final double? lng;

  /// Equipa (19/11/2026): uma reserva por profissional, ligadas por
  /// [teamGroupId]. A vaga 1 tem o preço e o pagamento da equipa toda
  /// ([totalCents] = total da equipa); as outras têm [totalCents] = 0.
  final String? teamGroupId;
  final int teamSize;
  final int teamSlot;
  final int? teamTotalCents;

  /// Parte desta profissional (trabalho + a sua deslocação + parte dos
  /// produtos). Em dinheiro é o que ela recebe do cliente.
  final int? shareCents;
  final String? cancelReason;
  final String? cancelledBy;
  final String? offerCleanerId;
  final DateTime? offerExpiresAt;
  final DateTime? doneAt;
  final DateTime? completedAt;

  /// Quando a marcação foi feita — os primeiros minutos
  /// (`cleaning_cancel_grace_minutes`) cancelam sem taxa (31/10/2026).
  final DateTime? createdAt;

  /// Plano de limpeza (28/11/2026): a visita pertence a um plano (só cartão, cobrada
  /// 24 h antes com a profissional confirmada). null nas reservas de sempre.
  final String? planId;
  bool get isPlanVisit => planId != null;

  /// Prémio do check-in descontado nesta marcação (28/11/2026). 0 = sem prémio.
  /// O total (totalCents) já vem com o prémio descontado; a Bora paga a diferença.
  final int checkinPremioCents;
  final String? checkinValeId;

  /// Extras contados em tempo (30/11/2026, PROPOSTA-2): já dentro de [totalCents].
  final int extrasMin;
  final int extrasCents;

  /// «Precisa de mais tempo?» (30/11/2026, PROPOSTA-4): cobrado À PARTE, fora de [totalCents].
  final int tempoExtraMin;
  final int tempoExtraCents;

  const CleaningBooking({
    required this.id,
    required this.clientUserId,
    this.cleanerId,
    this.requestedCleanerId,
    this.recurrenceGroupId,
    required this.recurrence,
    required this.cleaningType,
    required this.pricingMode,
    this.homeSize,
    this.hours,
    required this.scheduledAt,
    required this.durationMin,
    required this.addressStreet,
    required this.addressCity,
    required this.addressPostal,
    required this.notes,
    required this.productsBy,
    required this.status,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.baseCents,
    required this.typeSurchargeCents,
    required this.recurringDiscountCents,
    required this.productsFeeCents,
    required this.totalCents,
    required this.cleanerEarningsCents,
    required this.boraFeeCents,
    required this.cancelFeeCents,
    this.cleanerCompensationCents = 0,
    this.startedAt,
    this.travelFeeCents = 0,
    this.travelDistanceKm,
    this.lat,
    this.lng,
    this.teamGroupId,
    this.teamSize = 1,
    this.teamSlot = 1,
    this.teamTotalCents,
    this.shareCents,
    this.cancelReason,
    this.cancelledBy,
    this.offerCleanerId,
    this.offerExpiresAt,
    this.doneAt,
    this.completedAt,
    this.createdAt,
    this.planId,
    this.checkinPremioCents = 0,
    this.checkinValeId,
    this.extrasMin = 0,
    this.extrasCents = 0,
    this.tempoExtraMin = 0,
    this.tempoExtraCents = 0,
  });

  factory CleaningBooking.fromSupabase(Map<String, dynamic> m) {
    DateTime? ts(dynamic v) =>
        v == null ? null : DateTime.tryParse(v.toString())?.toLocal();
    int i(dynamic v) => (v as num?)?.toInt() ?? 0;
    return CleaningBooking(
      id: m['id'] as String,
      clientUserId: m['client_user_id'] as String? ?? '',
      cleanerId: m['cleaner_id'] as String?,
      requestedCleanerId: m['requested_cleaner_id'] as String?,
      recurrenceGroupId: m['recurrence_group_id'] as String?,
      recurrence: m['recurrence'] as String? ?? 'single',
      cleaningType: m['cleaning_type'] as String? ?? 'standard',
      pricingMode: m['pricing_mode'] as String? ?? 'fixed',
      homeSize: m['home_size'] as String?,
      hours: (m['hours'] as num?)?.toInt(),
      scheduledAt: ts(m['scheduled_at']) ?? DateTime.now(),
      durationMin: i(m['duration_min']),
      addressStreet: m['address_street'] as String? ?? '',
      addressCity: m['address_city'] as String? ?? '',
      addressPostal: m['address_postal'] as String? ?? '',
      notes: m['notes'] as String? ?? '',
      productsBy: m['products_by'] as String? ?? 'client',
      status: CleaningStatus.fromDb(m['status'] as String?),
      paymentMethod: m['payment_method'] as String? ?? 'cash',
      paymentStatus: m['payment_status'] as String? ?? 'unpaid',
      baseCents: i(m['base_cents']),
      typeSurchargeCents: i(m['type_surcharge_cents']),
      recurringDiscountCents: i(m['recurring_discount_cents']),
      productsFeeCents: i(m['products_fee_cents']),
      totalCents: i(m['total_cents']),
      cleanerEarningsCents: i(m['cleaner_earnings_cents']),
      boraFeeCents: i(m['bora_fee_cents']),
      cancelFeeCents: i(m['cancel_fee_cents']),
      cleanerCompensationCents: i(m['cleaner_compensation_cents']),
      startedAt: ts(m['started_at']),
      travelFeeCents: i(m['travel_fee_cents']),
      travelDistanceKm: (m['travel_distance_km'] as num?)?.toDouble(),
      lat: (m['lat'] as num?)?.toDouble(),
      lng: (m['lng'] as num?)?.toDouble(),
      teamGroupId: m['team_group_id'] as String?,
      teamSize: (m['team_size'] as num?)?.toInt() ?? 1,
      teamSlot: (m['team_slot'] as num?)?.toInt() ?? 1,
      teamTotalCents: (m['team_total_cents'] as num?)?.toInt(),
      shareCents: (m['share_cents'] as num?)?.toInt(),
      cancelReason: m['cancel_reason'] as String?,
      cancelledBy: m['cancelled_by'] as String?,
      offerCleanerId: m['offer_cleaner_id'] as String?,
      offerExpiresAt: ts(m['offer_expires_at']),
      doneAt: ts(m['done_at']),
      completedAt: ts(m['completed_at']),
      createdAt: ts(m['created_at']),
      planId: m['plan_id'] as String?,
      checkinPremioCents: i(m['checkin_premio_cents']),
      checkinValeId: m['checkin_vale_id'] as String?,
      extrasMin: (m['extras_min'] as num?)?.toInt() ?? 0,
      extrasCents: (m['extras_cents'] as num?)?.toInt() ?? 0,
      tempoExtraMin: (m['tempo_extra_min'] as num?)?.toInt() ?? 0,
      tempoExtraCents: (m['tempo_extra_cents'] as num?)?.toInt() ?? 0,
    );
  }

  String get typeLabel => CleaningLabels.types[cleaningType] ?? cleaningType;
  String get sizeLabel => pricingMode == 'hourly'
      ? '${hours ?? 0}h à hora'
      : (CleaningLabels.sizes[homeSize] ?? '');
  String get recurrenceLabel =>
      CleaningLabels.recurrences[recurrence] ?? recurrence;
  bool get isRecurring => recurrence != 'single';

  /// Limpeza com mais do que uma profissional.
  bool get isTeam => teamGroupId != null && teamSize > 1;

  /// Vaga 2..N de uma equipa: não aparece nas listas do cliente (o cliente
  /// vê a equipa pela vaga 1, que tem o preço e o pagamento).
  bool get isTeamSister => isTeam && teamSlot > 1;

  /// Quanto ESTA profissional recebe do cliente em dinheiro. Fora de equipa
  /// é o total de sempre.
  int get myShareCents => isTeam ? (shareCents ?? 0) : totalCents;

  /// Total que o cliente paga (a equipa toda).
  int get clientTotalCents => isTeam ? (teamTotalCents ?? totalCents) : totalCents;

  /// Trabalho de UMA profissional (base + extra do tipo − desconto da série).
  int get perProWorkCents =>
      baseCents + typeSurchargeCents - recurringDiscountCents;

  /// Produtos de limpeza da equipa toda (uma vez só). Na vaga 1 sai do total
  /// da equipa menos o trabalho e a deslocação de cada profissional.
  int get teamProductsCents => isTeam
      ? (clientTotalCents - teamSize * (perProWorkCents + travelFeeCents))
          .clamp(0, 1 << 30)
      : productsFeeCents;

  /// O cliente pediu esta profissional pelo nome (S4): "Cliente habitual".
  bool pedidaPor(String? cleanerId) =>
      cleanerId != null &&
      cleanerId.isNotEmpty &&
      requestedCleanerId == cleanerId;

  /// Próxima limpeza da série DEPOIS desta (S1): a irmã ainda ativa mais
  /// cedo já marcada; se não houver, a data que o servidor vai gerar
  /// ([doServidor], `cleaning_series_next_at`). As canceladas não contam — a
  /// série continua depois delas. Null se não for recorrente ou sem data.
  /// Uma data do servidor já passada ([agora]) não se mostra: o gerador não
  /// cria limpezas para trás (`generate_recurring_bookings`).
  DateTime? proximaDaSerie(
      Iterable<CleaningBooking> irmas, DateTime? doServidor,
      {DateTime? agora}) {
    if (!isRecurring || recurrenceGroupId == null) return null;
    DateTime? melhor;
    for (final o in irmas) {
      if (o.id == id || o.recurrenceGroupId != recurrenceGroupId) continue;
      if (!o.status.isActive || !o.scheduledAt.isAfter(scheduledAt)) continue;
      if (melhor == null || o.scheduledAt.isBefore(melhor)) {
        melhor = o.scheduledAt;
      }
    }
    if (melhor != null) return melhor;
    if (doServidor == null || !doServidor.isAfter(scheduledAt)) return null;
    if (agora != null && doServidor.isBefore(agora)) return null;
    return doServidor;
  }

  /// Cancelar nos primeiros [minutos] depois de marcar não tem taxa — a mesma
  /// conta do servidor (`now() - created_at <= cleaning_cancel_grace_minutes`).
  bool cancelaSemTaxaPorAcabarDeMarcar(DateTime agora, int minutos) {
    final c = createdAt;
    if (c == null || minutos <= 0) return false;
    return agora.difference(c).inSeconds <= minutos * 60;
  }
}

/// Uma linha por limpeza nas listas do cliente (B4 de 03/12/2026).
///
/// Fora de equipa fica tudo. Numa equipa a linha é a vaga 1 (tem o preço e o
/// pagamento da equipa toda) — MENOS quando a vaga 1 caiu sem profissional
/// (`cancelled_no_cleaner`, cron da hora marcada) e outra vaga continua de pé
/// com a sua profissional: a equipa vai trabalhar e o cliente via a limpeza
/// como "Cancelada — sem profissional". Aí a linha é a primeira vaga viva.
List<CleaningBooking> reservasParaListaDoCliente(List<CleaningBooking> todas) {
  final porEquipa = <String, List<CleaningBooking>>{};
  for (final b in todas) {
    if (b.isTeam) porEquipa.putIfAbsent(b.teamGroupId!, () => []).add(b);
  }
  CleaningBooking? linhaDaEquipa(List<CleaningBooking> vagas) {
    final ordem = [...vagas]..sort((a, c) => a.teamSlot.compareTo(c.teamSlot));
    final principal = ordem.where((v) => v.teamSlot == 1).firstOrNull;
    if (principal == null) return null; // como antes: sem a vaga 1, não aparece
    if (principal.status != CleaningStatus.cancelledNoCleaner) return principal;
    return ordem
            .where((v) => v.teamSlot > 1 && !v.status.isCancelled)
            .firstOrNull ??
        principal;
  }

  final escolhida = <String, CleaningBooking?>{
    for (final e in porEquipa.entries) e.key: linhaDaEquipa(e.value),
  };
  return [
    for (final b in todas)
      if (!b.isTeam || identical(escolhida[b.teamGroupId], b)) b,
  ];
}

/// Cancelamento pelo CLIENTE (regra do Danilo de 24/11/2026). Espelho, só
/// para MOSTRAR antes de confirmar, da conta do servidor
/// (`cancel_cleaning_booking`, migração 20261124055354); quem decide o valor
/// é sempre o servidor. Os números vêm das definições
/// `cleaning_cancel_travel_comp_cents`, `cleaning_cancel_bora_cut_cents` e
/// `cleaning_pro_late_no_fee_minutes` — nunca cravados aqui.
///
///  * profissional atrasada (não começou [atrasoMinutos] depois da hora):
///    ninguém paga nada;
///  * nenhuma profissional a caminho: grátis;
///  * cada profissional a caminho: o cliente paga a deslocação dela, o maior
///    entre o mínimo e a taxa de deslocação dessa vaga; a profissional
///    recebe isso menos a parte da Bora.
class CancelamentoLimpeza {
  const CancelamentoLimpeza({
    required this.taxaClienteCents,
    required this.profissionaisACaminho,
    required this.profissionalAtrasada,
  });

  /// O que o cliente paga (0 = grátis).
  final int taxaClienteCents;

  /// Quantas profissionais já estavam a caminho (e contam para a taxa).
  final int profissionaisACaminho;

  /// A profissional não começou depois da tolerância: cancelamento sem taxa.
  final bool profissionalAtrasada;

  bool get gratis => taxaClienteCents <= 0;

  /// O que volta ao cliente de um pagamento por cartão/MB Way: o total
  /// menos a taxa (`cleaning-checkout`, ação reverse).
  static int devolvidoCents(int totalPagoCents, int taxaCents) {
    final r = totalPagoCents - taxaCents;
    return r > 0 ? r : 0;
  }

  /// Deslocação de UMA vaga quando a profissional está a caminho.
  static int deslocacaoDaVaga(CleaningBooking vaga, int minimoCents) =>
      vaga.travelFeeCents > minimoCents ? vaga.travelFeeCents : minimoCents;

  /// O que a profissional recebe de uma deslocação (taxa menos a parte da
  /// Bora; nunca negativo).
  static int compensacaoProfissional(int taxaVagaCents, int parteBoraCents) {
    final r = taxaVagaCents - parteBoraCents;
    return r > 0 ? r : 0;
  }

  static bool _aCaminho(CleaningBooking v) =>
      v.status == CleaningStatus.onTheWay && v.startedAt == null;

  /// Conta para a reserva [principal] (numa equipa, a vaga 1, onde está o
  /// pagamento) e as outras vagas da [equipa] (pode trazer a principal; é
  /// ignorada).
  static CancelamentoLimpeza calcular({
    required CleaningBooking principal,
    Iterable<CleaningBooking> equipa = const [],
    required DateTime agora,
    required int minimoCents,
    required int atrasoMinutos,
  }) {
    final atrasada = principal.startedAt == null &&
        agora.toUtc().isAfter(principal.scheduledAt
            .toUtc()
            .add(Duration(minutes: atrasoMinutos)));
    if (atrasada) {
      return const CancelamentoLimpeza(
          taxaClienteCents: 0,
          profissionaisACaminho: 0,
          profissionalAtrasada: true);
    }
    var taxa = 0;
    var n = 0;
    if (_aCaminho(principal)) {
      taxa += deslocacaoDaVaga(principal, minimoCents);
      n++;
    }
    if (principal.teamGroupId != null && principal.teamSlot == 1) {
      for (final v in equipa) {
        if (v.id == principal.id ||
            v.teamGroupId != principal.teamGroupId ||
            v.teamSlot <= 1) {
          continue;
        }
        if (_aCaminho(v)) {
          taxa += deslocacaoDaVaga(v, minimoCents);
          n++;
        }
      }
    }
    return CancelamentoLimpeza(
        taxaClienteCents: taxa,
        profissionaisACaminho: n,
        profissionalAtrasada: false);
  }
}

/// Orçamento devolvido pela RPC cleaning_quote (preço live no wizard).
class CleaningQuote {
  final int baseCents;
  final int typeSurchargeCents;
  final int recurringDiscountCents;
  final int productsFeeCents;
  final int totalCents;
  final int durationMin;

  /// Taxa de deslocação (19/11/2026, RPC `cleaning_quote_at`). Já está
  /// incluída em [totalCents]. 0 sem morada ou a menos de 10 km de estrada.
  final int travelFeeCents;

  /// Km de ESTRADA até ao centro da Guarda, como o servidor os devolve.
  /// A app NUNCA calcula distâncias: só mostra este número.
  final double? travelDistanceKm;

  /// Morada além do máximo da limpeza ([maxDistanceKm], vem do servidor).
  final bool outOfArea;
  final double? maxDistanceKm;

  /// Equipa (RPC `cleaning_quote_team`): nº de profissionais e a parte de
  /// cada uma. Com 1 profissional, [shares] tem uma só linha (ou fica vazio).
  final int teamSize;
  final List<TeamShare> shares;

  const CleaningQuote({
    required this.baseCents,
    required this.typeSurchargeCents,
    required this.recurringDiscountCents,
    required this.productsFeeCents,
    required this.totalCents,
    required this.durationMin,
    this.travelFeeCents = 0,
    this.travelDistanceKm,
    this.outOfArea = false,
    this.maxDistanceKm,
    this.teamSize = 1,
    this.shares = const [],
  });

  /// Trabalho de UMA profissional (base + extra do tipo − desconto da série).
  int get perProWorkCents =>
      baseCents + typeSurchargeCents - recurringDiscountCents;

  /// Deslocação da equipa toda (cada profissional conduz e recebe a sua).
  int get teamTravelFeeCents => travelFeeCents * teamSize;

  factory CleaningQuote.fromJson(Map<String, dynamic> m) => CleaningQuote(
        baseCents: (m['base_cents'] as num?)?.toInt() ?? 0,
        typeSurchargeCents: (m['type_surcharge_cents'] as num?)?.toInt() ?? 0,
        recurringDiscountCents:
            (m['recurring_discount_cents'] as num?)?.toInt() ?? 0,
        productsFeeCents: (m['products_fee_cents'] as num?)?.toInt() ?? 0,
        totalCents: (m['total_cents'] as num?)?.toInt() ?? 0,
        durationMin: (m['duration_min'] as num?)?.toInt() ?? 180,
        travelFeeCents: (m['travel_fee_cents'] as num?)?.toInt() ?? 0,
        travelDistanceKm: (m['travel_distance_km'] as num?)?.toDouble(),
        outOfArea: m['out_of_area'] == true,
        maxDistanceKm: (m['max_distance_km'] as num?)?.toDouble(),
        teamSize: (m['team_size'] as num?)?.toInt() ?? 1,
        shares: [
          for (final x in (m['shares'] as List? ?? const []))
            TeamShare.fromJson(Map<String, dynamic>.from(x as Map)),
        ],
      );
}

/// A parte de uma profissional numa equipa (vem do servidor).
class TeamShare {
  final int slot;
  final int shareCents;
  final int cleanerEarningsCents;

  const TeamShare({
    required this.slot,
    required this.shareCents,
    required this.cleanerEarningsCents,
  });

  factory TeamShare.fromJson(Map<String, dynamic> m) => TeamShare(
        slot: (m['slot'] as num?)?.toInt() ?? 1,
        shareCents: (m['share_cents'] as num?)?.toInt() ?? 0,
        cleanerEarningsCents:
            (m['cleaner_earnings_cents'] as num?)?.toInt() ?? 0,
      );
}

/// Perfil público de profissional disponível (Passo 3 do wizard).
class AvailableCleaner {
  final String id;
  final String name;
  final String photoUrl;
  final String bio;
  final double ratingAvg;
  final int ratingsCount;
  final int cleaningsDone;
  final bool isFavorite;

  const AvailableCleaner({
    required this.id,
    required this.name,
    required this.photoUrl,
    required this.bio,
    required this.ratingAvg,
    required this.ratingsCount,
    required this.cleaningsDone,
    required this.isFavorite,
  });

  factory AvailableCleaner.fromJson(Map<String, dynamic> m) => AvailableCleaner(
        id: m['id'] as String,
        name: m['name'] as String? ?? '',
        photoUrl: m['photo_url'] as String? ?? '',
        bio: m['bio'] as String? ?? '',
        ratingAvg: (m['rating_avg'] as num?)?.toDouble() ?? 0,
        ratingsCount: (m['ratings_count'] as num?)?.toInt() ?? 0,
        cleaningsDone: (m['cleanings_done'] as num?)?.toInt() ?? 0,
        isFavorite: m['is_favorite'] == true,
      );
}

/// Registo da própria profissional (linha de cleaners — app da profissional).
class CleanerProfile {
  final String id;
  final String userId;
  final String name;
  final String phone;
  final String bio;
  final String photoUrl;
  final String approvalStatus; // pending | approved | rejected | suspended
  final bool isActive;
  final double serviceRadiusKm;
  final String baseAddress;
  final double? baseLat;
  final double? baseLng;
  final double ratingAvg;
  final int ratingsCount;
  final int cleaningsDone;
  final String? rejectionReason;

  const CleanerProfile({
    required this.id,
    required this.userId,
    required this.name,
    required this.phone,
    required this.bio,
    required this.photoUrl,
    required this.approvalStatus,
    required this.isActive,
    required this.serviceRadiusKm,
    required this.baseAddress,
    this.baseLat,
    this.baseLng,
    required this.ratingAvg,
    required this.ratingsCount,
    required this.cleaningsDone,
    this.rejectionReason,
  });

  factory CleanerProfile.fromSupabase(Map<String, dynamic> m) => CleanerProfile(
        id: m['id'] as String,
        userId: m['user_id'] as String? ?? '',
        name: m['name'] as String? ?? '',
        phone: m['phone'] as String? ?? '',
        bio: m['bio'] as String? ?? '',
        photoUrl: m['photo_url'] as String? ?? '',
        approvalStatus: m['approval_status'] as String? ?? 'pending',
        isActive: m['is_active'] == true,
        serviceRadiusKm: (m['service_radius_km'] as num?)?.toDouble() ?? 10,
        baseAddress: m['base_address'] as String? ?? '',
        baseLat: (m['base_lat'] as num?)?.toDouble(),
        baseLng: (m['base_lng'] as num?)?.toDouble(),
        ratingAvg: (m['rating_avg'] as num?)?.toDouble() ?? 0,
        ratingsCount: (m['ratings_count'] as num?)?.toInt() ?? 0,
        cleaningsDone: (m['cleanings_done'] as num?)?.toInt() ?? 0,
        rejectionReason: m['rejection_reason'] as String?,
      );

  bool get isApproved => approvalStatus == 'approved';
}

/// Janela de disponibilidade semanal da profissional.
class CleanerSlot {
  final int weekday; // 0=domingo … 6=sábado
  final String start; // 'HH:mm'
  final String end;

  const CleanerSlot(
      {required this.weekday, required this.start, required this.end});

  Map<String, dynamic> toJson() =>
      {'weekday': weekday, 'start': start, 'end': end};

  factory CleanerSlot.fromSupabase(Map<String, dynamic> m) => CleanerSlot(
        weekday: (m['weekday'] as num).toInt(),
        start: (m['start_time'] as String).substring(0, 5),
        end: (m['end_time'] as String).substring(0, 5),
      );

  static const weekdaysPt = ['Dom', 'Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb'];
}
