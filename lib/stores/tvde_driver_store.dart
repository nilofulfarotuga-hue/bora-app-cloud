import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/falha_de_acao.dart';
import '../services/notification_service.dart';
import '../models/tvde_ride.dart';
import '../services/definicoes_cache.dart';

/// O que o servidor respondeu a uma leitura do estado do motorista: as
/// corridas activas (a mais comprometida primeiro), a que está em fila e a
/// oferta pendente.
class TvdeLeituraActual {
  const TvdeLeituraActual({required this.ativas, this.fila, this.oferta});
  final List<TvdeRide> ativas;
  final TvdeRide? fila;
  final TvdeRide? oferta;
}

/// [É dele · 04/10/2026 · corrida 8c7f5ca6] O aviso "já foi para outro
/// motorista" só se mostra quando a corrida NÃO é deste motorista.
///
/// **A cicatriz.** Oferta às 16:57:55 a UM só motorista; ele aceitou às
/// 16:58:18, a 2 s do fim do prazo. O cartão decidia "foi para outro" só pelo
/// relógio: com o aceite ainda a caminho do servidor o prazo passou e o aviso
/// apareceu por cima da corrida que era DELE.
///
/// Regra, pura (sem rede, sem relógio):
///  - com o aceite a decorrer nunca se mostra — espera-se pela resposta;
///  - `driver_id` (ou `reservation_driver_id`, na reserva) igual ao MEU
///    `user_id` → é minha, por qualquer caminho (ecrã, sobreposição,
///    notificação, outro aparelho): fecha em silêncio e segue para a corrida;
///  - o resto (outro motorista, cancelada, expirou para mim, ou a linha que a
///    RLS já me esconde → [ride] null) → mostra-se.
/// Identidade: [meuUid] é o `user_id` (auth uid), nunca `drivers.id`.
bool devoMostrarFoiParaOutro(
  TvdeRide? ride,
  String? meuUid, {
  bool aceiteEmCurso = false,
}) {
  if (aceiteEmCurso) return false;
  if (ride == null || meuUid == null || meuUid.isEmpty) return true;
  return ride.driverId != meuUid && ride.reservationDriverId != meuUid;
}

/// TVDE — Bora Motorista. Store reativo do MOTORISTA (modo passageiros).
/// 100% isolado do delivery (OrderStore/DispatchEngine intocados). Todas as
/// transições passam por RPC no backend (Fase 1+2); aqui só lemos e chamamos.
///
/// - Oferta: o backend grava `current_offer_driver_id = <este motorista>` e o
///   push (`notify-tvde-driver`) acorda o app. A RLS de `tvde_rides` deixa o
///   motorista ver as corridas ofertadas/atribuídas a si.
/// - Aceite atómico: `tvde_accept_ride` (Fase 2). Se já foi reivindicada/expirou
///   a RPC falha e a UI mostra "oferta já não disponível" — sem crashar.
class TvdeDriverStore extends ChangeNotifier {
  SupabaseClient get _sb => Supabase.instance.client;
  String? get _uid => debugUid ?? _sb.auth.currentUser?.id;

  /// Só para testes: o `user_id` do motorista sem sessão montada. Nunca
  /// escrever aqui em código de produção.
  @visibleForTesting
  String? debugUid;

  /// Só para testes: entrega uma linha como se viesse do realtime.
  @visibleForTesting
  void debugEventoRealtime(Map<String, dynamic> record) =>
      _onRideChange(record);

  /// Oferta pendente para este motorista (status 'solicitada').
  TvdeRide? _offeredRide;
  TvdeRide? get offeredRide => _offeredRide;

  /// Corrida ativa atribuída a este motorista (a caminho → em andamento).
  TvdeRide? _activeRide;
  TvdeRide? get activeRide => _activeRide;

  /// Corrida EM FILA (back-to-back): aceite durante a viagem atual
  /// ('motorista_atribuido' + is_queued). Máx 1; ativa-se no backend ao
  /// finalizar/cancelar a viagem atual.
  TvdeRide? _queuedRide;
  TvdeRide? get queuedRide => _queuedRide;

  /// Janela (minutos) de espera no pickup antes de habilitar
  /// "Passageiro não apareceu" (platform_settings.tvde_noshow_wait_minutes).
  int _noshowWaitMinutes = 5;
  int get noshowWaitMinutes => _noshowWaitMinutes;

  bool _busy = false;
  bool get busy => _busy;

  /// Preferência de trabalho: 'everything' (tudo) | 'rides_only' (só corridas).
  String _workMode = 'everything';
  String get workMode => _workMode;
  bool get ridesOnly => _workMode == 'rides_only';

  /// Ganhos do dia (cêntimos) — soma dos `driver_earn_cents` das corridas
  /// finalizadas hoje. Mostrado na home (estilo Uber Driver).
  int _todayEarnCents = 0;
  int get todayEarnCents => _todayEarnCents;

  RealtimeChannel? _channel;

  /// Reserva que já foi activada pelo servidor mas que NÃO pode tomar o ecrã
  /// porque o motorista está a meio de outra corrida. Fica guardada aqui e a
  /// home mostra-a como "tens uma reserva à espera". Ver [_grauCompromisso].
  TvdeRide? _standByRide;
  TvdeRide? get standByRide => _standByRide;

  static const _activeStatuses = <String>[
    'motorista_atribuido',
    'motorista_a_caminho',
    'motorista_chegou',
    'em_andamento',
  ];

  /// Quão comprometido o motorista está com ESTA corrida. Quanto maior, mais
  /// perto do passageiro — ou já com ele dentro do carro.
  ///
  /// [Fix 2026-09-05 — caso do Valdemir, noite de 03→04/09] Um motorista pode
  /// ter DUAS corridas não-em-fila ao mesmo tempo: a que está a fazer e uma
  /// reserva que o relógio do servidor acabou de activar. Antes o ecrã ficava
  /// com a de `updated_at` mais recente — bastava o sweep tocar na reserva para
  /// ela roubar o ecrã a meio de uma viagem. O botão de finalizar passava a
  /// apontar para a reserva, que estava em 'motorista_a_caminho', e o servidor
  /// respondia `invalid_transition: motorista_a_caminho`. Era, literalmente, o
  /// "não me deixaram finalizar" que o Valdemir contou.
  static int _grauCompromisso(String status) {
    switch (status) {
      case 'em_andamento':
        return 4; // passageiro a bordo — nada tira isto do ecrã
      case 'motorista_chegou':
        return 3;
      case 'motorista_a_caminho':
        return 2;
      case 'motorista_atribuido':
        return 1;
      default:
        return 0;
    }
  }

