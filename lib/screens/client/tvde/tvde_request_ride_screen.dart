import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../auth/auth_store.dart';
import '../../../config/app_colors.dart';
import '../../../config/app_spacing.dart';
import '../../../config/bora_tema.dart';
import '../../../config/maps_config.dart';
import '../../../models/tvde_ride.dart';
import '../../../services/atalhos_morada_service.dart';
import '../../../services/directions_service.dart';
import '../../../services/location_service.dart';
import '../../../services/payment_service.dart';
import '../../../services/saved_card_checkout.dart';
import '../../../services/tvde_conformidade_service.dart';
import '../../../services/web_health_log.dart';
import '../../../stores/tvde_store.dart';
import '../../../utils/euros.dart';
import '../../../utils/map_utils.dart';
import '../../../widgets/address_autocomplete_field.dart';
import '../../../widgets/atalhos_morada.dart';
import '../../../widgets/bora/bora.dart';
import '../../../widgets/checkout_legal_notice.dart';
import '../../../widgets/customer_note_field.dart';
import '../../../widgets/tvde/tvde_opcoes_acessibilidade.dart';
import '../../../widgets/tvde/tvde_payment_selector.dart';
import '../../../widgets/tvde/tvde_preco_discriminado.dart';
import 'ride_mbway_waiting_dialog.dart';
import 'tvde_my_reservations_screen.dart';
import 'tvde_operador_plataforma_screen.dart';
import 'tvde_pedir_estado.dart';
import 'tvde_plans_screen.dart';
import 'tvde_queixas_screen.dart';
import 'tvde_rate_screen.dart';
import 'tvde_rides_history_screen.dart';
import 'tvde_ride_tracking_screen.dart';
import 'tvde_schedule_ride_sheet.dart';
import 'tvde_volta_sheet.dart';

import '../../../l10n/tr.dart';
import '../../../models/ride_kind.dart';
import '../../../utils/ride_kind_context.dart';

/// Frente 4 — como o cliente paga ESTA corrida, decidido pela cobertura do
/// plano. Espelha a matemática do `tvde_finish_ride` para mostrar o valor e o
/// porquê ANTES de pedir (nunca cobrar sem o cliente ver).
enum _PayCase {
  normal, // sem plano (ou plano não cobre hoje) → tarifa cheia
  freeCovered, // coberta e ≤ base_km → grátis, não abre pagamento
  excess, // coberta mas > base_km → só o excesso (€/km acima)
  extra, // membro sem corridas hoje → €4,50 + excesso
}

/// TVDE — Ecrã para o passageiro pedir uma corrida.
/// Pickup por GPS + destino (Google Places, reuso do Favores) + preço estimado.
///
/// 21/10/2026 (A1): o MESMO ecrã pede ENCOMENDAS ([rideKind]) — mesmo preço,
/// mesmos pagamentos e reservas; só as palavras mudam (`ride_kind.dart`).
class TvdeRequestRideScreen extends StatefulWidget {
  const TvdeRequestRideScreen({super.key, this.rideKind = RideKind.passageiros});

  /// Passageiros (Bora Motorista, por omissão) ou encomendas (ladrilho
  /// "Enviar Encomenda" com `tvde_encomendas_enabled` ligado).
  final RideKind rideKind;

  @override
  State<TvdeRequestRideScreen> createState() => _TvdeRequestRideScreenState();
}

class _TvdeRequestRideScreenState extends State<TvdeRequestRideScreen> {
  final _destController = TextEditingController();
  final _pickupController = TextEditingController();
  final DirectionsService _directions = DirectionsService();
  gmaps.GoogleMapController? _mapCtrl;

  LatLng? _pickup;
  String _pickupLabel = 'A obter localização…'.tr;
  LatLng? _dest;
  String? _destLabel;

  bool _estimating = false;
  bool _locating = true;

  // ── Pedir nunca trava (missão tvde-pedir-nunca-trava, 14/10/2026) ──────
  // Cicatriz: a cliente Stela abriu este ecrã, escreveu a morada, e o botão
  // ficou cinzento sem dizer porquê — `_recalcEstimate` nunca correu porque a
  // recolha ou o destino ficaram sem coordenadas. Ligou ao Danilo.

  /// Para confirmar a morada escrita e levar o foco ao campo em falta.
  final _pickupFieldKey = GlobalKey<AddressAutocompleteFieldState>();
  final _destFieldKey = GlobalKey<AddressAutocompleteFieldState>();

  /// Moradas guardadas + destinos recentes, com um toque.
  List<AtalhoMorada> _atalhos = const [];

  /// A última tentativa de GPS não deu posição (negado/desligado/sem sinal).
  bool _gpsFalhou = false;

  /// Sobe a cada estimativa pedida: a resposta de uma rota antiga não pode
  /// pôr preço nem desligar o "a calcular" de uma rota nova.
  int _estimateSeq = 0;

  // B1 — distância efetiva usada na estimativa/pedido: rota real (Directions,
  // mesma chave) com fallback haversine. `_distanceSource` regista qual foi.
  double? _effectiveKm;
  // Tempo estimado da viagem (rota real) — só informativo, padrão Uber/Bolt.
  int? _etaMinutes;
  // ignore: unused_field — [Item D] guardado para futura persistência no ride.
  String _distanceSource = 'route';

  // Frente 4 — caso de pagamento decidido pela cobertura do plano (preview
  // read-only). Espelha o `tvde_finish_ride`: grátis / só-excesso / extra-membro
  // / normal, com o valor e a mensagem que o cliente vê ANTES de pedir.
  _PayCase _payCase = _PayCase.normal;
  int _payableCents = 0;
  String? _payMessage;

  // [CAMPO-02 · Feature 3] "Garantir a volta": pacote ida+volta pago adiantado.
  bool _roundtrip = false;
  int _roundtripPriceCents = 0;

  /// [Idempotência 06/09] Id DESTA compra do pacote ida-e-volta. Vive no ecrã,
  /// não dentro do método de pagamento.
  ///
  /// **Porquê:** nascia com `Uuid().v4()` DENTRO de `_solicitarRoundtripOnline`,
  /// ou seja um id novo a cada toque. Duas tentativas do mesmo cliente iam com
  /// chaves diferentes e a Stripe criava DOIS PaymentIntents — duas cobranças.
  /// Pior: como o app manda `request_id`, o servidor deixava de aplicar o seu
  /// próprio recurso (a janela de 10 minutos por utilizador+valor), que teria
  /// apanhado a repetição. Mandar um id novo era pior do que não mandar nenhum.
  ///
  /// Agora é estável enquanto a compra é a mesma, tal como o ecrã dos planos já
  /// fazia (`_idDaCompraDe`). Só se renova quando a compra fecha ou quando a
  /// rota muda — aí é outra compra e merece chave nova.
  String? _idDaCompraRoundtrip;

  String _idDaCompraRoundtripAtual() =>
      _idDaCompraRoundtrip ??= const Uuid().v4();
  int _roundtripSavingCents = 0;
  Map<String, dynamic>? _activeCredit; // vale-volta ativo (mostra "Chamar a volta")

  /// [04/10/2026, caso Priscila] Pacote PAGO online cuja ida nunca chegou a
  /// nascer. Não é uma "volta garantida": mostrar "Chamar a volta" sem ter
  /// havido ida foi o que a cliente viu. Fica à parte, com a verdade escrita,
  /// e só passa a vale de volta se o cliente disser que a ida já foi feita.
  Map<String, dynamic>? _valeSemIda;

  // Cartão + MB Way só aparecem (na FOLHA de pagamento, depois do botão) se o
  // kill switch estiver ligado (`tvde_card_payments_enabled`). Preços do plano
  // vêm do backend (platform_settings) para a UI bater certo com o finish.
  // [Reserva agendada 2026-08-19] Kill switch + limites das definições. O app
  // nunca crava valores: se o servidor disser que as reservas estão desligadas,
  // o botão "Marcar para depois" nem aparece.
  bool _reservasLigadas = false;

  /// [Ida-e-volta marcada · 23/09] "Marcar para depois" também no pacote.
  /// Interruptor `tvde_roundtrip_reservation_enabled` — só liga quando o
  /// servidor (tvde_schedule_roundtrip) e a Edge Function estão no ar.
  bool _rtReservaLigada = false;
  int _minAntecedenciaMin = 30;
  int _maxAntecedenciaDias = 30;

  bool _cardEnabled = false;

  /// Conformidade TVDE (Lei 59/2026). Começa DESLIGADA e em erro de rede fica
  /// desligada — assim o ecrã é exatamente o de sempre enquanto os
  /// interruptores estiverem desligados em `platform_settings`.
  TvdeConformidadeConfig _conf = TvdeConformidadeConfig.desligado;

  /// Preço discriminado (art. 15.º) da estimativa atual. `null` = não mostra
  /// (sem destino, ou a RPC falhou — nunca bloqueia o pedido).
  Map<String, dynamic>? _discriminado;

  /// Só pagamento eletrónico → a folha de pagamento não oferece Dinheiro.
  bool get _cashEnabled => !_conf.soPagamentoEletronico;
  int _perKmCents = 50;
  int _baseKm = 6;
  int _extraRideCents = 450;

  /// Trava de re-entrada LOCAL deste ecrã (PADRAO_BORA 3.13).
  ///
  /// Os botões estavam presos ao `busy` global do `TvdeStore` — um flag único
  /// mexido por TREZE operações (`requestAccess`, `requestRide`,
  /// `requestRidePaid`, `scheduleRideCash`, `scheduleRidePaid`,
  /// `cancelReservation`, `cancelRide`, `addStop`, `chargeStop`, `removeStop`,
  /// `rateDriver`, `requestPlan`, `requestReturnRide`). Qualquer uma delas
  /// matava o botão de pedir corrida — a cicatriz da corrida real de
  /// 05/09/2026.
  ///
  /// E no caso que mais custa dinheiro fazia o contrário do que parecia: o
  /// pacote ida-e-volta ONLINE (`createRoundtripPayment` /
  /// `createRoundtripPaymentMbway`) **nunca** liga o `busy`, por isso o botão
  /// dos €8 corria destravado entre a folha de pagamento fechar e a folha da
  /// Stripe abrir. A Edge Fn `tvde-plan-payment` (`create_roundtrip`) não tem
  /// chave de idempotência nem guarda de estado — dois toques nessa janela são
  /// dois PaymentIntents, e no MB Way (confirmado no servidor) dois pedidos na
  /// app do banco.
  ///
  /// Esta trava fecha ANTES do primeiro `await` e só abre no `finally`, e vale
  /// para o ecrã inteiro porque todas estas ações competem pela MESMA coisa: a
  /// próxima corrida do cliente.
  bool _acionando = false;

  /// Corre uma ação de dinheiro deste ecrã com a trava fechada do princípio ao
  /// fim. Mesmo desenho do `UnifiedCheckoutButton` (`_loading` + saída à
  /// entrada), aplicado ao ecrã em vez de a um só botão.
  Future<void> _comTrava(Future<void> Function() acao) async {
    if (_acionando) return;
    setState(() => _acionando = true);
    try {
      await acao();
    } finally {
      if (mounted) setState(() => _acionando = false);
    }
  }

