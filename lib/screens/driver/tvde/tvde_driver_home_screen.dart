import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../auth/auth_store.dart';
import '../../../config/app_colors.dart';
import '../../../config/bora_tema.dart';
import '../../../config/app_spacing.dart';
import '../../../models/driver_model.dart';
import '../../../utils/mensagem_online_recusado.dart';
import '../../../services/driver_location_ping_service.dart';
import '../../../services/heartbeat_service.dart';
import '../../../services/bateria_por_marca.dart';
import '../../../services/localizacao_online.dart';
import '../../../services/notification_service.dart';
import '../../../services/papeis_de_trabalho.dart';
import '../../../widgets/caixa_de_papeis.dart';
import '../../../widgets/ganho_de_hoje_card.dart';
import '../../../services/incoming_job_alert.dart';
import '../../../models/order_model.dart';
import '../../../services/permission_gate_service.dart';
import '../../../services/push_token_service.dart';
import '../../../stores/driver_store.dart';
import '../../../stores/order_store.dart';
import '../../../stores/tvde_driver_store.dart';
import '../../../widgets/atalho_trabalho_em_curso.dart';
import '../../../widgets/barra_falta_conta.dart';
import '../../../services/minha_conta_service.dart';
import '../minha_conta_screen.dart';
import '../../../widgets/aviso_toque_banner.dart';
import '../../../widgets/background_location_disclosure.dart';
import '../../../widgets/bora_support_sheet.dart';
import '../../../widgets/estafeta_documentos_em_falta.dart';
import '../../../widgets/tvde_conformidade_em_falta.dart';
import '../../driver_home_screen.dart';
import '../../ganhos_screen.dart';
import '../../prestador/conta_suspensa_screen.dart';
import '../../../widgets/trocar_de_papel.dart';
import '../../../services/ficha_legal_service.dart';
import '../../../services/tvde_conformidade_service.dart';
import '../../../widgets/tvde/tvde_horas_servico_card.dart';
import 'fiscalizacao_screen.dart';
import 'ficha_legal_form_screen.dart';
import 'tvde_conformidade_screen.dart';
import '../../../stores/tvde_store.dart';
import '../../../models/ride_kind.dart';
import '../../../utils/ride_kind_context.dart';
import 'tvde_driver_agenda_screen.dart';
import 'tvde_offer_screen.dart';
import 'tvde_ride_active_screen.dart';

/// TVDE — Bora Motorista. Home do motorista de passageiros (modo escondido,
/// roteado a partir do _RootNavigator quando vehicle_type='carro_passageiros').
/// Reusa o MESMO mecanismo de is_online + heartbeat (90s) + GPS do delivery —
/// não cria heartbeat novo. 100% isolado do dispatch de entregas.
///
/// 17/10/2026 (cancelamento tardio): liga também o toque das mensagens do
/// painel (`setupBroadcastDeepLink`), para o aviso de compensação abrir o sino.
class TvdeDriverHomeScreen extends StatefulWidget {
  const TvdeDriverHomeScreen({super.key});

  @override
  State<TvdeDriverHomeScreen> createState() => _TvdeDriverHomeScreenState();
}

