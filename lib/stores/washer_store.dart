import 'dart:async';

import '../services/incoming_job_alert.dart';
import '../services/oferta_trabalho_aviso.dart';
import '../services/servico_localizacao.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/carwash_models.dart';
import '../models/falha_de_acao.dart';

/// LAVAGEM AUTO — store do lavador.
///
/// LIÇÃO CARA (Valdemir, 16/08): a identidade do profissional é o `user_id`.
/// O perfil resolve-se SEMPRE por `washers.user_id = auth.uid()`, e todas as
/// consultas de pedidos filtram pelo `washers.id` que daí sai — exatamente a
/// mesma chave que as policies de SELECT e de UPDATE usam
/// (`_carwash_my_washer_id()`). Se divergirem, o lavador vê o pedido e não
/// consegue avançá-lo, e o bug fica escondido.
class WasherStore extends ChangeNotifier {
  SupabaseClient get _sb => Supabase.instance.client;
  String? get _uid => _sb.auth.currentUser?.id;

  WasherProfile? _profile;
  WasherProfile? get profile => _profile;
  bool get isWasher => _profile != null;
  bool get isApproved => _profile?.isApproved == true;

  /// Ofertas por responder (o servidor roda-as com timeout).
  List<CarwashBooking> _offers = const [];
  List<CarwashBooking> get offers => _offers;

  /// [09/10] As ofertas que ainda esperam resposta AGORA (prazo por passar),
  /// só de lavador aprovado. É o que o cartão global da oferta mostra.
  List<CarwashBooking> ofertasVivas({DateTime? agora}) {
    if (!isApproved) return const [];
    final now = agora ?? DateTime.now();
    return _offers
        .where((b) =>
            (b.washerId == null || b.washerId!.isEmpty) &&
            (b.offerExpiresAt == null || b.offerExpiresAt!.isAfter(now)))
        .toList();
  }

  /// Trabalhos já aceites e ainda por fechar.
  List<CarwashBooking> _jobs = const [];
  List<CarwashBooking> get jobs => _jobs;

  CarwashBooking? get activeJob =>
      _jobs.where((j) => j.status.isActive).isEmpty ? null : _jobs.firstWhere((j) => j.status.isActive);

  bool _busy = false;
  bool get busy => _busy;

  RealtimeChannel? _channel;