  @override
  void initState() {
    super.initState();
    // Antes do primeiro build: as palavras e o p_ride_kind saem deste valor.
    context.read<TvdeStore>().pedidoKind = widget.rideKind;
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  @override
  void dispose() {
    _destController.dispose();
    _pickupController.dispose();
    _mapCtrl?.dispose();
    _directions.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final store = context.read<TvdeStore>();
    await store.loadActiveRide();
    if (!mounted) return;
    if (store.activeRide != null && store.activeRide!.isLive) {
      _openTracking();
      return;
    }
    // [04/10] Corrida terminada com a app fechada: a avaliação aparece aqui,
    // uma vez (as duas corridas de 04/10 ficaram sem avaliação do cliente).
    unawaited(TvdeRateScreen.abrirSePendente(context));
    // Atalhos (Casa, destinos recentes) em paralelo com o GPS — nunca o atrasam.
    unawaited(_carregarAtalhos());
    await _detectPickup();
    // [F3] vale ativo (para "Chamar a minha volta").
    final credit = await store.activeRoundtripCredit();
    // Kill switch de card/mbway (falha fechada → só dinheiro).
    final cardEnabled =
        await store.getSettingBool('tvde_card_payments_enabled', false);
    // Preços do plano (mesmos que o backend usa no finish) para a UI mostrar o
    // valor certo do excesso/extra ANTES de pedir.
    final perKm = await store.getSettingInt('tvde_extra_per_km_cents', 50);
    final baseKm = await store.getSettingInt('tvde_base_distance_km', 6);
    final extraRide = await store.getSettingInt('tvde_extra_ride_cents', 450);
    // [Reserva agendada] kill switch + limites da marcação.
    final reservasOn = await store.reservationsEnabled();
    final rtReservaOn = await store.roundtripReservationsEnabled();
    final limites = await store.loadReservationLimits();
    // Conformidade TVDE — em erro devolve tudo desligado (nunca bloqueia).
    final conf = await TvdeConformidadeService.instance.config();
    if (mounted) {
      setState(() {
        _conf = conf;
        final semIda = credit != null &&
            credit['outbound_ride_id'] == null &&
            credit['return_ride_id'] == null &&
            credit['payment_intent_id'] != null &&
            credit['outbound_scheduled_at'] == null;
        _activeCredit = semIda ? null : credit;
        _valeSemIda = semIda ? credit : null;
        _cardEnabled = cardEnabled;
        _perKmCents = perKm;
        _baseKm = baseKm;
        _extraRideCents = extraRide;
        _reservasLigadas = reservasOn;
        _rtReservaLigada = rtReservaOn;
        _minAntecedenciaMin = limites['minAdvanceMinutes'] ?? 30;
        _maxAntecedenciaDias = limites['maxAdvanceDays'] ?? 30;
      });
    }
  }

  Future<void> _carregarAtalhos() async {
    final atalhos = await carregarAtalhosMorada();
    if (!mounted || atalhos.isEmpty) return;
    setState(() => _atalhos = atalhos);
  }

  Future<void> _detectPickup() async {
    setState(() {
      _locating = true;
      _gpsFalhou = false;
    });
    // PADRAO_BORA 1.2 — se o cliente escrever ou escolher a recolha enquanto o
    // GPS resolve, ganha quem escreveu: o GPS não lhe passa por cima.
    final textoAntes = _pickupController.text;
    final pickupAntes = _pickup;
    bool clienteMexeu() =>
        _pickupController.text != textoAntes || _pickup != pickupAntes;
    try {
      final loc = await LocationService.getCurrentLocation();
      if (!mounted) return;
      if (loc == null) {
        if (!clienteMexeu() && _pickup == null) {
          // Sem GPS (negado, desligado, sem sinal): o campo diz o que fazer.
          setState(() {
            _gpsFalhou = true;
            _pickupLabel = 'Localização indisponível'.tr;
          });
        }
        return;
      }
      if (clienteMexeu()) return;
      String? addr;
      try {
        addr = await LocationService.reverseGeocode(loc, googleApiKey);
      } catch (_) {}
      // [Paridade 2026-09-21] Segundo `await` sem `mounted`: quem saía do
      // ecrã enquanto o geocoding respondia apanhava "Null check operator"
      // no setState (build 608, 20/09; já tinha acontecido na 496).
      if (!mounted || clienteMexeu()) return;
      setState(() {
        _pickup = loc;
        _pickupLabel = addr ?? 'Localização atual';
        _pickupController.text = _pickupLabel;
      });
      _moveCamera(loc);
      if (_dest != null) _recalcEstimate();
    } finally {
      // Nada fica preso a "A procurar a tua localização…" (Bloco E).
      if (mounted) setState(() => _locating = false);
    }
  }

  /// Tira o preço calculado (a recolha ou o destino deixaram de valer) e
  /// descarta qualquer cálculo que ainda esteja a meio.
  void _limparEstimativa() {
    _estimateSeq++;
    _estimating = false;
    _effectiveKm = null;
    _etaMinutes = null;
    _payableCents = 0;
    _roundtripPriceCents = 0;
    _roundtripSavingCents = 0;
    _discriminado = null;
  }

  /// O cliente escreveu na recolha: a localização antiga deixa de valer (tal
  /// como no destino). A morada escrita confirma-se ao sair do campo ou no
  /// botão de pedir — nunca fica uma recolha diferente da que está escrita.
  void _onPickupEditado(String _) {
    if (_pickup == null) return;
    setState(() {
      _pickup = null;
      _limparEstimativa();
    });
  }

  /// Toque num atalho (Casa, destino recente) na recolha.
  void _aplicarRecolha(AtalhoMorada a) {
    setState(() {
      _pickup = a.coords;
      _pickupLabel = a.morada;
      _pickupController.text = a.morada;
      _gpsFalhou = false;
    });
    _moveCamera(a.coords);
    if (_dest != null) _recalcEstimate();
  }

  /// Toque num atalho no destino.
  void _aplicarDestino(AtalhoMorada a) {
    setState(() {
      _dest = a.coords;
      _destLabel = a.morada;
      _destController.text = a.morada;
    });
    _moveCamera(a.coords);
    _recalcEstimate();
  }

  /// O que falta para poder pedir, em palavras — `null` quando já se pode.
  /// O botão mostra isto em vez de ficar cinzento e mudo (Bloco D).
  String? get _oQueFalta => oQueFaltaParaPedir(
        temRecolha: _pickup != null,
        temDestino: _dest != null,
        aLocalizar: _locating,
        aCalcular: _estimating,
        temPreco: _effectiveKm != null,
      );

  /// Toque no botão de pedir quando ainda falta alguma coisa: primeiro tenta
  /// aceitar a morada escrita (sem ter tocado numa sugestão); se continuar a
  /// faltar, diz porquê, leva o foco ao campo e regista para o painel admin.
  Future<void> _onPedirIncompleto() async {
    final pickupCampo = _pickupFieldKey.currentState;
    final destCampo = _destFieldKey.currentState;
    var geocodeFalhou = false;

    if (_pickup == null && (pickupCampo?.temTextoPorConfirmar ?? false)) {
      final ok = await pickupCampo!.confirmarTextoEscrito();
      if (!mounted) return;
      if (!ok) geocodeFalhou = true;
    }
    if (_dest == null && (destCampo?.temTextoPorConfirmar ?? false)) {
      final ok = await destCampo!.confirmarTextoEscrito();
      if (!mounted) return;
      if (!ok) geocodeFalhou = true;
    }

    if (_pickup != null && _dest != null) {
      // As duas moradas estão aceites. O preço aparece e o cliente confirma
      // no mesmo botão — nunca se pede sem ele ver o valor.
      if (!_estimating && _effectiveKm == null) _recalcEstimate();
      return;
    }

    final motivo = motivoPedidoTravado(
      geocodeFalhou: geocodeFalhou,
      temRecolha: _pickup != null,
      gpsFalhou: _gpsFalhou,
    );
    WebHealthLog.log(
      motivo: 'pedido_travado',
      ecra: 'tvde_pedir',
      detalhe: motivo,
      repetir: true,
    );
    if (!mounted) return;
    if (geocodeFalhou) {
      _avisoMoradaSemCoordenadas();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_pickup == null
            ? 'Falta o ponto de recolha: escreve a morada ou escolhe uma das tuas.'.tr
            : 'Falta o destino: escreve para onde vais ou escolhe uma das tuas moradas.'.tr),
      ));
    }
    if (_pickup == null) {
      pickupCampo?.pedirFoco();
    } else {
      destCampo?.pedirFoco();
    }
  }

  /// C2 — recolha definida por pin arrastável: ao largar, reverse geocode
  /// (mesma chave/serviço do delivery) e reestima.
  Future<void> _onPickupDragEnd(gmaps.LatLng pos) async {
    final loc = LatLng(pos.latitude, pos.longitude);
    setState(() {
      _pickup = loc;
      _pickupLabel = 'A obter morada…'.tr;
      _pickupController.text = _pickupLabel;
      _gpsFalhou = false;
    });
    String? addr;
    try {
      addr = await LocationService.reverseGeocode(loc, googleApiKey);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _pickupLabel = addr ?? 'Local no mapa';
      _pickupController.text = _pickupLabel;
    });
    if (_dest != null) _recalcEstimate();
  }

  /// Morada aceite mas sem coordenadas (nem o geocode do servidor resolveu):
  /// nunca falhar em silêncio — dizer ao cliente o que fazer.
  void _avisoMoradaSemCoordenadas() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
          'Não consegui localizar essa morada no mapa. Tenta acrescentar a rua e a cidade (ex.: Guarda).'.tr),
    ));
  }

  /// C2 — recolha por autocomplete (Google Places, reuso do destino).
  void _onPickupSelected(String address, LatLng? coords) {
    if (coords == null) {
      _avisoMoradaSemCoordenadas();
      return;
    }
    setState(() {
      _pickup = coords;
      _pickupLabel = address;
      _gpsFalhou = false;
    });
    _moveCamera(coords);
    if (_dest != null) _recalcEstimate();
  }

  void _moveCamera(LatLng target) {
    _mapCtrl?.animateCamera(
        gmaps.CameraUpdate.newLatLngZoom(target.toGMaps(), 15));
  }

  /// Fallback haversine (linha reta) — usado só quando a rota real falha.
  double? get _haversineKm {
    if (_pickup == null || _dest == null) return null;
    final km = const Distance().as(LengthUnit.Kilometer, _pickup!, _dest!);
    return double.parse(km.toStringAsFixed(2));
  }

  /// B1 — estimativa pela DISTÂNCIA DE ROTA REAL (Directions, mesma chave do
  /// estafeta). Se a rota falhar (offline/erro API) cai para haversine e
  /// regista `_distanceSource='haversine'` (persistido no ride ao finalizar).
  Future<void> _recalcEstimate() async {
    // [14/10, Bloco E] Cada estimativa tem número: só a mais recente põe preço
    // e só ela desliga o "a calcular" — e desliga-o SEMPRE (finally).
    final seq = ++_estimateSeq;
    final fallback = _haversineKm;
    if (_pickup == null || _dest == null || fallback == null) {
      setState(() {
        _estimating = false;
        _effectiveKm = null;
        _etaMinutes = null;
        _payCase = _PayCase.normal;
        _payableCents = 0;
        _payMessage = null;
        _roundtripPriceCents = 0;
        _roundtripSavingCents = 0;
        _discriminado = null;
      });
      return;
    }
    final store = context.read<TvdeStore>();
    final origem = _pickup!;
    final destino = _dest!;
    setState(() => _estimating = true);
    try {
      double km = fallback;
      String source = 'haversine';
      int? etaMin;
      // [Item D] a rota real é a FONTE do preço. O Directions falha às vezes de
      // forma transitória (rede/limite de QPS) e, ao cair para haversine, o km e o
      // preço ficam SUBESTIMADOS (linha reta << rota real). Uma 2ª tentativa
      // recupera a rota real na esmagadora maioria desses casos.
      for (var attempt = 0; attempt < 2 && source == 'haversine'; attempt++) {
        try {
          final route = await _directions
              .fetchRoute(
                origin: origem,
                destination: destino,
              )
              // [14/10] sem resposta em 10 s conta como falha (vai à 2.ª
              // tentativa / haversine) — nunca fica preso a calcular.
              .timeout(const Duration(seconds: 10));
          if (route != null && route.distanceKm > 0) {
            km = double.parse(route.distanceKm.toStringAsFixed(2));
            source = 'route';
            final mins = route.durationMinutes.round();
            if (mins > 0) etaMin = mins;
          }
        } catch (_) {
          // mantém haversine; volta a tentar se ainda houver tentativa
        }
      }
      final cents = await store.estimateFareCents(km);
      // [Item B] cobertura pelo plano (read-only, NÃO consome — só o finish consome).
      final cov = await store.previewCoverage();
      if (!mounted || seq != _estimateSeq) return;
      // Planos só cobrem Segunda a Sexta — a RPC tvde_preview_coverage não checa
      // o dia da semana (só o consumo no finish o faz), então replicamos aqui
      // para não mostrar "Incluída no plano" ao fim de semana por engano.
      final isWeekend =
          DateTime.now().weekday == DateTime.saturday || DateTime.now().weekday == DateTime.sunday;
      final covered = !isWeekend && cov['covered'] == true;
      final used = (cov['daily_used'] as num?)?.toInt();
      final incl = (cov['daily_included'] as num?)?.toInt();
      final reason = cov['reason'] as String?;
      // Membro = tem plano ativo (mesmo que hoje não cubra: fim de semana ou já
      // usou as de hoje). O finish cobra €4,50 + excesso a membros não-cobertos.
      final isMember = covered || reason == 'daily_limit';
      final excessKm = km > _baseKm ? (km - _baseKm).ceil() : 0;
      final excessCents = excessKm * _perKmCents;

      _PayCase pc;
      int payable;
      String? message;
      if (covered) {
        if (excessKm == 0) {
          pc = _PayCase.freeCovered;
          payable = 0;
          message = (used != null && incl != null)
              ? 'Incluída no teu plano · {0}.ª de {1} hoje'.trArgs([used + 1, incl])
              : 'Incluída no teu plano';
        } else {
          pc = _PayCase.excess;
          payable = excessCents;
          message = 'Corrida do plano — só pagas o excesso: {0} km acima de {1} = €{2}'.trArgsK(context.tvdeKind, [excessKm, _baseKm, (payable / 100).toStringAsFixed(2)]);
        }
      } else if (isMember) {
        pc = _PayCase.extra;
        payable = _extraRideCents + excessCents;
        message = 'Já usaste as corridas de hoje — esta fica €{0} (preço de membro).'.trArgsK(context.tvdeKind, [(payable / 100).toStringAsFixed(2)]);
      } else {
        pc = _PayCase.normal;
        payable = cents;
        message = null;
      }
      setState(() {
        _effectiveKm = km;
        _etaMinutes = etaMin;
        _distanceSource = source;
        _payCase = pc;
        _payableCents = payable;
        _payMessage = message;
        _estimating = false;
      });
      _fetchRoundtripQuote(km);
      _fetchDiscriminado(km);
    } finally {
      if (mounted && seq == _estimateSeq && _estimating) {
        setState(() => _estimating = false);
      }
    }
  }

  /// Preço discriminado (Lei 45/2018, art. 15.º) para a distância estimada.
  /// Só informação: falha de rede → o bloco simplesmente não aparece.
  Future<void> _fetchDiscriminado(double km) async {
    Map<String, dynamic>? res;
    try {
      res = await TvdeConformidadeService.instance.precoDiscriminado(km);
    } catch (e) {
      debugPrint('[TvdeRequest] preço discriminado indisponível: $e');
    }
    // Resposta atrasada de um destino que já mudou → ignora.
    if (!mounted || _effectiveKm != km) return;
    setState(() => _discriminado = res);
  }

  Future<void> _fetchRoundtripQuote(double km) async {
    final store = context.read<TvdeStore>();
    final quote = await store.quoteRoundtrip(km);
    if (!mounted || quote == null) return;
    setState(() {
      final anterior = _roundtripPriceCents;
      _roundtripPriceCents = (quote['price_cents'] as num?)?.toInt() ?? 0;
      _roundtripSavingCents = (quote['saving_cents'] as num?)?.toInt() ?? 0;
      // Preço diferente = outra compra, e tem de levar chave nova. A chave de
      // idempotência da Stripe é rejeitada se for reutilizada com um valor
      // diferente — sem isto, mudar a rota depois de uma tentativa falhada
      // dava erro em vez de uma compra nova.
      if (anterior != 0 && anterior != _roundtripPriceCents) {
        _idDaCompraRoundtrip = null;
      }
    });
  }

  /// Frente 3 — carregar em "Solicitar corrida" abre a FOLHA de pagamento
  /// (como no checkout do delivery: método só APÓS o botão). Grátis (coberta
  /// ≤ base_km) cria já, sem folha.
  Future<void> _onRequestPressed() => _comTrava(_pedirCorrida);

  Future<void> _pedirCorrida() async {
    if (_payCase == _PayCase.freeCovered) {
      await _solicitar('cash');
      return;
    }
    // Online (cartão/MB Way) em QUALQUER corrida com valor > 0. A Edge Function
    // cobra o valor do plano (`tvde_ride_charge_cents`), não a tarifa cheia — por
    // isso excesso/extra também pagam por cartão/MB Way sem sobre-cobrar.
    final allowOnline = _cardEnabled && _payableCents > 0;
    final result = await showModalBottomSheet<_TvdePayResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.tema.superficie,
      // Protege o topo (notch). O FUNDO não vem daqui — `useSafeArea` aplica
      // `SafeArea(bottom: false)`; quem trata da barra do sistema é o
      // `padding.bottom` somado dentro de `_TvdePaymentSheet`.
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _TvdePaymentSheet(
        amountCents: _payableCents,
        message: _payMessage,
        allowOnline: allowOnline,
        cashEnabled: _cashEnabled,
      ),
    );
    if (result == null || !mounted) return;
    await _solicitar(result.method,
        note: result.note,
        tokensUsed: result.tokensUsed,
        mbwayPhone: result.mbwayPhone);
  }

  // ══ RESERVA AGENDADA (2026-08-19) ═══════════════════════════════════════

  /// "Marcar para depois": escolhe dia/hora → escolhe como paga (a MESMA folha
  /// da corrida normal) → marca. Dinheiro vai pela RPC; cartão e MB Way vão
  /// pela Edge Function, que cria a reserva E cobra o preço fechado no servidor.
  Future<void> _onSchedulePressed() => _comTrava(_marcarParaDepois);

  Future<void> _marcarParaDepois() async {
    final km = _effectiveKm;
    if (_pickup == null || _dest == null || km == null) return;

    // 1. Dia e hora.
    final quando = await showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.tema.superficie,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => TvdeScheduleRideSheet(
        minAdvanceMinutes: _minAntecedenciaMin,
        maxAdvanceDays: _maxAntecedenciaDias,
        priceCents: _payableCents,
        km: km,
        cashEnabled: _cashEnabled,
      ),
    );
    if (quando == null || !mounted) return;

    // 2. Como paga — reutiliza a folha de pagamento da corrida normal.
    final allowOnline = _cardEnabled && _payableCents > 0;
    final pag = await showModalBottomSheet<_TvdePayResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.tema.superficie,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _TvdePaymentSheet(
        amountCents: _payableCents,
        message: _payMessage,
        allowOnline: allowOnline,
        scheduled: true,
        cashEnabled: _cashEnabled,
      ),
    );
    if (pag == null || !mounted) return;

    await _marcarReserva(
      quando: quando,
      method: pag.method,
      note: pag.note,
      mbwayPhone: pag.mbwayPhone,
    );
  }

  Future<void> _marcarReserva({
    required DateTime quando,
    required String method,
    String? note,
    String? mbwayPhone,
  }) async {
    final store = context.read<TvdeStore>();
    final km = _effectiveKm;
    if (_pickup == null || _dest == null || km == null) return;

    try {
      if (method == 'cash') {
        await store.scheduleRideCash(
          originLat: _pickup!.latitude,
          originLng: _pickup!.longitude,
          originLabel: _pickupLabel,
          destLat: _dest!.latitude,
          destLng: _dest!.longitude,
          destLabel: _destLabel,
          distanceKm: km,
          scheduledAt: quando,
          note: note,
        );
        if (!mounted) return;
        _reservaMarcada('Reserva marcada. Pagas em dinheiro ao motorista.'.trK(context.tvdeKind));
        return;
      }

      // Cartão / MB Way — mesmo caminho da corrida normal.
      String? savedPmId;
      if (method == 'card') {
        final auth = await SavedCardCheckout.instance.authorize(
            context: context, amountEur: _payableCents / 100);
        if (!mounted) return;
        if (auth.cancelled) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(
                  'Pagamento cancelado. A reserva não ficou marcada.'.tr)));
          return;
        }
        savedPmId = auth.savedPmId;
      }

      final res = await store.scheduleRidePaid(
        originLat: _pickup!.latitude,
        originLng: _pickup!.longitude,
        originLabel: _pickupLabel,
        destLat: _dest!.latitude,
        destLng: _dest!.longitude,
        destLabel: _destLabel,
        distanceKm: km,
        scheduledAt: quando,
        method: method,
        mbwayPhone: mbwayPhone,
        note: note,
        savedPmId: savedPmId,
        confirmCard: (clientSecret) => PaymentService().processPayment(
          clientSecret,
          vertical: 'tvde-reserva',
        ),
      );
      if (!mounted) return;

      final piId = res.paymentIntentId;
      if (piId == null) {
        _reservaMarcada('Reserva marcada.'.tr);
        return;
      }

      // Só depois de o SERVIDOR confirmar o pagamento é que a reserva começa
      // a procurar motorista. Nunca dizer "à procura" antes disso.
      final pago = await _aguardarPagamentoReserva(store, piId, method);
      if (!mounted) return;
      if (pago) {
        _reservaMarcada('Reserva marcada e paga. Já estamos à procura de motorista.'.trK(context.tvdeKind));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Ainda não recebemos a confirmação do pagamento. Vê o estado em "As minhas reservas" — se não concluíres em 15 minutos, cancelamos sozinhos e não és cobrado.'.tr),
        ));
        _abrirReservas();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_erroReserva(e))));
    }
  }

  /// Recusa de "só pagamento eletrónico" tem texto próprio; o resto segue o
  /// tradutor de sempre das reservas.
  String _erroReserva(Object e) =>
      e.toString().contains('PAGAMENTO_ELETRONICO_OBRIGATORIO')
          ? mensagemErroConformidade(e)
          : traduzErroReserva(e);

  /// Polling de 3 em 3 segundos até o pagamento da reserva fechar.
  /// O servidor cancela sozinho aos 15 minutos (`payment_timeout`), por isso
  /// desistir aqui não deixa lixo — e nunca se chama `refund` para reservas.
  Future<bool> _aguardarPagamentoReserva(
      TvdeStore store, String paymentIntentId, String method) async {
    // MB Way precisa do toque na app do banco — dá-se mais tempo.
    final tentativas = method == 'mbway' ? 40 : 8;
    for (var i = 0; i < tentativas; i++) {
      final ok = await store.confirmReservationPayment(paymentIntentId);
      if (!mounted) return false;
      if (ok) return true;
      await Future.delayed(const Duration(seconds: 3));
      if (!mounted) return false;
    }
    return false;
  }

  // ══ IDA-E-VOLTA MARCADA (2026-09-23) ════════════════════════════════════

  /// "Marcar para depois" no pacote: hora da IDA → como é a VOLTA → como paga.
  Future<void> _onScheduleRoundtripPressed() =>
      _comTrava(_marcarIdaEVoltaParaDepois);

  Future<void> _marcarIdaEVoltaParaDepois() async {
    final km = _effectiveKm;
    if (_pickup == null || _dest == null || km == null) return;
    if (_roundtripPriceCents <= 0) return;

    // 1. Dia e hora da IDA — a mesma folha da reserva normal.
    final ida = await showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.tema.superficie,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => TvdeScheduleRideSheet(
        minAdvanceMinutes: _minAntecedenciaMin,
        maxAdvanceDays: _maxAntecedenciaDias,
        priceCents: _roundtripPriceCents,
        km: km,
        // Hora demasiado em cima para marcar? Então pede-se já, e a volta marca-se
        // logo a seguir — que era exactamente o que a cliente de 24/09 queria.
        aoPedirJa: () => unawaited(_solicitarRoundtrip()),
        cashEnabled: _cashEnabled,
      ),
    );
    if (ida == null || !mounted) return;

    // 2. A VOLTA: "Chamo quando terminar" (predefinida) ou hora marcada.
    final volta = await showModalBottomSheet<TvdeEscolhaVolta>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.tema.superficie,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => TvdeVoltaSheet(ida: ida),
    );
    if (volta == null || !mounted) return;

    // 3. Como paga o pacote — a mesma folha, sem tokens (preço do servidor).
    final pag = await showModalBottomSheet<_TvdePayResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.tema.superficie,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _TvdePaymentSheet(
        amountCents: _roundtripPriceCents,
        message: 'Pacote ida e volta marcado. Pagas o pacote todo agora; se a ida for cancelada ou ficar sem motorista, devolvemos tudo.'.trK(context.tvdeKind),
        allowOnline: _cardEnabled,
        allowTokens: false,
        cashEnabled: _cashEnabled,
      ),
    );
    if (pag == null || !mounted) return;

    await _marcarPacote(
      ida: ida,
      voltaAs: volta.hora,
      method: pag.method,
      note: pag.note,
      mbwayPhone: pag.mbwayPhone,
    );
  }

  Future<void> _marcarPacote({
    required DateTime ida,
    required DateTime? voltaAs,
    required String method,
    String? note,
    String? mbwayPhone,
  }) async {
    final store = context.read<TvdeStore>();
    final km = _effectiveKm;
    if (_pickup == null || _dest == null || km == null) return;
    final fraseVolta = voltaAs == null
        ? 'Quando terminares, carrega em "Chamar a volta".'.tr
        : 'A volta também ficou marcada.'.tr;
    try {
      if (method == 'cash') {
        await store.scheduleRoundtripCash(
          originLat: _pickup!.latitude,
          originLng: _pickup!.longitude,
          originLabel: _pickupLabel,
          destLat: _dest!.latitude,
          destLng: _dest!.longitude,
          destLabel: _destLabel,
          distanceKm: km,
          outboundAt: ida,
          returnAt: voltaAs,
          note: note,
        );
        if (!mounted) return;
        _reservaMarcada('${'Ida e volta marcadas. Pagas o pacote em dinheiro ao motorista da ida.'.trK(context.tvdeKind)} $fraseVolta');
        return;
      }

      String? savedPmId;
      if (method == 'card') {
        final auth = await SavedCardCheckout.instance.authorize(
            context: context, amountEur: _roundtripPriceCents / 100);
        if (!mounted) return;
        if (auth.cancelled) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(
                  'Pagamento cancelado. A reserva não ficou marcada.'.tr)));
          return;
        }
        savedPmId = auth.savedPmId;
      }

      final res = await store.scheduleRoundtripPaid(
        originLat: _pickup!.latitude,
        originLng: _pickup!.longitude,
        originLabel: _pickupLabel,
        destLat: _dest!.latitude,
        destLng: _dest!.longitude,
        destLabel: _destLabel,
        distanceKm: km,
        outboundAt: ida,
        returnAt: voltaAs,
        method: method,
        mbwayPhone: mbwayPhone,
        note: note,
        savedPmId: savedPmId,
        confirmCard: (clientSecret) => PaymentService().processPayment(
          clientSecret,
          vertical: 'tvde-reserva',
        ),
      );
      if (!mounted) return;
      final piId = res.paymentIntentId;
      if (piId == null) {
        _reservaMarcada('Ida e volta marcadas.'.tr);
        return;
      }
      // Só depois de o SERVIDOR confirmar o pagamento é que as reservas
      // procuram motorista — nunca dizer "à procura" antes disso.
      final tentativas = method == 'mbway' ? 40 : 8;
      var pago = false;
      for (var i = 0; i < tentativas && !pago; i++) {
        pago = await store.confirmRoundtripReservationPayment(piId);
        if (!mounted) return;
        if (!pago) await Future.delayed(const Duration(seconds: 3));
        if (!mounted) return;
      }
      if (pago) {
        _reservaMarcada('${'Ida e volta marcadas e pagas. Já estamos à procura de motorista.'.trK(context.tvdeKind)} $fraseVolta');
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Ainda não recebemos a confirmação do pagamento. Vê o estado em "As minhas reservas" — se não concluíres em 15 minutos, cancelamos sozinhos e não és cobrado.'.tr),
        ));
        _abrirReservas();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_erroReserva(e))));
    }
  }

  void _reservaMarcada(String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
    // 10/10: com a faixa "Corrida marcada" e o botão para o separador Reservas.
    _abrirReservas(acabadaDeMarcar: true);
  }

  void _abrirReservas({bool acabadaDeMarcar = false}) {
    Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) =>
              TvdeMyReservationsScreen(acabadaDeMarcar: acabadaDeMarcar)),
    );
  }

  Future<void> _solicitar(String method,
      {String? note, int tokensUsed = 0, String? mbwayPhone}) async {
    final store = context.read<TvdeStore>();
    final km = _effectiveKm;
    if (_pickup == null || _dest == null || km == null) return;
    // Guardada assim que a corrida nasce, para a podermos cancelar se o
    // pagamento falhar — inclusive quando o `confirmCard` lança.
    TvdeRide? criada;
    try {
      TvdeRide? ride;
      // Carteira Unica (2026-07-21): so o cartao usa cartao guardado +
      // biometria. MB Way confirma-se na app do banco e dinheiro nao cobra.
      String? savedPmId;
      if (method == 'card') {
        final auth = await SavedCardCheckout.instance.authorize(
            context: context, amountEur: _payableCents / 100);
        if (!mounted) return;
        if (auth.cancelled) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('Pagamento cancelado. A corrida não foi pedida.'.trK(context.tvdeKind))));
          return;
        }
        savedPmId = auth.savedPmId;
      }
      if (method == 'card' || method == 'mbway') {
        // A Edge Function cria a corrida e cobra. Com o backend novo ela nasce
        // em 'aguarda_pagamento' e NÃO despacha até o pagamento confirmar; com
        // o backend antigo nasce 'solicitada' e já despacha. Os dois casos são
        // suportados — ver `_aguardarPagamentoOnline`.
        ride = await store.requestRidePaid(
          originLat: _pickup!.latitude,
          originLng: _pickup!.longitude,
          originLabel: _pickupLabel,
          destLat: _dest!.latitude,
          destLng: _dest!.longitude,
          destLabel: _destLabel,
          distanceKm: km,
          method: method,
          mbwayPhone: mbwayPhone,
          tokensUsed: tokensUsed,
          savedPmId: savedPmId,
          onRideCreated: (r) => criada = r,
          // `criada` já está preenchida aqui: o store entrega a corrida ao
          // ecrã ANTES de confirmar o cartão. É esse id que deixa a app, ao
          // voltar de um pagamento no mesmo separador, perguntar ao servidor
          // se esta corrida ficou paga (ver `retoma_pagamento_web.dart`).
          confirmCard: (clientSecret) => PaymentService().processPayment(
            clientSecret,
            vertical: 'tvde',
            referenciaId: criada?.id,
          ),
        );
        if (!mounted) return;
        // Corrida estacionada → só segue para o tracking depois de o SERVIDOR
        // confirmar o pagamento. Nunca mostrar "à procura de motorista" antes.
        if (ride != null && ride.isAwaitingPayment) {
          final libertada = await _aguardarPagamentoOnline(store, ride, method);
          if (!mounted || !libertada) return;
        }
      } else {
        ride = await store.requestRide(
          originLat: _pickup!.latitude,
          originLng: _pickup!.longitude,
          originLabel: _pickupLabel,
          destLat: _dest!.latitude,
          destLng: _dest!.longitude,
          destLabel: _destLabel,
          distanceKm: km,
          paymentMethod: 'cash',
          tokensUsed: tokensUsed,
        );
      }
      // Nota do cliente para o motorista (não-financeiro): grava após a corrida
      // criada. Falha silenciosa — nunca bloqueia o pedido por causa da nota.
      final trimmed = note?.trim() ?? '';
      if (ride != null && trimmed.isNotEmpty) {
        await store.setRideNote(ride.id, trimmed);
      }
      if (!mounted) return;
      _openTracking();
    } catch (e) {
      final orfa = criada;
      final s = e.toString();
      final foiDesistencia = s.contains('cancel') || s.contains('Cancel');
      // Cliente abriu a PaymentSheet e voltou sem pagar (corrida d947b446,
      // 2026-08-16): a corrida existe mas NUNCA foi cobrada. Em vez de a
      // cancelar em silêncio, mostrar o estado real com escolha explícita —
      // "Pagar de novo" (mesmo PaymentIntent) ou "Cancelar corrida".
      //
      // [22/09] Deixou de exigir `foiDesistencia`. O Ricardo (960386302) perdeu
      // a corrida f423e98e a 21/09 com o PaymentIntent parado em
      // `requires_action`: a confirmação do banco não se completou, a excepção
      // não trazia a palavra "cancel", e a corrida morreu em silêncio. Nada foi
      // cobrado em nenhum destes casos — por isso quem decide é o cliente,
      // qualquer que tenha sido a falha.
      if (orfa != null && orfa.isAwaitingPayment && mounted) {
        final secret = store.cardClientSecretFor(orfa.id);
        if (secret != null) {
          await _pagamentoAbandonado(store, orfa, secret);
          return;
        }
      }
      // Falha a sério (ou desistência sem PI reaproveitável) com a corrida já
      // criada e estacionada → cancelá-la, senão fica pendurada até o cron a
      // apanhar. Nada foi cobrado, por isso não se pede refund.
      if (orfa != null && orfa.isAwaitingPayment) {
        // [30/08] A exceção pode ter rebentado DEPOIS de o pagamento passar.
        // Confirmar no servidor antes de cancelar; pago/processing → manter.
        final res = await store.confirmRidePayment(orfa.id);
        final st = res?['payment_status'] as String?;
        if ((res != null && res['succeeded'] == true) || st == 'processing') {
          if (!mounted) return;
          _openTracking();
          return;
        }
        try {
          await store.cancelRide(orfa.id,
              reason: 'payment_failed', skipRefund: true);
        } catch (_) {/* o cron limpa (payment_timeout) */}
        store.clearActiveRide();
      }
      if (!mounted) return;
      final msg = s.contains('PAGAMENTO_ELETRONICO_OBRIGATORIO')
          ? mensagemErroConformidade(e)
          : s.contains('no_tvde_access')
          ? 'Esta categoria ainda não está liberada para ti.'.tr
          : s.contains('ride_in_progress')
          ? 'Já tens uma corrida em curso.'.trK(context.tvdeKind)
          : s.contains('card_payments_not_enabled')
              ? 'Pagamento por cartão ainda não está disponível.'.tr
              : foiDesistencia
                  ? 'Pagamento não concluído. A corrida não foi pedida.'.trK(context.tvdeKind)
                  : 'Não foi possível pedir a corrida.'.trK(context.tvdeKind);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  /// Pagamento que não se concluiu, com a corrida estacionada em
  /// `aguarda_pagamento`. NUNCA seguir para "à procura de motorista", e nunca
  /// matar a corrida em silêncio: dizer o estado real e dar as saídas.
  ///
  /// [22/09] Pergunta-se **primeiro ao servidor**, por duas razões. A excepção
  /// pode ter rebentado depois de o pagamento passar (e aí a corrida é boa), e
  /// é o estado verdadeiro do PaymentIntent que diz ao cliente o que aconteceu
  /// — `requires_action` é o banco que não confirmou, não uma recusa.
  Future<void> _pagamentoAbandonado(
      TvdeStore store, TvdeRide orfa, String secret) async {
    while (mounted) {
      final res = await store.confirmRidePayment(orfa.id);
      if (!mounted) return;
      final estado = res?['payment_status'] as String?;

      // Pago à mesma → segue, sem perguntar nada.
      if ((res != null && res['succeeded'] == true) || estado == 'processing') {
        _openTracking();
        return;
      }

      final porBanco = estado == 'requires_action';
      final titulo = porBanco
          ? 'O teu banco não confirmou'.tr
          : 'Pagamento não concluído'.tr;
      final explicacao = porBanco
          ? 'A confirmação de segurança do banco não chegou ao fim. A corrida não foi pedida e não foste cobrado.'
              .trK(context.tvdeKind)
          : 'A corrida ainda não foi pedida e não foste cobrado. Queres tentar pagar outra vez?'
              .trK(context.tvdeKind);

      final saida = await showDialog<_SaidaDoPagamento>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text(titulo),
          content: Text(explicacao),
          actionsOverflowButtonSpacing: 4,
          actions: [
            TextButton(
                onPressed: () =>
                    Navigator.pop(ctx, _SaidaDoPagamento.cancelar),
                child: Text('Cancelar corrida'.trK(context.tvdeKind))),
            TextButton(
                onPressed: () =>
                    Navigator.pop(ctx, _SaidaDoPagamento.outroMetodo),
                child: Text('Escolher outro método'.tr)),
            FilledButton(
                onPressed: () =>
                    Navigator.pop(ctx, _SaidaDoPagamento.pagarDeNovo),
                child: Text('Pagar de novo'.tr)),
          ],
        ),
      );
      if (!mounted) return;

      // "Pagar de novo" reusa o MESMO PaymentIntent — não nasce cobrança nova.
      if (saida == _SaidaDoPagamento.pagarDeNovo) {
        try {
          await PaymentService().processPayment(
            secret,
            vertical: 'tvde',
            referenciaId: orfa.id,
          );
        } catch (_) {
          continue; // voltou a falhar → mesma escolha outra vez
        }
        if (!mounted) return;
        final libertada = await _aguardarPagamentoOnline(store, orfa, 'card');
        if (!mounted) return;
        if (libertada) _openTracking();
        return;
      }

      // Cancelar e "outro método" cancelam os dois — a diferença é que o
      // segundo reabre a folha de pagamento em vez de deixar o cliente parado.
      await _largarCorridaNaoPaga(store, orfa.id);
      if (!mounted) return;

      if (saida == _SaidaDoPagamento.outroMetodo) {
        // Já estamos dentro de `_comTrava`; chamar directamente evita a trava
        // dupla (que devolveria sem abrir nada).
        await _pedirCorrida();
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Corrida cancelada. Não foste cobrado.'.trK(context.tvdeKind))));
      return;
    }
  }

  /// Larga uma corrida que o servidor já disse que não está paga. Sem refund
  /// porque não houve cobrança nenhuma.
  Future<void> _largarCorridaNaoPaga(TvdeStore store, String rideId) async {
    try {
      await store.cancelRide(rideId,
          reason: 'payment_failed', skipRefund: true);
    } catch (_) {/* o cron limpa (payment_timeout) */}
    store.clearActiveRide();
  }

  /// Espera que o SERVIDOR liberte a corrida (`aguarda_pagamento` →
  /// `solicitada`). Devolve true se pode seguir para o tracking.
  ///
  /// Cartão: já foi confirmado no cliente, falta o servidor revalidar o
  /// PaymentIntent — tenta 3 vezes. MB Way: confirma-se na app do banco, por
  /// isso faz poll até 120 s com o diálogo de espera.
  ///
  /// Regra de segurança: só cancela quando o servidor **responde** que não está
  /// pago. Se não se conseguir falar com o servidor, NÃO cancela — seguir para
  /// o tracking (que mostra "a aguardar pagamento") é melhor do que cancelar às
  /// cegas uma corrida que pode ter sido cobrada. O cron limpa se ficar presa.
  Future<bool> _aguardarPagamentoOnline(
      TvdeStore store, TvdeRide ride, String method) async {
    Future<void> cancelar() async {
      try {
        await store.cancelRide(ride.id,
            reason: 'payment_failed', skipRefund: true);
      } catch (_) {/* o cron limpa (payment_timeout) */}
    }

    if (method == 'mbway') {
      final paid = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => TvdeRideMbwayWaitingDialog.forRide(
          rideId: ride.id,
          amountEur: _payableCents / 100,
          rideKind: ride.rideKind,
        ),
      );
      if (paid == true) return true;
      if (!mounted) return false;
      // [30/08, corrida 5bac9a76] O diálogo devolveu false (timeout / morte),
      // mas isso NÃO prova que o pagamento falhou. Perguntar uma última vez ao
      // servidor antes de cancelar; 'processing' ou sem resposta → manter.
      final res = await store.confirmRidePayment(ride.id);
      if (!mounted) return false;
      if (res != null && res['succeeded'] == true) return true;
      final st = res?['payment_status'] as String?;
      if (res == null || st == 'processing') {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Ainda estamos a confirmar o pagamento. Vê o estado no ecrã da corrida — se o MB Way passou, ela segue sozinha.'.trK(context.tvdeKind))));
        return true;
      }
      // [22/09] Dizer a VERDADE: o MB Way só passa se a pessoa aprovar na app
      // do banco, e quem não aprovou precisa de saber isso — não de um aviso
      // técnico. E precisa de uma saída, não de um beco.
      await cancelar();
      if (!mounted) return false;
      final tentarOutra = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text('O MB Way não foi aprovado'.tr),
          content: Text(
              'Não aprovaste o pagamento a tempo na app do teu banco. A corrida não foi pedida e não foste cobrado.'
                  .trK(context.tvdeKind)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text('Agora não'.tr)),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text('Tentar outra vez'.tr)),
          ],
        ),
      );
      if (!mounted) return false;
      if (tentarOutra == true) {
        // Reabre a folha: pode repetir o MB Way ou trocar para dinheiro/cartão.
        await _pedirCorrida();
      }
      return false;
    }

    // Cartão.
    bool respondeu = false;
    for (var i = 0; i < 3; i++) {
      final res = await store.confirmRidePayment(ride.id);
      if (!mounted) return false;
      if (res != null) {
        respondeu = true;
        if (res['succeeded'] == true) return true;
      }
      if (i < 2) await Future.delayed(const Duration(seconds: 2));
      if (!mounted) return false;
    }

    if (!respondeu) {
      // Nunca se conseguiu perguntar. Não cancelar às cegas.
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Não conseguimos confirmar o pagamento agora. Vê o estado no ecrã da corrida.'.trK(context.tvdeKind))));
      return true;
    }
    await cancelar();
    if (!mounted) return false;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Pagamento não concluído. A corrida não foi pedida.'.trK(context.tvdeKind))));
    return false;
  }

  /// [F3 · Fase B] Pedido "garantir a volta": o preço dinâmico cobre as DUAS
  /// pernas (ida+volta com desconto). A folha é a mesma do pedido normal, por
  /// isso tem **Dinheiro** além de cartão/MB Way. A volta é disparada depois.
  ///
  /// Em qualquer dos caminhos a ida TEM de acabar ligada ao vale
  /// (`tvde_rides.roundtrip_credit_id`): é essa ligação que faz o
  /// `tvde_finish_ride` tratá-la como prepaga. Uma ida do pacote sem vale
  /// cobraria a tarifa por cima dos €8 — o "€13" que não pode acontecer.
  Future<void> _solicitarRoundtrip() => _comTrava(_comprarIdaEVolta);

  /// «E a volta?» — logo depois de comprar o pacote NA HORA (24/09/2026).
  ///
  /// Até aqui, quem pedia o pacote na hora só tinha «chamo quando terminar». Uma cliente
  /// quis ir às 16h36 e voltar às 21h40 e não teve onde o dizer: a reserva não aceitava as
  /// 17h00 por causa da antecedência mínima, e acabou com a IDA marcada para as 21h40.
  /// Agora, comprado o pacote, abre-se a mesma folha do pacote marcado com a ida = agora.
  ///
  /// Se o cliente escolher hora, marca-se já. Se não escolher, fica tudo como estava — o
  /// vale continua a dar para chamar a volta quando ele quiser. E se o servidor recusar a
  /// hora, diz-se em palavras e o vale fica intacto: nunca se perde a volta por causa disto.
  Future<void> _perguntarVoltaDepoisDaCompra(String creditId) async {
    if (!mounted) return;
    final store = context.read<TvdeStore>();
    final messenger = ScaffoldMessenger.of(context);
    final agora = DateTime.now();

    final escolha = await showModalBottomSheet<TvdeEscolhaVolta>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.tema.superficie,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => TvdeVoltaSheet(ida: agora),
    );
    if (escolha?.hora == null || !mounted) return;

    final feito = await store.scheduleRoundtripReturn(creditId, escolha!.hora!);
    if (!mounted) return;
    if (feito == null) {
      messenger.showSnackBar(SnackBar(
          content: Text('Não deu para marcar a volta a essa hora. A tua volta está garantida à mesma — chama-a quando quiseres.'.tr)));
      return;
    }
    final h = escolha.hora!;
    messenger.showSnackBar(SnackBar(
        content: Text('Volta marcada para as {0}. Vamos procurar motorista a tempo.'.trArgsK(context.tvdeKind, [
      '${h.hour.toString().padLeft(2, '0')}:${h.minute.toString().padLeft(2, '0')}'
    ]))));
  }

  Future<void> _comprarIdaEVolta() async {
    final km = _effectiveKm;
    if (_pickup == null || _dest == null || km == null) return;

    final result = await showModalBottomSheet<_TvdePayResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.tema.superficie,
      // Protege o topo (notch). O FUNDO não vem daqui — `useSafeArea` aplica
      // `SafeArea(bottom: false)`; quem trata da barra do sistema é o
      // `padding.bottom` somado dentro de `_TvdePaymentSheet`.
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _TvdePaymentSheet(
        amountCents: _roundtripPriceCents,
        message: _roundtripSavingCents > 0
            ? 'Ida + volta com desconto. Poupas €{0} face a duas corridas separadas.'.trArgsK(context.tvdeKind, [(_roundtripSavingCents / 100).toStringAsFixed(2)])
            : 'Preço total da ida + volta — chamas a volta quando quiseres.',
        allowOnline: _cardEnabled,
        // 2026-08-13 — DESLIGADO de propósito, e só metade da razão mudou.
        //
        // O caminho em DINHEIRO já honra tokens: a
        // `tvde_create_roundtrip_credit_cash(uuid, integer)` foi aplicada e
        // abate o desconto ao `paid_cents`.
        //
        // O caminho ONLINE **não**: quem o serve é a Edge Fn
        // `tvde-plan-payment`, que está bloqueada para deploy (chama
        // `tvde_create_roundtrip_credit` com 6 argumentos e em produção tem 4).
        // A versão que está no ar ignora `tokens_used` — o cliente escolheria
        // tokens, veria um preço mais baixo na folha de pagamento, e seria
        // cobrado o valor cheio. Mostrar o toggle seria prometer um desconto
        // que não acontece.
        //
        // A folha é a mesma para dinheiro e online (o método só se escolhe lá
        // dentro), por isso não dá para ligar só a metade que funciona.
        // Passar a `true` assim que a `20260804000000_PROPOSTA_tvde_roundtrip_tokens.sql`
        // estiver aplicada e a `tvde-plan-payment` deployada.
        allowTokens: false,
        cashEnabled: _cashEnabled,
      ),
    );
    if (result == null || !mounted) return;

    if (result.method == 'cash') {
      await _solicitarRoundtripCash(km,
          note: result.note, tokensUsed: result.tokensUsed);
    } else {
      await _solicitarRoundtripOnline(km,
          isMbway: result.method == 'mbway',
          mbwayPhone: result.mbwayPhone,
          note: result.note,
          tokensUsed: result.tokensUsed);
    }
  }

  /// [Fase B] Pacote em **DINHEIRO** — zero Stripe. A ida nasce cash e despacha
  /// na hora (o motorista recolhe o valor em mão por conta da Bora); logo a
  /// seguir a RPC cria o vale e liga-lhe a ida.
  Future<void> _solicitarRoundtripCash(double km,
      {String? note, int tokensUsed = 0}) async {
    final store = context.read<TvdeStore>();
    final messenger = ScaffoldMessenger.of(context);

    TvdeRide? ida;
    Object? erroIda;
    try {
      ida = await store.requestRide(
        originLat: _pickup!.latitude,
        originLng: _pickup!.longitude,
        originLabel: _pickupLabel,
        destLat: _dest!.latitude,
        destLng: _dest!.longitude,
        destLabel: _destLabel,
        distanceKm: km,
        paymentMethod: 'cash',
      );
    } catch (e) {
      erroIda = e;
      debugPrint('_solicitarRoundtripCash requestRide error => $e');
    }
    if (!mounted) return;
    if (ida == null) {
      final soEletronico = erroIda != null &&
          erroIda.toString().contains('PAGAMENTO_ELETRONICO_OBRIGATORIO');
      messenger.showSnackBar(SnackBar(
          content: Text(soEletronico
              ? mensagemErroConformidade(erroIda)
              : 'Não foi possível pedir a corrida.'.trK(context.tvdeKind))));
      return;
    }

    // Ligar ao vale. Idempotente por ida, por isso o retry é seguro.
    Map<String, dynamic>? vale;
    for (var i = 0; i < 3 && vale == null; i++) {
      vale = await store.createRoundtripCreditCash(ida.id,
          tokensUsed: tokensUsed);
      if (!mounted) return;
      if (vale == null && i < 2) {
        await Future.delayed(const Duration(seconds: 2));
        if (!mounted) return;
      }
    }

    if (vale == null) {
      // A ida ficou por ligar: seria uma corrida cash normal a cobrar a tarifa
      // ao cliente por cima dos €8. Cancelar é a única saída honesta — nada foi
      // cobrado (é dinheiro), por isso não há refund nenhum a pedir.
      try {
        await store.cancelRide(ida.id,
            reason: 'roundtrip_credit_failed', skipRefund: true);
      } catch (_) {/* o cron limpa; o admin vê a ida sem vale */}
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
          content: Text('Não foi possível garantir a volta. A corrida não foi pedida — tenta outra vez.'.trK(context.tvdeKind))));
      return;
    }

    final trimmed = note?.trim() ?? '';
    if (trimmed.isNotEmpty) await store.setRideNote(ida.id, trimmed);
    if (!mounted) return;
    // Pacote comprado em dinheiro: perguntar já a hora da volta (24/09/2026).
    final idVale = vale['id']?.toString();
    if (idVale != null) await _perguntarVoltaDepoisDaCompra(idVale);
    if (!mounted) return;
    _openTracking();
  }

  /// [Fase B] Pacote em **CARTÃO / MB Way** — o contrato que já existia, intacto:
  /// PaymentIntent do valor dinâmico → cria a ida → `activate_roundtrip` liga-a.
  Future<void> _solicitarRoundtripOnline(double km,
      {required bool isMbway,
      String? mbwayPhone,
      String? note,
      int tokensUsed = 0}) async {
    final store = context.read<TvdeStore>();
    final messenger = ScaffoldMessenger.of(context);
    final priceEur = _roundtripPriceCents / 100;

    // Um id por COMPRA (não por toque). Vai como chave de idempotência até à
    // Stripe: se o pedido se perder na rede e o cliente tentar outra vez, volta
    // o MESMO PaymentIntent em vez de nascer uma segunda cobrança. Vive no
    // ecrã — ver `_idDaCompraRoundtrip`.
    final requestId = _idDaCompraRoundtripAtual();

    // 1) Corrida de IDA — nasce no SERVIDOR ANTES de se abrir o cartão.
    //
    //    [04/10/2026, cliente Priscila, Safari do iPhone] Era ao contrário:
    //    cobrava-se primeiro e a ida só nascia depois, nesta página. Na web o
    //    cartão sai da página (mesmo separador / 3-D Secure) e ela morre: a
    //    cliente pagou 9,60 EUR, a ida nunca foi criada, nenhum motorista foi
    //    chamado e ninguém soube. Agora a ida fica guardada e parqueada
    //    (cartão/MB Way sem `payment_status` não despacha — BUG 6, 13/08) e
    //    quem a liberta é o SERVIDOR: o `stripe-webhook` cria o vale, liga-lhe
    //    esta ida e o `tr_tvde_dispatch_on_paid` chama o motorista. Nada
    //    depende de esta página continuar aberta. Se o pagamento nunca chegar,
    //    o cron `tvde-sweep-abandoned-payments` cancela-a sem despachar.
    //
    //    O PI do pacote vive no VALE; esta corrida não tem `payment_intent_id`.
    TvdeRide? ida;
    Object? erroIda;
    try {
      ida = await store.requestRide(
        originLat: _pickup!.latitude,
        originLng: _pickup!.longitude,
        originLabel: _pickupLabel,
        destLat: _dest!.latitude,
        destLng: _dest!.longitude,
        destLabel: _destLabel,
        distanceKm: km,
        paymentMethod: isMbway ? 'mbway' : 'card',
      );
    } catch (e) {
      erroIda = e;
      debugPrint('[TVDE] ida-e-volta: a ida não nasceu (nada cobrado): $e');
    }
    if (ida == null) {
      if (!mounted) return;
      final s = '$erroIda';
      messenger.showSnackBar(SnackBar(
          content: Text(s.contains('no_tvde_access')
              ? 'Esta categoria ainda não está liberada para ti.'.tr
              : s.contains('ride_in_progress')
              ? 'Já tens uma corrida em curso.'.trK(context.tvdeKind)
              : s.contains('card_payments_not_enabled')
                  ? 'Pagamento por cartão ainda não está disponível.'.tr
                  : 'Não foi possível pedir a corrida. Não foste cobrado.'.trK(context.tvdeKind))));
      return;
    }
    final idaId = ida.id;

    // Larga a ida que ficou por pagar. Sem refund: não houve cobrança.
    Future<void> largarIda() async {
      await store.clearPendingRoundtrip();
      try {
        await store.cancelRide(idaId,
            reason: 'payment_failed', skipRefund: true);
      } catch (_) {/* o cron limpa (payment_abandoned) */}
      store.clearActiveRide();
    }

    // O cliente saiu do ecrã com a ida já criada e nada cobrado: larga-se já,
    // senão ficava estacionada a bloqueá-lo (`ride_in_progress`) até ao cron.
    if (!mounted) {
      await largarIda();
      return;
    }
    // Nota para o motorista (não-financeiro) — grava-se ANTES do pagamento: na
    // web a página morre no cartão e o que vem depois nunca corre.
    final trimmed = note?.trim() ?? '';
    if (trimmed.isNotEmpty) {
      await store.setRideNote(idaId, trimmed);
      if (!mounted) {
        await largarIda();
        return;
      }
    }

    // 2) PaymentIntent do preço dinâmico (server-side). MB Way confirma-se na
    //    app do banco; cartão confirma-se já a seguir.
    final created = isMbway
        ? await store.createRoundtripPaymentMbway(mbwayPhone!, km,
            tokensUsed: tokensUsed, requestId: requestId)
        : await store.createRoundtripPayment(km,
            tokensUsed: tokensUsed, requestId: requestId);
    final paymentIntentId = created?['paymentIntentId'] as String?;
    if (created == null ||
        paymentIntentId == null ||
        (!isMbway && created['clientSecret'] == null)) {
      await largarIda();
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
          content: Text(isMbway
              ? 'Não foi possível iniciar o MBWay. Confirma o número e tenta de novo.'.tr
              : 'Não foi possível iniciar o pagamento da volta.'.tr)));
      return;
    }
    // [30/08, ride 9f543c4b] Persistir JÁ o par (ida, PaymentIntent): se a app
    // morrer a partir daqui, a reabertura retoma a ativação sozinha.
    await store.savePendingRoundtrip(
        paymentIntentId: paymentIntentId, outboundRideId: idaId);
    if (!mounted) {
      // Ecrã fechado com o pagamento já iniciado (o MB Way pode estar no
      // telemóvel do cliente): não se cancela às cegas; o poll fecha.
      unawaited(store.resumePendingRoundtripActivation());
      return;
    }
    if (!isMbway) {
      try {
        // `referenciaId` = a ida: é o que deixa a retoma web
        // (`retoma_pagamento_web.dart`) saber que corrida mostrar ao voltar.
        await PaymentService().processPayment(
          created['clientSecret'] as String,
          vertical: 'tvde-roundtrip',
          referenciaId: idaId,
          paymentIntentId: paymentIntentId,
        );
      } catch (e) {
        // A folha fechou/falhou. Pode ter rebentado DEPOIS de o pagamento
        // passar — pergunta-se ao servidor antes de largar a ida.
        final estado =
            await store.activateRoundtripDetailed(idaId, paymentIntentId);
        if (!mounted) return;
        if (estado == 'failed') {
          await largarIda();
          if (!mounted) return;
          // Cartão pelo site desligado (StateError): diz-se a razão
          // verdadeira em vez de "cancelado".
          messenger.showSnackBar(SnackBar(
              content: Text(e is StateError
                  ? e.message
                  : 'Pagamento cancelado. A corrida não foi pedida e não foste cobrado.'
                      .trK(context.tvdeKind))));
          return;
        }
        if (estado != 'ok') {
          // 'pending'/'unknown': o dinheiro pode estar a caminho. Não se
          // cancela às cegas; o servidor (webhook) e o poll fecham o resto.
          unawaited(store.resumePendingRoundtripActivation());
          messenger.showSnackBar(SnackBar(
              content: Text(
                  'A confirmar o pagamento… Se foi aprovado, a corrida segue sozinha dentro de momentos.'
                      .trK(context.tvdeKind))));
          _openTracking();
          return;
        }
      }
    }
    // Esta compra está feita: o id sai de cena. Sem isto, um segundo pacote
    // igual (mesma rota, mesmo preço) na mesma sessão do ecrã reusava a chave
    // e a Stripe devolvia o PaymentIntent ANTIGO — a segunda compra não era
    // cobrada. A chave só protege repetições da MESMA compra.
    _idDaCompraRoundtrip = null;
    if (!mounted) return;

    // 3) Liga a ida ao vale. O `activate_roundtrip` só passa com o PaymentIntent
    //    em 'succeeded' — no MB Way é isso que o dialog espera (poll), no cartão
    //    já está confirmado.
    if (isMbway) {
      final ok = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => TvdeRideMbwayWaitingDialog.forRoundtrip(
          outboundRideId: idaId,
          paymentIntentId: paymentIntentId,
          amountEur: priceEur,
        ),
      );
      if (!mounted) return;
      if (ok != true) {
        // [30/08, corrida 5bac9a76] NUNCA cancelar sem confirmar no servidor
        // que o PaymentIntent NÃO passou — o diálogo pode ter morrido (app
        // fechada, timeout) com o dinheiro já cobrado ou a caminho.
        final estado =
            await store.activateRoundtripDetailed(idaId, paymentIntentId);
        if (!mounted) return;
        if (estado == 'ok') {
          // Afinal passou (o diálogo é que já cá não estava). Seguir normal.
          await store.clearPendingRoundtrip();
        } else if (estado == 'failed') {
          // Terminal na Stripe: aqui sim, cancela-se — nada foi cobrado.
          await store.clearPendingRoundtrip();
          try {
            await store.cancelRide(idaId,
                reason: 'payment_failed', skipRefund: true);
          } catch (_) {/* o cron limpa (payment_timeout) */}
          if (!mounted) return;
          messenger.showSnackBar(SnackBar(
              content: Text('Não recebemos a confirmação MBWay. A corrida não foi pedida e não foste cobrado.'.trK(context.tvdeKind))));
          return;
        } else {
          // 'pending'/'unknown': o dinheiro pode estar a caminho — manter a
          // corrida, dizer a verdade e deixar o poll de fundo fechar o resto.
          unawaited(store.resumePendingRoundtripActivation());
          messenger.showSnackBar(SnackBar(
              content: Text('A confirmar o pagamento… Se já confirmaste no MB Way, a corrida segue sozinha dentro de momentos.'.trK(context.tvdeKind))));
          _openTracking();
          return;
        }
      } else {
        await store.clearPendingRoundtrip();
      }
    } else {
      try {
        final ativado = await store.activateRoundtrip(idaId, paymentIntentId);
        if (ativado) {
          await store.clearPendingRoundtrip();
        } else {
          // Cartão cobrado mas ativação por fechar: o par pendente fica, e o
          // poll de fundo volta a tentar (o activate é idempotente).
          unawaited(store.resumePendingRoundtripActivation());
        }
      } catch (_) {
        // Cartão já cobrado mas o vale não ficou ligado: a ida fica parqueada
        // em "aguarda pagamento" (payment_status NULL nunca despacha) e o
        // cliente vê o estado real no tracking em vez de "à procura".
        if (!mounted) return;
        messenger.showSnackBar(SnackBar(
            content: Text('Pago, mas falhou ativar a ida e volta. Fala com o suporte — ninguém foi chamado.'.tr)));
        _openTracking();
        return;
      }
    }

    if (!mounted) return;
    // Pacote pago por cartão ou MB Way: a mesma pergunta da volta (24/09/2026). O id do vale
    // não vem do `activate_roundtrip`, por isso pergunta-se ao servidor qual é o vale ativo
    // deste cliente — que neste ponto é, por força, o que acabou de nascer.
    final vale = await store.activeRoundtripCredit();
    if (!mounted) return;
    final idVale = vale?['id']?.toString();
    if (idVale != null) await _perguntarVoltaDepoisDaCompra(idVale);
    if (!mounted) return;
    _openTracking();
  }

  /// [F3] Dispara a corrida de VOLTA usando o vale ativo (pede o destino).
  Future<void> _callReturn() => _comTrava(_chamarVolta);

  Future<void> _chamarVolta() async {
    final credit = _activeCredit;
    // Sem vale não há volta. A falta de GPS já NÃO trava — a folha deixa
    // escrever a origem à mão (antes o botão não fazia nada, em silêncio).
    if (credit == null) return;
    final store = context.read<TvdeStore>();

    // Relê a localização AGORA: a volta parte de onde o cliente está neste
    // momento, não de onde estava quando pediu a ida.
    var origin = _pickup;
    var originLabel = _pickupLabel;
    try {
      final now = await LocationService.getCurrentLocation();
      if (now != null) {
        origin = now;
        final addr = await LocationService.reverseGeocode(now, googleApiKey);
        if (addr != null && addr.isNotEmpty) originLabel = addr;
      }
    } catch (_) {/* fica o da ida; o cliente pode editar na folha */}
    if (!mounted) return;

    // [Bloco 4b, 30/08] Ecrã INTEIRO em vez de folha: com o teclado aberto a
    // folha abria cortada (só um campo branco e o botão). Em full-screen os
    // campos e o botão ficam sempre visíveis. Fechar continua a ser só pelo
    // "X" (a lição da Ronda 2 mantém-se — sem barrier-tap a enganar).
    final picked = await Navigator.push<_ReturnDest>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _ReturnSheet(
          initialOriginLabel: originLabel,
          initialOrigin: origin,
        ),
      ),
    );
    if (!mounted) return;
    if (picked == null) {
      // Desistiu de propósito (X): o vale não se perde — dizer-lho, para não
      // ficar com a ideia de que tem de pedir (e pagar) outra corrida.
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('A tua volta continua disponível — podes chamá-la quando quiseres.'.tr)));
      return;
    }

    final from = LatLng(picked.originLat, picked.originLng);
    final to = LatLng(picked.lat, picked.lng);
    // distância por rota real (fallback haversine) da origem escolhida ao destino.
    double km = const Distance().as(LengthUnit.Kilometer, from, to);
    try {
      final route = await _directions.fetchRoute(origin: from, destination: to);
      if (route != null && route.distanceKm > 0) km = route.distanceKm;
    } catch (_) {}
    if (!mounted) return;
    try {
      await store.requestReturnRide(
        creditId: credit['id'] as String,
        originLat: picked.originLat,
        originLng: picked.originLng,
        originLabel: picked.originLabel,
        destLat: picked.lat,
        destLng: picked.lng,
        destLabel: picked.label,
        distanceKm: double.parse(km.toStringAsFixed(2)),
      );
      if (!mounted) return;
      _openTracking();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Não foi possível chamar a volta.'.tr)));
    }
  }

  /// [Bloco 4, 30/08] Chamar a volta a partir do FLUXO NORMAL: com vale ativo,
  /// os campos que a pessoa preencheu servem a volta tal e qual — o botão
  /// principal usa o vale (`tvde_request_return_ride`) em vez de vender outra
  /// corrida. Impossível pagar duas vezes sem querer.
  Future<void> _callReturnFromForm() => _comTrava(_chamarVoltaPeloFormulario);

  Future<void> _chamarVoltaPeloFormulario() async {
    final credit = _activeCredit;
    final km = _effectiveKm;
    if (credit == null || _pickup == null || _dest == null || km == null) {
      return;
    }
    final store = context.read<TvdeStore>();
    try {
      await store.requestReturnRide(
        creditId: credit['id'] as String,
        originLat: _pickup!.latitude,
        originLng: _pickup!.longitude,
        originLabel: _pickupLabel,
        destLat: _dest!.latitude,
        destLng: _dest!.longitude,
        destLabel: _destLabel,
        distanceKm: double.parse(km.toStringAsFixed(2)),
      );
      if (!mounted) return;
      _openTracking();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Não foi possível chamar a volta.'.tr)));
    }
  }

  void _openTracking() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const TvdeRideTrackingScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Mantém a subscrição ao store (rebuild quando ele muda) sem ler nada dele:
    // o `busy` global era a única coisa que este build lia, e saiu de propósito.
    context.watch<TvdeStore>();
    // `_acionando` (local) em vez de `store.busy` (global): o botão trava-se
    // pelo SEU pedido. A trava local cobre uma janela MAIOR do que a antiga —
    // do toque até o fluxo acabar, e não só enquanto a chamada ao store corre.
    // [14/10] O botão nunca fica cinzento e mudo: com algo em falta mostra o
    // QUÊ ("Escolhe o destino") e, tocado, leva ao campo (Bloco D).
    final oQueFalta = _oQueFalta;
    final canRequest = oQueFalta == null && !_acionando;

    return Scaffold(
      appBar: BoraScreenAppBar(
        title: 'Bora Motorista'.trK(context.tvdeKind),
        actions: [
          IconButton(
            icon: const Icon(Icons.card_membership),
            tooltip: 'Planos'.tr,
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const TvdePlansScreen())),
          ),
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: 'Histórico'.tr,
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const TvdeRidesHistoryScreen())),
          ),
          // Conformidade TVDE (Lei 45/2018, art. 19.º n.º 3): queixas sempre
          // à vista na página principal do TVDE.
          IconButton(
            key: const Key('tvde_abrir_queixas'),
            icon: const Icon(Icons.feedback_outlined),
            tooltip: 'Queixas',
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const TvdeQueixasScreen())),
          ),
        ],
      ),
      body: SingleChildScrollView(
        // Parte 9 — respiro no fundo (safe-area + extra) para o card "Planos Bora
        // Motorista" (último item) não ficar cortado no fundo do ecrã.
        padding: EdgeInsets.fromLTRB(
          Spacing.lg,
          Spacing.lg,
          Spacing.lg,
          Spacing.lg + Spacing.xl + MediaQuery.of(context).padding.bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Pacote pago sem ida: dizer a verdade, nunca "Chamar a volta".
            if (_valeSemIda != null) ...[
              _ValeSemIdaCard(
                onJaFizAIda: () => setState(() {
                  _activeCredit = _valeSemIda;
                  _valeSemIda = null;
                }),
              ),
              const SizedBox(height: Spacing.md),
            ],
            // [F3] vale-volta ativo → "Chamar a minha volta".
            if (_activeCredit != null) ...[
              _ReturnCreditCard(
                credit: _activeCredit!,
                busy: _acionando,
                onCall: _callReturn,
              ),
              const SizedBox(height: Spacing.md),
            ],
            // C1 — mapa na tela inicial com o pin da recolha (arrastável).
            _PickupMap(
              pickup: _pickup,
              dest: _dest,
              onMapCreated: (c) => _mapCtrl = c,
              onPickupDragEnd: _onPickupDragEnd,
              onRecenter: () {
                if (_pickup != null) _moveCamera(_pickup!);
              },
            ),
            const SizedBox(height: Spacing.md),
            // C2 — recolha editável (autocomplete + botão "usar localização").
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: AddressAutocompleteField(
                    key: _pickupFieldKey,
                    controller: _pickupController,
                    labelText: 'Ponto de recolha'.tr,
                    prefixIcon:
                        Icon(Icons.my_location, color: context.tema.marcaTexto),
                    onSelected: _onPickupSelected,
                    onChanged: _onPickupEditado,
                    helperText: ajudaDaRecolha(
                        gpsFalhou: _gpsFalhou, temRecolha: _pickup != null),
                  ),
                ),
                const SizedBox(width: Spacing.sm),
                _locating
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox(
                            width: 18,
                            height: 18,
                            child:
                                CircularProgressIndicator(strokeWidth: 2)),
                      )
                    : IconButton.filledTonal(
                        tooltip: 'Usar a minha localização'.tr,
                        icon: const Icon(Icons.gps_fixed),
                        onPressed: _detectPickup,
                      ),
              ],
            ),
            // [14/10, Bloco C] Casa e destinos recentes com um toque.
            if (_atalhos.isNotEmpty) ...[
              const SizedBox(height: Spacing.xs),
              AtalhosMorada(
                atalhos: _atalhos,
                prefixoChave: 'tvde_atalho_recolha',
                onEscolher: _aplicarRecolha,
              ),
            ],
            const SizedBox(height: Spacing.md),
            AddressAutocompleteField(
              key: _destFieldKey,
              controller: _destController,
              labelText: 'Para onde vais?'.tr,
              prefixIcon: const Icon(Icons.flag_outlined),
              onSelected: (address, coords) {
                if (coords == null) {
                  _avisoMoradaSemCoordenadas();
                  return;
                }
                setState(() {
                  _dest = coords;
                  _destLabel = address;
                });
                _moveCamera(coords);
                _recalcEstimate();
              },
              onChanged: (_) {
                if (_dest != null) {
                  setState(() {
                    _dest = null;
                    _limparEstimativa();
                  });
                }
              },
            ),
            if (_atalhos.isNotEmpty) ...[
              const SizedBox(height: Spacing.xs),
              AtalhosMorada(
                atalhos: _atalhos,
                prefixoChave: 'tvde_atalho_destino',
                onEscolher: _aplicarDestino,
              ),
            ],
            const SizedBox(height: Spacing.lg),
            _EstimateCard(
              payableCents: _payableCents,
              km: _effectiveKm,
              etaMinutes: _etaMinutes,
              loading: _estimating,
              // [Bloco 4, 30/08] Vale ativo → esta corrida é a VOLTA já paga.
              // Mostrar "€5,00 estimado" aqui fez uma cliente real quase
              // comprar o pacote segunda vez pelo fluxo normal.
              isFree: _payCase == _PayCase.freeCovered || _activeCredit != null,
              freeLabel: _activeCredit != null ? 'Volta garantida' : 'Plano',
              message: _activeCredit != null
                  ? 'Grátis — volta incluída no pacote'.tr
                  : _payMessage,
            ),
            // Conformidade TVDE (art. 15.º): como se calcula o preço, antes de
            // pedir. Só na tarifa normal — com plano/vale o valor a pagar é
            // outro e a tabela confundiria. Falha de rede → não aparece.
            if (_discriminado != null &&
                _effectiveKm != null &&
                _payCase == _PayCase.normal &&
                _activeCredit == null &&
                !_roundtrip) ...[
              const SizedBox(height: Spacing.sm),
              TvdePrecoDiscriminado(dados: _discriminado!),
            ],
            // Motorista que fala português / mobilidade reduzida — só com o
            // interruptor `tvde_client_options_enabled` ligado.
            // [21/10 · A1 r1] Numa encomenda não há passageiro: as opções de
            // acessibilidade/língua não aparecem (o servidor também não as copia).
            if (_conf.opcoesCliente && _activeCredit == null && !widget.rideKind.isEncomenda) ...[
              const SizedBox(height: Spacing.md),
              const TvdeOpcoesAcessibilidade(),
            ],
            const SizedBox(height: Spacing.md),
            // [F3] "Garantir a volta" — pacote ida+volta pago adiantado.
            // Escondido com vale ativo: comprar o pacote outra vez com uma
            // volta já paga só pode ser engano.
            if (_activeCredit == null) ...[
              _RoundtripToggle(
                value: _roundtrip,
                priceCents: _roundtripPriceCents,
                savingCents: _roundtripSavingCents,
                onChanged: (v) => setState(() => _roundtrip = v),
              ),
              // Parte 9 — prazo do vale bem claro (validade = 12h, aplicada em prod).
              if (_roundtrip)
                Padding(
                  padding: const EdgeInsets.only(top: Spacing.xs),
                  child: Text(
                    'Válida por 12 horas após a compra — depois disso perdes a volta.'.tr,
                    style: TextStyle(fontSize: 12, color: context.tema.textoSuave),
                  ),
                ),
            ],
            const SizedBox(height: Spacing.xl),
            BoraAccentButton(
              key: const Key('tvde_pedir_botao'),
              label: oQueFalta ??
                  (_activeCredit != null
                      ? 'Chamar a volta'.tr
                      : _roundtrip
                          ? _roundtripPriceCents > 0
                              ? 'Garantir ida e volta · €{0}'.trArgs([(_roundtripPriceCents / 100).toStringAsFixed(2)])
                              : 'Garantir ida e volta'
                          : 'Solicitar corrida'.trK(context.tvdeKind)),
              icon: oQueFalta != null
                  ? Icons.edit_location_alt_outlined
                  : _activeCredit != null
                      ? Icons.sync_alt
                      : _roundtrip
                          ? Icons.sync_alt
                          : Icons.local_taxi,
              loading: _acionando,
              onPressed: _acionando
                  ? null
                  : oQueFalta != null
                      ? _onPedirIncompleto
                      : (_activeCredit != null
                          ? _callReturnFromForm
                          : _roundtrip
                              ? _solicitarRoundtrip
                              : _onRequestPressed),
            ),
            // [Reserva agendada 2026-08-19] "Marcar para depois", ao lado do
            // pedir agora. Botão SECUNDÁRIO de propósito: o laranja do ecrã já
            // é do CTA principal (regra "1 laranja por ecrã").
            // [Ida-e-volta marcada · 23/09] No pacote também aparece — marca a
            // IDA e escolhe a VOLTA ("chamo quando terminar" ou hora marcada).
            if (_reservasLigadas &&
                (!_roundtrip || _rtReservaLigada) &&
                _activeCredit == null) ...[
              const SizedBox(height: Spacing.md),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('tvde_marcar_para_depois'),
                  // [04/10] desligado enquanto a acção da trava corre.
                  onPressed: canRequest && !_acionando
                      ? (_roundtrip
                          ? _onScheduleRoundtripPressed
                          : _onSchedulePressed)
                      : null,
                  icon: const Icon(Icons.schedule),
                  label: Text('Marcar para depois'.tr),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.tema.marcaTexto,
                    side: BorderSide(color: context.tema.marcaTexto),
                    padding:
                        const EdgeInsets.symmetric(vertical: Spacing.lg),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: Spacing.md),
            Text(
              _activeCredit != null
                  ? 'A volta já está paga no pacote — não pagas nada agora.'.tr
                  : _payCase == _PayCase.freeCovered
                      ? 'Incluída no teu plano — não pagas nada ao motorista.'.trK(context.tvdeKind)
                      : 'Escolhes como pagar depois de solicitares.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.tema.textoSuave, fontSize: 12),
            ),
            if (_reservasLigadas) ...[
              const SizedBox(height: Spacing.sm),
              Center(
                child: TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const TvdeMyReservationsScreen()),
                  ),
                  icon: const Icon(Icons.event_note, size: 18),
                  label: Text('As minhas reservas'.tr),
                ),
              ),
            ],
            const SizedBox(height: Spacing.lg),
            // C3 — planos visíveis na tela principal (card discreto, clicável).
            _PlansTeaser(
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const TvdePlansScreen())),
            ),
            // Conformidade TVDE: queixas e identificação do operador da
            // plataforma, em linha discreta no fim da página.
            const SizedBox(height: Spacing.sm),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const TvdeQueixasScreen())),
                  icon: const Icon(Icons.feedback_outlined, size: 18),
                  label: const Text('Queixas e reclamações'),
                ),
                TextButton.icon(
                  key: const Key('tvde_abrir_operador'),
                  onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) =>
                              const TvdeOperadorPlataformaScreen())),
                  icon: const Icon(Icons.info_outline, size: 18),
                  label: const Text('Sobre o operador da plataforma'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// C1/C2 — mapa da tela inicial com o pin da recolha (arrastável). Reusa o
/// stack de mapa do delivery (google_maps_flutter). Destino aparece como pin
/// laranja quando escolhido.
class _PickupMap extends StatelessWidget {
  const _PickupMap({
    required this.pickup,
    required this.dest,
    required this.onMapCreated,
    required this.onPickupDragEnd,
    required this.onRecenter,
  });

  final LatLng? pickup;
  final LatLng? dest;
  final void Function(gmaps.GoogleMapController) onMapCreated;
  final void Function(gmaps.LatLng) onPickupDragEnd;
  final VoidCallback onRecenter;

  static const _guarda = LatLng(40.5373, -7.2657);

  @override
  Widget build(BuildContext context) {
    final center = pickup ?? _guarda;
    final markers = <gmaps.Marker>{
      gmaps.Marker(
        markerId: const gmaps.MarkerId('pickup'),
        position: center.toGMaps(),
        draggable: true,
        onDragEnd: onPickupDragEnd,
        icon: gmaps.BitmapDescriptor.defaultMarkerWithHue(
            gmaps.BitmapDescriptor.hueGreen),
        infoWindow: gmaps.InfoWindow(title: 'Arrasta para ajustar a recolha'.tr),
      ),
      if (dest != null)
        gmaps.Marker(
          markerId: const gmaps.MarkerId('dest'),
          position: dest!.toGMaps(),
          icon: gmaps.BitmapDescriptor.defaultMarkerWithHue(
              gmaps.BitmapDescriptor.hueOrange),
          infoWindow: gmaps.InfoWindow(title: 'Destino'.tr),
        ),
    };

    return ClipRRect(
      borderRadius: BorderRadius.circular(context.tema.raioLg),
      child: SizedBox(
        height: 220,
        child: Stack(
          children: [
            gmaps.GoogleMap(
              initialCameraPosition:
                  gmaps.CameraPosition(target: center.toGMaps(), zoom: 15),
              markers: markers,
              myLocationEnabled: true,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              compassEnabled: false,
              mapToolbarEnabled: false,
              onMapCreated: onMapCreated,
            ),
            Positioned(
              right: Spacing.sm,
              bottom: Spacing.sm,
              child: FloatingActionButton.small(
                heroTag: 'tvde_pickup_recenter',
                backgroundColor: context.tema.superficie,
                foregroundColor: context.tema.marcaTexto,
                onPressed: onRecenter,
                child: const Icon(Icons.my_location),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// C3 — card discreto dos planos na tela principal (clicável).
class _PlansTeaser extends StatelessWidget {
  const _PlansTeaser({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(context.tema.raioMd + 2),
      child: Container(
        padding: const EdgeInsets.all(Spacing.md),
        decoration: BoxDecoration(
          color: context.tema.superficie,
          borderRadius: BorderRadius.circular(context.tema.raioMd + 2),
          border: Border.all(color: context.tema.divisor),
        ),
        child: Row(
          children: [
            Icon(Icons.card_membership, color: context.tema.marcaTexto),
            const SizedBox(width: Spacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Planos Bora Motorista'.trK(context.tvdeKind),
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: context.tema.texto)),
                  const SizedBox(height: 2),
                  Text('Corridas incluídas por dia a partir de €3. Vê e adere.'.trK(context.tvdeKind),
                      style: TextStyle(
                          fontSize: 12, color: context.tema.textoSuave)),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: context.tema.textoSuave),
          ],
        ),
      ),
    );
  }
}

class _EstimateCard extends StatelessWidget {
  _EstimateCard({
    required this.payableCents,
    required this.km,
    required this.etaMinutes,
    required this.loading,
    required this.isFree,
    this.freeLabel = 'Plano',
    this.message,
  });
  final int payableCents;
  final double? km;
  final int? etaMinutes; // tempo estimado (rota real) — padrão Uber/Bolt
  final bool loading;
  final bool isFree; // coberta ≤ base_km → cliente paga €0
  final String freeLabel; // título do grátis: 'Plano' ou 'Volta garantida'
  final String? message; // linha do porquê (plano/excesso/extra)

  @override
  Widget build(BuildContext context) {
    final hasKm = km != null;
    return Container(
      padding: const EdgeInsets.all(Spacing.lg),
      decoration: BoxDecoration(
        gradient: AppColors.headerGradient,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
      ),
      child: Row(
        children: [
          Icon(Icons.receipt_long, color: context.tema.sobreMarca),
          const SizedBox(width: Spacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(isFree ? freeLabel : 'Valor estimado'.tr,
                    style: const TextStyle(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 2),
                if (loading)
                  SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: context.tema.sobreMarca))
                else
                  Text(
                    !hasKm
                        ? 'Escolhe o destino'.tr
                        : '${isFree ? 'Grátis' : eurCents(payableCents)}'
                            '  ·  ${km!.toStringAsFixed(1)} km'
                            '${etaMinutes != null ? '  ·  ~$etaMinutes min' : ''}',
                    style: TextStyle(
                        color: context.tema.sobreMarca,
                        fontSize: 20,
                        fontWeight: FontWeight.w700),
                  ),
                if (message != null && hasKm) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(isFree ? Icons.check_circle : Icons.info_outline,
                          color: context.tema.sobreMarca, size: 14),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(message!,
                            style: TextStyle(
                                color: context.tema.sobreMarca,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Frente 3 — folha de pagamento (aparece SÓ depois de "Solicitar corrida",
/// como no checkout do delivery): mostra o valor final + os métodos e confirma.
/// Dinheiro sempre; Cartão/MB Way só se [allowOnline] (switch on + tarifa normal).
/// Resultado da folha de pagamento TVDE: método escolhido + nota opcional +
/// tokens usados + número MB Way (só preenchido quando o método é 'mbway').
/// Saídas de um pagamento que não se concluiu. Nada foi cobrado em nenhuma.
enum _SaidaDoPagamento {
  /// Reabrir o MESMO PaymentIntent — não nasce cobrança nova.
  pagarDeNovo,

  /// Largar esta corrida e voltar à folha de pagamento (MB Way, dinheiro…).
  outroMetodo,

  /// Largar e ficar por aqui.
  cancelar,
}

class _TvdePayResult {
  const _TvdePayResult(this.method, this.note, this.tokensUsed,
      {this.mbwayPhone});
  final String method;
  final String? note;
  final int tokensUsed;
  final String? mbwayPhone;
}

class _TvdePaymentSheet extends StatefulWidget {
  const _TvdePaymentSheet({
    required this.amountCents,
    required this.message,
    required this.allowOnline,
    this.allowTokens = true,
    this.scheduled = false,
    this.cashEnabled = true,
  });
  final int amountCents;
  final String? message;
  final bool allowOnline;

  /// Conformidade TVDE (Lei 59/2026, art. 15.º n.º 7): `false` com o
  /// interruptor `tvde_electronic_payment_only` ligado — sem Dinheiro e com
  /// o cartão como método por defeito. Por defeito `true` (igual a hoje).
  final bool cashEnabled;

  /// DL 24/2014 (ronda-fecho 2026-09-22): corrida marcada para uma data certa
  /// (art. 17.º) ou corrida imediata — muda só a frase legal acima do botão.
  final bool scheduled;

  /// [Fase B] Desconto em Bora Tokens. **false no pacote ida-e-volta**: o preço
  /// é server-side (RPC `tvde_quote_roundtrip`) e as RPCs do vale não recebem
  /// tokens — deixar o toggle aparecer prometeria um desconto que não acontece.
  final bool allowTokens;

  @override
  State<_TvdePaymentSheet> createState() => _TvdePaymentSheetState();
}

class _TvdePaymentSheetState extends State<_TvdePaymentSheet> {
  String _method = 'cash';
  final TextEditingController _noteController = TextEditingController();

  // MB Way — número do cliente. Sem isto a Edge Function recebe `phone` vazio e
  // a Stripe recusa. Pré-preenchido do perfil, tal como no picker das Reservas.
  final TextEditingController _phoneController = TextEditingController();
  String? _phoneError;

  // ── Token discount state ───────────────────────────────────────────────────
  int _availableTokens = 0;
  bool _tokensLoaded = false;
  int _tokenMaxPct = 50;
  // 14/10/2026 (regra do Danilo): só METADE do saldo de tokens por corrida
  // (platform_settings.token_balance_max_use_pct; o servidor corta igual).
  int _tokenBalanceMaxPct = 50;

  /// Adendo2.3 (2026-08-16): SLIDER — o cliente escolhe QUANTOS tokens usar;
  /// o teto é o fim físico do trilho. Conversão lida das settings.
  int _tokensSelected = 0;
  double _tokenValueEur = 0.005; // fallback = BR (token_value_cents_x100=50)

  @override
  void initState() {
    super.initState();
    // Só pagamento eletrónico: o método por defeito deixa de ser dinheiro.
    if (!widget.cashEnabled) _method = widget.allowOnline ? 'card' : '';
    if (widget.allowTokens) _loadTokens();
    final profilePhone = context.read<AuthStore>().currentClient?.phone;
    if (profilePhone != null && profilePhone.isNotEmpty) {
      final digits = profilePhone.replaceAll(RegExp(r'\D'), '');
      _phoneController.text =
          digits.startsWith('351') ? digits.substring(3) : digits;
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  /// Carrega saldo de tokens e configuração de percentagem máxima.
  Future<void> _loadTokens() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) {
      setState(() => _tokensLoaded = true);
      return;
    }
    try {
      final response = await Supabase.instance.client.rpc(
        'get_user_tokens',
        params: {'p_user_id': userId},
      );
      int pct = _tokenMaxPct;
      try {
        final pctRes = await Supabase.instance.client.rpc(
          'get_setting',
          params: {'p_key': 'token_payment_max_pct'},
        );
        if (pctRes is num) {
          pct = pctRes.toInt();
        } else if (pctRes is String) {
          pct = int.tryParse(pctRes) ?? pct;
        }
      } catch (e) {
        debugPrint('[TvdePaymentSheet] token_payment_max_pct fallback: $e');
      }
      int balPct = _tokenBalanceMaxPct;
      try {
        final balRes = await Supabase.instance.client.rpc(
          'get_setting',
          params: {'p_key': 'token_balance_max_use_pct'},
        );
        if (balRes is num) {
          balPct = balRes.toInt();
        } else if (balRes is String) {
          balPct = int.tryParse(balRes.replaceAll('"', '')) ?? balPct;
        }
      } catch (e) {
        debugPrint('[TvdePaymentSheet] token_balance_max_use_pct fallback: $e');
      }
      // Adendo2.3: valor do token vem das settings, nunca cravado.
      double tokenValue = _tokenValueEur;
      try {
        final valRes = await Supabase.instance.client.rpc(
          'get_setting',
          params: {'p_key': 'token_value_cents_x100'},
        );
        final raw = valRes is num
            ? valRes.toDouble()
            : double.tryParse('${valRes ?? ''}'.replaceAll('"', ''));
        if (raw != null && raw > 0) tokenValue = raw / 100.0 / 100.0;
      } catch (e) {
        debugPrint('[TvdePaymentSheet] token_value fallback: $e');
      }
      if (mounted) {
        setState(() {
          _availableTokens = (response as num?)?.toInt() ?? 0;
          _tokenMaxPct = pct;
          _tokenBalanceMaxPct = balPct;
          _tokenValueEur = tokenValue;
          _tokensLoaded = true;
        });
      }
    } catch (e) {
      debugPrint('[TvdePaymentSheet] _loadTokens error: $e');
      if (mounted) setState(() => _tokensLoaded = true);
    }
  }

  /// Calcula o TETO de tokens usáveis (limitado a _tokenMaxPct% do total).
  /// Adendo2.3: valor do token vem das settings (_tokenValueEur), não cravado.
  int _calculateTokensToUse() {
    final double maxDiscountEur =
        (widget.amountCents / 100) * (_tokenMaxPct / 100.0);
    final int tokensToUse = (maxDiscountEur / _tokenValueEur).toInt();
    final int metadeDoSaldo =
        (_availableTokens * _tokenBalanceMaxPct / 100).floor();
    final int teto = tokensToUse < metadeDoSaldo ? tokensToUse : metadeDoSaldo;
    return teto.clamp(0, _availableTokens);
  }

  /// Adendo2.3 (2026-08-16): SLIDER de tokens (estilo delivery) — o cliente
  /// escolhe QUANTO usar; o teto (_tokenMaxPct%) é o fim físico do trilho,
  /// com marca escura intransponível no limite.
  Widget _buildTokenToggle() {
    final tokensMax = _calculateTokensToUse();
    final tokensChosen = _tokensSelected.clamp(0, tokensMax);
    final tokenDiscount = (tokensChosen * _tokenValueEur * 100).floor() / 100;

    return Container(
      decoration: BoxDecoration(
        color: context.tema.ouroFundo,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.tema.ouroTraco),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.monetization_on,
                    color: context.tema.ouro, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Bora Tokens'.tr,
                    style:
                        const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                ),
                Text(
                  tokensChosen > 0
                      ? '{0} tokens · -€{1}'.trArgs([tokensChosen, tokenDiscount.toStringAsFixed(2)])
                      : 'não usar',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.amber.shade900),
                ),
              ],
            ),
            Text(
              'Tens €{0} em tokens — podes usar até €{1} nesta corrida (no máximo metade dos teus tokens).'.trArgsK(context.tvdeKind, [(_availableTokens * _tokenValueEur).toStringAsFixed(2), ((tokensMax * _tokenValueEur * 100).floor() / 100).toStringAsFixed(2)]),
              style: TextStyle(fontSize: 12, color: Colors.amber.shade800),
            ),
            Row(
              children: [
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: context.tema.ouroTexto,
                      thumbColor: Colors.amber.shade800,
                      inactiveTrackColor: Colors.amber.shade100,
                    ),
                    child: Slider(
                      value: tokensChosen.toDouble(),
                      max: tokensMax.toDouble(),
                      divisions: tokensMax > 0 ? 20 : null,
                      onChanged: tokensMax > 0
                          ? (v) => setState(() => _tokensSelected = v.round())
                          : null,
                    ),
                  ),
                ),
                Container(
                  width: 4,
                  height: 22,
                  decoration: BoxDecoration(
                    color: Colors.brown.shade800,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final inset = media.viewInsets.bottom; // teclado
    final safeBottom = media.padding.bottom; // barra de navegação do sistema
    final eur = eurCents(widget.amountCents); // app-15-11: "7,50 €"
    // Rolável: com MB Way escolhido aparece o campo do número e o teclado, e
    // sem scroll o conteúdo estoura em ecrãs baixos (o botão fica inalcançável).
    //
    // [Ronda 2] Porque é que o `useSafeArea: true` da folha NÃO chegava: no
    // Flutter esse flag aplica `SafeArea(bottom: false)` — protege o topo e
    // **exclui o fundo de propósito**. E `viewInsets.bottom` é o TECLADO, que
    // vale 0 com o teclado fechado; a barra de navegação do sistema é outra
    // coisa (`padding.bottom`) e ninguém a compensava — o botão de confirmar
    // ficava por baixo dela. Somam-se as duas: o `padding.bottom` já vem a 0
    // quando o teclado tapa a barra, por isso nunca há espaço a dobrar.
    return SingleChildScrollView(
      padding: EdgeInsets.only(
          left: Spacing.lg,
          right: Spacing.lg,
          top: Spacing.lg,
          bottom: Spacing.lg + inset + safeBottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.payments_outlined, color: context.tema.marcaTexto),
              const SizedBox(width: Spacing.sm),
              Expanded(
                child: Text('Pagamento'.tr,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: context.tema.texto)),
              ),
              IconButton(
                  tooltip: 'Fechar'.tr,
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close)),
            ],
          ),
          const SizedBox(height: Spacing.xs),
          Text('Total: {0}'.trArgs([eur]),
              style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: context.tema.texto)),
          if (widget.message != null) ...[
            const SizedBox(height: 4),
            Text(widget.message!,
                style: TextStyle(
                    fontSize: 13, color: context.tema.textoSecundario)),
          ],
          const SizedBox(height: Spacing.md),
          TvdePaymentSelector(
            current: _method,
            cardEnabled: widget.allowOnline,
            onChanged: (m) => setState(() {
              _method = m;
              _phoneError = null;
            }),
            phoneController: _phoneController,
            phoneError: _phoneError,
            cashEnabled: widget.cashEnabled,
          ),
          const SizedBox(height: Spacing.md),
          // Nota opcional para o MOTORISTA — mesmo widget/limite do delivery.
          CustomerNoteField(
            controller: _noteController,
            title: 'Nota para o motorista (opcional)'.trK(context.tvdeKind),
            hint: 'Ex.: espero à porta, levo mala grande, cadeira de bebé'.tr,
          ),

          // ── Token discount toggle ──────────────────────────
          if (widget.allowTokens && _tokensLoaded && _availableTokens > 0) ...[
            const SizedBox(height: Spacing.md),
            _buildTokenToggle(),
          ],

          const SizedBox(height: Spacing.lg),
          // DL 24/2014 (ronda-fecho 2026-09-22): valor e método numa linha,
          // aviso de livre resolução por baixo, e o botão diz "obrigação de
          // pagar" (art. 5.º, n.º 2). Corrida marcada = art. 17.º.
          Text(
            _method == 'cash'
                ? 'Pagar {0} em dinheiro'.trArgs([eur])
                : 'Pagar $eur',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: context.tema.texto,
            ),
          ),
          const SizedBox(height: Spacing.sm),
          CheckoutLegalNotice(
            kind: widget.scheduled
                ? CheckoutLegalKind.marcacao
                : CheckoutLegalKind.entrega,
          ),
          const SizedBox(height: Spacing.sm),
          BoraAccentButton(
            label: 'Encomenda com obrigação de pagar'.tr,
            icon: Icons.check,
            // Só pagamento eletrónico sem cartão/MB Way ligados: não há
            // método válido — o botão fica desligado (o "X" continua vivo).
            onPressed: _method.isEmpty
                ? null
                : () {
              // MB Way exige o número (9 dígitos PT) — mesma validação do
              // picker das Reservas. Sem ele a Stripe recusa o PaymentIntent.
              String? phone;
              if (_method == 'mbway') {
                final digits =
                    _phoneController.text.replaceAll(RegExp(r'\D'), '');
                if (digits.length != 9) {
                  setState(() =>
                      _phoneError = 'Número MBWay inválido (9 dígitos).'.tr);
                  return;
                }
                phone = digits;
              }
              final tokensToUse =
                  _tokensSelected.clamp(0, _calculateTokensToUse());
              Navigator.pop(
                context,
                _TvdePayResult(_method, _noteController.text, tokensToUse,
                    mbwayPhone: phone),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// [F3] Toggle "Garantir a volta" — pacote ida+volta com desconto dinâmico.
class _RoundtripToggle extends StatelessWidget {
  const _RoundtripToggle(
      {required this.value,
      required this.priceCents,
      required this.savingCents,
      required this.onChanged});
  final bool value;
  final int priceCents;
  final int savingCents;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final hasPrice = priceCents > 0;
    return Container(
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioMd + 2),
        border: Border.all(
            color: value ? context.tema.marca : context.tema.divisor),
      ),
      child: SwitchListTile(
        value: value,
        onChanged: hasPrice ? onChanged : null,
        activeColor: context.tema.marca,
        contentPadding: const EdgeInsets.symmetric(horizontal: Spacing.md),
        title: Row(
          children: [
            Icon(Icons.sync_alt, size: 18, color: context.tema.marcaTexto),
            const SizedBox(width: Spacing.sm),
            Text('Garantir a volta'.tr,
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: context.tema.texto)),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: hasPrice
              ? Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text:
                          'Ida + volta por €{0}'.trArgs([(priceCents / 100).toStringAsFixed(2)]),
                    ),
                    if (savingCents > 0)
                      TextSpan(
                        text:
                            ' · poupas €{0}'.trArgs([(savingCents / 100).toStringAsFixed(2)]),
                        style: TextStyle(
                            color: context.tema.marcaTexto,
                            fontWeight: FontWeight.w600),
                      ),
                  ]),
                  style: TextStyle(
                      fontSize: 12, color: context.tema.textoSuave),
                )
              : Text(
                  'Escolhe o destino para ver o preço do pacote.'.tr,
                  style: TextStyle(fontSize: 12, color: context.tema.textoSuave),
                ),
        ),
      ),
    );
  }
}

/// [F3] Card do vale-volta ativo (topo do ecrã) com "Chamar a volta".
class _ReturnCreditCard extends StatelessWidget {
  const _ReturnCreditCard(
      {required this.credit, required this.busy, required this.onCall});
  final Map<String, dynamic> credit;
  final bool busy;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    final expStr = credit['expires_at']?.toString();
    final exp = expStr == null ? null : DateTime.tryParse(expStr);
    String prazo = '';
    if (exp != null) {
      final left = exp.difference(DateTime.now());
      if (!left.isNegative) {
        final h = left.inHours;
        final m = left.inMinutes % 60;
        prazo = h > 0
            ? 'Válido mais {0}h{1}'.trArgs([h, m.toString().padLeft(2, '0')])
            : 'Válido mais ${left.inMinutes} min';
      }
    }
    return Container(
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        gradient: AppColors.headerGradient,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
      ),
      child: Row(
        children: [
          Icon(Icons.sync_alt, color: context.tema.sobreMarca),
          const SizedBox(width: Spacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tens uma volta garantida'.tr,
                    style: TextStyle(
                        color: context.tema.sobreMarca, fontWeight: FontWeight.w700)),
                if (prazo.isNotEmpty)
                  Text(prazo,
                      style: const TextStyle(
                          color: Colors.white70, fontSize: 12)),
              ],
            ),
          ),
          FilledButton(
            onPressed: busy ? null : onCall,
            style: FilledButton.styleFrom(
                backgroundColor: context.tema.sobreMarca,
                foregroundColor: context.tema.marcaTexto),
            child: Text('Chamar a volta'.tr),
          ),
        ],
      ),
    );
  }
}

/// Pacote ida-e-volta pago online cuja corrida de ida não chegou a nascer
/// (04/10/2026). A Bora é avisada pelo servidor em 2 minutos; aqui o cliente
/// lê o que se passa em vez de um "Chamar a volta" que não faz sentido.
class _ValeSemIdaCard extends StatelessWidget {
  const _ValeSemIdaCard({required this.onJaFizAIda});
  final VoidCallback onJaFizAIda;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        border: Border.all(color: context.tema.marcaTexto),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Pagaste a ida e volta, mas a ida não chegou a ser pedida'.tr,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
              'O teu pagamento está guardado e a Bora já foi avisada — vamos falar contigo. Não precisas de pagar outra vez.'
                  .tr,
              style: TextStyle(
                  fontSize: 13, color: context.tema.textoSecundario)),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onJaFizAIda,
              child: Text('Já fiz a ida — chamar a volta'.tr),
            ),
          ),
        ],
      ),
    );
  }
}

