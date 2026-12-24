import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/order_model.dart';
import '../utils/fica_pronto.dart';
import 'definicoes_cache.dart';

/// Computes a rough ETA (minutes remaining) until the client receives the
/// order. Uses haversine distance + average speed. Not meant to be precise —
/// this matches what Uber Eats / Glovo show on their cards.
///
/// [botoes-navbar-eta 31/08] Passou a ler as definições da plataforma
/// (`eta_avg_speed_kmh`, `eta_shopping_minutes_nonpartner_min`/`_max`) via
/// [ensureConfigured] — o Danilo afina no admin, nada fica cravado. E ganhou
/// o ETA por FASES estilo Glovo para compras não-parceiro: enquanto o
/// estafeta ainda não comprou, o cliente vê um INTERVALO honesto
/// (deslocação à loja + intervalo de compra + loja→cliente); comprado, passa
/// ao ETA vivo só da deslocação.
class OrderEtaService {
  // roundResult:false — o latlong2 arredonda AO QUILOMETRO INTEIRO por
  // defeito. Com o default, um restaurante a 380 m dava "0 km" e tres
  // fast-food a 2,03 / 2,12 / 2,36 km davam todos "2 km" — e essa distancia
  // alimenta a TAXA DE ENTREGA ESTIMADA mostrada na lista e na ficha da loja
  // (PricingService.estimatedDeliveryFee), alem do ETA.
  // O teste order_eta_service_distance_test ja apanhava isto: esperava 4
  // distancias distintas e recebia 2.
  // Nao mexe no que e COBRADO — quem manda no preco final e o servidor.
  static const _distance = Distance(roundResult: false);

  /// Average urban speed used for all trip legs. Sobrescrita por
  /// `platform_settings.eta_avg_speed_kmh` no [ensureConfigured]; 25 é só o
  /// valor de arranque antes de a leitura chegar.
  static double avgSpeedKmh = 25.0;

  /// Intervalo de compra (min/max) para storeShopping NÃO-parceiro, em
  /// minutos. Sobrescrito por `eta_shopping_minutes_nonpartner_min`/`_max`.
  static int shoppingMinutesMin = 30;
  static int shoppingMinutesMax = 45;

  static bool _configured = false;

  /// Lê as três chaves `eta_*` das definições, uma vez por sessão.
  /// Best-effort: sem rede ficam os fallbacks (28 / 30 / 45). Idempotente —
  /// chamar à vontade nos initState dos ecrãs que mostram ETA.
  static Future<void> ensureConfigured() async {
    if (_configured) return;
    _configured = true;
    Future<int> lerInt(String key, int fallback) async {
      try {
        final res = await lerDefinicao(Supabase.instance.client, key);
        return int.tryParse(res?.toString() ?? '') ?? fallback;
      } catch (e) {
        debugPrint('OrderEtaService.ensureConfigured($key) => $e');
        return fallback;
      }
    }

    final results = await Future.wait([
      lerInt('eta_avg_speed_kmh', 28),
      lerInt('eta_shopping_minutes_nonpartner_min', 30),
      lerInt('eta_shopping_minutes_nonpartner_max', 45),
    ]);
    if (results[0] > 0) avgSpeedKmh = results[0].toDouble();
    if (results[1] > 0) shoppingMinutesMin = results[1];
    if (results[2] >= results[1]) shoppingMinutesMax = results[2];
  }

  /// Restaurant prep time buffer (applied while status is still at the
  /// restaurant — created / preparing / callingDriver).
  static const int prepBufferMin = 8;

  /// Handoff buffer added when the driver is on the way to the pickup —
  /// accounts for parking + picking up the bag.
  static const int pickupBufferMin = 2;

  /// Distância máxima (km) a que a posição do estafeta pode estar do ponto de
  /// referência (loja ou cliente) para entrar no ETA. Acima disto é uma posição
  /// velha ou de outro sítio, não uma deslocação a sério: visto a 29/10/2026 na
  /// auditoria, com a conta demo do estafeta gravada na Califórnia o cliente via
  /// "Entrega estimada: 19580–19600 min". Sem posição fiável, o ETA cai para o
  /// cálculo sem estafeta (o mesmo de quando ainda não há ninguém atribuído).
  static const double maxDriverDistanceKm = 60;

  /// [driver] se for plausível em relação a [referencia]; senão null.
  static LatLng? _driverPlausivel(LatLng? driver, LatLng? referencia) {
    if (driver == null || referencia == null) return driver;
    final km = _distance.as(LengthUnit.Kilometer, driver, referencia);
    return km > maxDriverDistanceKm ? null : driver;
  }

