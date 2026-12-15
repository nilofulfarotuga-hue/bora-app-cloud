import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/falha_de_acao.dart';
import '../models/cleaning_models.dart';
import '../services/definicoes_cache.dart';
import '../utils/falha_servidor.dart';

/// LIMPEZA — store reativo do cliente. Camada read-only: preço e transições
/// passam SEMPRE por RPC no backend (cleaning_quote / create_cleaning_booking).
/// Espelha o padrão TvdeStore (vertical paralela, realtime por reserva).
class CleaningStore extends ChangeNotifier {
  SupabaseClient get _sb => Supabase.instance.client;
  String? get _uid => _sb.auth.currentUser?.id;

  // ── Reservas do cliente ──────────────────────────────────────────────────
  List<CleaningBooking> _bookings = const [];

  /// As reservas do cliente para as listas: uma linha por equipa (a vaga 1,
  /// que tem o preço e o pagamento; ou a primeira vaga viva se a vaga 1 caiu
  /// sem profissional e a equipa continua — ver [reservasParaListaDoCliente]).
  List<CleaningBooking> get bookings => reservasParaListaDoCliente(_bookings);

  /// Todas as vagas de uma equipa, por ordem (vaga 1 primeiro), do que já foi
  /// carregado. Vazia fora de equipa.
  List<CleaningBooking> teamOf(CleaningBooking b) {
    final g = b.teamGroupId;
    if (g == null) return const [];
    return _bookings.where((x) => x.teamGroupId == g).toList()
      ..sort((a, c) => a.teamSlot.compareTo(c.teamSlot));
  }

  /// Relê do servidor as vagas de uma equipa (acompanhamento do cliente).
  Future<List<CleaningBooking>> loadTeam(String teamGroupId) async {
    try {
      final rows = await _sb
          .from('cleaning_bookings')
          .select()
          .eq('team_group_id', teamGroupId)
          .order('team_slot')
          .timeout(kAcaoTimeout);
      final team =
          rows.map<CleaningBooking>(CleaningBooking.fromSupabase).toList();
      final ids = {for (final t in team) t.id};
      _bookings = [
        for (final b in _bookings)
          if (!ids.contains(b.id)) b,
        ...team,
      ]..sort((a, c) => c.scheduledAt.compareTo(a.scheduledAt));
      notifyListeners();
      return team;
    } catch (e) {
      debugPrint('CleaningStore.loadTeam error => $e');
      return _bookings.where((b) => b.teamGroupId == teamGroupId).toList()
        ..sort((a, c) => a.teamSlot.compareTo(c.teamSlot));
    }
  }

  /// Nome da profissional de uma vaga (null enquanto ninguém aceitou).
  Future<String?> cleanerNameOf(String bookingId) async {
    try {
      final res = await _sb.rpc('cleaning_booking_cleaner_public',
          params: {'p_booking_id': bookingId}).timeout(kAcaoTimeout);
      if (res is Map) return res['name'] as String?;
    } catch (e) {
      debugPrint('CleaningStore.cleanerNameOf error => $e');
    }
    return null;
  }

  /// Ativas pela ordem em que acontecem (a mais próxima primeiro — S3,
  /// 01/11/2026). O histórico fica do mais recente para o mais antigo.
  List<CleaningBooking> get activeBookings =>
      bookings.where((b) => b.status.isActive).toList()
        ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
  List<CleaningBooking> get pastBookings =>
      bookings.where((b) => !b.status.isActive).toList();

  /// Reserva aberta no ecrã de acompanhamento (atualizada por realtime).
  CleaningBooking? _tracked;
  CleaningBooking? get tracked => _tracked;

  bool _busy = false;
  bool get busy => _busy;

  /// cleaning_stripe_enabled — enquanto false, cartão/MB Way ficam
  /// "brevemente" no wizard (Lista Vermelha: cobrança real só após "vai").
  bool _stripeEnabled = false;
  bool get stripeEnabled => _stripeEnabled;

  RealtimeChannel? _channel;

  // ══════════════════════════════════════════════════════════════════════════
  // SETTINGS
  // ══════════════════════════════════════════════════════════════════════════