/// Destino escolhido para a corrida de volta.
class _ReturnDest {
  const _ReturnDest({
    required this.label,
    required this.lat,
    required this.lng,
    required this.originLabel,
    required this.originLat,
    required this.originLng,
  });
  final String label;
  final double lat;
  final double lng;

  /// Origem escolhida pelo cliente (pré-preenchida com a localização atual,
  /// mas editável — a volta pode partir de outro sítio que não o da ida).
  final String originLabel;
  final double originLat;
  final double originLng;
}

/// [F3] Folha da volta: **de onde sais** (pré-preenchido com a localização
/// atual, editável) e **destino**. Ocupa mais de meio ecrã de propósito — o
/// overlay de sugestões do autocomplete tem ~260 px e numa folha baixa ficava
/// cortado (mesmo motivo do `_AddStopSheet` no ecrã de tracking).
class _ReturnSheet extends StatefulWidget {
  const _ReturnSheet({
    required this.initialOriginLabel,
    required this.initialOrigin,
  });

  final String initialOriginLabel;
  final LatLng? initialOrigin;

  @override
  State<_ReturnSheet> createState() => _ReturnSheetState();
}

class _ReturnSheetState extends State<_ReturnSheet> {
  late final TextEditingController _origin;
  final TextEditingController _dest = TextEditingController();