  /// Returns estimated minutes remaining, rounded up to the nearest 5 min
  /// (minimum 5). Returns null when we cannot compute a meaningful value.
  ///
  /// [driverPos] — posição VIVA do estafeta (realtime do DriverStore), quando
  /// o ecrã a tem: mais fresca do que a gravada na linha do pedido.
  ///
  /// [now] só serve aos testes (C6): o relógio com que se mede a promessa
  /// "fica pronto às HH:MM" do parceiro.
  ///
  /// [etaViagem] (04/12/2026, vários pedidos): hora prevista da entrega deste
  /// cliente pela viagem do estafeta, quando há paragens antes dela
  /// ([ClienteViagemEta]). Com estafeta atribuído, o tempo nunca fica abaixo
  /// dessa hora: as paragens antes contam.
  static int? minutesRemaining(OrderModel order,
      {LatLng? driverPos, DateTime? now, DateTime? etaViagem}) {
    driverPos = _posVisivel(order, driverPos);
    final base = _minutosSemViagem(order, driverPos: driverPos, now: now);
    if (etaViagem == null || !_comEstafeta(order.clientVisibleStatus)) {
      return base;
    }
    final ateViagem =
        etaViagem.difference(now ?? DateTime.now()).inSeconds / 60.0;
    final viagem = _round5(ateViagem);
    if (base == null) return viagem;
    return viagem > base ? viagem : base;
  }

  /// 24/12/2026 (regra do Danilo): em loja não parceira o cliente só vê o
  /// estafeta depois da compra finalizada ([OrderModel.clientCanSeeDriver]).
  /// Até lá a posição viva não entra em conta nenhuma deste serviço (só o
  /// cliente o usa) e o estado conta como "em preparação"
  /// ([OrderModel.clientVisibleStatus]).
  static LatLng? _posVisivel(OrderModel order, LatLng? driverPos) =>
      order.clientCanSeeDriver ? driverPos : null;

  static bool _comEstafeta(OrderStatus s) =>
      s == OrderStatus.driverAccepted ||
      s == OrderStatus.pickedUp ||
      s == OrderStatus.onTheWay;

  /// 04/12/2026: o tempo a mostrar AGORA, sempre recalculado — a mesma conta
  /// da barra do pedido ativo e do ecrã de acompanhamento.
  /// * [naFase]: há quanto tempo o pedido está neste estado. Enquanto a loja
  ///   prepara (ou se procura estafeta), o que já passou desconta-se, nunca
  ///   abaixo de 5 min. Com "fica pronto às HH:MM" já vem descontado.
  /// * [etaViagem]: ver [minutesRemaining].
  static int? minutosAgora(OrderModel order,
      {Duration naFase = Duration.zero,
      LatLng? driverPos,
      DateTime? etaViagem,
      DateTime? now}) {
    final base = minutesRemaining(order,
        driverPos: driverPos, now: now, etaViagem: etaViagem);
    if (base == null) return null;
    var minutos = base;
    final desconta = order.status == OrderStatus.preparing ||
        order.status == OrderStatus.callingDriver;
    if (desconta && order.readyAtPromised == null) {
      minutos = base - naFase.inMinutes;
    }
    if (minutos < 5) minutos = 5;
    return ((minutos / 5).ceil()) * 5;
  }