  // ══════════════════════════════════════════════════════════════════════════
  // PERFIL — a chave é o user_id
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> loadProfile() async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final row = await _sb
          .from('washers')
          .select()
          .eq('user_id', uid) // <- user_id, nunca o id da tabela
          .maybeSingle()
          .timeout(kAcaoTimeout);
      _profile = row == null
          ? null
          : WasherProfile.fromSupabase(Map<String, dynamic>.from(row));
      notifyListeners();
      if (_profile != null) _subscribe();
    } catch (e) {
      debugPrint('WasherStore.loadProfile => $e');
    }
  }

  /// Candidatura a lavador. Molde do `CleanerStore.apply` — mesmos campos,
  /// mesma ordem, mesma forma de erro. A diferenca esta so no nome da funcao.
  ///
  /// Ate 2026-08-29 este metodo nao existia e nao havia funcao na base: a
  /// Lavagem Auto estava aberta ao publico sem que ninguem se pudesse
  /// inscrever para a fazer.
  Future<void> apply({
    required String name,
    required String phone,
    String email = '',
    String nif = '',
    String bio = '',
    String baseAddress = '',
    double? baseLat,
    double? baseLng,
    double serviceRadiusKm = 10,
    String photoUrl = '',
    Map<String, dynamic> docs = const {},
  }) async {
    _setBusy(true);
    try {
      final res = await _sb.rpc('washer_apply', params: {
        'p_name': name,
        'p_phone': phone,
        'p_email': email,
        'p_nif': nif,
        'p_bio': bio,
        'p_photo_url': photoUrl,
        'p_base_address': baseAddress,
        'p_base_lat': baseLat,
        'p_base_lng': baseLng,
        'p_service_radius_km': serviceRadiusKm,
        'p_docs': docs,
      }).timeout(kAcaoTimeout);
      _profile = WasherProfile.fromSupabase(Map<String, dynamic>.from(res as Map));
      notifyListeners();
      if (_profile != null) _subscribe();
    } catch (e) {
      debugPrint('WasherStore.apply error => $e');
      rethrow;
    } finally {
      _setBusy(false);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // OFERTAS E TRABALHOS
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> refreshAll() async {
    await Future.wait([loadOffers(), loadJobs()]);
  }

  Future<void> loadOffers() async {
    final w = _profile;
    if (w == null) return;
    try {
      final rows = await _sb
          .from('carwash_bookings')
          .select(kCarwashColunasLavador)
          .eq('offer_washer_id', w.id) // mesma chave da policy
          .eq('status', 'scheduled')
          .order('scheduled_at')
          .timeout(kAcaoTimeout);
      _offers = (rows as List)
          .map((r) => CarwashBooking.fromSupabase(Map<String, dynamic>.from(r as Map)))
          .toList();
      notifyListeners();
    } catch (e) {
      debugPrint('WasherStore.loadOffers => $e');
    }
  }

  Future<void> loadJobs() async {
    final w = _profile;
    if (w == null) return;
    try {
      final rows = await _sb
          .from('carwash_bookings')
          .select(kCarwashColunasLavador)
          .eq('washer_id', w.id) // mesma chave da policy
          .order('scheduled_at', ascending: false)
          .limit(50)
          .timeout(kAcaoTimeout);
      _jobs = (rows as List)
          .map((r) => CarwashBooking.fromSupabase(Map<String, dynamic>.from(r as Map)))
          .toList();
      notifyListeners();
    } catch (e) {
      debugPrint('WasherStore.loadJobs => $e');
    }
  }

  void _subscribe() {
    final w = _profile;
    if (w == null) return;
    _unsubscribe();
    // Sem filtro por coluna: interessam tanto as ofertas (offer_washer_id)
    // como os trabalhos (washer_id). A RLS já limita o que chega.
    _channel = _sb.channel('washer_feed_${w.id}')
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'carwash_bookings',
        callback: (mudanca) {
          _talvezAlertarOfertaNova(mudanca.newRecord);
          refreshAll();
        },
      )
      ..subscribe();
  }

  /// Ids já alertados, para não tocar duas vezes pelo mesmo trabalho — o
  /// realtime dispara em cada alteração da linha.
  final Set<String> _ofertasJaAlertadas = <String>{};

  /// A rotação atribuiu-me esta lavagem: toca o alerta insistente, o MESMO do
  /// estafeta e da limpeza (canal urgente, som em loop, ecrã aceso por cima do
  /// que estiver à frente).
  ///
  /// Isto faltava por inteiro. A lavagem não tinha uma única linha de alerta no
  /// lado da app — nem valor, nem som, nem sítio para onde tocar. Foi por isso
  /// que a 2026-08-28 um pedido de vinte euros ficou seis horas parado e o
  /// aviso que chegou não dizia quanto era nem abria nada.
  ///
  /// A app fechada é coberta pela Edge Function `notify-washer`; isto cobre a
  /// app aberta, inclusive noutro papel — é o que faz tocar com a pessoa
  /// parada no ecrã de motorista.
  void _talvezAlertarOfertaNova(Map<String, dynamic> linha) {
    final id = (linha['id'] ?? '').toString();
    if (id.isEmpty) return;
    final eu = _profile?.id ?? ' ';
    if ((linha['offer_washer_id'] ?? '').toString() != eu) return;
    if ((linha['washer_id'] ?? '').toString().isNotEmpty) return; // já aceite
    // [09/10] Com a app à frente, o cartão global em ecrã inteiro mostra a
    // oferta (com som em ciclo). Em segundo plano toca a notificação com
    // Aceitar/Recusar. (Antes de marcar como avisada.)
    if (!kIsWeb &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      return;
    }
    if (!_ofertasJaAlertadas.add(id)) return;

    // O valor VAI no aviso. Mostra-se o que a pessoa ganha, não o que o
    // cliente paga — foi o que se pediu, e um aviso sem valor não decide nada.
    final ganho = linha['washer_earnings_cents'];
    final ganhoStr =
        ganho is num && ganho > 0 ? '€${(ganho / 100).toStringAsFixed(2)}' : '';
    final cidade = (linha['address_city'] ?? '').toString();
    unawaited(mostrarOfertaDeTrabalho(
      categoria: 'lavagem',
      bookingId: id,
      titulo: '🚿 Nova lavagem!',
      corpo: [
        if (ganhoStr.isNotEmpty) 'Ganhas $ganhoStr',
        if (cidade.isNotEmpty) cidade,
        'Aceita ou recusa.',
      ].join(' · '),
    ));
  }

  // ══════════════════════════════════════════════════════════════════════════
  // AÇÕES — todas por RPC (o servidor é que valida)
  // ══════════════════════════════════════════════════════════════════════════

  Future<bool> accept(String bookingId) async {
    IncomingJobAlert.dismiss(bookingId);
    final ok = await _call('washer_accept_booking', {'p_booking_id': bookingId});
    // Só depois de o servidor aceitar (falha de rede não cala o toque).
    if (ok) unawaited(marcarOfertaTrabalhoTratada(bookingId));
    return ok;
  }

  /// Rejeitar cala o alerta e devolve o trabalho à rotação — o servidor
  /// trata de o oferecer ao seguinte. O ecrã de quem rejeitou volta ao que
  /// estava, porque o alerta é notificação e não ecrã empurrado.
  Future<bool> reject(String bookingId) {
    IncomingJobAlert.dismiss(bookingId);
    unawaited(marcarOfertaTrabalhoTratada(bookingId));
    _ofertasJaAlertadas.remove(bookingId);
    return _call('washer_reject_booking', {'p_booking_id': bookingId});
  }

  Future<bool> markOnTheWay(String bookingId) =>
      _call('carwash_mark_on_the_way', {'p_booking_id': bookingId});

  /// As 4 fotos são obrigatórias — e o servidor valida-as outra vez.
  /// O botão cinzento é conforto; a garantia está na RPC.
  Future<bool> markPickedUp(String bookingId, List<CarwashPhoto> photos) =>
      _call('carwash_mark_picked_up', {
        'p_booking_id': bookingId,
        'p_photos': photos.map((p) => p.toJson()).toList(),
      });

  Future<bool> markStarted(String bookingId) =>
      _call('carwash_mark_started', {'p_booking_id': bookingId});

  Future<bool> markDelivering(String bookingId,
          {List<CarwashPhoto> photos = const []}) =>
      _call('carwash_mark_delivering', {
        'p_booking_id': bookingId,
        'p_photos': photos.map((p) => p.toJson()).toList(),
      });

  Future<bool> markDelivered(String bookingId,
          {List<CarwashPhoto> photos = const []}) =>
      _call('carwash_mark_delivered', {
        'p_booking_id': bookingId,
        'p_photos': photos.map((p) => p.toJson()).toList(),
      });

  Future<bool> giveUp(String bookingId, {String reason = ''}) =>
      _call('cancel_carwash_booking',
          {'p_booking_id': bookingId, 'p_reason': reason});

  String? _lastError;
  String? get lastError => _lastError;

  Future<bool> _call(String fn, Map<String, dynamic> params) async {
    _setBusy(true);
    _lastError = null;
    try {
      await _sb.rpc(fn, params: params).timeout(kAcaoTimeout);
      await refreshAll();
      return true;
    } catch (e) {
      _lastError = _humanize(e.toString());
      debugPrint('WasherStore.$fn => $e');
      return false;
    } finally {
      _setBusy(false);
    }
  }

  /// Erros do servidor em português, para o lavador perceber.
  String _humanize(String raw) {
    if (raw.contains('missing_photos')) {
      return 'Faltam fotos do carro. Tira as quatro antes de continuar.';
    }
    if (raw.contains('offer_expired')) return 'Esta oferta expirou.';
    if (raw.contains('offer_not_yours')) return 'Esta oferta já não é tua.';
    if (raw.contains('booking_not_yours')) return 'Este pedido não é teu.';
    if (raw.contains('invalid_transition')) {
      return 'Este pedido já mudou de estado. Actualiza a lista.';
    }
    if (raw.contains('not_a_washer')) return 'A tua conta de lavador não está activa.';
    return 'Não foi possível concluir. Tenta outra vez.';
  }

  void _setBusy(bool v) {
    _busy = v;
    notifyListeners();
  }

  void _unsubscribe() {
    final ch = _channel;
    _channel = null;
    if (ch != null) _sb.removeChannel(ch);
  }

  /// 23/12/2026: a posição ao vivo liga e desliga com o trabalho, em todos os
  /// caminhos que mudam a lista (ação, tempo real, releitura, sair da conta).
  @override
  void notifyListeners() {
    super.notifyListeners();
    ServicoLocalizacao.instance.atualizar('lavagem',
        aDecorrer: _jobs.any((b) => const {
              CarwashStatus.onTheWay,
              CarwashStatus.pickedUp,
              CarwashStatus.inProgress,
              CarwashStatus.delivering,
            }.contains(b.status)));
  }

  /// SÓ PARA TESTES: põe perfil e ofertas no store sem Supabase.
  @visibleForTesting
  void debugDefinir({WasherProfile? perfil, List<CarwashBooking>? ofertas}) {
    if (perfil != null) _profile = perfil;
    if (ofertas != null) _offers = List.of(ofertas);
    notifyListeners();
  }

  /// [09/10] Sessão terminada (ou outra pessoa entrou): esquece tudo e desliga
  /// o realtime — a oferta de uma conta nunca aparece a outra.
  void reset() {
    _unsubscribe();
    _profile = null;
    _offers = const [];
    _jobs = const [];
    _ofertasJaAlertadas.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _unsubscribe();
    super.dispose();
  }
}