  LatLng? _originCoords;
  double? _destLat;
  double? _destLng;
  String? _destLabel;
  String? _error;

  @override
  void initState() {
    super.initState();
    _origin = TextEditingController(text: widget.initialOriginLabel);
    _originCoords = widget.initialOrigin;
  }

  @override
  void dispose() {
    _origin.dispose();
    _dest.dispose();
    super.dispose();
  }

  // [14/10] Para confirmar a morada escrita sem sugestão tocada (a cliente de
  // 15/09 escreveu "De onde sais" à mão e a pesquisa veio vazia).
  final _originKey = GlobalKey<AddressAutocompleteFieldState>();
  final _destKey = GlobalKey<AddressAutocompleteFieldState>();

  Future<void> _confirm() async {
    final origemCampo = _originKey.currentState;
    if (_originCoords == null && (origemCampo?.temTextoPorConfirmar ?? false)) {
      await origemCampo!.confirmarTextoEscrito();
      if (!mounted) return;
    }
    final destCampo = _destKey.currentState;
    if ((_destLat == null || _destLng == null) &&
        (destCampo?.temTextoPorConfirmar ?? false)) {
      await destCampo!.confirmarTextoEscrito();
      if (!mounted) return;
    }
    final o = _originCoords;
    if (o == null) {
      origemCampo?.pedirFoco();
      setState(() => _error = 'Escolhe de onde sais na lista de sugestões.'.tr);
      return;
    }
    if (_destLat == null || _destLng == null) {
      destCampo?.pedirFoco();
      setState(() => _error = 'Escolhe o destino na lista de sugestões.'.tr);
      return;
    }
    Navigator.pop(
      context,
      _ReturnDest(
        label: _destLabel ?? _dest.text,
        lat: _destLat!,
        lng: _destLng!,
        originLabel: _origin.text,
        originLat: o.latitude,
        originLng: o.longitude,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // [Bloco 4b, 30/08] Passou de folha a ECRÃ INTEIRO (rota fullscreenDialog):
    // com o teclado aberto a folha aparecia cortada — só um campo branco e o
    // botão, o resto em branco. Num Scaffold o `resizeToAvoidBottomInset`
    // (default) encolhe o corpo acima do teclado e o scroll faz o resto:
    // campos e botão sempre visíveis. A lição da Ronda 2 mantém-se — sai-se
    // só pelo "X" do AppBar, nunca por toque fora.
    return Scaffold(
      backgroundColor: context.tema.superficie,
      appBar: BoraScreenAppBar(title: 'Chamar a minha volta'.tr),
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          Spacing.lg,
          Spacing.lg,
          Spacing.lg,
          Spacing.lg + MediaQuery.of(context).padding.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
                'A volta já está paga. Confirma de onde sais e para onde vais.'.tr,
                style: TextStyle(color: context.tema.textoSecundario, fontSize: 13)),
            const SizedBox(height: Spacing.md),
            AddressAutocompleteField(
              key: _originKey,
              controller: _origin,
              labelText: 'De onde sais'.tr,
              prefixIcon: const Icon(Icons.my_location, size: 20),
              onSelected: (address, coords) {
                if (coords == null) {
                  setState(() => _error =
                      'Não consegui localizar essa morada no mapa. Tenta acrescentar a rua e a cidade.'.tr);
                  return;
                }
                setState(() {
                  _originCoords = LatLng(coords.latitude, coords.longitude);
                  _error = null;
                });
              },
              // Editar à mão invalida as coordenadas antigas: sem escolher uma
              // sugestão não há coordenadas, e o botão avisa em vez de mandar
              // o cliente para o sítio errado.
              onChanged: (_) => setState(() => _originCoords = null),
            ),
            const SizedBox(height: Spacing.md),
            AddressAutocompleteField(
              key: _destKey,
              controller: _dest,
              labelText: 'Destino da volta'.tr,
              prefixIcon: const Icon(Icons.place_outlined, size: 20),
              onSelected: (address, coords) {
                if (coords == null) {
                  setState(() => _error =
                      'Não consegui localizar essa morada no mapa. Tenta acrescentar a rua e a cidade.'.tr);
                  return;
                }
                setState(() {
                  _destLat = coords.latitude;
                  _destLng = coords.longitude;
                  _destLabel = address;
                  _error = null;
                });
              },
              onChanged: (_) => setState(() {
                _destLat = null;
                _destLng = null;
              }),
            ),
            if (_error != null) ...[
              const SizedBox(height: Spacing.sm),
              Text(_error!,
                  style: TextStyle(color: context.tema.erro, fontSize: 12.5)),
            ],
            const SizedBox(height: Spacing.lg),
            BoraAccentButton(
              key: const Key('tvde_return_confirm'),
              label: 'Chamar a volta'.tr,
              onPressed: _confirm,
            ),
            // Espaço para o overlay de sugestões do autocomplete não ficar
            // cortado quando o campo está perto do fundo.
            const SizedBox(height: 260),
          ],
        ),
      ),
    );
  }
}