class _TvdeDriverHomeScreenState extends State<TvdeDriverHomeScreen>
    with WidgetsBindingObserver {
  final HeartbeatService _heartbeat = HeartbeatService();
  StreamSubscription<Position>? _gps;

  /// [GPS em fundo · 07/10] O [_gps] foi ligado sem serviço em primeiro plano
  /// só porque a app estava em fundo — religa-se ao voltar à frente.
  bool _gpsSemServicoPorFundo = false;
  int _gpsGeracao = 0;
  Position? _lastPos;
  Timer? _offerPoll;
  bool _offerOpen = false;
  // Parte 1 (rodada 2) — dedup do alerta sonoro de oferta de entrega/favor que
  // chega enquanto o motorista está no mapa TVDE (era silenciosa — ordem 9016).
  final Set<String> _alertedDeliveryOfferIds = <String>{};
  bool _activeOpen = false;
  bool _deliveryOpen = false;

  // F/M4 — tempo online desta sessão (relógio no cartão). Arranca ao ficar
  // online, para ao ficar offline. (Agregação diária real = backend, follow-up.)
  DateTime? _onlineSince;
  Timer? _onlineTicker;

  // [Conformidade TVDE · Lei 59/2026] Estado lido de `tvde_minha_conformidade`
  // (horas nas últimas 24 h, impedimentos, documentos a caducar). Só
  // informação: com os interruptores desligados nada muda no fluxo.
  // Refresca ao abrir e a cada 5 min enquanto online.
  Map<String, dynamic>? _conformidade;
  Timer? _conformidadeTicker;

  gmaps.GoogleMapController? _mapController;
  gmaps.LatLng? _lastCameraTarget;

  // [Item G] Paridade com o mapa do estafeta: seta verde rotativa (bearing) em
  // vez de pino grande; bússola + botão centralizar. Fallback à bolinha nativa
  // enquanto o ícone não carrega (e sempre na Web, onde fromBytes não existe).
  gmaps.BitmapDescriptor? _driverArrowIcon;
  double _bearing = 0;

  /// Centro por omissão (Guarda) enquanto não há 1º fix de GPS — garante que o
  /// mapa nunca aparece vazio/branco: renderiza sempre com câmara válida.
  static const gmaps.LatLng _guardaCenter = gmaps.LatLng(40.5373, -7.2657);

  /// [21/10 · A1 r1] `tvde_encomendas_enabled` (lido ao abrir; falha = desligado).
  bool _encomendasLigadas = false;

  /// Frase geral: a de sempre, ou a que também fala de encomendas.
  String _eEnc(String sem, String com) => _encomendasLigadas ? com : sem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadDriverArrowIcon();
    // [21/10 · A1 r1] Com as encomendas ligadas, o mesmo motorista recebe
    // corridas E encomendas: as frases gerais dizem as duas coisas.
    final tvdeCliente = context.read<TvdeStore>();
    tvdeCliente.getSettingBool('tvde_encomendas_enabled', false).then((v) {
      if (mounted && v != _encomendasLigadas) setState(() => _encomendasLigadas = v);
    });
    // [Uma corrida = uma stream · 05/09] Enquanto o ecrã de corrida activa tiver
    // GPS próprio a dar posições, a stream desta home fica suspensa. Ver
    // `_onCorridaGpsChanged`.
    tvdeCorridaControlaGps.addListener(_onCorridaGpsChanged);
    // [Oferta sobreposta 20/09 · C6] Os ganchos `tvdeOfferReload` e
    // `tvdeReservationReload` JÁ NÃO se registam aqui. Viviam neste
    // initState/dispose — a mesma cicatriz de 20/08 do "A caminho": presos ao
    // ciclo de vida de um ecrã, só funcionavam por acidente, porque a home
    // sobrevive por baixo. Agora são globais, no main.dart, junto do
    // `tvdeReservationReadyTap`. Este ecrã continua a reagir ao store (build
    // → _syncNav) e por isso a tela de oferta/corrida abre na mesma.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // Reflete admin approve/reject pós-login sem relogin (espelha o
      // DriverHomeScreen de entrega: refreshApprovalStatus → notifyListeners →
      // o gate em build() reage via context.watch<AuthStore>()).
      await context.read<AuthStore>().refreshApprovalStatus();
      if (!mounted) return;
      // [01/11/2026 · B8] Conta suspensa/banida/removida: este ecrã não o
      // verificava. Mostra "A minha conta" (motivo + Pedir revisão) e termina
      // a sessão ao sair — igual ao DriverHomeScreen.
      unawaited(verificarContaDoMotorista(context));
      await context.read<TvdeDriverStore>().start();
      if (!mounted) return;
      // Dual-driver: espelha o work_mode carregado no modelo local do delivery
      // (supportsService) — a fonte de verdade do matching é o backend.
      context.read<DriverStore>().currentDriver?.workMode =
          context.read<TvdeDriverStore>().workMode;
      // Se o motorista já estava Online (re-abertura), retoma heartbeat+GPS.
      final isOnline =
          context.read<DriverStore>().currentDriver?.isOnline ?? false;
      // [Redondo 26/09 · B7b] O token de push regista-se SEMPRE que a app
      // abre, online ou não. Antes só ao retomar online: o Ney (iPhone,
      // navegador) ficou online dois dias sem token nenhum e ninguém o podia
      // chamar. Idempotente — o PushTokenService deduplica.
      unawaited(PushTokenService.registerForRole('driver'));
      unawaited(_carregarConformidade());
      if (isOnline) {
        unawaited(_heartbeat.start());
        unawaited(_startGps());
        _startOfferPoll();
        _startOnlineClock();
        // [24/10/2026] Botão ligado mas o serviço de fundo morreu (o
        // telemóvel adormeceu a app): religa-o, e explica uma vez como tirar
        // a Bora da poupança de bateria, conforme a marca do telemóvel.
        unawaited(context.read<DriverStore>().garantirServicoDeFundo());
        unawaited(BateriaPorMarca.pedirUmaVez(context));
      }
      // F4B: presença honesta — escuta as falhas de heartbeat para o banner.
      _heartbeat.serverAck.addListener(_onServerAckChanged);
      _syncNav();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Tocar na notificação de oferta traz o app à frente → re-lê oferta/corrida
    // ativa (a par do realtime) para o ecrã de oferta aparecer.
    if (state == AppLifecycleState.resumed && mounted) {
      // Apanha admin approve/reject enquanto o app esteve em background — o
      // motorista volta ao app já aprovado e o gate atualiza sem relogin.
      unawaited(context.read<AuthStore>().refreshApprovalStatus());
      final driverStore = context.read<DriverStore>();
      if (driverStore.currentDriver?.isOnline == true) {
        unawaited(_heartbeat.start());
        unawaited(driverStore.garantirServicoDeFundo()); // [24/10/2026]
        // [GPS em fundo · 07/10] O GPS foi religado com a app em fundo (a
        // corrida acabou com ele noutra app) e ficou sem serviço: agora,
        // à frente, volta a ligar-se com serviço — senão ficava calado.
        if (_gpsSemServicoPorFundo &&
            _gps != null &&
            !tvdeCorridaControlaGps.value) {
          unawaited(_startGps());
        }
      }
      context.read<TvdeDriverStore>().loadCurrent().then((_) {
        if (mounted) _syncNav();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    tvdeCorridaControlaGps.removeListener(_onCorridaGpsChanged);
    _heartbeat.serverAck.removeListener(_onServerAckChanged);
    _heartbeat.stop();
    _gps?.cancel();
    _gps = null;
    _offerPoll?.cancel();
    _onlineTicker?.cancel();
    _conformidadeTicker?.cancel();
    _mapController?.dispose();
    super.dispose();
  }

  // ══ RESERVA AGENDADA (2026-08-19) ═══════════════════════════════════════

  void _openAgenda() {
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const TvdeDriverAgendaScreen()),
    );
  }

  /// Rede de segurança: enquanto online e sem oferta/corrida, relê a cada 10s.
  /// Garante a oferta mesmo que push E realtime falhem (Uber-grade). Barato —
  /// só corre quando online e ocioso.
  void _startOfferPoll() {
    _offerPoll?.cancel();
    _offerPoll = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted) return;
      final driverStore = context.read<DriverStore>();
      if (driverStore.currentDriver?.isOnline != true) return;
      final tvde = context.read<TvdeDriverStore>();
      // Elegível para oferta: sem oferta pendente e sem corrida em fila. Quem
      // decide se um motorista OCUPADO pode receber (sobreposição, à Uber) é
      // o servidor — tvde_offer_to_next, desde 14/09 — em qualquer fase da
      // corrida actual; aqui só não se vai buscar quando já há fila.
      final canReceive = tvde.offeredRide == null && tvde.queuedRide == null;
      if (!canReceive) return;
      tvde.loadCurrent().then((_) {
        if (mounted) _syncNav();
      });
    });
  }

  void _stopOfferPoll() {
    _offerPoll?.cancel();
    _offerPoll = null;
  }

  /// Segue a posição do motorista com a câmara (best-effort). Só anima quando o
  /// alvo muda de facto — evita animações a cada rebuild.
  void _followCamera(gmaps.LatLng target) {
    final c = _mapController;
    if (c == null) return;
    final prev = _lastCameraTarget;
    if (prev != null &&
        (prev.latitude - target.latitude).abs() < 0.0002 &&
        (prev.longitude - target.longitude).abs() < 0.0002) {
      return;
    }
    _lastCameraTarget = target;
    c.animateCamera(gmaps.CameraUpdate.newLatLng(target));
  }

  /// [Item G] Constrói a seta verde do motorista (igual ao mapa do estafeta).
  /// Off-Web apenas — BitmapDescriptor.bytes não existe na Web; aí cai na
  /// bolinha azul nativa (myLocationEnabled).
  Future<void> _loadDriverArrowIcon() async {
    if (kIsWeb) return;
    try {
      final bytes = await _createArrowIcon();
      if (!mounted) return;
      setState(() => _driverArrowIcon = gmaps.BitmapDescriptor.bytes(bytes));
    } catch (_) {
      // Fallback silencioso — o marker fica null e usa-se a bolinha nativa.
    }
  }

  Future<Uint8List> _createArrowIcon() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const size = 56.0;
    final paint = Paint()..color = AppColors.primary; // verde Bora
    final path = ui.Path()
      ..moveTo(size / 2, 0)
      ..lineTo(size, size)
      ..lineTo(size / 2, size * 0.7)
      ..lineTo(0, size)
      ..close();
    canvas.drawPath(path, paint);
    final stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawPath(path, stroke);
    final picture = recorder.endRecording();
    final img = await picture.toImage(size.toInt(), size.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  // ── Navegação reativa para oferta / corrida ativa ──────────────────────────
  void _syncNav() {
    if (!mounted) return;
    final store = context.read<TvdeDriverStore>();
    final active = store.activeRide;
    // [Oferta sobreposta 20/09] `TvdeRideActiveScreen.estaAberto`: o cartão
    // global (ou o botão da notificação) pode ter aberto o ecrã da corrida
    // antes desta home — nunca se empilha um segundo por cima.
    // [Oferta fantasma 01/10] Com o ecrã da oferta aberto NÃO se abre o da
    // corrida por cima dele: era assim que a oferta ficava presa por baixo e
    // reaparecia no fim da viagem. A oferta fecha-se sozinha quando a corrida
    // passa a ser dele e, ao fechar, volta-se aqui (ver o `.then` em baixo).
    if (active != null &&
        active.isLive &&
        !_activeOpen &&
        !_offerOpen &&
        !TvdeRideActiveScreen.estaAberto) {
      _activeOpen = true;
      Navigator.of(context)
          .push(MaterialPageRoute<void>(
              builder: (_) => const TvdeRideActiveScreen()))
          .then((_) {
        _activeOpen = false;
        // Corrida terminou → atualiza os ganhos do dia.
        if (mounted) context.read<TvdeDriverStore>().loadTodayEarnings();
      });
      return;
    }
    final offer = store.offeredRide;
    if (offer != null && !_offerOpen && !_activeOpen) {
      _offerOpen = true;
      Navigator.of(context)
          .push(MaterialPageRoute<void>(
              builder: (_) => TvdeOfferScreen(ride: offer)))
          .then((_) {
        _offerOpen = false;
        _syncNav(); // aceitou → abre já a corrida, sem esperar outro rebuild
      });
    }
  }

  /// [Item F] Auto-abre o fluxo de estafeta APENAS para RETOMAR uma entrega já
  /// ativa (myOrders) — ex.: reabrir a app a meio de uma entrega. As ofertas
  /// NOVAS (availableOrders) já NÃO teleportam: aparecem como overlay sobre o
  /// mapa TVDE (tela única). Ao terminar (back), volta ao modo corridas.
  void _maybeResumeDeliveryFlow() {
    if (!mounted || _deliveryOpen || _activeOpen || _offerOpen) return;
    final tvde = context.read<TvdeDriverStore>();
    if (tvde.ridesOnly ||
        tvde.activeRide != null ||
        tvde.queuedRide != null) {
      return;
    }
    if (context.read<OrderStore>().myOrders.isEmpty) return;
    _openDeliveryFlow();
  }

  void _openDeliveryFlow() {
    if (_deliveryOpen) return;
    _deliveryOpen = true;
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const DriverHomeScreen()))
        .then((_) => _deliveryOpen = false);
  }

  /// Parte 1 (rodada 2) — oferta de entrega/favor a chegar enquanto o motorista
  /// está no mapa TVDE aparece como overlay MAS era SILENCIOSA (ordem 9016).
  /// Juntamos o alerta sonoro/heads-up (canal urgente). Tipo próprio para não
  /// colidir com o roteamento do gate do estafeta. Dedup + dispensa ao sair.
  void _maybeAlertDeliveryOffers(List<OrderModel> offers) {
    final currentIds = <String>{};
    for (final o in offers) {
      currentIds.add(o.id);
    }
    for (final id in _alertedDeliveryOfferIds.toList()) {
      if (!currentIds.contains(id)) {
        IncomingJobAlert.dismiss(id);
        _alertedDeliveryOfferIds.remove(id);
      }
    }
    for (final o in offers) {
      if (!_alertedDeliveryOfferIds.add(o.id)) continue;
      IncomingJobAlert.show(
        id: o.id,
        type: 'tvde_incoming_delivery',
        title: '🛵 Nova entrega/favor!',
        body: 'Toca para abrir e responder.',
        extraPayload: {'orderId': o.id},
      );
    }
  }

  /// Ganhos UNIFICADOS (HOJE/ESTA SEMANA/SEMANA PASSADA/ÚLTIMO ACERTO + extrato
  /// TVDE/entregas/tokens + settlement), da RPC driver_earnings_summary. O
  /// motorista TVDE passa a ver o quadro completo, não só o histórico de corridas.
  void _openEarnings() {
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const GanhosScreen()));
  }

  /// F — suporte (reusa a folha de suporte do delivery: Bora IA + WhatsApp + Email).
  void _openSupport() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const BoraSupportSheet(),
    );
  }

  // F/M4 — relógio de tempo online (sessão).
  void _startOnlineClock() {
    _onlineSince ??= DateTime.now();
    _onlineTicker ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    // Contador de horas TVDE: refresca a cada 5 min enquanto online.
    _conformidadeTicker ??= Timer.periodic(const Duration(minutes: 5), (_) {
      unawaited(_carregarConformidade());
    });
  }

  void _stopOnlineClock() {
    _onlineTicker?.cancel();
    _onlineTicker = null;
    _onlineSince = null;
    _conformidadeTicker?.cancel();
    _conformidadeTicker = null;
  }

  /// Lê `tvde_minha_conformidade`. Em erro (rede, conta sem linha de
  /// motorista) mantém o que havia: é só informação, nunca trava nada.
  Future<void> _carregarConformidade() async {
    try {
      final c = await TvdeConformidadeService.instance.minhaConformidade();
      if (mounted) setState(() => _conformidade = c);
    } catch (e) {
      debugPrint('[TvdeDriverHome] conformidade falhou: $e');
    }
  }

  Future<void> _abrirConformidade() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const TvdeConformidadeScreen()));
    if (mounted) unawaited(_carregarConformidade());
  }

  /// Motivos que o servidor devolveu na pré-verificação — mesmo desenho do
  /// aviso de documento expirado.
  Future<void> _avisarImpedimentos(List<String> motivos) async {
    final abrir = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Não podes ficar online'),
        content: Text(motivos.isEmpty
            ? 'A tua conformidade TVDE tem impedimentos.'
            : motivos.map((m) => '• $m').join('\n')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Agora não')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Ver conformidade')),
        ],
      ),
    );
    if (abrir == true && mounted) await _abrirConformidade();
  }

  /// Cartão de impedimentos (vermelho) ou documentos a caducar em ≤30 dias
  /// (amarelo). Null quando não há nada a dizer.
  Widget? _cartaoAvisosConformidade() {
    final c = _conformidade;
    if (c == null) return null;
    final motivos = (c['motivos'] as List? ?? const []).whereType<Map>().toList();
    final avisos = (c['avisos'] as List? ?? const [])
        .whereType<Map>()
        .where((a) => a['dias'] is num && (a['dias'] as num) <= 30)
        .toList();
    if (motivos.isEmpty && avisos.isEmpty) return null;
    final vermelho = motivos.isNotEmpty;
    final cor = vermelho ? context.tema.erro : const Color(0xFFD97706);
    final texto = vermelho
        ? (motivos.length == 1
            ? 'Conformidade TVDE: ${motivos.first['rotulo'] ?? '1 impedimento'}'
            : 'Conformidade TVDE: ${motivos.length} impedimentos')
        : (avisos.length == 1
            ? '${avisos.first['rotulo'] ?? 'Documento'} caduca em ${(avisos.first['dias'] as num).round()} dias'
            : '${avisos.length} documentos a caducar nos próximos 30 dias');
    return Material(
      color: cor.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(context.tema.raioMd),
      child: InkWell(
        key: const Key('tvde_conformidade_aviso'),
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        onTap: _abrirConformidade,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Icon(vermelho ? Icons.error_outline : Icons.warning_amber_rounded,
                  size: 18, color: cor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(texto,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12.5,
                        color: cor,
                        fontWeight: FontWeight.w700)),
              ),
              Icon(Icons.chevron_right, size: 18, color: cor),
            ],
          ),
        ),
      ),
    );
  }

  String? _onlineElapsedLabel() {
    final since = _onlineSince;
    if (since == null) return null;
    final d = DateTime.now().difference(since);
    final h = d.inHours;
    final m = d.inMinutes % 60;
    return h > 0 ? '${h}h ${m}min' : '${m}min';
  }

  Future<void> _avisarFaltasDaConta() async {
    final conta = await MinhaContaService.carregar();
    if (!mounted) return;
    avisarFaltasAoFicarOnline(context, conta);
  }

  // ── Online toggle (reuso DriverStore + heartbeat + GPS) ────────────────────
  Future<void> _toggleOnline(bool value) async {
    final driverStore = context.read<DriverStore>();
    final id = driverStore.currentDriverId;
    // Declaração em destaque (Google Play) de LOCALIZAÇÃO EM SEGUNDO PLANO —
    // antes de ficar Online (o GPS transmite enquanto Online + app minimizada).
    if (value && !await BackgroundLocationDisclosure.ensureAccepted(context)) {
      return; // Recusou — não fica Online.
    }
    // [Ficha legal · 23/09] Documento expirado = não fica online (Lei
    // 45/2018 rev. 59/2026). O travão verdadeiro é o gatilho no servidor;
    // perguntar antes evita o "verdinho" local com o servidor a recusar.
    if (value) {
      final expirados = await FichaLegalService.documentosExpirados();
      if (!mounted) return;
      if (expirados.isNotEmpty) {
        await _avisarDocumentoExpirado(expirados);
        return;
      }
      // [Conformidade TVDE · Lei 59/2026] Pré-verificação no servidor. Com os
      // interruptores desligados devolve sempre ok=true (e em erro de rede
      // também): só pára aqui quando o SERVIDOR diz que não. Desde 01/11 o
      // alternarOnline do DriverStore também confirma no servidor antes de
      // ficar verde; esta pré-verificação fica porque dá os motivos TVDE um
      // a um (diálogo de impedimentos).
      final pode = await TvdeConformidadeService.instance.podeFicarOnline();
      if (!mounted) return;
      if (pode['ok'] == false) {
        final motivos = (pode['motivos'] as List? ?? const [])
            .map((m) => m is Map
                ? (m['rotulo'] ?? m['codigo'] ?? '').toString()
                : m.toString())
            .where((s) => s.isNotEmpty)
            .toList();
        await _avisarImpedimentos(motivos);
        return;
      }
    }
    if (!mounted) return;
    // [B4 · 01/11/2026] Ao ligar, o servidor decide ANTES de o botão mudar
    // (`prestador_pode_ficar_online` + gatilho `trg_online_so_aprovado`):
    // recusado = frase única, fica offline, sem batimento nem GPS.
    final r = await driverStore.alternarOnline(id, value);
    if (!mounted) return;
    if (!r.ok) {
      if (r.codigo == CodigoOnline.emCurso) return;
      if (r.codigo == CodigoOnline.tvdeBloqueado && r.motivos.isNotEmpty) {
        await _avisarImpedimentos(r.motivos);
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          duration: const Duration(seconds: 6),
          content: Text(r.codigo == CodigoOnline.pedidosAtivos
              ? 'Conclui a corrida atual antes de ficar offline.'
                  .rk(context.tvdeDriverKind)
              : (r.mensagemComFaltas ?? mensagemOnlineRecusado(r.codigo)))));
      // A cache dizia "aprovado" e o servidor não: relê para o portão certo.
      if (r.recusaDaConta) {
        unawaited(context.read<AuthStore>().refreshApprovalStatus());
      }
      return;
    }
    if (value) {
      // Missão m2 (08/11/2026): ficou online — se ainda falta alguma coisa à
      // conta (recibo verde, IBAN…), diz-se numa linha com "Ver". No TVDE
      // isto só avisa: o fiscal não impede as corridas.
      unawaited(_avisarFaltasDaConta());
      // [A] 2026-06-30 — gate MÍNIMO partilhado com o estafeta. Antes o TVDE
      // não tinha gate nenhum. Garante a notificação persistente (best-effort)
      // e oferece o overlay no máximo uma vez. NUNCA bloqueia ir online — o
      // alternarOnline acima já passou; overlay é só um bónus.
      await PermissionGateService.ensureMinimumOnlinePermissions(context);
      if (!mounted) return;
      unawaited(OverlayPermissionGate.maybeOfferOnce(context));
      // [Oferta na hora · 23/09] uma vez: localização "sempre" + bateria.
      await LocalizacaoOnline.pedirUmaVez(context);
      if (!mounted) return;
      await BateriaPorMarca.pedirUmaVez(context); // [24/10/2026]
      if (!mounted) return;
      unawaited(_heartbeat.start());
      // F4B (2026-08-16): registar/renovar o token FCM SEMPRE ao ficar online
      // (regra do Danilo). Idempotente — o PushTokenService deduplica.
      unawaited(PushTokenService.registerForRole('driver'));
      await _startGps();
      _startOfferPoll();
      _startOnlineClock();
      unawaited(_carregarConformidade());
    } else {
      unawaited(_heartbeat.stop());
      _gpsGeracao++; // [07/10] um arranque a meio já não subscreve depois
      await _gps?.cancel();
      _gps = null;
      _stopOfferPoll();
      _stopOnlineClock();
      await _goOfflinePing();
    }
  }

  /// [Uma corrida = uma stream · 05/09] O ecrã de corrida activa avisou que
  /// assumiu (ou largou) o GPS.
  ///
  /// Durante uma corrida ficavam DUAS streams de GPS abertas ao mesmo tempo —
  /// esta (`medium`, 50 m) e a do ecrã de corrida (`bestForNavigation`, 3 m) —
  /// a desenhar o mesmo carro e a gastar bateria a dobrar. Passa a haver uma:
  /// enquanto a corrida está no ecrã, o dono do GPS é ela.
  ///
  /// O aviso só chega DEPOIS de a stream de lá dar a primeira posição, e o ecrã
  /// de corrida assume também o envio da posição ao servidor (mesmos destinos,
  /// mesmos travões, portão de 50 m igual a esta stream). Se o GPS de lá
  /// falhar, o aviso volta a `false` e esta stream reabre.
  void _onCorridaGpsChanged() {
    if (!mounted) return;
    if (tvdeCorridaControlaGps.value) {
      _gps?.cancel();
      _gps = null;
      return;
    }
    // Corrida fechada (ou GPS de lá em baixo): retoma, se ainda estiver online.
    final online = context.read<DriverStore>().currentDriver?.isOnline ?? false;
    if (online && _gps == null) unawaited(_startGps());
  }

  Future<void> _startGps() async {
    // O ecrã da corrida é o dono do GPS agora — abrir aqui uma segunda stream
    // era voltar exactamente ao problema que isto resolve.
    if (tvdeCorridaControlaGps.value) return;
    final geracao = ++_gpsGeracao;
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_eEnc('GPS desativado. Ative a localização para receber corridas.',
              'GPS desativado. Ative a localização para receber corridas e encomendas.')),
          duration: const Duration(seconds: 8),
          action: const SnackBarAction(
            label: 'Ativar',
            onPressed: Geolocator.openLocationSettings,
          ),
        ));
      }
      return;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      return;
    }
    // Ping imediato → aparece já uma linha fresca em driver_locations (fonte do
    // matching TVDE) sem esperar o 1º fix do stream.
    try {
      // Com limite de tempo (2026-08-29): sem ele, se a posicao nunca chegar
      // — e no browser, ou com o pedido de permissao por responder, nunca
      // chega nem rebenta — este `await` fica pendurado e o resto da funcao
      // nunca corre, incluindo o arranque do fluxo de posicao. Mesmo defeito
      // que prendia o ecra do estafeta.
      final first = await Geolocator.getCurrentPosition()
          .timeout(const Duration(seconds: 15));
      _lastPos = first;
      await DriverLocationPingService.instance.ping(
        latitude: first.latitude,
        longitude: first.longitude,
        heading: first.heading.isFinite ? first.heading : null,
        speedKmh: first.speed.isFinite ? first.speed * 3.6 : null,
        isOnline: true,
      );
    } catch (_) {/* o stream cobre o ping seguinte */}

    await _gps?.cancel();
    // [Oferta na hora · 23/09] Serviço em primeiro plano de localização +
    // posição a cada ~15 s mesmo parado. Antes: sem serviço (estrangulado em
    // fundo) e distanceFilter 50 m (parado = zero posições) — o motorista
    // saía do matching a conduzir com a app em fundo. Ver LocalizacaoOnline.
    final definicoes = await LocalizacaoOnline.definicoes(
      titulo: 'Bora — estás online',
      texto: _eEnc('Recebes as corridas na hora, mesmo com a app em fundo.',
          'Recebes as corridas e encomendas na hora, mesmo com a app em fundo.'),
    );
    // [GPS órfão · 07/10] Só o arranque mais recente subscreve (dois arranques
    // sobrepostos deixavam uma subscrição sem dono a escrever posições).
    if (!mounted || tvdeCorridaControlaGps.value || geracao != _gpsGeracao) {
      return;
    }
    _gpsSemServicoPorFundo = gpsLigadoSemServicoPorEstarEmFundo(definicoes);
    final anterior = _gps;
    _gps = null;
    if (anterior != null) unawaited(anterior.cancel());
    _gps = Geolocator.getPositionStream(
      locationSettings: definicoes,
    ).listen((pos) {
      if (!mounted) return;
      // [Item G] bearing (direção de marcha) a partir do delta de posição —
      // roda a seta como no mapa do estafeta. Só quando andou o suficiente para
      // não amplificar ruído de GPS em rotação.
      final prev = _lastPos;
      _lastPos = pos;
      if (prev != null) {
        final moved = Geolocator.distanceBetween(
            prev.latitude, prev.longitude, pos.latitude, pos.longitude);
        if (moved >= 5) {
          var b = Geolocator.bearingBetween(
              prev.latitude, prev.longitude, pos.latitude, pos.longitude);
          if (b < 0) b += 360;
          _bearing = b;
        }
      }
      final store = context.read<DriverStore>();
      store.updateDriverLocation(
          store.currentDriverId, LatLng(pos.latitude, pos.longitude));
      // Alimenta driver_locations por user_id via RPC partilhada (throttle 45s).
      // É a fonte que o tvde_offer_to_next lê para elegibilidade.
      DriverLocationPingService.instance.ping(
        latitude: pos.latitude,
        longitude: pos.longitude,
        heading: pos.heading.isFinite ? pos.heading : null,
        speedKmh: pos.speed.isFinite ? pos.speed * 3.6 : null,
        isOnline: true,
      );
    }, onError: (Object e) {
      // GPS desligado a meio do stream emite LocationServiceDisabledException.
      // Sem este handler, o erro fica por tratar e rebenta o app.
      if (!mounted) return;
      if (e is LocationServiceDisabledException) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_eEnc('GPS desativado. Ative a localização para receber corridas.',
                'GPS desativado. Ative a localização para receber corridas e encomendas.')),
            duration: const Duration(seconds: 8),
            action: const SnackBarAction(
              label: 'Ativar',
              onPressed: Geolocator.openLocationSettings,
            ),
          ),
        );
      }
    });
  }

  /// Marca driver_locations.is_online=false (por user_id) ao ficar offline/logout
  /// — sai do matching de imediato, sem esperar a janela de frescura. Reusa a RPC
  /// partilhada driver_update_location (apenas CHAMADA, não alterada).
  Future<void> _goOfflinePing() async {
    final pos = _lastPos;
    if (pos == null) return; // sem fix prévio: a frescura (janela) já exclui
    try {
      await Supabase.instance.client.rpc('driver_update_location', params: {
        'p_latitude': pos.latitude,
        'p_longitude': pos.longitude,
        'p_is_online': false,
      });
    } catch (_) {/* best-effort */}
  }

  /// F4B (2026-08-16): presença HONESTA. 3 heartbeats falhados (~90s) = o
  /// servidor já nos marcou offline (expire_stale_driver_presence corre a 90s)
  /// — proibido verdinho enganoso: banner vermelho + reconectar.
  void _onServerAckChanged() {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (!_heartbeat.serverAck.value) {
      messenger.showMaterialBanner(MaterialBanner(
        backgroundColor: context.tema.erroTexto,
        content: Text(
          _eEnc('Sem ligação ao servidor — podes não estar a receber corridas.',
              'Sem ligação ao servidor — podes não estar a receber corridas nem encomendas.'),
          style: const TextStyle(color: Colors.white),
        ),
        actions: [
          TextButton(
            onPressed: () => _heartbeat.pingNow(),
            child:
                const Text('TENTAR JÁ', style: TextStyle(color: Colors.white)),
          ),
        ],
      ));
    } else {
      messenger.hideCurrentMaterialBanner();
    }
  }

  Future<void> _avisarDocumentoExpirado(List<String> expirados) async {
    final atualizar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Documento expirado'),
        content: Text(
            'Não podes ficar online com ${expirados.length == 1 ? 'este documento expirado' : 'estes documentos expirados'}: ${expirados.join(', ')}.\n\nAtualiza a validade na tua ficha legal.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Agora não')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Atualizar ficha')),
        ],
      ),
    );
    if (atualizar == true && mounted) {
      await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const FichaLegalFormScreen()));
    }
  }

  void _abrirFiscalizacao() {
    Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const FiscalizacaoScreen()));
  }

  void _logout() {
    _heartbeat.stop();
    _gps?.cancel();
    unawaited(_goOfflinePing());
    context.read<AuthStore>().logout();
  }

  // ── O que queres aceitar? ──────────────────────────────────────────────────
  //
  // Isto era um rádio de duas opções fixas — só corridas, ou corridas mais
  // entregas. Quem acumula quatro papéis via duas linhas e não tinha onde
  // ligar a limpeza nem a lavagem de carros: a categoria estava no ar e o
  // prestador não a via em lado nenhum.
  //
  // Agora a caixa é construída dos papéis REAIS da pessoa, lidos de
  // `user_roles`. Quem tem dois vê dois; quem tem quatro vê quatro. Cada um é
  // um interruptor independente e a escolha fica gravada no servidor.
  Future<void> _openWorkModeSheet() async {
    final papeis = await PapeisDeTrabalhoService.meus();
    if (!mounted) return;

    // Sem papéis de trabalho não há caixa nenhuma a mostrar. Não existe
    // caminho de recurso: a caixa antiga foi APAGADA porque escrevia
    // `drivers.work_mode` à mão, e esse campo passou a ser projecção da
    // preferência. Dois sítios a escrever a mesma verdade é o erro dos
    // gémeos — o menu velho ficou por baixo dos interruptores novos a dizer
    // a mesma coisa duas vezes, e o Danilo apanhou-o no ecrã a 2026-08-28.
    if (papeis.isEmpty) return;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CaixaDePapeis(iniciais: papeis),
    );
  }


  @override
  Widget build(BuildContext context) {
    // [17/10/2026 · cancelamento tardio] Toque numa mensagem do painel
    // (push `admin_message`, ex.: compensação de cancelamento) abre o ecrã de
    // notificações. Estava só nas homes da entrega e do parceiro — o motorista
    // só de TVDE nunca o ligava. Idempotente.
    NotificationService.setupBroadcastDeepLink(context);
    // Dispara a navegação reativa sempre que o store muda.
    context.watch<TvdeDriverStore>();
    // [Item F] Ofertas de entrega/favor (OrderStore) aparecem como overlay SOBRE
    // este mapa (tela única). O auto-open fica só para retomar entrega ativa.
    final deliveryOffers = context.watch<OrderStore>().availableOrders;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncNav();
      _maybeResumeDeliveryFlow();
      _maybeAlertDeliveryOffers(deliveryOffers);
    });

    final status = context.watch<AuthStore>().currentDriverStatus;
    // [O4 · 01/11/2026] A mesma regra do ecrã das entregas: sem aprovação,
    // nenhum botão Online.
    if (!mostraInterruptorOnline(status)) {
      return _GateScreen(status: status, onLogout: _logout);
    }

    final isOnline =
        context.select<DriverStore, bool>((d) => d.currentDriver?.isOnline ?? false);
    final LatLng? locLl =
        context.select<DriverStore, LatLng?>((d) => d.currentDriver?.location);
    final gmaps.LatLng? mePos =
        locLl == null ? null : gmaps.LatLng(locLl.latitude, locLl.longitude);
    // [Perf] Este ecrã fica MONTADO por baixo quando a corrida ativa é aberta
    // com Navigator.push. Continuar a animar a câmara de um mapa invisível é
    // trabalho puro no platform channel e roubava frames ao mapa que está à
    // frente. Só segue a câmara quando esta rota é a de cima.
    final isTopRoute = ModalRoute.of(context)?.isCurrent ?? true;
    if (mePos != null && isTopRoute) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _followCamera(mePos));
    }

    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
        title: const Text('Bora Motorista'),
        actions: [
          // SALTAR ENTRE PAPEIS (2026-08-29): o Danilo tinha de sair da app e
          // voltar a entrar para passar de motorista a lavador.
          IconButton(
            icon: const Icon(Icons.work_outline),
            tooltip: 'Trabalhar noutra coisa',
            onPressed: () => abrirTrocaDePapel(context),
          ),
          // [Item F] Removido o atalho separado de "Entregas" — as ofertas de
          // entrega/favor agora aparecem como overlay no próprio mapa (tela única).
          // [Reserva agendada 2026-08-19] A AGENDA — as corridas marcadas dele.
          // Badge com o número para ele ver de relance que tem trabalho hoje.
          IconButton(
            tooltip: 'Agenda',
            onPressed: _openAgenda,
            icon: Builder(builder: (_) {
              final n = context.watch<TvdeDriverStore>().agenda.length;
              final icone = const Icon(Icons.event_note);
              if (n == 0) return icone;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  icone,
                  Positioned(
                    right: -4,
                    top: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: context.tema.nota,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$n',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              );
            }),
          ),
          IconButton(
            tooltip: 'Mostrar à autoridade',
            onPressed: _abrirFiscalizacao,
            icon: const Icon(Icons.local_police_outlined),
          ),
          // Missão m2 (08/11/2026): tudo o que a conta precisa, num sítio.
          IconButton(
            key: const Key('tvde_minha_conta'),
            tooltip: 'A minha conta',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const MinhaContaScreen())),
            icon: const Icon(Icons.fact_check_outlined),
          ),
          IconButton(
            key: const Key('tvde_conformidade_entrada'),
            tooltip: 'Conformidade TVDE',
            onPressed: _abrirConformidade,
            icon: const Icon(Icons.verified_user_outlined),
          ),
          IconButton(
            tooltip: 'Ganhos',
            onPressed: _openEarnings,
            icon: const Icon(Icons.bar_chart),
          ),
          IconButton(
            tooltip: 'Preferências',
            onPressed: _openWorkModeSheet,
            icon: const Icon(Icons.tune),
          ),
          IconButton(
            tooltip: 'Suporte',
            onPressed: _openSupport,
            icon: const Icon(Icons.help_outline),
          ),
          IconButton(
            tooltip: 'Sair',
            onPressed: _logout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      // Estilo Uber Driver: mapa em tela cheia com a posição própria + cartão de
      // estado/toggle flutuante. O cartão vive num Stack por CIMA do mapa, logo
      // renderiza SEMPRE (mesmo que a platform view do GoogleMap demore) — é o
      // fallback defensivo contra tela sem controlo.
      body: Column(
        children: [
          // [10/10/2026] O que pode calar a oferta (volume do alarme, canal,
          // "Não incomodar"…) + "Corrigir". Por cima do mapa e fora do
          // Stack, para nunca tapar a oferta de entrega nem os botões.
          AvisoToqueBanner(
            ativo: isOnline,
            margem: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          ),
          // Missão m2 (08/11/2026): a barra fina "Falta: …" (comprovativo,
          // NIF, IBAN, dívida…) no lugar do aviso só do comprovativo. Nunca
          // com uma oferta à vista.
          if (deliveryOffers.isEmpty)
            const BarraFaltaConta(margem: EdgeInsets.fromLTRB(12, 4, 12, 4)),
          Expanded(
            child: Stack(
              children: [
                gmaps.GoogleMap(
                  initialCameraPosition: gmaps.CameraPosition(
                    target: mePos ?? _guardaCenter,
                    zoom: 14.5,
                  ),
                  myLocationEnabled: _driverArrowIcon == null,
                  myLocationButtonEnabled: false,
                  zoomControlsEnabled: false,
                  compassEnabled: true,
                  mapToolbarEnabled: false,
                  onMapCreated: (c) {
                    _mapController = c;
                    if (mePos != null) {
                      _lastCameraTarget = mePos;
                      c.moveCamera(gmaps.CameraUpdate.newLatLng(mePos));
                    }
                  },
                  markers: (mePos == null || _driverArrowIcon == null)
                      ? <gmaps.Marker>{}
                      : {
                          // [Item G] Seta verde rotativa (paridade com o estafeta) —
                          // sem o pino azul grande. Enquanto o ícone não carrega, a
                          // bolinha nativa (myLocationEnabled) marca a posição.
                          gmaps.Marker(
                            markerId: const gmaps.MarkerId('me'),
                            position: mePos,
                            rotation: _bearing,
                            icon: _driverArrowIcon!,
                            anchor: const Offset(0.5, 0.5),
                            flat: true,
                          ),
                        },
                ),
                if (mePos == null) const _LocatingBanner(),
                // [Oferta sobreposta 20/09] O cartão da oferta ANTECIPADA de reserva
                // saiu daqui. Vivia só neste mapa e a 20/09 ficou tapado pelo ecrã
                // da corrida activa — o Danilo ouviu o toque e não teve onde
                // aceitar. Agora desenha-se por cima de qualquer ecrã, no
                // `TvdeOfferOverlayHost` (main.dart), com o mesmo cartão.
                // [Item G] Botão centralizar (paridade com o estafeta) — recentra na
                // posição do motorista e volta ao zoom de navegação.
                // [Ficha legal · 23/09] Sempre à vista no mapa (é aqui que o
                // motorista está quando o mandam parar), não escondido num menu.
                Positioned(
                  left: 16,
                  top: MediaQuery.of(context).size.height * 0.55,
                  child: FloatingActionButton.extended(
                    heroTag: 'tvde_fiscalizacao',
                    backgroundColor: context.tema.superficie,
                    foregroundColor: context.tema.texto,
                    onPressed: _abrirFiscalizacao,
                    icon: const Icon(Icons.local_police_outlined),
                    label: const Text('Mostrar à autoridade'),
                  ),
                ),
                if (mePos != null)
                  Positioned(
                    right: 16,
                    top: MediaQuery.of(context).size.height * 0.55,
                    // Missão m2 · bloco 4: 48 px, à direita, zona do polegar.
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: FloatingActionButton(
                      key: const Key('tvde_map_recenter'),
                      heroTag: 'tvde_map_recenter',
                      backgroundColor: context.tema.acao,
                      foregroundColor: context.tema.sobreAcao,
                      onPressed: () {
                        final c = _mapController;
                        if (c == null) return;
                        _lastCameraTarget = mePos;
                        c.animateCamera(
                            gmaps.CameraUpdate.newLatLngZoom(mePos, 15.5));
                      },
                      child: const Icon(Icons.my_location),
                    ),
                    ),
                  ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: SafeArea(
                    // Missão m2 · bloco 3: com a faixa do trabalho em curso à
                    // vista, o painel (e o interruptor) sobe — nunca fica tapado.
                    child: ValueListenableBuilder<double>(
                      valueListenable: AtalhoTrabalhoEmCurso.alturaOcupada,
                      builder: (context, faixa, painel) => Padding(
                        padding: EdgeInsets.only(bottom: faixa),
                        child: painel,
                      ),
                      child: _OnlinePanel(
                      isOnline: isOnline,
                      encomendasLigadas: _encomendasLigadas,
                      todayEarnCents:
                          context.read<TvdeDriverStore>().todayEarnCents,
                      avgRating: context
                          .select<DriverStore, double?>((d) => d.currentDriver?.avgRating),
                      ratingsCount: context.select<DriverStore, int>(
                          (d) => d.currentDriver?.ratingsCount ?? 0),
                      onlineLabel: isOnline ? _onlineElapsedLabel() : null,
                      onChanged: _toggleOnline,
                      avisoConformidade: _cartaoAvisosConformidade(),
                      horasServico: _conformidade == null
                          ? null
                          : TvdeHorasServicoCard.fromConformidade(_conformidade!),
                    ),
                    ),
                  ),
                ),
                // [Item F] Ofertas de entrega/favor SOBRE o mapa TVDE (tela única) —
                // sem ícone separado nem teleporte automático; toca para aceitar no
                // fluxo de estafeta provado (com contagem + som).
                if (deliveryOffers.isNotEmpty)
                  Positioned(
                    left: 16,
                    right: 16,
                    top: 12,
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: _openDeliveryFlow,
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: context.tema.marca,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: const [
                              BoxShadow(
                                  color: Colors.black26,
                                  blurRadius: 8,
                                  offset: Offset(0, 2)),
                            ],
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.delivery_dining, color: context.tema.sobreMarca),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      deliveryOffers.length == 1
                                          ? 'Nova oferta de entrega/favor'
                                          : '${deliveryOffers.length} ofertas de entrega/favor',
                                      style: TextStyle(
                                          color: context.tema.sobreMarca,
                                          fontWeight: FontWeight.w700),
                                    ),
                                    const Text('Toca para ver e aceitar',
                                        style: TextStyle(
                                            color: Colors.white70, fontSize: 12)),
                                  ],
                                ),
                              ),
                              Icon(Icons.chevron_right, color: context.tema.sobreMarca),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Cartão flutuante de estado + toggle online/offline (estilo Uber Driver).
class _OnlinePanel extends StatelessWidget {
  const _OnlinePanel({
    required this.isOnline,
    this.encomendasLigadas = false,
    required this.todayEarnCents,
    required this.avgRating,
    required this.ratingsCount,
    required this.onlineLabel,
    required this.onChanged,
    this.avisoConformidade,
    this.horasServico,
  });
  final bool isOnline;

  /// [21/10 · A1 r1] Com as encomendas ligadas a frase diz "corridas e encomendas".
  final bool encomendasLigadas;
  String _eEnc(String sem, String com) => encomendasLigadas ? com : sem;
  final int todayEarnCents;
  final double? avgRating;
  final int ratingsCount;
  final String? onlineLabel;
  final ValueChanged<bool> onChanged;

  /// [Conformidade TVDE] Cartão de impedimentos / documentos a caducar.
  final Widget? avisoConformidade;

  /// [Conformidade TVDE] Contador de horas nas últimas 24 h (informativo).
  final Widget? horasServico;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.all(Spacing.md),
      padding:
          const EdgeInsets.symmetric(horizontal: Spacing.lg, vertical: Spacing.md),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        boxShadow: const [
          BoxShadow(color: Color(0x1F000000), blurRadius: 16, offset: Offset(0, -2)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 2026-09-05: era um cartão desenhado aqui que só somava corridas.
          // Passa a ser o cartão partilhado pelos quatro ecrãs de casa, com o
          // total do dia de todos os papéis (`meu_ganho_ao_vivo`).
          GanhoDeHojeCard(valorInicialCents: todayEarnCents),
          // F/M14 + M4 — avaliação média recebida + tempo online do dia (sessão).
          const SizedBox(height: Spacing.sm),
          Row(
            children: [
              Icon(Icons.star, size: 16, color: context.tema.nota),
              const SizedBox(width: 4),
              Text(
                (avgRating != null && avgRating! > 0)
                    ? '${avgRating!.toStringAsFixed(1)} · $ratingsCount avaliações'
                    : 'Sem avaliações ainda',
                style: TextStyle(
                    fontSize: 12.5,
                    color: context.tema.textoSecundario,
                    fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              if (onlineLabel != null) ...[
                Icon(Icons.timer_outlined,
                    size: 16, color: context.tema.marcaTexto),
                const SizedBox(width: 4),
                Text('Online há $onlineLabel',
                    style: TextStyle(
                        fontSize: 12.5,
                        color: context.tema.marcaTexto,
                        fontWeight: FontWeight.w700)),
              ],
            ],
          ),
          if (horasServico != null) ...[
            const SizedBox(height: Spacing.sm),
            horasServico!,
          ],
          if (avisoConformidade != null) ...[
            const SizedBox(height: Spacing.sm),
            avisoConformidade!,
          ],
          const SizedBox(height: Spacing.md),
          Row(
            children: [
          Icon(isOnline ? Icons.local_taxi : Icons.local_taxi_outlined,
              size: 32,
              color: isOnline ? context.tema.marcaTexto : context.tema.textoSuave),
          const SizedBox(width: Spacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(isOnline ? 'Estás online' : 'Estás offline',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: context.tema.texto)),
                Text(
                  isOnline
                      ? _eEnc('À espera de corridas de passageiros.',
                          'À espera de corridas e encomendas.')
                      : _eEnc('Fica online para receber corridas.',
                          'Fica online para receber corridas e encomendas.'),
                  style: TextStyle(color: context.tema.textoSecundario, fontSize: 12.5),
                ),
              ],
            ),
          ),
          Switch(
            value: isOnline,
            activeColor: context.tema.marca,
            onChanged: onChanged,
          ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Chip "a localizar" no topo enquanto não há 1º fix de GPS.
class _LocatingBanner extends StatelessWidget {
  const _LocatingBanner();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          margin: const EdgeInsets.all(Spacing.md),
          padding: const EdgeInsets.symmetric(
              horizontal: Spacing.lg, vertical: Spacing.sm),
          decoration: BoxDecoration(
            color: context.tema.superficie,
            borderRadius: BorderRadius.circular(999),
            boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 8)],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: Spacing.sm),
              Text('A obter a tua localização…',
                  style: TextStyle(color: context.tema.textoSecundario, fontSize: 13)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ecrã de espera quando o motorista ainda não foi aprovado (ou foi rejeitado).
class _GateScreen extends StatelessWidget {
  const _GateScreen({required this.status, required this.onLogout});
  final DriverStatus status;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final rejected = status == DriverStatus.rejected;
    return Scaffold(
      backgroundColor: context.tema.fundo,
      body: SafeArea(
        // [26/10/2026] Rola: a lista do que falta pode não caber no ecrã.
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Spacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(rejected ? Icons.cancel : Icons.hourglass_top,
                    size: 72,
                    color: rejected ? context.tema.erro : context.tema.marcaTexto),
                const SizedBox(height: Spacing.lg),
                Text(
                  rejected ? 'Candidatura rejeitada' : 'Candidatura em análise',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: context.tema.texto),
                ),
                const SizedBox(height: Spacing.sm),
                Text(
                  rejected
                      ? 'A tua candidatura a motorista de passageiros foi rejeitada. Contacta o suporte.'
                      : 'Vamos rever a tua candidatura a motorista de passageiros. Avisamos-te assim que for aprovada.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.tema.textoSecundario),
                ),
                const SizedBox(height: Spacing.xl),
                // [26/10/2026 · missão docs-reenvio-26-10] O que falta, com o
                // envio ali mesmo: os documentos da conta (a mesma regra do
                // painel do estafeta) e a conformidade TVDE (os impedimentos
                // que o servidor calcula, com o botão para a Conformidade).
                if (status == DriverStatus.pending) ...[
                  const EstafetaDocumentosEmFalta(mostrarTudoEmOrdem: false),
                  const SizedBox(height: Spacing.md),
                  const TvdeConformidadeEmFalta(),
                  const SizedBox(height: Spacing.xl),
                ],
                // [Ficha legal · 23/09] Adiantar a ficha enquanto espera: é o
                // que vai mostrar à autoridade no primeiro dia de trabalho.
                if (!rejected)
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const FichaLegalFormScreen())),
                    icon: const Icon(Icons.badge_outlined),
                    label: const Text(
                        'Preencher a ficha legal (IMT, seguro, inspeção)'),
                  ),
                TextButton(onPressed: onLogout, child: const Text('Sair')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