  // ════════════════════════════════════════════════════════════════════════
  // ARRANQUE / REALTIME
  // ════════════════════════════════════════════════════════════════════════

  /// Liga o realtime e carrega oferta/corrida ativa. Idempotente.
  Future<void> start() async {
    _subscribe();
    await loadCurrent();
    await loadWorkMode();
    await loadTodayEarnings();
    await loadNoshowWait();
    await loadAgenda();
  }

  /// Lê a janela de no-show (best-effort; default 5 min).
  Future<void> loadNoshowWait() async {
    try {
      final v = await lerDefinicao(_sb, 'tvde_noshow_wait_minutes');
      final n = v is num ? v.toInt() : int.tryParse(v.toString());
      if (n != null && n >= 0) {
        _noshowWaitMinutes = n;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('TvdeDriverStore.loadNoshowWait error => $e');
    }
  }

  /// Ganho de HOJE do prestador — de tudo o que ele faz, não só das corridas.
  ///
  /// 2026-09-05: isto lia só `tvde_rides`, e por isso o cartão "Ganhos de hoje"
  /// do ecrã de casa mostrava €4,00 num dia de €9,32 — a entrega feita nesse
  /// mesmo dia ficava de fora. Passa a vir da RPC `meu_ganho_ao_vivo`, que já
  /// existe, já soma todos os papéis (entregas, corridas, limpeza, lavagem) e
  /// já é a fonte do ecrã Ganhos. A soma antiga fica como rede de segurança
  /// para o caso de a RPC não responder — melhor mostrar só as corridas do que
  /// não mostrar nada.
  Future<void> loadTodayEarnings() async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final g = await _sb.rpc('meu_ganho_ao_vivo');
      if (g is Map && g['ok'] == true) {
        _todayEarnCents = (g['hoje_cents'] as num?)?.toInt() ?? 0;
        notifyListeners();
        return;
      }
      debugPrint('TvdeDriverStore.loadTodayEarnings: RPC sem ok -> soma antiga');
    } catch (e) {
      debugPrint('TvdeDriverStore.loadTodayEarnings rpc => $e');
    }
    await _loadTodayEarningsSoCorridas();
  }

  /// Rede de segurança do `loadTodayEarnings`: soma só as corridas TVDE do dia.
  Future<void> _loadTodayEarningsSoCorridas() async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final now = DateTime.now();
      final startLocalUtc = DateTime(now.year, now.month, now.day).toUtc();
      final rows = await _sb
          .from('tvde_rides')
          .select('driver_earn_cents')
          .eq('driver_id', uid)
          .eq('status', 'finalizada')
          .gte('updated_at', startLocalUtc.toIso8601String());
      var sum = 0;
      for (final r in rows) {
        sum += (r['driver_earn_cents'] as num?)?.toInt() ?? 0;
      }
      _todayEarnCents = sum;
      notifyListeners();
    } catch (e) {
      debugPrint('TvdeDriverStore.loadTodayEarnings error => $e');
    }
  }

  /// Lê a preferência de trabalho do motorista (drivers.work_mode).
  Future<void> loadWorkMode() async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final row = await _sb
          .from('drivers')
          .select('work_mode')
          .eq('user_id', uid)
          .maybeSingle();
      _workMode = (row?['work_mode'] as String?) ?? 'everything';
      notifyListeners();
    } catch (e) {
      debugPrint('TvdeDriverStore.loadWorkMode error => $e');
    }
  }

  /// Grava a preferência ('everything' | 'rides_only') via RPC.
  Future<void> setWorkMode(String mode) async {
    _setBusy(true);
    try {
      await _sb.rpc('tvde_set_work_mode', params: {'p_mode': mode});
      _workMode = mode;
      notifyListeners();
    } finally {
      _setBusy(false);
    }
  }

  /// [Oferta fantasma · 01/10] Sequência das leituras do `loadCurrent`.
  ///
  /// O push, o arranque do canal, o regresso ao primeiro plano e a rede de
  /// segurança dos 10 s chamam todos o `loadCurrent`, e ele faz três
  /// perguntas ao servidor. Uma leitura que saiu ANTES de o motorista aceitar
  /// podia chegar DEPOIS e escrever a oferta de volta (ou pôr a corrida
  /// activa a null) — a oferta ressuscitada da corrida 03874579.
  ///  - [_loadGen]: só a leitura mais recente escreve; as anteriores largam.
  ///  - [_versao]: sobe sempre que o estado muda por outro caminho (realtime,
  ///    aceitar, recusar, terminar…). Uma leitura que apanhou uma mudança a
  ///    meio não escreve o que leu: repete.
  int _loadGen = 0;
  int _versao = 0;

  /// Uma corrida só pode ser OFERTA se não for já deste motorista (activa,
  /// em fila ou em stand by) nem tiver sido respondida nesta roda.
  bool _podeSerOferta(TvdeRide r) =>
      r.id != _activeRide?.id &&
      r.id != _queuedRide?.id &&
      r.id != _standByRide?.id &&
      !ofertaTvdeJaTratada(r.id, prazo: r.offerExpiresAt);

  /// O que o cartão global pergunta antes de desenhar a oferta: continua a
  /// ser uma oferta viva, para este motorista? (Não olha à marca de "já
  /// respondida": essa trava a ENTRADA no store; aqui, com o aceite a
  /// decorrer, o cartão tem de ficar à vista com o indicador de espera.)
  bool ofertaApresentavel(TvdeRide r) {
    if (r.status != 'solicitada' ||
        r.id == _activeRide?.id ||
        r.id == _queuedRide?.id ||
        r.id == _standByRide?.id) {
      return false;
    }
    // [Recusar não fecha · 03/10 · corrida 540b738a] Recusada há pouco: uma
    // leitura atrasada do servidor não a traz de volta ao ecrã. (Só a recusa —
    // com o aceite a decorrer o cartão tem de ficar à vista.)
    final recusadaEm = _recusadas[r.id];
    if (recusadaEm != null &&
        DateTime.now().difference(recusadaEm) < const Duration(minutes: 10)) {
      return false;
    }
    final para = r.currentOfferDriverId;
    if (para == null) return true;
    String? eu;
    try {
      eu = _uid;
    } catch (_) {/* sem sessão montada (testes): não se filtra por dono */}
    return eu == null || para == eu;
  }

  /// Re-lê do servidor a oferta pendente e a corrida ativa deste motorista.
  /// Chamar no toggle Online, no resume e ao tocar na notificação (deep-link).
  Future<void> loadCurrent() async {
    final leitor = debugLeitor;
    final uid = leitor == null ? _uid : null;
    if (leitor == null && uid == null) return;
    final gen = ++_loadGen;
    try {
      for (var tentativa = 0; tentativa < 3; tentativa++) {
        final versao = _versao;
        final lido =
            leitor != null ? await leitor() : await _lerDoServidor(uid!);
        // Entretanto saiu uma leitura mais nova: é ela que escreve.
        if (gen != _loadGen) return;
        // O estado mudou enquanto se lia (realtime, aceite, recusa): o que
        // se leu pode já ser passado. Não se escreve — lê-se outra vez.
        if (versao != _versao) continue;

        final ativas = lido.ativas;
        final fila = lido.fila;
        var nova = lido.oferta;

        _activeRide = ativas.isEmpty ? null : ativas.first;
        _standByRide = ativas.length > 1 ? ativas[1] : null;
        // [Sobreposição 14/09 · item 10] Duas activas não-fila é um estado
        // que o servidor já não deixa nascer (guarda em tvde_accept_ride). Se
        // mesmo assim aparecer, o ecrã fica com a mais comprometida (acima) e
        // reporta-se — nunca se mostram duas.
        if (ativas.length > 1) _reportarDuasActivas(ativas);
        _queuedRide = fila;

        // [Oferta fantasma 01/10] Nunca entra como oferta uma corrida que já
        // é dele ou que ele já respondeu.
        if (nova != null && !_podeSerOferta(nova)) nova = null;
        // Se a oferta que estava em memória já não vem do servidor (expirou
        // ou foi para outro), a notificação persistente morre com ela.
        if (nova == null || nova.id != _offeredRide?.id) _limparOferta();
        _offeredRide = nova;
        notifyListeners();
        // [03/10] Avisos na barra de corridas já terminadas saem (1x/min).
        if (leitor == null) unawaited(limparAvisosTvdeTerminados());
        return;
      }
    } catch (e) {
      debugPrint('TvdeDriverStore.loadCurrent error => $e');
    }
  }

  /// Só para testes: substitui as três perguntas ao servidor do
  /// [loadCurrent], para se poder provar a ordem das respostas. Nunca
  /// escrever aqui em código de produção.
  @visibleForTesting
  Future<TvdeLeituraActual> Function()? debugLeitor;

  /// As três perguntas do [loadCurrent]: activas, fila e oferta. Só lê.
  Future<TvdeLeituraActual> _lerDoServidor(String uid) async {
    // [Fix 2026-09-05] Trazer TODAS as activas, não só a de `updated_at` mais
    // recente: quando o relógio activa uma reserva a meio de uma viagem ficam
    // duas. Manda a mais comprometida; a outra vai para stand by.
    final active = await _sb
        .from('tvde_rides')
        .select()
        .eq('driver_id', uid)
        .eq('is_queued', false)
        .inFilter('status', _activeStatuses)
        .order('updated_at', ascending: false);

    final ativas = active
        .map((m) => TvdeRide.fromMap(Map<String, dynamic>.from(m)))
        .toList()
      ..sort((a, b) =>
          _grauCompromisso(b.status).compareTo(_grauCompromisso(a.status)));

    // Corrida em fila (back-to-back), se existir — a mais antiga primeiro
    // (é a que o servidor promove quando a actual termina).
    final queued = await _sb
        .from('tvde_rides')
        .select()
        .eq('driver_id', uid)
        .eq('is_queued', true)
        .eq('status', 'motorista_atribuido')
        .order('created_at', ascending: true)
        .limit(1);
    final fila = queued.isEmpty ? null : TvdeRide.fromMap(queued.first);

    // Oferta: quem decide se este motorista pode receber é o SERVIDOR
    // (tvde_offer_to_next: livre, ou ocupado elegível para sobreposição —
    // a caminho, chegou ou em viagem). Aqui só se esconde a oferta quando já
    // há uma corrida em fila: essa nunca leva outra por cima.
    // [Sobreposição 14/09] Antes exigia 'em_andamento' e o motorista a
    // caminho do passageiro nunca via a oferta que o servidor lhe fazia.
    if (fila != null) return TvdeLeituraActual(ativas: ativas, fila: fila);

    // [Oferta sobreposta 20/09 · C2] Uma oferta MORTA nunca chega à UI.
    // O motorista tocava na notificação 20 s depois de a oferta ter
    // expirado, isto carregava-a na mesma, e o cartão devolvia um
    // `SizedBox.shrink()` — ecrã sem nada, sem explicação. O sweep só
    // roda ao próximo de 15 em 15 s, por isso a linha ainda está lá com
    // o prazo passado. Sem prazo (null) deixa-se passar: é o servidor a
    // dizer "sem limite conhecido", não "expirada".
    final agora = DateTime.now().toUtc().toIso8601String();
    final offer = await _sb
        .from('tvde_rides')
        .select()
        .eq('current_offer_driver_id', uid)
        .eq('status', 'solicitada')
        .or('offer_expires_at.is.null,offer_expires_at.gt.$agora')
        .order('offer_expires_at', ascending: false)
        .limit(1);
    return TvdeLeituraActual(
      ativas: ativas,
      oferta: offer.isEmpty ? null : TvdeRide.fromMap(offer.first),
    );
  }

  void _subscribe() {
    final uid = _uid;
    if (uid == null || _channel != null) return;
    _channel = _sb.channel('tvde_driver_$uid')
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'tvde_rides',
        callback: (payload) {
          // [Item E] DELETE não traz newRecord → tratar à parte, senão uma
          // oferta removida fica presa no ecrã (o "travou" do teste de campo).
          if (payload.eventType == PostgresChangeEvent.delete) {
            _onRideDeleted(payload.oldRecord);
          } else {
            _onRideChange(payload.newRecord);
          }
        },
      )
      // [Ronda 2] Cada (re)ligação do canal puxa a linha fresca. Sem isto, tudo
      // o que mudou enquanto o canal esteve em baixo (app em background durante
      // a viagem) ficava por saber: a corrida em memória mantinha
      // `extra_stops_fee_cents = 0` e o badge mandava cobrar €8 em vez de €10.
      ..subscribe((status, _) {
        if (status == RealtimeSubscribeStatus.subscribed) loadCurrent();
      });
  }

  void _onRideChange(Map<String, dynamic>? record) {
    if (record == null || record.isEmpty) return;
    final uid = _uid;
    if (uid == null) return;
    final ride = TvdeRide.fromMap(record);

    // [Reserva agendada 2026-08-19] Reservas viajam no MESMO canal, mas noutras
    // colunas (`reservation_*`, não `driver_id`) — por isso são tratadas aqui,
    // antes do caminho da corrida imediata, e devolvem já.
    if (ride.status == 'agendada') {
      _applyReservationChange(ride, uid);
      return;
    }

    _versao++; // uma leitura do servidor a meio já não vale (ver _loadGen)

    // [Cartão preso · 06/10] A corrida da oferta passou a ser minha ou deixou
    // de procurar motorista: a oferta sai JÁ, venha o evento por onde vier
    // (aceite noutro caminho, terminada, cancelada, para outro). Antes uma
    // corrida minha já terminada deixava a oferta em memória.
    final limpou = _offeredRide?.id == ride.id &&
        (ride.status != 'solicitada' ||
            ride.driverId == uid ||
            ride.currentOfferDriverId != uid);
    if (limpou) _limparOferta();

    // Corrida ativa minha → atualiza/limpa.
    if (ride.driverId == uid) {
      // Back-to-back: corrida em fila nunca substitui a ativa.
      if (ride.isQueued && ride.status == 'motorista_atribuido') {
        _queuedRide = ride;
        _limparOferta();
        notifyListeners();
        return;
      }
      if (_activeStatuses.contains(ride.status)) {
        // Ativação da fila (a_caminho vinda da fila) ou update da ativa.
        if (_queuedRide?.id == ride.id) _queuedRide = null;

        // [Fix 2026-09-05] Uma corrida DIFERENTE só toma o ecrã se estiver mais
        // comprometida do que a que lá está. Uma reserva activada pelo relógio
        // não interrompe quem tem passageiro a bordo — fica em stand by.
        final actual = _activeRide;
        final outra = actual != null && actual.id != ride.id;
        if (outra &&
            _grauCompromisso(actual.status) >= _grauCompromisso(ride.status)) {
          _standByRide = ride;
        } else {
          if (_standByRide?.id == ride.id) _standByRide = null;
          _activeRide = ride;
        }
        // [Oferta sobreposta 20/09 · C3] Só se limpa a oferta quando a
        // corrida que acabou de ficar activa É a oferta (ele aceitou-a).
        // Antes limpava-se em QUALQUER update da corrida em curso — "cheguei
        // ao passageiro", "iniciar viagem", o cliente a juntar uma paragem,
        // o admin a mexer na linha — e a oferta que estava a contar sumia do
        // ecrã e o telemóvel calava-se.
        _limparOfertaSe(ride.id);
        // [Nada por cima · 04/10] A corrida passou a ser dele por um caminho
        // que não este aparelho (aceitou noutro, ou o admin atribuiu): o
        // aviso de oferta que ainda toque morre pelo id, haja ou não oferta
        // em memória. Só a imediata — o id é o mesmo do lembrete "A caminho"
        // da reserva, que tem de ficar até ele confirmar.
        if (actual?.id != ride.id && ride.scheduledAt == null) {
          unawaited(cancelTvdeRideNotification(ride.id));
        }
      } else if (ride.isTerminal) {
        if (_standByRide?.id == ride.id) _standByRide = null;
        if (_queuedRide?.id == ride.id) {
          // A corrida em fila caiu (passageiro cancelou) — limpa o indicador.
          _queuedRide = null;
        } else if (_activeRide?.id == ride.id) {
          // finalizada/cancelada — a UI trata a transição; mantemos o objeto
          // até o ecrã ativo o consumir (avaliação) e chamar clearActive().
          _activeRide = ride;
        }
      }
      notifyListeners();
      return;
    }

    // Oferta para mim (ainda por aceitar).
    if (ride.currentOfferDriverId == uid && ride.status == 'solicitada') {
      // [Oferta fantasma 01/10] Já é dele ou já a respondeu: não volta.
      if (!_podeSerOferta(ride)) return;
      _offeredRide = ride;
      notifyListeners();
    } else if (limpou || _offeredRide?.id == ride.id) {
      // A oferta saiu de mim (expirou/recusada → passou ao próximo) ou mudou
      // de estado. Limpa para fechar o ecrã de oferta — e avisa SEMPRE quem
      // a mostra, mesmo que a guarda de cima já a tenha tirado.
      _limparOferta();
      notifyListeners();
    }
  }

  /// [Item E] Corrida APAGADA (raro em produção — normalmente muda de estado via
  /// UPDATE — mas defensivo): se era a oferta/fila/ativa atual, limpa para nunca
  /// prender o ecrã de oferta. O DELETE só traz o oldRecord (PK).
  void _onRideDeleted(Map<String, dynamic>? oldRecord) {
    if (oldRecord == null || oldRecord.isEmpty) return;
    final deletedId = oldRecord['id'] as String?;
    if (deletedId == null) return;
    _versao++;
    var changed = false;
    if (_offeredRide?.id == deletedId) {
      _limparOferta();
      changed = true;
    }
    if (_queuedRide?.id == deletedId) {
      _queuedRide = null;
      changed = true;
    }
    if (_activeRide?.id == deletedId) {
      _activeRide = null;
      changed = true;
    }
    if (_standByRide?.id == deletedId) {
      _standByRide = null;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  // ════════════════════════════════════════════════════════════════════════
  // AÇÕES DO MOTORISTA (RPCs Fase 1/2 — params exatos)
  // ════════════════════════════════════════════════════════════════════════

  /// Aceita a oferta (atómico). Devolve a corrida ('motorista_a_caminho' —
  /// ou 'motorista_atribuido' EM FILA se o motorista está em viagem).
  /// Lança em caso de corrida já reivindicada/expirada — a UI traduz.
  /// [Fix persistente que nao para — 2026-08-21] Limpar a oferta e SEMPRE
  /// matar tambem a notificacao persistente.
  ///
  /// Estavam separados: o `_offeredRide = null` acontecia em 10 sitios e a
  /// notificacao (ongoing + som em loop) nao morria em nenhum. O Danilo
  /// RECUSOU uma oferta as 06:41 e o telemovel continuou a tocar. No delivery
  /// isto ja existia (cancelDriverOfferNotification); no TVDE nao.
  void _limparOferta() {
    final id = _offeredRide?.id;
    _offeredRide = null;
    if (id != null && id.isNotEmpty) {
      unawaited(cancelTvdeRideNotification(id));
    }
  }

  /// Limpa a oferta SÓ se for a corrida [rideId]. Serve para os caminhos em
  /// que uma corrida diferente muda de estado (a activa avança, termina ou é
  /// cancelada) — nesses casos a oferta que está a contar continua válida
  /// no servidor e tem de continuar no ecrã.
  void _limparOfertaSe(String rideId) {
    if (_offeredRide?.id == rideId) _limparOferta();
  }

  /// [É dele · 04/10] Corridas/reservas com o ACEITE a caminho do servidor,
  /// venha de onde vier (ecrã, cartão, botão da notificação). Enquanto cá
  /// estiver, o cartão espera pela resposta — nunca diz "foi para outro".
  final Set<String> _aAceitar = <String>{};
  bool aceiteEmCurso(String rideId) => _aAceitar.contains(rideId);

  /// [É dele · 04/10] O prazo passou no cartão: antes de dizer "foi para
  /// outro", pergunta-se ao servidor de quem é a corrida. Se for DELE (aceite
  /// por outro caminho ou noutro aparelho, com o realtime em baixo) relê o
  /// estado — a corrida entra como activa/fila (ou na agenda, se [reserva]) e
  /// a oferta sai — e devolve true: o cartão fecha em silêncio. Nunca lança.
  Future<bool> ofertaExpiradaEMinha(String rideId,
      {bool reserva = false}) async {
    if (rideId == _activeRide?.id ||
        rideId == _queuedRide?.id ||
        rideId == _standByRide?.id) {
      return true;
    }
    try {
      final uid = _uid;
      if (uid == null) return false;
      final ride = await fetchRideById(rideId);
      if (devoMostrarFoiParaOutro(ride, uid)) return false;
      if (reserva) {
        await loadAgenda();
      } else {
        await loadCurrent();
      }
      return true;
    } catch (_) {
      return false; // sem sessão/rede: não se afirma que é dele
    }
  }

  Future<TvdeRide> acceptOffer(String rideId) async {
    _aAceitar.add(rideId);
    _setBusy(true);
    // [Oferta fantasma 01/10] A notificação morre SEMPRE pelo id da corrida,
    // haja ou não oferta em memória (antes só morria via `_limparOferta`, e
    // com `_offeredRide` a null ficava presa). E a oferta fica marcada como
    // respondida ANTES da RPC: um aviso que ainda esteja a nascer, ou uma
    // leitura atrasada, já não a trazem de volta.
    final prazo =
        _offeredRide?.id == rideId ? _offeredRide?.offerExpiresAt : null;
    unawaited(marcarOfertaTvdeTratada(rideId, prazo: prazo));
    unawaited(cancelTvdeRideNotification(rideId));
    try {
      final res = await _sb
          .rpc('tvde_accept_ride', params: {'p_ride_id': rideId})
          .timeout(kAcaoTimeout);
      final ride = TvdeRide.fromMap(_asMap(res));
      _versao++;
      if (ride.isQueued) {
        // back-to-back: fica em fila; a viagem atual continua ativa.
        _queuedRide = ride;
      } else {
        _activeRide = ride;
      }
      _limparOferta();
      notifyListeners();
      return ride;
    } catch (_) {
      // Falhou (rede, ou já foi levada): deixa de contar como respondida,
      // para a rede de segurança a poder trazer de volta se ainda for dele.
      desmarcarOfertaTvdeTratada(rideId);
      rethrow;
    } finally {
      _aAceitar.remove(rideId);
      _setBusy(false);
    }
  }

  /// Recusa a oferta → backend liberta para o próximo motorista (dispatch).
  // ══ RESERVA AGENDADA (2026-08-19) ═══════════════════════════════════════
  // O motorista vê 2 coisas: a OFERTA antecipada (aceitar/recusar) e a AGENDA
  // (as reservas que já são dele). O relógio é todo do cron — aqui só se
  // responde e se lê.

  TvdeRide? _reservationOffer;

  /// Oferta antecipada de reserva à espera de resposta deste motorista.
  TvdeRide? get reservationOffer => _reservationOffer;

  List<TvdeRide> _agenda = const [];

  /// Reservas que já são deste motorista, da mais próxima para a mais longe.
  /// É a "memória" que o Danilo pediu.
  List<TvdeRide> get agenda => _agenda;

  /// Aplica uma linha `status='agendada'` vinda do realtime.
  void _applyReservationChange(TvdeRide ride, String uid) {
    var mudou = false;

    // Oferta antecipada para mim?
    final ehOfertaMinha = ride.reservationOfferDriverId == uid &&
        ride.reservationStatus == 'a_procurar';
    if (ehOfertaMinha) {
      _reservationOffer = ride;
      mudou = true;
    } else if (_reservationOffer?.id == ride.id) {
      // Deixou de ser minha (aceitei, recusei, ou rodou para o seguinte).
      _limparOfertaReserva();
      mudou = true;
    }

    // Agenda: entra se for minha e viva; sai se deixou de ser.
    final minhaEViva = ride.reservationDriverId == uid &&
        (ride.reservationStatus == 'atribuida' ||
            ride.reservationStatus == 'ativada');
    final lista = List<TvdeRide>.from(_agenda);
    final idx = lista.indexWhere((r) => r.id == ride.id);
    if (minhaEViva) {
      if (idx >= 0) {
        lista[idx] = ride;
      } else {
        lista.add(ride);
      }
      lista.sort((a, b) => (a.scheduledAt ?? DateTime(2100))
          .compareTo(b.scheduledAt ?? DateTime(2100)));
      _agenda = lista;
      mudou = true;
    } else if (idx >= 0) {
      lista.removeAt(idx);
      _agenda = lista;
      mudou = true;
    }

    if (mudou) notifyListeners();
  }

  /// Carrega a agenda + a oferta antecipada pendente (arranque e refresh).
  Future<void> loadAgenda() async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final agora = DateTime.now().toUtc().toIso8601String();
      final minhas = await _sb
          .from('tvde_rides')
          .select()
          .eq('reservation_driver_id', uid)
          .eq('status', 'agendada')
          .inFilter('reservation_status', const ['atribuida', 'ativada'])
          .gte('scheduled_at', agora)
          .order('scheduled_at', ascending: true);
      _agenda = (minhas as List)
          .map((r) => TvdeRide.fromMap(Map<String, dynamic>.from(r as Map)))
          .toList();

      // [Oferta sobreposta 20/09 · C2] Mesma regra da oferta imediata: uma
      // oferta de reserva com o prazo passado não chega à UI. O sweep das
      // reservas só roda ao minuto; entre o prazo e a rotação a linha ainda
      // aponta para este motorista.
      final oferta = await _sb
          .from('tvde_rides')
          .select()
          .eq('reservation_offer_driver_id', uid)
          .eq('status', 'agendada')
          .eq('reservation_status', 'a_procurar')
          .or('reservation_offer_expires_at.is.null,'
              'reservation_offer_expires_at.gt.$agora')
          .maybeSingle();
      final nova = oferta == null
          ? null
          : TvdeRide.fromMap(Map<String, dynamic>.from(oferta));
      if (nova == null || nova.id != _reservationOffer?.id) {
        _limparOfertaReserva();
      }
      _reservationOffer = nova;

      notifyListeners();
    } catch (e) {
      debugPrint('TvdeDriverStore.loadAgenda error => $e');
    }
  }

  /// Tira a oferta de reserva do ecrã e mata a notificação persistente dela
  /// (o `tvde_reservation_offer` é insistente: som em ciclo até resposta).
  void _limparOfertaReserva() {
    final id = _reservationOffer?.id;
    _reservationOffer = null;
    if (id != null && id.isNotEmpty) {
      unawaited(cancelTvdeRideNotification(id));
    }
  }

  /// Chamado pelo cartão global quando a oferta de reserva expirou nas mãos
  /// do motorista (prazo local passado): fecha-se e cala-se, sem esperar
  /// pela rotação do servidor.
  void clearReservationOffer() {
    _limparOfertaReserva();
    notifyListeners();
  }

  /// Relê do servidor as duas ofertas (imediata e reserva) e o estado das
  /// corridas. É o que os ganchos globais dos pushes e o regresso ao
  /// primeiro plano chamam — de qualquer ecrã, em qualquer papel.
  Future<void> reloadOffers() async {
    await loadCurrent();
    await loadAgenda();
  }

  /// Motorista aceita a oferta antecipada. A reserva passa a ser dele.
  Future<void> acceptReservation(String rideId) async {
    _aAceitar.add(rideId); // [04/10] ver [aceiteEmCurso]
    _setBusy(true);
    // [Nada por cima · 04/10] Como na imediata: o aviso insistente da oferta
    // de reserva cala-se JÁ, pelo id — não só depois de o servidor responder.
    unawaited(cancelTvdeRideNotification(rideId));
    try {
      await _sb.rpc('tvde_reservation_accept', params: {'p_ride_id': rideId});
      _limparOfertaReserva();
      await loadAgenda();
    } catch (e) {
      debugPrint('TvdeDriverStore.acceptReservation error => $e');
      rethrow;
    } finally {
      _aAceitar.remove(rideId);
      _setBusy(false);
    }
  }

  /// Motorista recusa — o servidor passa ao seguinte da rotação.
  Future<void> rejectReservation(String rideId) async {
    _setBusy(true);
    try {
      await _sb.rpc('tvde_reservation_reject', params: {'p_ride_id': rideId});
      _limparOfertaReserva();
      notifyListeners();
    } catch (e) {
      debugPrint('TvdeDriverStore.rejectReservation error => $e');
      rethrow;
    } finally {
      _setBusy(false);
    }
  }

  /// "A caminho" do lembrete dos 10 minutos.
  ///
  /// CRÍTICO: sem isto, aos 5 minutos da hora o servidor dá a reserva a outro
  /// motorista. Idempotente do lado do servidor — pode ser chamada duas vezes
  /// (pelo botão da notificação e pelo ecrã) sem estragar nada.
  Future<bool> reservationReady(String rideId) async {
    try {
      final res =
          await _sb.rpc('tvde_reservation_ready', params: {'p_ride_id': rideId});
      await loadAgenda();
      return res == true;
    } catch (e) {
      debugPrint('TvdeDriverStore.reservationReady error => $e');
      return false;
    }
  }

  /// Devolve a reserva à Bora — "já vi que não vou conseguir".
  ///
  /// [2026-09-05, Bloco 4.4] A função do servidor `tvde_reservation_release`
  /// já existia e estava provada; faltava só maneira de lhe chamar a partir do
  /// telemóvel. Sem isto, um motorista que percebe a meio que não chega a tempo
  /// não tinha como avisar — ou ficava a segurar a reserva até ao corte
  /// automático, ou desaparecia. Devolver cedo dá tempo à Bora de procurar
  /// outro.
  ///
  /// Devolve `true` quando o servidor aceitou. Idempotente do lado de lá.
  Future<bool> releaseReservation(String rideId, {String? motivo}) async {
    _setBusy(true);
    try {
      final res = await _sb.rpc('tvde_reservation_release', params: {
        'p_ride_id': rideId,
        'p_motivo': motivo ?? 'o motorista devolveu a reserva',
      }).timeout(kAcaoTimeout);
      if (_activeRide?.id == rideId) _activeRide = null;
      if (_standByRide?.id == rideId) _standByRide = null;
      if (_queuedRide?.id == rideId) _queuedRide = null;
      unawaited(cancelTvdeRideNotification(rideId));
      await loadCurrent();
      await loadAgenda();
      notifyListeners();
      return res != false;
    } catch (e) {
      debugPrint('TvdeDriverStore.releaseReservation error => $e');
      return false;
    } finally {
      _setBusy(false);
    }
  }

  /// Lê uma corrida pelo id, directamente do servidor.
  ///
  /// [Fix 2026-08-20] Rede de segurança do "A caminho": quando o sweep activa
  /// a reserva, muda `status` para 'motorista_atribuido' e ela SAI da agenda
  /// (que pede `status='agendada'`). Como o push `reservation_start_now` só é
  /// enviado depois de activada, procurar só na agenda falhava sempre.
  Future<TvdeRide?> fetchRideById(String rideId) async {
    try {
      final row = await _sb
          .from('tvde_rides')
          .select()
          .eq('id', rideId)
          .maybeSingle();
      if (row == null) return null;
      return TvdeRide.fromMap(Map<String, dynamic>.from(row));
    } catch (e) {
      debugPrint('TvdeDriverStore.fetchRideById error => $e');
      return null;
    }
  }

  /// Corridas recusadas por este motorista e quando (ver [ofertaApresentavel]).
  final Map<String, DateTime> _recusadas = <String, DateTime>{};

  Future<void> rejectOffer(String rideId) async {
    _recusadas[rideId] = DateTime.now();
    _setBusy(true);
    // [Oferta fantasma 01/10] Como no aceitar: mata a notificação pelo id e
    // marca a oferta como respondida, haja ou não oferta em memória.
    final prazo =
        _offeredRide?.id == rideId ? _offeredRide?.offerExpiresAt : null;
    unawaited(marcarOfertaTvdeTratada(rideId, prazo: prazo));
    unawaited(cancelTvdeRideNotification(rideId));
    try {
      await _sb
          .rpc('tvde_reject_ride', params: {'p_ride_id': rideId})
          .timeout(kAcaoTimeout);
      _versao++;
      _limparOferta();
      notifyListeners();
    } catch (_) {
      // Não chegou ao servidor: continua a ser uma oferta por responder.
      _recusadas.remove(rideId);
      desmarcarOfertaTvdeTratada(rideId);
      rethrow;
    } finally {
      _setBusy(false);
    }
  }

  Future<TvdeRide> markArrived(String rideId) =>
      _transition('tvde_driver_arrived', {'p_ride_id': rideId});

  Future<TvdeRide> startRide(String rideId) =>
      _transition('tvde_start_ride', {'p_ride_id': rideId});

  /// Finaliza com a distância real → tarifa final + ganho motorista/Bora.
  /// Back-to-back: se havia corrida em fila, o backend ativou-a — recarrega o
  /// estado (a ativada passa a `activeRide`) e devolve a corrida FINALIZADA
  /// (para o resumo do ganho). Sem fila, comporta-se como antes.
  Future<TvdeRide> finishRide(String rideId, double finalDistanceKm,
      {String? distanceSource}) async {
    _setBusy(true);
    try {
      // Passa SEMPRE os 4 params: existem 3 overloads de tvde_finish_ride (2/3/4
      // args) e um subconjunto de nomes deixa o PostgREST ambíguo (PGRST203
      // "could not choose the best candidate") → era o "a corrida não finaliza,
      // dá erro" após adicionar parada. Com os 4 nomes casa UNICAMENTE o overload
      // de 4 args. Comportamento idêntico: tokens=0 é exatamente o que os
      // overloads 2/3-arg já delegavam; distanceSource null mantém o COALESCE.
      final res = await _sb.rpc('tvde_finish_ride', params: {
        'p_ride_id': rideId,
        'p_final_distance_km': finalDistanceKm,
        'p_distance_source': distanceSource,
        'p_tokens_to_apply': 0,
      }).timeout(kAcaoTimeout);
      final finished = TvdeRide.fromMap(_asMap(res));
      // [Sobreposição 14/09 · item 8] Relê SEMPRE do servidor. Antes só relia
      // se ainda houvesse `_queuedRide` em memória — mas o realtime pode
      // entregar a promoção da fila ANTES de a RPC responder: nesse instante
      // `_queuedRide` já era null e o ramo antigo escrevia a corrida
      // finalizada por cima da promovida. O ecrã ia para a avaliação e a
      // corrida seguinte só abria quando alguma coisa voltasse a chamar
      // loadCurrent(). Agora: se o servidor promoveu alguém (fila ou reserva
      // em stand by), é essa que manda no ecrã; senão fica a finalizada, para
      // o resumo do ganho e a avaliação.
      // [Oferta sobreposta 20/09 · C3] Terminar a corrida NÃO apaga uma
      // oferta que esteja a contar: no servidor ela continua a ser dele e,
      // agora livre, aceitá-la dá-lhe a corrida directamente.
      _versao++;
      _limparOfertaSe(rideId);
      await _reloadActiveAfterTerminal(finished);
      _versao++;
      notifyListeners();
      return finished;
    } finally {
      _setBusy(false);
    }
  }

  /// Cancela a corrida. [noShow]=true quando o passageiro não compareceu.
  Future<TvdeRide> cancelRide(String rideId,
      {bool noShow = false, String? reason}) async {
    _setBusy(true);
    // [Fix 2026-08-21] A corrida cancelada pode ser a ACTIVA e nao a oferta —
    // por isso mata-se a notificacao por id, alem do `_limparOferta()` que
    // corre mais abaixo. Idempotente.
    unawaited(cancelTvdeRideNotification(rideId));
    try {
      final res = await _sb.rpc('tvde_cancel_ride', params: {
        'p_ride_id': rideId,
        'p_actor': noShow ? 'no_show' : 'motorista',
        'p_reason': reason,
      }).timeout(kAcaoTimeout);
      final ride = TvdeRide.fromMap(_asMap(res));
      _versao++;
      if (_activeRide?.id == rideId) {
        // A activa caiu. Se havia fila, o backend promoveu-a — relê SEMPRE do
        // servidor (mesma corrida com o realtime do finishRide: decidir pelo
        // `_queuedRide` em memória falhava quando o evento chegava primeiro).
        // [20/09 · C3] Uma oferta a contar sobrevive ao cancelamento da activa.
        _limparOfertaSe(rideId);
        await _reloadActiveAfterTerminal(ride);
        _versao++;
      } else {
        _activeRide = ride;
        _limparOfertaSe(rideId);
      }
      notifyListeners();
      return ride;
    } finally {
      _setBusy(false);
    }
  }

  /// Depois de a corrida activa terminar (finalizada ou cancelada): relê do
  /// servidor a activa não-fila — a que o servidor promoveu da fila, ou uma
  /// reserva em stand by — e a fila. Sem nada promovido fica [fallback] (a
  /// corrida terminada, para o resumo do ganho e a avaliação).
  ///
  /// NUNCA deixa `_activeRide` a null pelo caminho: o ecrã da corrida faz
  /// `maybePop()` assim que vê a corrida a null, e um null momentâneo (com o
  /// realtime a notificar a meio) fechava o ecrã e perdia a transição
  /// automática para a corrida seguinte.
  Future<void> _reloadActiveAfterTerminal(TvdeRide fallback) async {
    final uid = _uid;
    if (uid == null) {
      _activeRide = fallback;
      return;
    }
    try {
      final active = await _sb
          .from('tvde_rides')
          .select()
          .eq('driver_id', uid)
          .eq('is_queued', false)
          .inFilter('status', _activeStatuses)
          .order('updated_at', ascending: false);
      final ativas = active
          .map((m) => TvdeRide.fromMap(Map<String, dynamic>.from(m)))
          .toList()
        ..sort((a, b) =>
            _grauCompromisso(b.status).compareTo(_grauCompromisso(a.status)));
      final queued = await _sb
          .from('tvde_rides')
          .select()
          .eq('driver_id', uid)
          .eq('is_queued', true)
          .eq('status', 'motorista_atribuido')
          .order('created_at', ascending: true)
          .limit(1);
      _standByRide = ativas.length > 1 ? ativas[1] : null;
      _queuedRide = queued.isEmpty ? null : TvdeRide.fromMap(queued.first);
      _activeRide = ativas.isEmpty ? fallback : ativas.first;
    } catch (e) {
      debugPrint('TvdeDriverStore._reloadActiveAfterTerminal error => $e');
      // Sem servidor: se o realtime já trouxe a promovida fica ela; senão a
      // terminada.
      if (_activeRide == null || _activeRide!.id == fallback.id) {
        _activeRide = fallback;
      }
    }
  }

  /// [Sobreposição 14/09 · item 9] Larga SÓ a corrida em fila, sem tocar na
  /// que ele leva. O servidor (`tvde_cancel_ride`, actor motorista, com a
  /// corrida em `motorista_atribuido`) devolve-a à roda — `status='solicitada'`
  /// — e, desde a guarda de 14/09, não promove mais nada por cima da viagem em
  /// curso. A activa fica exactamente como está.
  Future<void> releaseQueuedRide(String rideId, {String? reason}) async {
    _setBusy(true);
    unawaited(cancelTvdeRideNotification(rideId));
    try {
      await _sb.rpc('tvde_cancel_ride', params: {
        'p_ride_id': rideId,
        'p_actor': 'motorista',
        'p_reason': reason ?? 'o motorista largou a corrida em fila',
      }).timeout(kAcaoTimeout);
      if (_queuedRide?.id == rideId) _queuedRide = null;
      await loadCurrent();
      notifyListeners();
    } finally {
      _setBusy(false);
    }
  }

  /// [Sobreposição 14/09 · item 10] Duas corridas activas não-fila no mesmo
  /// motorista: o ecrã já escolheu a mais comprometida; aqui fica o rasto para
  /// se perceber por onde entrou. Best-effort, nunca lança.
  void _reportarDuasActivas(List<TvdeRide> ativas) {
    final ids = ativas.map((r) => '${r.id.substring(0, 8)}:${r.status}').join(', ');
    debugPrint('[TVDE-MOTORISTA] DUAS ACTIVAS não-fila: $ids');
    unawaited(_sb.from('e2e_log').insert({
      'fluxo': 'tvde-duas-activas',
      'passo': 'app-motorista-loadCurrent',
      'estado': 'aviso',
      'detalhe': 'motorista $_uid com ${ativas.length} activas não-fila: $ids',
      'device': 'app-motorista',
      'run_id': 'tvde-duas-activas',
    }).then((_) {}, onError: (Object e) {
      debugPrint('[TVDE-MOTORISTA] e2e_log falhou: $e');
    }));
  }

  /// Avalia o passageiro (tvde_rate deteta o sujeito por quem chama:
  /// motorista → subject_type='tvde_passenger'). Best-effort.
  Future<void> ratePassenger(String rideId, int stars, {String? comment}) async {
    _setBusy(true);
    try {
      await _sb.rpc('tvde_rate', params: {
        'p_ride_id': rideId,
        'p_stars': stars,
        'p_comment': comment,
      });
    } finally {
      _setBusy(false);
    }
  }

  Future<TvdeRide> _transition(String rpc, Map<String, dynamic> params) async {
    _setBusy(true);
    try {
      final res = await _sb.rpc(rpc, params: params).timeout(kAcaoTimeout);
      final ride = TvdeRide.fromMap(_asMap(res));
      _versao++;
      _activeRide = ride;
      notifyListeners();
      return ride;
    } finally {
      _setBusy(false);
    }
  }

  // ── limpeza de estado ─────────────────────────────────────────────────────
  void clearOffer() {
    _versao++;
    _limparOferta();
    notifyListeners();
  }

  /// [Cartão preso · 06/10] Limpa a oferta SÓ se ainda for a corrida
  /// [rideId]. O cartão que se despede de uma oferta nunca apaga outra que
  /// entretanto tenha entrado (a releitura do "é dele?" pode trazê-la).
  void clearOfferSe(String rideId) {
    if (_offeredRide?.id != rideId) return;
    clearOffer();
  }

  /// Só para testes de widget: mete o estado directamente, sem servidor.
  /// Nunca chamar em código de produção.
  @visibleForTesting
  void debugInjectar({TvdeRide? oferta, TvdeRide? reserva, TvdeRide? activa}) {
    _versao++;
    _offeredRide = oferta;
    _reservationOffer = reserva;
    _activeRide = activa;
    notifyListeners();
  }

  void clearActive() {
    _versao++;
    _activeRide = null;
    notifyListeners();
  }

  // ── infra ──────────────────────────────────────────────────────────────────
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

  @override
  void dispose() {
    if (_channel != null) {
      _sb.removeChannel(_channel!);
      _channel = null;
    }
    super.dispose();
  }
}