  static int? _minutosSemViagem(OrderModel order,
      {LatLng? driverPos, DateTime? now}) {
    driverPos = _posVisivel(order, driverPos);
    switch (order.clientVisibleStatus) {
      case OrderStatus.delivered:
      case OrderStatus.rejected:
      case OrderStatus.cancelled:
      case OrderStatus.readyForPickup:
        // Takeaway: sem driver, sem ETA de entrega. UI mostra `takeawayReadyAt`
        // ou `takeawayPrepMinutes` directamente (PickupCodeCard).
        return null;
      case OrderStatus.created:
      case OrderStatus.preparing:
      case OrderStatus.callingDriver:
        // Driver not assigned yet — assume full trip + prep. Parceiro com
        // tempo de preparação anunciado (prep_time_minutes) usa-o; senão o
        // buffer fixo de sempre.
        final km = _fullTripKm(order);
        if (km == null) return null;
        // C6: a loja prometeu "fica pronto às HH:MM" → espera-se até essa hora
        // (recalculada a cada chamada: já descontada do que passou) e depois a viagem.
        final pronto = order.readyAtPromised;
        if (pronto != null) {
          // 17/11/2026: prometido para daqui a mais de 1 h (ex.: a A3 "fica
          // pronto sexta às 15:00") — nada de "Chega em ~2900 min": o ecrã mostra
          // o dia e a hora ([textoProntoLonge]).
          if (prontoLonge(pronto, now ?? DateTime.now())) return null;
          final espera = pronto.difference(now ?? DateTime.now()).inSeconds / 60.0;
          return _round5(
              (km / avgSpeedKmh) * 60 + (espera > 0 ? espera : 0));
        }
        return _round5((km / avgSpeedKmh) * 60 +
            (order.prepTimeMinutes ?? prepBufferMin));
      case OrderStatus.driverAccepted:
        // Driver moving to pickup → then pickup → drop.
        final pickup = order.pickupLocation;
        final driver =
            _driverPlausivel(driverPos ?? _driverLatLng(order), pickup);
        final drop = order.destination;
        if (driver == null || pickup == null || drop == null) {
          final km = _fullTripKm(order);
          if (km == null) return null;
          return _round5((km / avgSpeedKmh) * 60 + pickupBufferMin);
        }
        final toPickup =
            _distance.as(LengthUnit.Kilometer, driver, pickup);
        final toDrop = _distance.as(LengthUnit.Kilometer, pickup, drop);
        return _round5(
            ((toPickup + toDrop) / avgSpeedKmh) * 60 + pickupBufferMin);
      case OrderStatus.pickedUp:
      case OrderStatus.onTheWay:
        // Driver heading to the client — only the last leg matters. Vivo:
        // recalculado a cada posição nova do estafeta que o ecrã passar.
        final drop = order.destination;
        final driver =
            _driverPlausivel(driverPos ?? _driverLatLng(order), drop);
        if (driver == null || drop == null) return null;
        final km = _distance.as(LengthUnit.Kilometer, driver, drop);
        return _round5((km / avgSpeedKmh) * 60);
    }
  }

  /// [31/08] True enquanto a COMPRA de um storeShopping não-parceiro ainda
  /// não acabou (o "picked up" é o momento "comprei, vou a caminho").
  static bool _shoppingEmCurso(OrderModel order) {
    if (order.serviceType != OrderServiceType.storeShopping) return false;
    switch (order.clientVisibleStatus) {
      case OrderStatus.created:
      case OrderStatus.preparing:
      case OrderStatus.callingDriver:
      case OrderStatus.driverAccepted:
        return true;
      default:
        return false;
    }
  }

  /// [31/08] Intervalo honesto (min, max) em minutos para storeShopping
  /// não-parceiro em compra — estilo Glovo: deslocação até à loja (se já
  /// houver estafeta com posição) + intervalo de compra das definições +
  /// deslocação loja→cliente. Null sem coordenadas suficientes.
  static (int, int)? shoppingWindowMinutes(OrderModel order,
      {LatLng? driverPos}) {
    final pickup = order.pickupLocation;
    final drop = order.destination;
    if (pickup == null || drop == null) return null;
    driverPos = _posVisivel(order, driverPos);
    final driver = _driverPlausivel(driverPos ?? _driverLatLng(order), pickup);
    final toStoreMin = (driver != null &&
            order.clientVisibleStatus == OrderStatus.driverAccepted)
        ? (_distance.as(LengthUnit.Kilometer, driver, pickup) / avgSpeedKmh) *
            60
        : 0.0;
    final dropMin =
        (_distance.as(LengthUnit.Kilometer, pickup, drop) / avgSpeedKmh) * 60;
    final minTotal = toStoreMin + shoppingMinutesMin + dropMin;
    final maxTotal = toStoreMin + shoppingMinutesMax + dropMin;
    var lo = _round5Floor(minTotal);
    var hi = _round5(maxTotal);
    if (hi <= lo) hi = lo + 5;
    return (lo, hi);
  }

  /// Delivery window (min,max) minutes for a restaurant card preview.
  /// Uses haversine client↔restaurant distance + prep buffer. Returns null
  /// when we don't have enough coords to guess.
  ///
  /// [extraMinutes] — C6 (29/10/2026), modo ocupado do parceiro: minutos a somar
  /// à preparação. Quem chama só passa um valor > 0 com o interruptor
  /// `partner_busy_mode_enabled` ligado e a loja ocupada; 0 (por defeito) dá a
  /// janela de sempre. Negativo conta como 0.
  static (int, int)? deliveryWindowMinutes({
    required LatLng? clientLocation,
    required LatLng? restaurantLocation,
    int extraMinutes = 0,
  }) {
    if (clientLocation == null || restaurantLocation == null) return null;
    final km = _distance.as(
        LengthUnit.Kilometer, clientLocation, restaurantLocation);
    final base = (km / avgSpeedKmh) * 60 +
        prepBufferMin +
        (extraMinutes > 0 ? extraMinutes : 0);
    final minMin = _round5Floor(base);
    final maxMin = minMin + 10;
    return (minMin, maxMin);
  }