  /// Lê um setting via get_setting; devolve [fallback] em erro (padrão TvdeStore).
  Future<int> getSettingInt(String key, int fallback) async {
    try {
      final res = await lerDefinicao(_sb, key).timeout(kAcaoTimeout);
      if (res == null) return fallback;
      return int.tryParse(res.toString()) ?? fallback;
    } catch (e) {
      debugPrint('CleaningStore.getSettingInt($key) error => $e');
      return fallback;
    }
  }

  Future<void> refreshStripeEnabled() async {
    try {
      final res = await lerDefinicao(_sb, 'cleaning_stripe_enabled').timeout(kAcaoTimeout);
      _stripeEnabled = res?.toString() == 'true';
      notifyListeners();
    } catch (e) {
      debugPrint('CleaningStore.refreshStripeEnabled error => $e');
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // ORÇAMENTO + PROFISSIONAIS DISPONÍVEIS (wizard)
  // ══════════════════════════════════════════════════════════════════════════

  /// Porque falhou o último [quote] (null = não falhou). O ecrã escolhe a
  /// frase por aqui: sem permissão nunca é "verifica a ligação"
  /// (erros-visitante-2026-12-15).
  FalhaServidor? ultimaFalhaOrcamento;

  /// Orçamento server-side. null em erro (o motivo fica em
  /// [ultimaFalhaOrcamento]).
  ///
  /// 19/11/2026: com a morada da limpeza vai a `cleaning_quote_at`, que soma a
  /// taxa de deslocação (km de ESTRADA ao centro da Guarda, calculados no
  /// servidor) e diz se a morada fica fora da área. Sem coordenadas a taxa é 0
  /// (a localização nunca trava). Se a `cleaning_quote_at` falhar SEM morada,
  /// cai na `cleaning_quote` de sempre (o resultado é o mesmo). COM morada não
  /// cai: mostrar um preço sem a taxa seria mostrar menos do que se cobra.
  Future<CleaningQuote?> quote({
    required String cleaningType,
    required String pricingMode,
    String? homeSize,
    int? hours,
    String recurrence = 'single',
    String productsBy = 'client',
    double? lat,
    double? lng,
    int teamSize = 1,
  }) async {
    ultimaFalhaOrcamento = null;
    final params = <String, dynamic>{
      'p_cleaning_type': cleaningType,
      'p_pricing_mode': pricingMode,
      'p_home_size': homeSize,
      'p_hours': hours,
      'p_recurrence': recurrence,
      'p_products_by': productsBy,
    };
    // Equipa (19/11/2026): preço de N profissionais, todo no servidor.
    if (teamSize > 1) {
      try {
        final res = await _sb.rpc('cleaning_quote_team', params: {
          ...params,
          'p_lat': lat,
          'p_lng': lng,
          'p_team_size': teamSize,
        }).timeout(kAcaoTimeout);
        return CleaningQuote.fromJson(_asMap(res));
      } catch (e) {
        debugPrint('CleaningStore.quote (cleaning_quote_team) error => $e');
        ultimaFalhaOrcamento = classificarFalha(e);
        return null;
      }
    }
    try {
      final res = await _sb.rpc('cleaning_quote_at', params: {
        ...params,
        'p_lat': lat,
        'p_lng': lng,
      }).timeout(kAcaoTimeout);
      return CleaningQuote.fromJson(_asMap(res));
    } catch (e) {
      debugPrint('CleaningStore.quote (cleaning_quote_at) error => $e');
      if (lat != null && lng != null) {
        ultimaFalhaOrcamento = classificarFalha(e);
        return null;
      }
    }
    try {
      final res =
          await _sb.rpc('cleaning_quote', params: params).timeout(kAcaoTimeout);
      return CleaningQuote.fromJson(_asMap(res));
    } catch (e) {
      debugPrint('CleaningStore.quote error => $e');
      ultimaFalhaOrcamento = classificarFalha(e);
      return null;
    }
  }

  /// Profissionais aprovadas + disponíveis no slot (Passo 3 do wizard).
  Future<List<AvailableCleaner>> listAvailableCleaners({
    required DateTime scheduledAt,
    required int durationMin,
    double? lat,
    double? lng,
  }) async {
    try {
      final res = await _sb.rpc('cleaning_list_available_cleaners', params: {
        'p_scheduled_at': scheduledAt.toUtc().toIso8601String(),
        'p_duration_min': durationMin,
        'p_lat': lat,
        'p_lng': lng,
      }).timeout(kAcaoTimeout);
      if (res is! List) return const [];
      return res
          .map((m) => AvailableCleaner.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (e) {
      debugPrint('CleaningStore.listAvailableCleaners error => $e');
      return const [];
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // RESERVA
  // ══════════════════════════════════════════════════════════════════════════

  /// Cria a reserva (preço 100% server-side) e começa a segui-la ao vivo.
  Future<CleaningBooking?> createBooking({
    required String cleaningType,
    required String pricingMode,
    String? homeSize,
    int? hours,
    required DateTime scheduledAt,
    required String recurrence,
    required String productsBy,
    required String paymentMethod,
    required String addressStreet,
    required String addressCity,
    required String addressPostal,
    double? lat,
    double? lng,
    String notes = '',
    String? requestedCleanerId,
    int teamSize = 1,
    /// Prémio do check-in a usar (28/11/2026): o servidor valida o vale e desconta.
    String? checkinValeId,
  }) async {
    _setBusy(true);
    try {
      // Uma chave por marcação, criada AQUI e não dentro do fecho: se o tecto de
      // tempo disparar e o pedido for repetido, vai a MESMA chave, e o servidor
      // devolve a reserva que já criou em vez de criar uma segunda. Se nascesse
      // dentro do fecho, a repetição levava chave nova e o duplicado voltava.
      final chaveDaMarcacao = const Uuid().v4();
      final res = await criarComTectoSeguro(() => _sb.rpc('create_cleaning_booking', params: {
        'p_idempotency_key': chaveDaMarcacao,
        'p_cleaning_type': cleaningType,
        'p_pricing_mode': pricingMode,
        'p_home_size': homeSize,
        'p_hours': hours,
        'p_scheduled_at': scheduledAt.toUtc().toIso8601String(),
        'p_recurrence': recurrence,
        'p_products_by': productsBy,
        'p_payment_method': paymentMethod,
        'p_address_street': addressStreet,
        'p_address_city': addressCity,
        'p_address_postal': addressPostal,
        'p_lat': lat,
        'p_lng': lng,
        'p_notes': notes,
        'p_requested_cleaner_id': requestedCleanerId,
        // Só vai com equipa: o servidor antigo não conhece o parâmetro.
        if (teamSize > 1) 'p_team_size': teamSize,
        // Só vai com o prémio: sem ele, a chamada é igual à de sempre.
        if (checkinValeId != null) 'p_checkin_vale_id': checkinValeId,
      }), trabalho: TrabalhoEmCurso.limpeza);
      final booking = CleaningBooking.fromSupabase(_asMap(res));
      _tracked = booking;
      _subscribeBooking(booking.id);
      await loadMyBookings();
      return booking;
    } catch (e) {
      debugPrint('CleaningStore.createBooking error => $e');
      rethrow;
    } finally {
      _setBusy(false);
    }
  }

  /// A última leitura de [loadMyBookings] falhou (a lista é a anterior).
  /// O separador Reservas usa isto para avisar em vez de dizer "nada marcado".
  bool _myBookingsFailed = false;
  bool get myBookingsFailed => _myBookingsFailed;

  /// Carrega as reservas do cliente (ativas + histórico, mais recentes primeiro).
  Future<void> loadMyBookings() async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final rows = await _sb
          .from('cleaning_bookings')
          .select()
          .eq('client_user_id', uid)
          .order('scheduled_at', ascending: false)
          .limit(50);
      _bookings =
          rows.map<CleaningBooking>(CleaningBooking.fromSupabase).toList();
      _myBookingsFailed = false;
      notifyListeners();
    } catch (e) {
      debugPrint('CleaningStore.loadMyBookings error => $e');
      _myBookingsFailed = true;
    }
  }

  /// Abre uma reserva no acompanhamento e liga o realtime dela.
  void trackBooking(CleaningBooking booking) {
    _tracked = booking;
    _subscribeBooking(booking.id);
    notifyListeners();
  }

  void _subscribeBooking(String bookingId) {
    _unsubscribe();
    _channel = _sb.channel('cleaning_booking_$bookingId')
      ..onPostgresChanges(
        event: PostgresChangeEvent.update,
        schema: 'public',
        table: 'cleaning_bookings',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'id',
          value: bookingId,
        ),
        callback: (payload) {
          final updated = CleaningBooking.fromSupabase(payload.newRecord);
          _tracked = updated;
          // Realtime substitui objetos — comparar por ID, nunca por referência.
          _bookings = [
            for (final b in _bookings) b.id == updated.id ? updated : b
          ];
          notifyListeners();
        },
      )
      ..subscribe();
  }

  /// Espelho do servidor ao voltar ao foreground (2026-08-16): rebusca a
  /// reserva acompanhada por id. O realtime pode ter perdido eventos com a
  /// app em background — a tela nunca assume o estado local como verdade.
  Future<void> refreshTracked() async {
    final t = _tracked;
    if (t == null) return;
    try {
      final row = await _sb
          .from('cleaning_bookings')
          .select()
          .eq('id', t.id)
          .maybeSingle()
          // 24/11/2026: o cancelamento espera por esta leitura antes do aviso;
          // sem limite de tempo, uma rede parada prendia o botão.
          .timeout(kAcaoTimeout);
      if (row != null) {
        final updated =
            CleaningBooking.fromSupabase(Map<String, dynamic>.from(row));
        _tracked = updated;
        _bookings = [
          for (final b in _bookings) b.id == updated.id ? updated : b
        ];
        notifyListeners();
      }
    } catch (e) {
      debugPrint('CleaningStore.refreshTracked error => $e');
    }
  }

  /// Fecha o acompanhamento (após concluir/cancelar/sair do ecrã).
  void clearTracked() {
    _unsubscribe();
    _tracked = null;
    notifyListeners();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // AÇÕES DO CLIENTE
  // ══════════════════════════════════════════════════════════════════════════

  /// Cliente confirma a conclusão (liberta o pagamento à profissional).
  Future<CleaningBooking?> confirmCompleted(String bookingId) async {
    _setBusy(true);
    try {
      final res = await _sb
          .rpc('client_confirm_cleaning', params: {'p_booking_id': bookingId}).timeout(kAcaoTimeout);
      final booking = CleaningBooking.fromSupabase(_asMap(res));
      _applyUpdate(booking);
      return booking;
    } catch (e) {
      debugPrint('CleaningStore.confirmCompleted error => $e');
      rethrow;
    } finally {
      _setBusy(false);
    }
  }

  /// Cancela a reserva. A taxa (grátis / 50% / 100%) é decidida no backend.
  Future<CleaningBooking?> cancelBooking(String bookingId,
      {String reason = ''}) async {
    _setBusy(true);
    try {
      final res = await _sb.rpc('cancel_cleaning_booking', params: {
        'p_booking_id': bookingId,
        'p_reason': reason,
        'p_no_show': false,
      }).timeout(kAcaoTimeout);
      final booking = CleaningBooking.fromSupabase(_asMap(res));
      _applyUpdate(booking);
      return booking;
    } catch (e) {
      debugPrint('CleaningStore.cancelBooking error => $e');
      rethrow;
    } finally {
      _setBusy(false);
    }
  }

  /// O que "Parar a série toda" vai cancelar e quanto volta
  /// (`cleaning_series_preview`, só leitura). Erro = [SeriePrevisao.vazia].
  Future<SeriePrevisao> previsaoSerie(String groupId) async {
    try {
      final res = await _sb.rpc('cleaning_series_preview',
          params: {'p_group_id': groupId}).timeout(kAcaoTimeout);
      return SeriePrevisao.fromJson(_asMap(res));
    } catch (e) {
      debugPrint('CleaningStore.previsaoSerie error => $e');
      return SeriePrevisao.vazia;
    }
  }

  /// Pára a série inteira: não se geram mais limpezas e as já marcadas para
  /// daqui a mais de 24 h são canceladas sem taxa (`cancel_cleaning_series`).
  ///
  /// 02/11/2026 (zerar B2): cada uma é cancelada no servidor como uma limpeza
  /// só (mesma taxa, mesmo aviso).
  /// 09/11/2026 (M10 b2, ordem do Danilo de 08/11): as já pagas voltam à
  /// CARTEIRA BORA, creditadas pelo próprio servidor dentro do
  /// `cancel_cleaning_series` (migração 20261109020000). A app NÃO pede o
  /// estorno ao cartão/MB Way ([reversePayment]): pedi-lo devolvia duas vezes.
  Future<void> cancelSeries(String groupId) async {
    _setBusy(true);
    try {
      await pararSerieNoServidor(groupId);
      // O servidor gravou a paragem: o ecrã mostra "Série parada" já, mesmo
      // que a leitura de cleaning_recurrence_stops ainda não chegue.
      _series[groupId] = const SerieEstado(parada: true);
      await loadMyBookings();
    } catch (e) {
      debugPrint('CleaningStore.cancelSeries error => $e');
      rethrow;
    } finally {
      _setBusy(false);
    }
  }

  /// A chamada `cancel_cleaning_series` (separada para os testes sem rede).
  @protected
  Future<void> pararSerieNoServidor(String groupId) async {
    await _sb.rpc('cancel_cleaning_series', params: {'p_group_id': groupId}).timeout(kAcaoTimeout);
  }

  // ── Série de recorrência (S1/S3, 01/11/2026) ──────────────────────────────
  // A app só LÊ: a série é gerida no servidor (generate_recurring_bookings,
  // cancel_cleaning_series). Cancelar UMA limpeza não pára a série.

  final Map<String, SerieEstado> _series = <String, SerieEstado>{};

  /// O último estado lido da série [groupId] (null se ainda não se leu).
  SerieEstado? serieEmCache(String groupId) => _series[groupId];

  /// Lê se a série está parada (`cleaning_recurrence_stops`, RLS: o cliente e
  /// a profissional da série) e a próxima data (`cleaning_series_next_at`).
  /// Erro ou vazio = "não parada"; sem data = null. Nunca lança.
  Future<SerieEstado> estadoDaSerie(String groupId) async {
    var parada = false;
    DateTime? proxima;
    try {
      final rows = await _sb
          .from('cleaning_recurrence_stops')
          .select('group_id')
          .eq('group_id', groupId)
          .limit(1)
          .timeout(kAcaoTimeout);
      parada = rows.isNotEmpty;
    } catch (e) {
      debugPrint('CleaningStore.estadoDaSerie(stops) error => $e');
    }
    if (!parada) {
      try {
        final res = await _sb.rpc('cleaning_series_next_at',
            params: {'p_gid': groupId}).timeout(kAcaoTimeout);
        proxima = res == null ? null : DateTime.tryParse(res.toString());
      } catch (e) {
        debugPrint('CleaningStore.estadoDaSerie(next_at) error => $e');
      }
    }
    // Uma paragem já confirmada por esta app não volta atrás por uma leitura
    // que falhou.
    if (!parada && _series[groupId]?.parada == true) {
      return _series[groupId]!;
    }
    final estado = SerieEstado(parada: parada, proxima: proxima);
    _series[groupId] = estado;
    notifyListeners();
    return estado;
  }

  /// Lê o estado das séries das limpezas ativas (lista "Os meus pedidos").
  Future<void> carregarSeries() async {
    final grupos = <String>{
      for (final b in activeBookings)
        if (b.isRecurring && b.recurrenceGroupId != null) b.recurrenceGroupId!,
    };
    for (final g in grupos) {
      await estadoDaSerie(g);
    }
  }

  /// Avalia a profissional (1–5 estrelas) após done/completed.
  Future<void> rateCleaner(String bookingId, int stars,
      {String? comment}) async {
    _setBusy(true);
    try {
      await _sb.rpc('cleaning_submit_rating', params: {
        'p_booking_id': bookingId,
        'p_stars': stars,
        'p_comment': comment ?? '',
      }).timeout(kAcaoTimeout);
    } catch (e) {
      debugPrint('CleaningStore.rateCleaner error => $e');
      rethrow;
    } finally {
      _setBusy(false);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PAGAMENTO — Edge Fn ISOLADA cleaning-checkout (Lista Vermelha; LIVE após
  // "vai" 2026-07-05). Cartão E MB Way cobram NA RESERVA (decisão do Danilo
  // 2026-07-05 — o hold manual de cartão expirava em ~7 dias); cancelamento
  // faz estorno automático do que exceder a taxa ('reverse').
  // ══════════════════════════════════════════════════════════════════════════

  /// Cria o PaymentIntent do CARTÃO (cobra na reserva). Devolve
  /// {clientSecret, paymentIntentId, amountCents, status, requiresAction}
  /// ou null em erro.
  ///
  /// Carteira Unica (2026-07-21): com [savedPmId] a Edge Fn cria o PI ja
  /// confirmado off_session (1 toque) e devolve `requiresAction` quando o
  /// banco ainda exige 3DS.
  Future<Map<String, dynamic>?> createCardPayment(String bookingId,
      {String? savedPmId}) async {
    try {
      final res = await _sb.functions.invoke('cleaning-checkout', body: {
        'action': 'create',
        'bookingId': bookingId,
        if (savedPmId != null) 'saved_pm_id': savedPmId,
        'stripe_contas_v2': true, // duas contas Stripe (02/11/2026)
      });
      final data = res.data;
      if (data is Map && data['clientSecret'] != null) {
        return Map<String, dynamic>.from(data);
      }
      debugPrint('CleaningStore.createCardPayment bad response => $data');
      return null;
    } catch (e) {
      debugPrint('CleaningStore.createCardPayment error => $e');
      return null;
    }
  }

  /// Cria + confirma o PaymentIntent MB WAY (push para a app MB WAY).
  /// Devolve {paymentIntentId, status, amountCents} ou null em erro.
  Future<Map<String, dynamic>?> createMbwayPayment(
      String bookingId, String phone) async {
    try {
      final res = await _sb.functions.invoke('cleaning-checkout', body: {
        'action': 'create_mbway',
        'bookingId': bookingId,
        'phone': phone,
        'stripe_contas_v2': true, // duas contas Stripe (02/11/2026)
      });
      final data = res.data;
      if (data is Map && data['paymentIntentId'] != null) {
        return Map<String, dynamic>.from(data);
      }
      debugPrint('CleaningStore.createMbwayPayment bad response => $data');
      return null;
    } catch (e) {
      debugPrint('CleaningStore.createMbwayPayment error => $e');
      return null;
    }
  }

  /// Valida o PI na Stripe e marca payment_status='held'. Devolve false
  /// enquanto o pagamento não estiver confirmado (402) — usado no poll MB Way.
  Future<bool> markPaymentHeld(String bookingId, String paymentIntentId) async {
    try {
      final res = await _sb.functions.invoke('cleaning-checkout', body: {
        'action': 'mark_held',
        'bookingId': bookingId,
        'paymentIntentId': paymentIntentId,
      });
      return res.data is Map && (res.data as Map)['ok'] == true;
    } catch (e) {
      debugPrint('CleaningStore.markPaymentHeld pending/erro => $e');
      return false;
    }
  }

  /// Cancelamento: estorna o que exceder a taxa de cancelamento (cartão e
  /// MB Way, ambos cobrados na reserva). No-op se não houver PaymentIntent.
  Future<void> reversePayment(String bookingId) async {
    try {
      await _sb.functions.invoke('cleaning-checkout',
          body: {'action': 'reverse', 'bookingId': bookingId});
    } catch (e) {
      debugPrint('CleaningStore.reversePayment error => $e');
    }
  }

  // ── infra ────────────────────────────────────────────────────────────────

  void _applyUpdate(CleaningBooking updated) {
    _tracked = _tracked?.id == updated.id ? updated : _tracked;
    _bookings = [
      for (final b in _bookings) b.id == updated.id ? updated : b
    ];
    notifyListeners();
  }

  Map<String, dynamic> _asMap(dynamic res) {
    if (res is Map) return Map<String, dynamic>.from(res);
    if (res is List && res.isNotEmpty) {
      return Map<String, dynamic>.from(res.first as Map);
    }
    throw StateError('Resposta inesperada da RPC: $res');
  }

  void _setBusy(bool v) {
    _busy = v;
    notifyListeners();
  }

  void _unsubscribe() {
    if (_channel != null) {
      _sb.removeChannel(_channel!);
      _channel = null;
    }
  }

  @override
  void dispose() {
    _unsubscribe();
    super.dispose();
  }
}