  static int _round5Floor(double minutes) {
    if (minutes <= 10) return 10;
    return ((minutes / 5).floor()) * 5;
  }

  /// Straight-line km client↔restaurant (for the card badge).
  static double? distanceKmBetween(LatLng? a, LatLng? b) {
    if (a == null || b == null) return null;
    return _distance.as(LengthUnit.Kilometer, a, b);
  }

  /// 17/11/2026: "Fica pronto sexta, 21/11, às 15:00" — a loja prometeu o
  /// pedido para mais de 1 h à frente e o estafeta ainda não o levou. Null nos
  /// outros casos (aí vale o "Chega em ~X min" de sempre).
  static String? textoProntoLonge(OrderModel order, {DateTime? now}) {
    if (order.status != OrderStatus.created &&
        order.status != OrderStatus.preparing &&
        order.status != OrderStatus.callingDriver) {
      return null;
    }
    final agora = now ?? DateTime.now();
    final pronto = order.readyAtPromised;
    if (pronto == null || !prontoLonge(pronto, agora)) return null;
    return textoFicaPronto(pronto, agora);
  }

  static String? label(OrderModel order,
      {LatLng? driverPos,
      Duration naFase = Duration.zero,
      DateTime? etaViagem}) {
    // Compra não-parceiro ainda em curso → intervalo estilo Glovo, nunca um
    // número seco que não podemos prometer.
    if (_shoppingEmCurso(order)) {
      final w = shoppingWindowMinutes(order, driverPos: driverPos);
      if (w != null) return 'Entrega estimada: ${w.$1}–${w.$2} min';
    }
    final m = minutosAgora(order,
        driverPos: driverPos, naFase: naFase, etaViagem: etaViagem);
    if (m == null) return null;
    return 'Chega em ~$m min';
  }

  /// M7 (08/11/2026, paridade com o Bora Motorista): hora estimada de chegada
  /// ("Chega em ~15 min · às 19:45"). Mesma conta de [minutesRemaining];
  /// null quando não há ETA (agendado, entregue, sem coordenadas).
  static DateTime? horaChegada(OrderModel order,
      {LatLng? driverPos,
      DateTime? now,
      Duration naFase = Duration.zero,
      DateTime? etaViagem}) {
    final agora = now ?? DateTime.now();
    final m = minutosAgora(order,
        driverPos: driverPos, now: agora, naFase: naFase, etaViagem: etaViagem);
    if (m == null) return null;
    return agora.add(Duration(minutes: m));
  }

  /// Raio em que se considera que o estafeta já está no sítio de recolha.
  static const double raioRecolhaMetros = 150;

  /// M7 (08/11/2026, paridade com o TVDE "o motorista chegou"): o estafeta
  /// aceitou e já está a ≤ [raioRecolhaMetros] do restaurante/loja. Só lê
  /// posições — não muda o estado do pedido.
  static bool estafetaNaRecolha(OrderModel order, {LatLng? driverPos}) {
    if (order.clientVisibleStatus != OrderStatus.driverAccepted) return false;
    driverPos = _posVisivel(order, driverPos);
    final recolha = order.pickupLocation;
    if (driverPos == null || recolha == null) return false;
    return _distance.as(LengthUnit.Meter, driverPos, recolha) <=
        raioRecolhaMetros;
  }

  static double? _fullTripKm(OrderModel order) {
    if (order.distanceKm > 0) return order.distanceKm;
    final pickup = order.pickupLocation;
    final drop = order.destination;
    if (pickup == null || drop == null) return null;
    return _distance.as(LengthUnit.Kilometer, pickup, drop);
  }

  static LatLng? _driverLatLng(OrderModel order) {
    // Posição gravada na linha do pedido: também fica escondida até à compra.
    if (!order.clientCanSeeDriver) return null;
    final lat = order.driverLat;
    final lng = order.driverLng;
    if (lat == null || lng == null) return null;
    return LatLng(lat, lng);
  }

  static int _round5(double minutes) {
    if (minutes <= 5) return 5;
    return ((minutes / 5).ceil()) * 5;
  }
}
