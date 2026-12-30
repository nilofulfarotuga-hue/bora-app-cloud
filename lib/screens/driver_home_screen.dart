import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' hide LatLng;
import 'package:vibration/vibration.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../auth/auth_store.dart';
import '../config/app_colors.dart';
import '../widgets/rota_semanal_oferta_card.dart';
import '../widgets/order_edit/driver_order_edit_notice.dart';
import '../services/compra_rascunho_service.dart';
import '../services/ativos_estafeta_service.dart';
import '../services/fila_estafeta.dart';
import '../widgets/fila_estafeta_widgets.dart';
import '../services/viagem_service.dart';
import '../widgets/viagem_widgets.dart';
import '../widgets/porta_certa_estafeta.dart';
import '../widgets/background_location_disclosure.dart';
import '../widgets/cliente_nome_destaque.dart';
import '../widgets/bora_support_fab.dart';
import '../widgets/cancel_blocked_pickup_sheet.dart';
import '../widgets/payments/loja_pagamento.dart';
import '../widgets/payments/conta_curta_dinheiro_texto.dart';
import '../utils/conta_curta_dinheiro.dart' show avisoCodigoPagoOnline;
import '../utils/estafeta_ve_total.dart';
import '../utils/favor_passos.dart';
import '../widgets/favor_passos_card.dart';
import '../widgets/bora/bora_bottom_action_bar.dart';
import 'package:url_launcher/url_launcher.dart';
import '../utils/constants.dart';
import '../utils/map_utils.dart';
import 'support_chat_screen.dart';

import '../models/falha_de_acao.dart';
import '../models/chat_message.dart';
import '../models/driver_model.dart';
import '../models/online_resultado.dart';
import '../models/order_model.dart';
import '../utils/mensagem_online_recusado.dart';
import '../services/driver_location_ping_service.dart';
import '../services/preco_balcao.dart';
import '../services/estafeta_premios_service.dart';
import '../utils/premio_checkin_linha.dart';
import '../services/navigation_service.dart';
import '../services/heartbeat_service.dart';
import '../services/bateria_por_marca.dart';
import '../services/localizacao_online.dart';
import '../services/notification_service.dart';
import '../services/permission_gate_service.dart';
import '../services/push_token_service.dart';
import '../services/sound_service.dart';
import '../services/talao_pendente_service.dart';
import '../services/web_presence.dart';
import '../widgets/driver_web_cards.dart';
import '../widgets/driver_push_warning_card.dart';
import '../widgets/aviso_toque_banner.dart';
import '../widgets/notification_bell.dart';
import '../stores/driver_store.dart';
import '../stores/order_store.dart';
import '../stores/session_store.dart';
import '../widgets/chat_bubble_button.dart';
import 'chat_screen.dart';
import '../widgets/oferta_resumo_estafeta.dart';
import '../widgets/entrega_marcada_estafeta.dart';
import 'driver/ajuda_estafeta_screen.dart' show BotaoAjudaEstafeta;
import '../widgets/trocar_de_papel.dart';
import '../widgets/driver_fiscal_card.dart';
import '../widgets/estafeta_documentos_em_falta.dart';
import '../widgets/driver/topo_estafeta.dart';
import '../services/role_switch_helper.dart';
import '../services/tvde_visibilidade.dart';
import 'driver_map_screen.dart';
import 'driver_order_action_helper.dart';
import '../widgets/bora/maior_18.dart';
import '../widgets/verificacao_idade_sheet.dart';
import '../l10n/bora_lang.dart';
import '../l10n/tr.dart';
import 'prestador/conta_suspensa_screen.dart';
import '../services/minha_conta_service.dart';
import '../widgets/barra_falta_conta.dart';
import '../widgets/atalho_trabalho_em_curso.dart';
import '../utils/pedido_agendado.dart';
// M10 2.14 iii (09/11/2026): preços no formato de Portugal ("2,50 €"),
// só a forma de mostrar — os valores são os mesmos.
import '../utils/euros.dart';
import '../config/bora_tema.dart';

class DriverHomeScreen extends StatefulWidget {
  const DriverHomeScreen({
    super.key,
    this.dentroDaBarra = false,
    this.aoAbrirGanhos,
    this.aoAbrirPedidos,
  });

  /// Bloco F (10/11/2026): `true` quando é o separador "Início" do
  /// [DriverMainScreen]. A barra de baixo já sobe a altura da faixa do
  /// trabalho em curso, por isso o cartão do Online não a soma outra vez.
  final bool dentroDaBarra;

  /// app-15-11: dentro da barra, o toque em "Ganhos de hoje" salta para o
  /// separador Ganhos em vez de abrir outro ecrã de Ganhos por cima.
  final VoidCallback? aoAbrirGanhos;

  /// topo-estafeta-uber (08/12/2026): "Última entrega" → "VER ATIVIDADE"
  /// salta para o separador Pedidos (histórico).
  final VoidCallback? aoAbrirPedidos;

  @override
  State<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends State<DriverHomeScreen>
    with WidgetsBindingObserver {
  Set<String> _knownOrderIds = {};
  // BUG 36: dedupe — cobre race entre realtime e refresh manual que dispara
  // _handleNewOrders 2× em <100ms para o mesmo order.id. Limpa ao sair de
  // callingDriver (aceite, rejeitado, expirado).
  final Set<String> _alreadyAlertedOrderIds = <String>{};
  // BUG H6 — Pedidos descartados localmente por chegarem com offer já vencida.
  // NÃO chamar onReject() (dispatch re-atribuiria → loop infinito). Apenas
  // remove do destaque/som local até backend re-atribuir a outro driver ou
  // limpar o offer. Limpa quando o pedido sai de callingDriver.
  final Set<String> _dismissedExpiredOrderIds = <String>{};
  bool _isShowingDialog = false;
  // ID of the offer currently visible in _showNewOrderDialog (null when none).
  // Used to discard duplicate stream re-emissions for the same offer and to
  // provide log context when a second offer event is dropped while the first
  // is still on screen. Cleared when the dialog closes.
  String? _lastOfferedOrderId;
  // [07/10/2026] A mesma oferta = mesmo pedido E mesmo prazo. Quando o despacho
  // volta a oferecer o MESMO pedido (só um estafeta ligado), o prazo é novo e o
  // cartão + som em loop têm de voltar (antes ficava calado: McDonald's 06/10).
  String? _lastOfferedKey;
  final Set<String> _alertedOfferKeys = <String>{};
  static String _offerKey(OrderModel o) =>
      '${o.id}|${o.driverOfferExpiresAt?.millisecondsSinceEpoch ?? ''}';
  String? _currentShowingOrderId;
  String? _highlightedOrderId;
  final SoundService _soundService = SoundService();
  final HeartbeatService _heartbeatService = HeartbeatService();
  final Set<String> _processingOrderIds = {};
  StreamSubscription<Position>? _positionSubscription;

  /// [GPS em fundo · 07/10] O GPS "online" foi ligado sem serviço em primeiro
  /// plano só porque a app estava em fundo — religa-se ao voltar à frente.
  bool _gpsSemServicoPorFundo = false;
  int _gpsGeracao = 0;
  OrderStore? _orderStore; // held so we can remove the listener in dispose

  /// GPS position obtained via getCurrentPosition() at startup.
  /// Used as the idle-map initial camera center so the map opens on the
  /// driver's real location instead of the default fallback.
  LatLng? _initialGpsCenter;

  /// Missão m2 · bloco 4: o mapa ocioso, para o botão de centrar.
  GoogleMapController? _mapaOciosoCtrl;

  /// [ronda 04/10 · #2] Este ecrã foi aberto POR CIMA do ecrã TVDE (que fica
  /// vivo por baixo, com o seu fluxo de GPS a alimentar a mesma DriverStore
  /// e a mesma RPC de posição). Nesse caso não se abre um segundo fluxo de
  /// GPS aqui — um só. O batimento já é partilhado (HeartbeatService).
  bool _porCimaDoTvde = false;

  @override
  void initState() {
    super.initState();
    ViagemService.atual.addListener(_viagemMudou);
    // Adenda 1 (14/11/2026): a fila lembra-se do pedido em curso depois de a
    // app reiniciar; as compras a meio (rascunho no telemóvel) contam.
    unawaited(CompraRascunhoService.reenviarPendentes().then((_) async {
      if (await FilaEstafeta.carregarMemoria() && mounted) setState(() {});
    }));
    // Só o ecrã TVDE empurra este ecrã; na raiz (_RootNavigator) não há
    // nada por baixo para voltar.
    // E só conta se já estava online ao abrir (então o TVDE já tem o seu
    // fluxo de GPS ligado); quem fica online aqui dentro abre o fluxo daqui.
    _porCimaDoTvde = (Navigator.maybeOf(context)?.canPop() ?? false) &&
        (context.read<DriverStore>().currentDriver?.isOnline ?? false);
    // BUG 3: observe app lifecycle to re-run safety net on resume
    // (apanha admin approve/ban/delete enquanto app esteve em background).
    WidgetsBinding.instance.addObserver(this);
    // M1 08/11/2026: fotos de talão que ficaram no telemóvel (sem rede ou app
    // fechada) sobem sozinhas — já e de 60 em 60 s. Idempotente.
    TalaoPendenteService.iniciarReenvioAutomatico();
    // 15/12/2026 (estafeta-sem-total): lê o interruptor do painel; ligado,
    // redesenha com o total do cliente (desligado por defeito).
    unawaited(carregarEstafetaVeTotalCliente().then((ve) {
      if (ve && mounted) setState(() {});
    }));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      // ── FIX: Ensure DriverStore has the current driver configured.
      // On session restore (app restart, hot reload), AuthStore restores
      // currentDriver from SharedPreferences but nobody calls
      // configurePrimaryDriver on DriverStore. This leaves _primaryDriverId
      // as 'driver-main' and _drivers empty, causing getDriverById to
      // return null and availableOrders to return an empty list.
      //
      // This sync runs once on screen init and is idempotent — if the
      // driver is already configured, configurePrimaryDriver just updates.
      _ensureDriverConfigured();

      // BUG E (sessão exec 2026-05-12) — defensive register driver_push_tokens.
      // Garante registo mesmo se driver_login_screen.saveTokenForDriver falhou
      // por timing (FCM token ainda não obtido) ou se app abriu já logged-in
      // (skip login flow). Idempotente via _lastRegisteredToken cache.
      Future.microtask(() {
        if (!mounted) return;
        PushTokenService.registerForRole('driver');
      });

      // [A] 2026-06-30 — overlay 100% opcional + gate ÚNICO partilhado com o
      // TVDE. Oferece a permissão NO MÁXIMO uma vez na vida (escolha
      // persistida); nunca abre as Definições sozinho e nunca bloqueia. Em
      // telemóveis fracos (onde a definição surge "Recurso não disponível")
      // deixa de haver nag — os pedidos chegam pela notificação persistente.
      Future<void>.delayed(const Duration(seconds: 2), () async {
        if (!mounted) return;
        await OverlayPermissionGate.maybeOfferOnce(context);
      });

      // Sessão 2026-05-22 — se driver já está Online (re-abertura da app)
      // verificar silenciosamente as 3 permissões críticas. Se utilizador
      // revogou alguma nas Definições enquanto a app esteve fechada, mostrar
      // banner accionável a abrir o gate completo.
      Future<void>.delayed(const Duration(seconds: 3), () async {
        if (!mounted) return;
        final driver = context.read<DriverStore>().currentDriver;
        if (driver?.isOnline != true) return;
        final ok = await PermissionGateService.areAllGranted();
        if (ok || !mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 8),
            backgroundColor: Colors.orange.shade800,
            content: Text(
              '⚠️ Faltam permissões para receber pedidos em background.'.tr,
            ),
            action: SnackBarAction(
              label: 'CORRIGIR'.tr,
              textColor: Colors.white,
              onPressed: () async {
                if (!mounted) return;
                await PermissionGateService.ensureDriverOnlinePermissions(
                    context);
              },
            ),
          ),
        );
      });

      // FASE 1: arranca heartbeat + overlay standby se driver já está online
      // (re-abertura do app, restore session). Toggle handlers tratam transições.
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (!mounted) return;
        final driver = context.read<DriverStore>().currentDriver;
        if (driver?.isOnline == true) {
          unawaited(_heartbeatService.start());
          // Pre-inicializar overlay em foreground — o driver pode sair da app
          // imediatamente após abrir e receber ofertas em background.
          NotificationService.instance.initDriverStandbyOverlay().ignore();
          // [24/10/2026] Botão ligado mas o serviço de fundo morreu (o
          // telemóvel adormeceu a app): religa-o, e explica uma vez como tirar
          // a Bora da poupança de bateria, conforme a marca do telemóvel.
          unawaited(context.read<DriverStore>().garantirServicoDeFundo());
          unawaited(BateriaPorMarca.pedirUmaVez(context));
        }
      });

      // Safety net: if admin has banned/suspended/removed this driver while
      // the session was alive, force a clean exit on next app foreground.
      // Edge Function admin-force-driver-logout already handles the active
      // session, but we may also have a banned/deleted driver who never
      // received a force_logout (e.g. ban without logout step).
      _enforceEffectiveStatus();

      // Attach a store listener so _handleNewOrders runs exactly once per
      // store change — not on every build frame. This prevents stale closure
      // accumulation from addPostFrameCallback inside build().
      _orderStore = context.read<OrderStore>();
      _orderStore!.addListener(_onOrderStoreChanged);
      _orderStore!.loadOrders();
      // Seed with current state in case orders already exist.
      _onOrderStoreChanged();

      // [Estafeta web 2026-09-16] Aviso da Edge notify-driver-assigned
      // (pedido atribuído/reservado/retirado) → relê os pedidos já.
      NotificationService.driverOrdersReload = (_) {
        if (mounted) _orderStore?.loadOrders(force: true);
      };
    });
    // [Estafeta web 2026-09-16] O servidor pôs-nos offline enquanto a página
    // esteve escondida (iPhone bloqueado): pergunta em vez de religar.
    _heartbeatService.serverMarkedOffline.addListener(_onServerMarkedOffline);
    _startIdleLocationTracking();
    _fetchInitialGpsCenter();
  }

  bool _aPerguntarVoltarOnline = false;

  Future<void> _onServerMarkedOffline() async {
    if (!_heartbeatService.serverMarkedOffline.value) return;
    if (!mounted || _aPerguntarVoltarOnline) return;
    _aPerguntarVoltarOnline = true;
    try {
      final voltar = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text('Ficaste desligado'.tr),
          content: Text(
            'Enquanto a Bora esteve fechada, o sistema pôs-te offline e deixaste de receber pedidos.\n\nQueres voltar a ficar online?'.tr,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('Ficar offline'.tr),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text('Voltar a ficar online'.tr),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (voltar == true) {
        await _heartbeatService.resumeAfterUserConfirmed();
      } else {
        context.read<OrderStore>().toggleDriverAvailability(false);
        unawaited(HeartbeatService.pararTodos());
        _gpsGeracao++; // [07/10] um arranque a meio já não subscreve depois
        await _positionSubscription?.cancel();
        _positionSubscription = null;
      }
    } finally {
      _aPerguntarVoltarOnline = false;
    }
  }

  /// [Estafeta web 2026-09-16] No navegador, sem localização não se fica
  /// online: o dispatch escolhe pela distância à loja. Mensagem clara em
  /// PT-PT e o botão fica como estava.
  Future<bool> _garantirLocalizacaoWeb() async {
    try {
      var perm = await Geolocator.checkPermission()
          .timeout(const Duration(seconds: 5), onTimeout: () => LocationPermission.denied);
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission()
            .timeout(const Duration(seconds: 60), onTimeout: () => LocationPermission.denied);
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
              'Sem localização não podes ficar online. Permite a localização no navegador (cadeado ao lado do endereço) e tenta de novo.'.tr,
            ),
            duration: const Duration(seconds: 8),
          ));
        }
        return false;
      }
      return true;
    } catch (e) {
      debugPrint('[DriverHome] localização web: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Não foi possível obter a localização. Tenta de novo.'.tr),
        ));
      }
      return false;
    }
  }

  /// [Estafeta web 2026-09-16] Botão "Ativar notificações" (só web): pede a
  /// permissão do navegador a partir de um toque e regista o token web.
  Future<void> _ativarNotificacoesWeb() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context.read<DriverStore>().registarPushAposToque();
      await PushTokenService.registerForRole('driver');
      final perm = WebPresence.instance.notificationPermission;
      if (!mounted) return;
      setState(() {});
      messenger.showSnackBar(SnackBar(
        content: Text(perm == 'granted'
            ? 'Notificações ativadas neste aparelho.'.tr
            : 'As notificações não ficaram ativas. Verifica a permissão do navegador.'.tr),
      ));
    } catch (e) {
      debugPrint('[DriverHome] ativar notificações web: $e');
      messenger.showSnackBar(SnackBar(
        content: Text('Não foi possível ativar as notificações. Tenta de novo.'.tr),
      ));
    }
  }

  /// BUG 3: re-run safety net + approval refresh when app comes to
  /// foreground. Apanha admin approve/ban/delete que aconteceu enquanto
  /// app esteve em background, sem precisar de logout-login completo.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed && mounted) {
      _enforceEffectiveStatus();
      // M1 08/11/2026: voltou a rede/app → tenta já os talões pendentes.
      unawaited(TalaoPendenteService.reenviarPendentes());
      // Safety net: garante heartbeat ligado no resume (idempotente).
      final driver = context.read<DriverStore>().currentDriver;
      if (driver?.isOnline == true) {
        unawaited(_heartbeatService.start());
        unawaited(context.read<DriverStore>().garantirServicoDeFundo()); // [24/10/2026]
        // [GPS em fundo · 07/10] Ligado em fundo sem serviço → religa à frente.
        if (_gpsSemServicoPorFundo && _positionSubscription != null) {
          unawaited(_startIdleLocationTracking());
        }
      }
    }
    // 2026-05-20 — NÃO parar heartbeat em paused/detached enquanto driver
    // está Online. O BoraForegroundService detém WAKE_LOCK + mantém o processo
    // vivo, o Timer.periodic(30s) continua a disparar e os pings continuam
    // a chegar ao Supabase. Parar aqui causava mark-stale-drivers-offline
    // (>90s sem ping) → estafeta ficava offline em background e perdia ofertas.
    // Stop legítimo só via toggle Offline, logout ou dispose() do screen.
  }

  /// Sessão 2026-05-22 — Gate Uber/Glovo: força concessão das 3 permissões
  /// críticas (notif + overlay + battery) ANTES de deixar o estafeta ficar
  /// Online. Sem isto, o overlay de novo pedido nunca aparece em background
  /// e o utilizador perde pedidos sem perceber porquê.
  ///
  /// Going OFFLINE: sem gate (mantém comportamento simples + snackbar para
  /// activeAssignments). Going ONLINE: gate primeiro; se algo falhar,
  /// snackbar e mantém Switch em offline.
  Future<void> _handleOnlineToggle(bool value) async {
    final orderStore = context.read<OrderStore>();
    // Going OFFLINE: comportamento legacy (sem gate de permissões).
    if (!value) {
      final success = orderStore.toggleDriverAvailability(false);
      if (!mounted) return;
      if (!success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Tens pedidos activos. Conclui-os antes de ficar offline.'.tr,
            ),
            duration: const Duration(seconds: 3),
          ),
        );
        return;
      }
      // [ronda 04/10 · #2] Offline pára TODOS os batimentos da app (o ecrã
      // TVDE por baixo também batia e o servidor punha-o online outra vez).
      unawaited(HeartbeatService.pararTodos());
      // Stop idle GPS — no location drain when offline.
      _gpsGeracao++; // [07/10] um arranque a meio já não subscreve depois
      await _positionSubscription?.cancel();
      _positionSubscription = null;
      // Fechar overlay de standby — driver já não vai receber pedidos.
      unawaited(NotificationService.instance.closeOverlayIfActive());
      return;
    }
    // Fecho mensal (2026-09-29): passado o prazo, sem NIF + atividade aberta
    // nas Finanças o estafeta não fica online (o servidor decide o prazo).
    // Missão m2 (08/11/2026): em vez da frase solta, a folha "Para ficares
    // online falta…" com o botão para tratar de cada coisa em "A minha conta".
    final conta = await MinhaContaService.carregar();
    if (!mounted) return;
    final bloqueantes = conta?.bloqueantes ?? const [];
    if (bloqueantes.isNotEmpty) {
      await mostrarFolhaParaFicarOnline(context, bloqueantes);
      return;
    }
    // Sem resposta da conta (rede): a regra antiga do fiscal continua a valer.
    if (conta == null && await DriverFiscalGate.bloqueado()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Confirma o teu NIF e a atividade aberta nas Finanças (Perfil › A minha conta) para voltares a aceitar entregas.'.tr,
          ),
          duration: const Duration(seconds: 5),
        ),
      );
      return;
    }
    if (!mounted) return;
    // [Estafeta web 2026-09-16] Navegador: sem foreground service nem
    // declaração da Play. Localização obrigatória (mensagem clara), áudio
    // desbloqueado no toque (exigência do iOS para a oferta tocar), e o
    // HeartbeatService trata do wake lock + sinal a cada 30 s.
    if (kIsWeb) {
      if (!await _garantirLocalizacaoWeb()) return;
      if (!mounted) return;
      unawaited(_soundService.desbloquearAudioAposToque());
      // [B4 · 01/11/2026] O servidor decide: conta por aprovar não liga.
      final okWeb = await _ficarOnlineNoServidor();
      if (!okWeb || !mounted) return;
      _porCimaDoTvde = false;
      avisarFaltasAoFicarOnline(context, conta);
      unawaited(_heartbeatService.start());
      unawaited(_startIdleLocationTracking());
      return;
    }
    // Declaração em destaque (Google Play) de LOCALIZAÇÃO EM SEGUNDO PLANO —
    // obrigatória ANTES de qualquer acesso à localização em background (o stream
    // de GPS continua enquanto Online + app minimizada). Recusar = não fica
    // Online; o switch reflecte o estado da store (currentDriver.isOnline).
    if (!await BackgroundLocationDisclosure.ensureAccepted(context)) return;
    if (!mounted) return;
    // Going ONLINE: gate MÍNIMO estilo Uber/Glovo — NUNCA bloqueia em
    // telemóveis fracos / Android antigo. Só garante notificações (best-effort
    // para a notificação persistente do FGS); overlay / ecrã-inteiro / bateria
    // passam a melhorias opcionais oferecidas depois, sem impedir a entrada.
    // O streaming de localização corre via foreground service (while-in-use);
    // o background "o tempo todo" nunca é exigido.
    await PermissionGateService.ensureMinimumOnlinePermissions(context);
    if (!mounted) return;
    // [B4 · 01/11/2026] Só com o servidor a confirmar: recusado = mensagem,
    // botão fica offline, sem batimento nem serviço em segundo plano.
    final success = await _ficarOnlineNoServidor();
    if (!success || !mounted) return;
    // Ficou online AQUI: o fluxo de GPS é deste ecrã (ver _porCimaDoTvde).
    _porCimaDoTvde = false;
    // Missão m2: "quando ficar online, tem que falar o que falta".
    avisarFaltasAoFicarOnline(context, conta);
    // [Oferta na hora · 23/09] uma vez: localização "sempre" + bateria.
    await LocalizacaoOnline.pedirUmaVez(context);
    if (!mounted) return;
    await BateriaPorMarca.pedirUmaVez(context); // [24/10/2026]
    if (!mounted) return;
    unawaited(_heartbeatService.start());
    // Start idle GPS now that driver is online.
    unawaited(_startIdleLocationTracking());
    // Pre-inicializar overlay em foreground (standby/click-through).
    // Quando chegar oferta, shareData() basta — sem showOverlay() em background.
    NotificationService.instance.initDriverStandbyOverlay().ignore();
    // Melhoria opcional (NÃO bloqueante): se faltarem permissões de
    // fiabilidade (overlay/ecrã-inteiro/bateria), oferecer corrigir — sem
    // impedir o estafeta de já estar online a receber pedidos.
    unawaited(_offerReliabilityEnhancements());
  }

  /// [B4 · 01/11/2026] Pede ao servidor para ficar online. Recusado (conta por
  /// aprovar, recusada, bloqueada…) → a frase única de
  /// [mensagemOnlineRecusado], o botão fica offline e devolve `false`.
  Future<bool> _ficarOnlineNoServidor() async {
    final driverStore = context.read<DriverStore>();
    final r =
        await driverStore.alternarOnline(driverStore.currentDriverId, true);
    if (!mounted) return false;
    if (r.ok) return true;
    _mostrarRecusaOnline(r);
    return false;
  }

  void _mostrarRecusaOnline(OnlineResultado r) {
    // Segundo toque enquanto o primeiro ainda espera pelo servidor: o
    // primeiro já vai dar a resposta.
    if (r.codigo == CodigoOnline.emCurso) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(r.mensagemComFaltas ?? mensagemOnlineRecusado(r.codigo)),
        duration: const Duration(seconds: 6),
      ),
    );
    // A cache local dizia "aprovado" e o servidor não: relê o estado para o
    // ecrã passar ao portão certo (em análise / recusado).
    if (r.recusaDaConta) {
      unawaited(context.read<AuthStore>().refreshApprovalStatus());
    }
  }

  /// Oferta NÃO bloqueante das permissões de fiabilidade (overlay / ecrã-
  /// inteiro / bateria) depois de o estafeta já estar online. Estilo Uber:
  /// online primeiro, melhorias depois. Recusar não impede receber pedidos —
  /// o foreground service continua a transmitir localização e o FCM heads-up
  /// continua a chegar.
  Future<void> _offerReliabilityEnhancements() async {
    final ok = await PermissionGateService.areAllGranted();
    if (ok || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(
          'Estás online. Para receberes pedidos de forma mais fiável (ecrã bloqueado ou noutra app), podes activar permissões extra.'.tr,
        ),
        action: SnackBarAction(
          label: 'MELHORAR'.tr,
          onPressed: () async {
            if (!mounted) return;
            await PermissionGateService.ensureDriverOnlinePermissions(context);
          },
        ),
      ),
    );
  }

  /// Calls `driver_effective_status(auth.uid())` and, if the driver is no
  /// longer operational (banned / suspended / deleted), shows an explanatory
  /// dialog and logs out locally.
  ///
  /// Safety net for: (a) an admin ban/delete that did NOT trigger force-logout
  /// (RPC succeeded, force-logout step skipped or failed), and (b) the
  /// "session refreshed after force-logout" race where the user briefly sees
  /// the home screen before the next API call fails.
  Future<void> _enforceEffectiveStatus() async {
    final auth = Supabase.instance.client.auth;
    final uid = auth.currentUser?.id;
    if (uid == null) return; // not logged in — nothing to enforce

    // BUG 3 fix: refresh approval_status cache no AuthStore antes de
    // verificar o effective_status. Garante que admin approve/reject
    // pós-login fica reflectido na UI sem precisar de logout-login.
    if (mounted) {
      try {
        await context.read<AuthStore>().refreshApprovalStatus();
      } catch (_) { /* fail-open */ }
    }

    String? status;
    DateTime? bannedUntil;
    try {
      final res = await Supabase.instance.client
          .rpc('driver_effective_status', params: {'p_driver_id': uid});
      status = res as String?;

      // For 'suspended' we also fetch the until-date for the message.
      if (status == 'suspended') {
        // IDENTIDADE (16/09): user_id manda (id ≠ user_id em contas da app).
        final row = await Supabase.instance.client
            .from('drivers')
            .select('banned_until')
            .eq('user_id', uid)
            .maybeSingle();
        final raw = row?['banned_until'] as String?;
        if (raw != null) bannedUntil = DateTime.tryParse(raw);
      }
    } catch (e) {
      debugPrint('[DriverHomeScreen] effective_status check failed: $e');
      return; // fail-open — don't lock the driver out on a network blip
    }

    if (status == null || status == 'active' || status == 'pending') return;

    if (!mounted) return;
    final authStore = context.read<AuthStore>();

    // [01/11/2026 · B8, Diretiva 2024/2831 art. 11.º] Em vez do diálogo
    // "Sessão terminada — Contacta o suporte": o ecrã "A minha conta" com o
    // motivo, a data, até quando, quem decidiu e o botão "Pedir revisão".
    // A sessão termina na mesma quando a pessoa sai desse ecrã.
    await abrirContaSuspensa(
      context,
      textoSemRegisto:
          textoContaEstafetaSemRegisto(status, ate: bannedUntil),
      tiposConta: const {'estafeta', 'motorista'},
    );
    if (!mounted) return;
    authStore.logout();
  }

  void _onOrderStoreChanged() {
    if (!mounted) return;
    final store = _orderStore;
    if (store == null) return;
    // Process new orders immediately — OrderStore via context.watch already
    // handles rebuild scheduling, and setState in _handleNewOrders is safe
    // because it's now guarded by _isShowingDialog check.
    final orders = store.availableOrders;
    _handleNewOrders(orders, store);
  }

  /// One-shot position request so the idle map opens centred on the driver's
  /// real GPS coordinates. Runs in parallel with the stream subscription.
  ///
  /// NENHUM ECRA FICA PRESO (2026-08-29). Isto tinha `try/catch` e um recurso
  /// que centrava na Guarda — parecia coberto. Nao estava: no browser, e num
  /// telemovel onde a pessoa nao responde ao pedido de permissao,
  /// `getCurrentPosition` **nao devolve e nao rebenta**. Fica pendurado, o
  /// `catch` nunca corre, `_initialGpsCenter` nunca deixa de ser nulo, e o
  /// ecra do estafeta roda um carregador para sempre, sem uma palavra a dizer
  /// porque. Quem instala, recusa o GPS e ve isto, desinstala.
  ///
  /// Agora ha limite de tempo em cada espera, e a recusa e tratada como
  /// recusa — com explicacao — em vez de silencio.
  Future<void> _fetchInitialGpsCenter() async {
    try {
      final ligado = await Geolocator.isLocationServiceEnabled()
          .timeout(const Duration(seconds: 5), onTimeout: () => false);
      if (!ligado) {
        _resolveGpsFallback(recusado: true);
        return;
      }
      var permission = await Geolocator.checkPermission()
          .timeout(const Duration(seconds: 5),
              onTimeout: () => LocationPermission.denied);
      if (permission == LocationPermission.denied) {
        // O pedido de permissao espera pela pessoa. Se ela nao responder, nao
        // se fica aqui: segue-se sem posicao e ela pode tentar depois.
        permission = await Geolocator.requestPermission()
            .timeout(const Duration(seconds: 30),
                onTimeout: () => LocationPermission.denied);
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _resolveGpsFallback(recusado: true);
        return;
      }

      // [4F · 05/09] `desiredAccuracy` saiu com o geolocator 14 (era só
      // deprecação, mas a subida foi minha — arruma-se já). Mesmo nível de
      // precisão, forma nova.
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      ).timeout(const Duration(seconds: 15));
      if (!mounted) return;
      final gps = LatLng(pos.latitude, pos.longitude);
      setState(() {
        _initialGpsCenter = gps;
        _gpsRecusado = false;
      });
      // Propagate to DriverStore so the idle-map marker is also correct.
      final driverStore = context.read<DriverStore>();
      driverStore.updateDriverLocation(driverStore.currentDriverId, gps);
    } catch (e) {
      // Sem sinal ou demorou de mais: nao e recusa, e o mapa abre no centro
      // da Guarda. Nao se prende a pessoa por causa disto.
      debugPrint('[DriverHome] GPS inicial falhou => $e');
      _resolveGpsFallback();
    }
  }

  /// A pessoa recusou a localizacao (ou tem o servico desligado)?
  bool _gpsRecusado = false;

  /// Tentar outra vez, do botao do ecra de explicacao.
  Future<void> _tentarGpsOutraVez() async {
    setState(() {
      _gpsRecusado = false;
      _initialGpsCenter = null;
    });
    await _fetchInitialGpsCenter();
  }

  void _resolveGpsFallback({bool recusado = false}) {
    if (!mounted) return;
    if (recusado) {
      // Recusa e outra coisa de "sem sinal": merece explicacao, nao um mapa
      // no sitio errado sem dizer porque.
      setState(() => _gpsRecusado = true);
      return;
    }
    final driverStore = context.read<DriverStore>();
    final fallback = driverStore.currentDriver?.location;
    if (fallback != null) {
      setState(() => _initialGpsCenter = fallback);
    } else {
      // Último recurso — centro padrão.
      setState(() => _initialGpsCenter = kGuardaCenter);
    }
  }

  /// Syncs DriverStore with AuthStore so the current driver always exists
  /// in the _drivers list with the correct ID.
  void _ensureDriverConfigured() {
    final authStore = context.read<AuthStore>();
    final driverStore = context.read<DriverStore>();
    final driver = authStore.currentDriver;
    if (driver == null) return;

    // Use the Supabase auth user ID if available — this matches the ID
    // stored in the 'drivers' table and used by registerDriverAsync.
    final authUserId = Supabase.instance.client.auth.currentUser?.id;

    driverStore.configurePrimaryDriver(
      name: driver.name,
      phone: driver.phone,
      vehicleType: driver.vehicleType,
      licensePlate: driver.licensePlate,
      driverId: authUserId,
    );

    debugPrint(
      'DriverHomeScreen: ensureDriverConfigured — '
      'id=${driverStore.currentDriverId}, '
      'name=${driver.name}, '
      'authUid=$authUserId',
    );
  }

  void _viagemMudou() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this); // BUG 3 lifecycle observer
    ViagemService.atual.removeListener(_viagemMudou);
    _orderStore?.removeListener(_onOrderStoreChanged);
    _heartbeatService.serverMarkedOffline.removeListener(_onServerMarkedOffline);
    NotificationService.driverOrdersReload = null;
    _positionSubscription?.cancel();
    _soundService.dispose();
    _heartbeatService.stop();
    super.dispose();
  }

  /// Keeps driver location in DriverStore fresh while on the home screen.
  /// Only runs when driver is ONLINE (offline = no GPS drain).
  /// Active delivery pauses this stream — DriverMapScreen takes over.
  Future<void> _startIdleLocationTracking() async {
    // Gate: no GPS when offline. ONLINE toggle calls this explicitly.
    final isOnline =
        context.read<DriverStore>().currentDriver?.isOnline ?? false;
    if (!isOnline) return;
    // [ronda 04/10 · #2] Por cima do TVDE o fluxo de GPS dele já corre.
    if (_porCimaDoTvde) return;
    // [GPS órfão · 07/10] Só o arranque mais recente subscreve.
    final geracao = ++_gpsGeracao;
    // Cancel any stale subscription before opening a new one.
    await _positionSubscription?.cancel();
    _positionSubscription = null;
    // GPS service check.
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (mounted) {
        _resolveGpsFallback();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'GPS desligado. Ativa a localização para veres a tua posição.'.tr),
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Ativar'.tr,
              onPressed: Geolocator.openLocationSettings,
            ),
          ),
        );
      }
      return;
    }

    // Permission check.
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (!mounted) return;

    if (permission == LocationPermission.deniedForever) {
      _resolveGpsFallback();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text('Permissão de localização bloqueada. Ativa-a nas definições.'.tr),
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: 'Definições'.tr,
            onPressed: Geolocator.openAppSettings,
          ),
        ),
      );
      return;
    }
    if (permission == LocationPermission.denied) {
      _resolveGpsFallback();
      // [ronda 04/10 · #9] Online sem localização = sem pedidos (o despacho
      // escolhe pela distância e precisa de GPS fresco). Antes isto era
      // silencioso e o estafeta ficava "online" à espera de nada.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Estás online mas sem localização: assim não recebes pedidos. Permite a localização para começares a receber.'.tr),
          duration: const Duration(seconds: 10),
          action: SnackBarAction(
            label: 'Permitir'.tr,
            onPressed: () async {
              final p = await Geolocator.requestPermission();
              if (!mounted) return;
              if (p == LocationPermission.deniedForever) {
                await Geolocator.openAppSettings();
              } else if (p != LocationPermission.denied) {
                unawaited(_startIdleLocationTracking());
              }
            },
          ),
        ),
      );
      return;
    }

    // T3.1: Background-capable location settings.
    // [Oferta na hora · 23/09] Mesmo caminho do TVDE (LocalizacaoOnline):
    // serviço em primeiro plano de localização + uma posição a cada ~15 s
    // MESMO PARADO. Antes era distanceFilter 50 m — estafeta parado à porta
    // do restaurante não mandava posição nenhuma e o GPS ficava velho.
    final LocationSettings locationSettings = await LocalizacaoOnline.definicoes(
      titulo: 'Bora — estás online'.tr,
      texto: 'Recebes os pedidos na hora, mesmo com a app em fundo.'.tr,
    );
    if (!mounted || geracao != _gpsGeracao) return;
    _gpsSemServicoPorFundo = gpsLigadoSemServicoPorEstarEmFundo(locationSettings);
    final anterior = _positionSubscription;
    _positionSubscription = null;
    if (anterior != null) unawaited(anterior.cancel());

    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).listen((position) {
      if (!mounted) return;
      final driverStore = context.read<DriverStore>();
      driverStore.updateDriverLocation(
        driverStore.currentDriverId,
        LatLng(position.latitude, position.longitude),
      );
      // Feed the admin live ops map (B1). Throttled to 10s internally.
      DriverLocationPingService.instance.ping(
        latitude: position.latitude,
        longitude: position.longitude,
        heading: position.heading.isFinite ? position.heading : null,
        speedKmh: position.speed.isFinite ? position.speed * 3.6 : null,
        isOnline: driverStore.currentDriver?.isOnline ?? true,
      );
    }, onError: (Object e) {
      // GPS desligado a meio do stream emite LocationServiceDisabledException.
      // Sem este handler, o erro fica por tratar e rebenta o app.
      if (!mounted) return;
      if (e is LocationServiceDisabledException) {
        _resolveGpsFallback();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'GPS desligado. Ativa a localização para veres a tua posição.'.tr),
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Ativar'.tr,
              onPressed: Geolocator.openLocationSettings,
            ),
          ),
        );
      }
    });
  }

  /// Opens DriverMapScreen, pausing the idle GPS stream while the map is
  /// active (DriverMapScreen has its own high-precision stream). Resumes
  /// the idle stream when the map is popped.
  Future<void> _navigateToMap() async {
    _gpsGeracao++; // [07/10] o mapa é o dono do GPS; um arranque a meio larga
    await _positionSubscription?.cancel();
    _positionSubscription = null;
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const DriverMapScreen()),
    );
    if (!mounted) return;
    context.read<DriverStore>().loadTokenBalance();
    _startIdleLocationTracking();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _confirmarAtivosNaBase());
  }

  /// [14/12/2026 pedido-seguinte-aparece] Nunca "À espera de pedidos" com
  /// pedidos atribuídos: quando o início fica parado (e ao voltar do mapa),
  /// a BASE diz se o estafeta ainda tem pedidos. Se tiver, carrega-os e abre
  /// o mapa com eles. Só com o início à vista (o mapa por cima trata de si).
  bool _paradoAntes = false;
  bool _aConfirmarAtivos = false;

  Future<void> _confirmarAtivosNaBase() async {
    if (!mounted || _aConfirmarAtivos) return;
    final rota = ModalRoute.of(context);
    if (rota != null && !rota.isCurrent) return;
    final store = _orderStore ?? context.read<OrderStore>();
    final driverId = context.read<DriverStore>().currentDriverId;
    if (store.myOrders.isNotEmpty) return;
    _aConfirmarAtivos = true;
    List<OrderModel> ativos = const [];
    try {
      ativos = await AtivosEstafetaService.confirmar(store, driverId);
    } finally {
      _aConfirmarAtivos = false;
    }
    if (!mounted || ativos.isEmpty) return;
    final agora = ModalRoute.of(context);
    if (agora != null && !agora.isCurrent) return;
    unawaited(_navigateToMap());
  }

  // Bloco F (10/11/2026): o "Mudar modo" (TROCA DE MODO NAO E SAIR,
  // 2026-08-29) saiu daqui com os botões só com ícone — vive agora em
  // Conta > "Mudar modo", no DriverMainScreen, com a mesma lógica.

  @override
  Widget build(BuildContext context) {
    // ── Approval gate — block non-approved drivers ─────────────────────────
    final driverStatus = context.watch<AuthStore>().currentDriverStatus;
    // [O4 · 01/11/2026] Pendente/recusado: ecrã de espera, SEM o interruptor
    // `driver_online_toggle` (uma regra só: mostraInterruptorOnline).
    if (!mostraInterruptorOnline(driverStatus)) {
      return _buildPendingScreen(context, driverStatus);
    }

    final orderStore = context.watch<OrderStore>();
    // PERFORMANCE: read DriverStore (no full subscription) and use scoped
    // selectors below. The unscoped watch was rebuilding the entire screen
    // (incl. GoogleMap) on every animation step of EVERY driver received via
    // the `drivers` realtime channel — a constant 10–60 rebuilds/second when
    // multiple drivers are online. select() rebuilds only when the selected
    // value actually changes, eliminating cross-driver noise.
    final driverStore = context.read<DriverStore>();
    final vehicleType = context.select<DriverStore, VehicleType>(
      (s) => s.currentVehicleType,
    );
    final tokenBalance = context.select<DriverStore, int>(
      (s) => s.tokenBalance,
    );
    final availableOrders = orderStore.availableOrders;
    // Adenda 1 (14/11/2026): só o pedido em curso tem cartão; os aceites por
    // cima esperam na fila e abrem quando ele entregar.
    final fila = FilaEstafeta.doEstafeta(orderStore.myOrders);
    final myOrders = fila.ativos;
    // Viagem 03/12: a ordem das paragens vem do servidor (viagem_do_estafeta).
    final ativosViagem = orderStore.myOrders
        .where((o) =>
            o.status == OrderStatus.driverAccepted ||
            o.status == OrderStatus.pickedUp ||
            o.status == OrderStatus.onTheWay)
        .toList();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ViagemService.atualizarSeMudou(
        [for (final o in ativosViagem) '${o.id}:${o.status.name}'],
        foiCancelado: (id) => orderStore.orders
            .any((o) => o.id == id && o.status == OrderStatus.cancelled),
      );
    });
    final viagemServidor = ViagemService.atual.value;
    final viagemHome = viagemServidor.pedidos.length >= 2 &&
            viagemServidor.paragemAtual != null &&
            viagemServidor.paragemAtual!.pedidos
                .every((p) => ativosViagem.any((o) => o.id == p.orderId))
        ? viagemServidor
        : null;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (await FilaEstafeta.atualizarDoServidor(orderStore.myOrders) &&
          mounted) {
        setState(() {});
      }
    });
    final isAvailable = orderStore.isDriverAvailable;
    final highlightedOrder =
        _findOrderById(availableOrders, _highlightedOrderId);
    final canInteractWithOrders = isAvailable;
    final List<OrderModel> otherOrders = highlightedOrder == null
        ? availableOrders
        : availableOrders
            .where((order) => order.id != highlightedOrder.id)
            .toList();

    // Idle map mode — no active orders, no incoming offers.
    // Shows a full-screen map like Uber/Glovo. Reverts automatically when
    // orders appear because availableOrders / myOrders are watched above.
    final parado = myOrders.isEmpty && availableOrders.isEmpty;
    if (parado && !_paradoAntes) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _confirmarAtivosNaBase());
    }
    _paradoAntes = parado;
    if (myOrders.isEmpty && availableOrders.isEmpty) {
      return _buildIdleMapScaffold(
        context,
        driverStore,
        orderStore,
        isAvailable,
        tokenBalance,
      );
    }

    NotificationService.setupBroadcastDeepLink(context);
    return Scaffold(
      backgroundColor: context.tema.fundo,
      floatingActionButton: const BoraSupportFab(),
      appBar: AppBar(
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
        elevation: 0,
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.headerGradient),
        ),
        title: RichText(
          text: TextSpan(
            children: [
              TextSpan(
                text: 'BO',
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: context.tema.sobreBarraTopo,
                    letterSpacing: 1),
              ),
              const TextSpan(
                text: 'RA ',
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: AppColors.accent,
                    letterSpacing: 1),
              ),
              TextSpan(
                text: '· Estafeta'.tr,
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w400,
                    color: Colors.white70),
              ),
            ],
          ),
        ),
        actions: [
          const NotificationBell(),
          // Bloco F (10/11/2026): "Mudar modo" e "Ganhos" (só ícones) saíram
          // daqui — Ganhos é separador da barra de baixo e "Mudar modo" é uma
          // linha com texto no separador Conta (DriverMainScreen).
          Row(
            children: [
              Text(
                isAvailable ? 'Online'.tr : 'Offline'.tr,
                style: const TextStyle(fontSize: 12),
              ),
              Semantics(
                identifier: 'btn_toggle_online',
                child: Switch(
                  key: const Key('driver_online_toggle'),
                  value: isAvailable,
                  // Sessão 2026-05-22 — gate Uber/Glovo (3 perms) antes de
                  // ficar Online; legacy snackbar + heartbeat stop no offline.
                  onChanged: (value) => _handleOnlineToggle(value),
                ),
              ),
            ],
          ),
          // Token balance chip — uses scoped selector value (no full watch).
          _TokenChip(balance: tokenBalance),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // [ronda-fecho A8 23/09] Online sem aparelho para notificações →
            // aviso + "Ativar notificações". Nos DOIS desenhos (PADRAO 2.6).
            DriverPushWarningCard(isOnline: isAvailable),
            // [10/10/2026] O que pode calar a oferta (volume do alarme, canal,
            // "Não incomodar"…) + "Corrigir". Nos DOIS desenhos (PADRAO 2.6).
            AvisoToqueBanner(ativo: isAvailable),
            // app-15-11 (Danilo 15/11 10:14, "tira o que confunde"): com a
            // barra de baixo o veículo vive no Perfil; aqui só ocupava lugar
            // por cima da oferta e da entrega em curso.
            if (!widget.dentroDaBarra)
            Card(
              margin: const EdgeInsets.only(bottom: 16),
              child: ListTile(
                // 26/11/2026 (arquivo-tvde-total): com o Bora Motorista
                // fechado o carro de passageiros é um carro como os outros
                // (ícone e frase do carro; o rótulo já diz só "Carro").
                leading: Icon(
                  (vehicleType == VehicleType.car ||
                          (!TvdeVisibilidade.aberto &&
                              vehicleType == VehicleType.carPassengers))
                      ? Icons.directions_car
                      : Icons.motorcycle,
                ),
                title: Text('Veículo: {0}'.trArgs([vehicleType.label.tr])),
                subtitle: Text(
                  (vehicleType == VehicleType.car ||
                          (!TvdeVisibilidade.aberto &&
                              vehicleType == VehicleType.carPassengers))
                      ? 'Pode aceitar todos os serviços disponíveis.'.tr
                      : 'Disponível para restaurantes e pequenas entregas.'.tr,
                ),
              ),
            ),
            // Viagem 03/12 (2+ pedidos): aqui só a paragem atual; as ações
            // (um só botão, com o nome) fazem-se no mapa. Nunca dois cartões
            // com "Recolher pedido" iguais.
            if (myOrders.isNotEmpty && viagemHome != null) ...[
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.only(
                      bottom: BoraBottomActionBar.folgaInferior(context,
                          base: 0)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ViagemBarra(
                        viagem: viagemHome,
                        feitas: ViagemService.paragensFeitas,
                        onTap: () => mostrarListaParagens(
                          context,
                          viagem: viagemHome,
                          feitas: ViagemService.paragensFeitas,
                          onEscolher: ViagemService.escolher,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ParagemAtualCartao(
                        paragem: viagemHome.paragemAtual!,
                        pedidosLocais: {
                          for (final o in orderStore.myOrders) o.id: o,
                        },
                      ),
                      const SizedBox(height: 10),
                      ElevatedButton.icon(
                        key: const Key('btn_abrir_paragem_mapa'),
                        onPressed: _navigateToMap,
                        icon: const Icon(Icons.map_outlined),
                        label: Text('Abrir a paragem no mapa'.tr),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else if (myOrders.isNotEmpty) ...[
              if (fila.emEspera.isNotEmpty) ...[
                FilaEmEsperaContador(emEspera: fila.emEspera),
                const SizedBox(height: 8),
              ],
              Expanded(
                child: ListView.builder(
                  // [08/10] Os botões do último cartão ("Tratar do favor",
                  // "Cancelar entrega"…) ficavam por baixo da barra de 3
                  // botões do Android (edge-to-edge do Android 15).
                  padding: EdgeInsets.only(
                      bottom: BoraBottomActionBar.folgaInferior(context,
                          base: 0)),
                  itemCount: myOrders.length,
                  itemBuilder: (ctx, i) =>
                      _buildActiveOrderCard(context, orderStore, myOrders[i]),
                ),
              ),
            ] else ...[
              // Missão m2 (08/11/2026): o comprovativo de atividade e o
              // NIF/recibo verde já NÃO aparecem aqui — este ramo é o das
              // ofertas. Vivem em "A minha conta" e na barra fina do mapa.
              Text(
                'Pedidos disponíveis'.tr,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  children: [
                    // Missão loja-semanal-terca (13/12/2026): rotas da terça oferecidas.
                    RotaSemanalOfertaCard(ativo: canInteractWithOrders),
                    if (highlightedOrder != null) ...[
                      _DriverOrderAlertCard(
                        key: ValueKey(highlightedOrder.id),
                        order: highlightedOrder,
                        isEnabled: canInteractWithOrders,
                        driverLocation: driverStore.currentDriver?.location,
                        onAccept: () async {
                          await _handleAcceptOrder(
                            highlightedOrder,
                            orderStore,
                            driverStore,
                            isAvailable,
                          );
                        },
                        onReject: () =>
                            _handleRejectOrder(highlightedOrder, orderStore),
                        onDismissExpired: () {
                          // BUG H6 — dismiss silencioso quando o offer chega
                          // já vencido. NÃO chama _handleRejectOrder (evita
                          // loop dispatch). Apenas remove do destaque local;
                          // o backend já vai re-atribuir a outro driver.
                          if (mounted) {
                            setState(() {
                              _dismissedExpiredOrderIds
                                  .add(highlightedOrder.id);
                              if (_highlightedOrderId == highlightedOrder.id) {
                                _highlightedOrderId = null;
                              }
                            });
                            unawaited(_soundService.stop());
                          }
                        },
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (highlightedOrder == null && otherOrders.isEmpty)
                      _buildEmptyState(myOrders.isNotEmpty)
                    else
                      ...otherOrders.map(
                        (order) => _AvailableOrderCard(
                          key: ValueKey(order.id),
                          order: order,
                          isEnabled: canInteractWithOrders,
                          driverLocation: driverStore.currentDriver?.location,
                          onAccept: () async {
                            await _handleAcceptOrder(
                              order,
                              orderStore,
                              driverStore,
                              isAvailable,
                            );
                          },
                          onReject: () => _handleRejectOrder(order, orderStore),
                        ),
                      ),
                    // app-15-11: com a barra de baixo as entregas feitas vivem
                    // no separador Pedidos (com período e total) — aqui eram
                    // a mesma lista repetida.
                    if (!widget.dentroDaBarra &&
                        orderStore.completedOrders.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      Text(
                        'Entregas concluídas'.tr,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ...orderStore.completedOrders.map(
                        (order) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(order.serviceType.label.tr),
                          // 15/12/2026 (estafeta-sem-total): loja + km, sem o
                          // total do cliente.
                          subtitle: Text(
                            '{0} • {1} km'.trArgs([
                              (order.vendorName?.trim().isNotEmpty ?? false)
                                  ? order.vendorName!.trim()
                                  : order.serviceType.label.tr,
                              order.distanceKm.toStringAsFixed(1),
                            ]),
                          ),
                          trailing: Text(
                            "+${eur(order.driverEarnings)}",
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Shown when the driver account is pending approval or rejected.
  Widget _buildPendingScreen(BuildContext context, DriverStatus status) {
    final isRejected = status == DriverStatus.rejected;
    return Scaffold(
      appBar: AppBar(
        title: Text('BORA — Estafeta'.tr),
        actions: [
          // SALTAR ENTRE PAPEIS (2026-08-29): sem isto, quem acumula tinha de
          // sair da app e voltar a entrar para passar de estafeta a lavador.
          IconButton(
            icon: const Icon(Icons.work_outline),
            tooltip: 'Trabalhar noutra coisa'.tr,
            onPressed: () => abrirTrocaDePapel(context),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Terminar sessão'.tr,
            onPressed: () async {
              context.read<AuthStore>().logout();
              await context.read<SessionStore>().clearRole();
            },
          ),
        ],
      ),
      // 22/10/2026: rola — a lista do que falta pode não caber num ecrã pequeno.
      body: Center(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  isRejected ? Icons.cancel_outlined : Icons.hourglass_top,
                  size: 72,
                  color: isRejected ? context.tema.erroVivo : Colors.orange,
                ),
                const SizedBox(height: 24),
                Text(
                  isRejected ? 'Conta rejeitada'.tr : 'Conta em análise'.tr,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 16),
                Text(
                  isRejected
                      ? 'A sua candidatura não foi aprovada. Contacte o suporte para mais informações.'.tr
                      : 'A sua conta está a ser verificada pela nossa equipa. Receberá uma notificação quando for aprovada.'.tr,
                  textAlign: TextAlign.center,
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: context.tema.pedra600),
                ),
                const SizedBox(height: 20),
                // 22/10/2026 (missão cadastro-estafeta-fotos): o que falta, com
                // um botão por item para enviar aqui mesmo (mesma regra do painel).
                const EstafetaDocumentosEmFalta(),
                const SizedBox(height: 28),
                // PEDIDO PENDENTE NAO BLOQUEIA (2026-08-29). Este ecra e so do
                // perfil de estafeta; a app e a mesma. Enquanto a candidatura e
                // revista, a pessoa continua a poder pedir como cliente — e ate
                // aqui so tinha 'Terminar sessao', que a mandava embora da app
                // inteira por causa de um perfil so.
                Text(
                  'Entretanto podes usar a app normalmente para fazer os teus pedidos. A análise continua na mesma.'.tr,
                  textAlign: TextAlign.center,
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: context.tema.pedra600),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: context.tema.acao,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 14)),
                  onPressed: () async {
                    final ok = await activateRole(context, UserRole.client);
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text('Não foi possível abrir o teu perfil de cliente. Tenta de novo.'.tr)));
                    }
                  },
                  icon: const Icon(Icons.shopping_bag_outlined),
                  label: Text('Usar a app como cliente'.tr),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Full-screen map shown when the driver has no active or incoming orders.
  /// Mirrors the Uber/Glovo idle state: clean map + floating status controls.
  Widget _buildIdleMapScaffold(
    BuildContext context,
    DriverStore driverStore,
    OrderStore orderStore,
    bool isAvailable,
    int tokenBalance,
  ) {
    // A localizacao foi recusada, ou o servico esta desligado: diz-se porque
    // e da-se caminho. Antes de 2026-08-29 isto era um carregador para sempre.
    if (_gpsRecusado) {
      return _SemLocalizacao(
        onTentarOutraVez: _tentarGpsOutraVez,
        onAbrirDefinicoes: () async {
          // Em Android abre as definicoes de localizacao do sistema; se o que
          // esta recusado e a permissao da app, as da app.
          try {
            await Geolocator.openLocationSettings();
          } catch (_) {
            try {
              await Geolocator.openAppSettings();
            } catch (_) {}
          }
        },
      );
    }

    // Block rendering until the one-shot GPS fetch completes so the map
    // never opens at the default fallback coordinates. Ja nao fica preso: o
    // pedido de posicao tem limite de tempo e cai sempre para algum lado.
    if (_initialGpsCenter == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final driverPos = _initialGpsCenter!;

    return Scaffold(
      body: Stack(
        children: [
          // ── Full-screen map ───────────────────────────────────────────
          // Markers are rebuilt via a scoped Selector listening ONLY to the
          // current driver's location. Other drivers' realtime updates no
          // longer trigger this scaffold to rebuild.
          Selector<DriverStore, LatLng?>(
            selector: (_, s) => s.currentDriver?.location,
            builder: (_, driverLocation, __) {
              return GoogleMap(
                initialCameraPosition: CameraPosition(
                  target: driverPos.toGMaps(),
                  zoom: 15,
                ),
                myLocationEnabled: true,
                // Missão m2 · bloco 4 (pedido de 07/11): a mira nativa vivia
                // no canto de cima; agora é o botão de 48 px à direita, a
                // meio do ecrã (zona do polegar) — ver _botaoCentrarMapa.
                myLocationButtonEnabled: false,
                zoomControlsEnabled: false,
                compassEnabled: false,
                markers: const {},
                onMapCreated: (c) => _mapaOciosoCtrl = c,
              );
            },
          ),

          // ── Top controls ─────────────────────────────────────────────
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  // Status chip — app-15-11: dentro da barra sai; o cartão de
                  // baixo já diz "À espera de pedidos…"/"Estás offline" ao
                  // lado do interruptor (como na Uber: o estado vive em baixo).
                  if (!widget.dentroDaBarra)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: isAvailable
                          ? Colors.green.shade600
                          : context.tema.pedra700,
                      borderRadius: BorderRadius.circular(context.tema.raioXxl),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x33000000),
                          blurRadius: 8,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: isAvailable
                                ? Colors.greenAccent.shade100
                                : context.tema.pedra400,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isAvailable ? 'Online'.tr : 'Offline'.tr,
                          style: TextStyle(
                            // v1: branco (igual a hoje). No escuro a pastilha
                            // é clara, por isso o texto tem de ser escuro.
                            color: context.tema.superficie,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  // Token balance chip — uses scoped selector value.
                  _TokenChip(balance: tokenBalance),
                  // Bloco F (10/11/2026, pedido do Danilo: barra de baixo
                  // igual à Uber/Glovo): os quatro botões redondos só com
                  // ícone que viviam aqui (Perfil, Ganhos, Trabalhar noutra
                  // coisa, Mudar modo) passaram para a barra de baixo do
                  // DriverMainScreen — Ganhos é separador; os outros três são
                  // linhas com texto no separador Conta.
                ],
              ),
            ),
          ),

          // ── Centrar o mapa (missão m2 · bloco 4) ──────────────────────
          Positioned(
            right: 16,
            top: MediaQuery.of(context).size.height * 0.55,
            child: _botaoCentrarMapa(driverStore, driverPos),
          ),

          // ── Bottom status card ────────────────────────────────────────
          // [botoes-navbar-eta 31/08] viewPadding em vez de padding: o
          // padding pode chegar consumido por um SafeArea acima e o cartão
          // colava na navbar de 3 botões.
          // Missão m2 · bloco 3: com a faixa do trabalho em curso à vista, o
          // cartão (e o interruptor Online) sobe — a faixa nunca o tapa.
          ValueListenableBuilder<double>(
            valueListenable: AtalhoTrabalhoEmCurso.alturaOcupada,
            builder: (context, faixa, cartao) => Positioned(
              left: 16,
              right: 16,
              // Bloco F: dentro da barra de baixo, quem sobe a faixa é a barra.
              bottom: MediaQuery.of(context).viewPadding.bottom +
                  16 +
                  (widget.dentroDaBarra ? 0 : faixa),
              child: cartao!,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // [ronda-fecho A8 23/09] Online sem aparelho para notificações →
                // aviso + "Ativar notificações". Nos DOIS desenhos (PADRAO 2.6).
                DriverPushWarningCard(isOnline: isAvailable),
                // [10/10/2026] O que pode calar a oferta + "Corrigir". Aqui e
                // não no topo: o topo do mapa é dos botões e dos ganhos.
                AvisoToqueBanner(ativo: isAvailable),
            // [Estafeta web 2026-09-16] Só no navegador: aviso do iPhone,
            // "instalar no ecrã principal" e "ativar notificações".
            if (kIsWeb)
              DriverWebCards(
                isOnline: isAvailable,
                onAtivarNotificacoes: _ativarNotificacoesWeb,
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: context.tema.superficie,
                borderRadius: BorderRadius.circular(context.tema.raioXl),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x26000000),
                    blurRadius: 16,
                    offset: Offset(0, -2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isAvailable
                              ? 'À espera de pedidos…'.tr
                              : 'Estás offline'.tr,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isAvailable
                              ? 'Novos pedidos aparecerão aqui.'.tr
                              : 'Ativa para começar a receber pedidos.'.tr,
                          style: TextStyle(
                            fontSize: 12,
                            color: context.tema.pedra600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: isAvailable,
                    // Sessão 2026-05-22 — idem ao callsite no app bar.
                    onChanged: (v) => _handleOnlineToggle(v),
                    activeColor: Colors.green.shade600,
                    activeTrackColor: context.tema.sucessoTraco,
                  ),
                ],
              ),
            ),
              ],
            ),
          ),

          // ── Topo: ganho de hoje, metas e atalhos ─────────────────────
          // topo-estafeta-uber (08/12/2026, pedido do Danilo com fotos da
          // Uber Driver): o cartão que tapava 2/3 do mapa passou a uma
          // pastilha "€0,00 ▾" + a tira fina das metas; tocando, abre o
          // cartão com Hoje / Metas / Última entrega e os 4 atalhos
          // (cada um com o seu interruptor). Fica por ÚLTIMO na pilha para,
          // aberto, o fundo escuro tapar o resto e fechar ao toque.
          // "Falta: NIF, IBAN…" (missão m2) vive lá dentro, por baixo da tira.
          Positioned.fill(
            child: TopoEstafeta(
              recarregarQuando: orderStore,
              aoAbrirGanhos: widget.aoAbrirGanhos,
              aoAbrirPedidos: widget.aoAbrirPedidos,
              aoFicarComPedido: (_) => orderStore.loadOrders(force: true),
              // Missão m2 (08/11/2026): "Falta: NIF, IBAN e dívida" só aqui,
              // no mapa sem ofertas; toque abre "A minha conta".
              faltaConta:
                  const BarraFaltaConta(margem: EdgeInsets.only(top: 6)),
              // O chip dos tokens (à direita, na mesma linha) não é tapado.
              reservaDireita: 132,
            ),
          ),
        ],
      ),
    );
  }

  /// Missão m2 · bloco 4 (pedido de 07/11): o botão de centrar o mapa, à
  /// direita, a meio do ecrã um pouco abaixo (zona do polegar), 48 px — igual
  /// no ecrã do motorista.
  Widget _botaoCentrarMapa(DriverStore driverStore, LatLng inicial) {
    return SizedBox(
      width: 48,
      height: 48,
      child: FloatingActionButton(
        key: const Key('driver_map_recenter'),
        heroTag: 'driver_idle_recenter',
        tooltip: 'Centrar no mapa'.tr,
        backgroundColor: context.tema.acao,
        foregroundColor: context.tema.sobreAcao,
        onPressed: () {
          final pos = driverStore.currentDriver?.location ?? inicial;
          _mapaOciosoCtrl
              ?.animateCamera(CameraUpdate.newLatLngZoom(pos.toGMaps(), 15.5));
        },
        child: const Icon(Icons.my_location),
      ),
    );
  }

  Widget _buildEmptyState(bool hasActiveOrder) {
    final message = hasActiveOrder
        ? 'Conclua o pedido atual para receber novas entregas.'.tr
        : 'Nenhum pedido disponível no momento.'.tr;

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        boxShadow: context.tema.sombraCartao,
      ),
      child: Center(
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, color: context.tema.pedra700),
        ),
      ),
    );
  }

  /// Shows a dialog for the driver to input how many bags were used.
  /// Returns the count if confirmed, or null if cancelled.
  /// Only shown for market/store orders before delivery confirmation.
  Future<int?> _showBagCountDialog(OrderModel order) async {
    int count = 0;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final bagFee = count * 0.10;
            return AlertDialog(
              title: Text('Sacolas utilizadas'.tr),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Quantas sacolas usou para embalar os produtos?'.tr,
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Menos uma sacola'.tr,
                        icon: const Icon(Icons.remove_circle_outline, size: 32),
                        onPressed: count > 0
                            ? () => setDialogState(() => count--)
                            : null,
                      ),
                      const SizedBox(width: 16),
                      Text(
                        '$count',
                        style: const TextStyle(
                            fontSize: 28, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 16),
                      IconButton(
                        tooltip: 'Mais uma sacola'.tr,
                        icon: const Icon(Icons.add_circle_outline, size: 32),
                        onPressed: count < 10
                            ? () => setDialogState(() => count++)
                            : null,
                      ),
                    ],
                  ),
                  if (count > 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      BoraLang.isEnglish
                          ? '{0} sacola{1} × {2} = {3}'.trArgs([count, count > 1 ? 's' : '', eur(0.10), eur(bagFee)])
                          : '$count sacola${count > 1 ? 's' : ''} × ${eur(0.10)} = ${eur(bagFee)}',
                      style:
                          TextStyle(color: context.tema.pedra600, fontSize: 13),
                    ),
                  ] else
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Sem sacolas utilizadas'.tr,
                        style: TextStyle(
                            color: context.tema.pedra500, fontSize: 13),
                      ),
                    ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: Text('Cancelar'.tr),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: Text('Confirmar'.tr),
                ),
              ],
            );
          },
        );
      },
    );

    return confirmed == true ? count : null;
  }

  Future<bool> _showDeliveryCodeDialog(OrderModel order) async {
    final controller = TextEditingController();
    String? errorText;
    // 2026-10-03: trava contra duplo toque — cada envio errado gasta uma das
    // 5 tentativas do PIN, e com rede lenta o estafeta tocava duas vezes.
    var aEnviar = false;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text('Código de entrega'.tr),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Peça ao cliente o código de 4 dígitos para confirmar a entrega.'.tr,
                  ),
                  // 30/11/2026: pedido a dinheiro pago em parte online.
                  if (avisoCodigoPagoOnline(order) != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      avisoCodigoPagoOnline(order)!,
                      key: const Key('aviso_codigo_pago_online_dialogo'),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: controller,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'Código'.tr,
                      counterText: '',
                      errorText: errorText,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) {
                      if (errorText != null) {
                        setDialogState(() => errorText = null);
                      }
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: Text('Cancelar'.tr),
                ),
                ElevatedButton(
                  onPressed: aEnviar
                      ? null
                      : () async {
                    final entered = controller.text.trim();
                    if (entered.length != 4) {
                      setDialogState(() => errorText = 'Escreve os 4 dígitos.'.tr);
                      return;
                    }
                    setDialogState(() => aEnviar = true);
                    // P6 (2026-08-17) — o SERVIDOR valida o PIN e fecha a
                    // entrega. A app envia; nunca decide localmente.
                    final DeliveryPinResult r;
                    try {
                      r = await context
                          .read<OrderStore>()
                          .finishOrderWithPin(order, entered)
                          .timeout(kAcaoTimeout);
                    } on TimeoutException {
                      // Sem resposta: pode ter ficado fechada no servidor.
                      // Não se repete às cegas — o estado real chega por
                      // realtime e o botão volta a ficar activo.
                      if (dialogContext.mounted) {
                        setDialogState(() {
                          aEnviar = false;
                          errorText =
                              'O servidor não respondeu. Espera uns segundos e tenta de novo.'.tr;
                        });
                      }
                      return;
                    }
                    if (dialogContext.mounted) {
                      setDialogState(() => aEnviar = false);
                    }
                    if (r.ok) {
                      if (dialogContext.mounted) {
                        Navigator.of(dialogContext).pop(true);
                      }
                    } else if (r.error == 'wrong_pin') {
                      setDialogState(() => errorText =
                          'Código incorreto. Tentativas restantes: {0}.'.trArgs([r.attemptsLeft ?? '-']));
                      controller.clear();
                    } else if (r.error == 'blocked') {
                      setDialogState(() => errorText =
                          'Bloqueado após 5 tentativas. O suporte foi avisado.'.tr);
                    } else if (r.error == 'network') {
                      setDialogState(() => errorText =
                          'Sem ligação ao servidor. Tenta de novo.'.tr);
                    } else if (r.error == 'invalid_status') {
                      setDialogState(() => errorText =
                          'Esta entrega já não está em curso (pode já ter ficado concluída). Fecha e confirma em Pedidos.'.tr);
                    } else {
                      setDialogState(() => errorText =
                          'Não foi possível concluir. Tenta de novo.'.tr);
                    }
                  },
                  child: aEnviar
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : Text('Confirmar'.tr),
                ),
              ],
            );
          },
        );
      },
    );

    // true = servidor validou o PIN e fechou a entrega (finishOrderWithPin).
    return confirmed == true;
  }

  Widget _buildActiveOrderCard(
    BuildContext context,
    OrderStore orderStore,
    OrderModel order,
  ) {
    final nextAction = resolveDriverOrderAction(orderStore, order);
    final pickupTarget = order.pickupLocation ?? order.destination;
    final deliveryTarget = order.destination;
    final hasPickedUp = order.status.index >= OrderStatus.pickedUp.index;
    // Favor (08/10): o "Navegar" leva sempre à morada do passo atual (casa da
    // cliente → local do favor → entrega), nunca ao pickup_address.
    final favorRota = FavorRota.de(order);
    final LatLng? navigationTarget = favorRota != null
        ? favorRota.atual.coords
        : (hasPickedUp ? deliveryTarget : pickupTarget);
    final String navigationLabel = favorRota != null
        ? 'Navegar — {0}'.trArgs([favorRota.atual.rotuloCurto])
        : (hasPickedUp ? 'Navegar para cliente'.tr : 'Navegar para recolha'.tr);

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Entrega em curso".tr,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                // Missão maiores-18: o estafeta sabe que vai pedir documento.
                if (order.hasAgeRestricted) ...[
                  const SizedBox(height: 8),
                  Row(children: [
                const Maior18Badge(),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Pede documento de identificação na entrega.'.tr,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ]),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    _InfoChip(
                      icon: Icons.restaurant,
                      label: 'Serviço'.tr,
                      value: order.serviceType.label.tr,
                    ),
                    // 15/12/2026 (estafeta-sem-total): sem o total do
                    // cliente; "Pagamento" diz só o meio (Dinheiro / Pago na
                    // app). Volta com o interruptor `estafeta_ve_total_cliente`.
                    if (estafetaVeTotalCliente())
                      _InfoChip(
                        icon: Icons.euro,
                        label: 'Pedido'.tr,
                        value: eur(order.finalTotal ?? order.total),
                      ),
                    _InfoChip(
                      icon: Icons.payments,
                      label: 'Ganhos'.tr,
                      value: "+${eur(order.driverEarnings)}",
                    ),
                    _InfoChip(
                      icon: Icons.social_distance,
                      label: 'Distância'.tr,
                      value: "${order.distanceKm.toStringAsFixed(1)} km",
                    ),
                    _InfoChip(
                      icon: Icons.account_balance_wallet,
                      label: 'Pagamento'.tr,
                      value: order.paymentMethod.label.tr,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // pagar-na-loja (10/11): quanto paga à loja e quanto cobra.
                LojaDinheiroResumo(order: order),
                // 28/10/2026 (C3): parte já paga com saldo/tokens.
                ContaCurtaDinheiroTexto(order: order),
                // 2026-09-22: a loja parceira acrescentou/tirou produtos.
                DriverOrderEditNotice(order: order),
                // BUG #1 frontend (§54) — linha extra se inclui dívida prévia
                if (order.paymentMethod == PaymentMethod.cash &&
                    order.hasCashDebt) ...[
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.only(left: 28),
                    child: Text(
                      BoraLang.isEnglish
                          ? '↳ inclui {0} de dívida anterior'.trArgs([eurCents(order.debtCollectedCents)])
                          : '↳ inclui ${eurCents(order.debtCollectedCents)} de dívida anterior',
                      style: TextStyle(
                        color: context.tema.nota,
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                ],
                if (order.vendorName != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    order.vendorName!,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                // Favor (08/10): os passos (casa → favor → entrega) em vez de
                // "Recolha:" — num favor o pickup_address é texto herdado.
                if (favorRota != null &&
                    order.status != OrderStatus.delivered &&
                    order.status != OrderStatus.cancelled) ...[
                  const SizedBox(height: 12),
                  FavorPassosCard(
                    order: order,
                    posicaoEstafeta:
                        context.read<DriverStore>().currentDriver?.location,
                  ),
                ],
                if (favorRota == null &&
                    order.pickupAddress != null &&
                    order.pickupAddress!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Recolha:'.tr,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    order.pickupAddress!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (favorRota == null &&
                    order.dropoffAddress != null &&
                    order.dropoffAddress!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Entrega:'.tr,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    order.dropoffAddress!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (order.customerNotes != null &&
                    order.customerNotes!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Nota do cliente:'.tr,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(order.customerNotes!),
                ],
                if (order.apartmentDelivery) ...[
                  const SizedBox(height: 12),
                  const _ApartmentDeliveryBanner(),
                ],
                // Pedido agendado (30/10/2026): a hora marcada em destaque.
                if (order.scheduledFor != null) ...[
                  const SizedBox(height: 12),
                  EntregaMarcadaEstafeta(order: order),
                ],
                const SizedBox(height: 16),
                Text('Estado: {0}'.trArgs([order.status.label.tr])),
                if (order.isPurchaseFinalized) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: context.tema.sucessoFundo,
                      borderRadius: BorderRadius.circular(context.tema.raioSm),
                      border: Border.all(color: context.tema.sucessoTraco),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.check_circle_outline,
                            color: context.tema.sucessoTexto, size: 16),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            // pagar-na-loja (10/11): na loja parceira o que
                            // ficou registado é o preço de balcão pago à loja.
                            order.lojaRecebeNoFecho
                                ? 'Não pagaste nada na loja'.tr
                                : order.lojaPagamento == LojaPagamento.pagarLoja
                                ? 'Pagaste {0} à loja na recolha'.trArgs(
                                    [eur(order.finalPurchaseValue ?? order.lojaPagarValor)])
                                // 15/12/2026 (estafeta-sem-total): o que ELE
                                // pagou na loja (talão), nunca o total do
                                // cliente (final_total).
                                : order.finalPurchaseValue != null
                                    ? 'Compra realizada · Pagaste {0} na loja'.trArgs([eur(order.finalPurchaseValue!)])
                                    : 'Compra realizada'.tr,
                            style: TextStyle(
                              color: context.tema.sucessoTexto,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            // [ronda 04/10 · #7] "Deixar à porta" visível no cartão do pedido.
            FutureBuilder<Map<String, dynamic>?>(
              future: ProvaDeEntrega.info(order.id),
              builder: (ctx, snap) {
                if (snap.data?['deixar_a_porta'] != true) {
                  return const SizedBox.shrink();
                }
                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 12),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: context.tema.marca.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.door_front_door_outlined,
                          color: context.tema.marcaTexto, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Deixar à porta — tira uma foto ao entregar.'.tr,
                          style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: context.tema.marcaTexto),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            // nota-90 B29 (06/12/2026): Porta certa — pino e foto da entrada
            // guardados por um estafeta na mesma morada (só estafetas veem).
            PortaCertaEstafeta(order: order),
            // ── fixed buttons ────────────────────────────────────────────
            const SizedBox(height: 16),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Row 1: map + navigation (equal width, never overflow)
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _navigateToMap,
                        icon: const Icon(Icons.map),
                        label: Text('Ver mapa'.tr),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: navigationTarget == null
                            ? null
                            : () {
                                NavigationService.openNavigationOptions(
                                  context,
                                  navigationTarget,
                                );
                              },
                        icon: const Icon(Icons.navigation),
                        label: Text(navigationLabel),
                      ),
                    ),
                  ],
                ),
                // Row 2: status-advance action (full width, shown when available)
                if (nextAction != null) ...[
                  const SizedBox(height: 8),
                  ElevatedButton(
                    onPressed: _processingOrderIds.contains(order.id)
                        ? null
                        : () async {
                            final messenger = ScaffoldMessenger.of(context);
                            // Gate "Concluir entrega" behind delivery confirmation.
                            if (order.status == OrderStatus.onTheWay) {
                              // Missão maiores-18 (07/10): pedido com tabaco/
                              // álcool — primeiro o documento do cliente.
                              // Sem escolha não há entrega; recusa → o
                              // servidor abre o cancelamento.
                              final idade = await VerificacaoIdade.garantir(
                                  context, order);
                              if (idade != VerificacaoIdadeDecisao.seguir ||
                                  !mounted) {
                                return;
                              }
                              // [ronda 04/10 · #7] "Deixar à porta" / foto
                              // obrigatória: a foto vem antes de tudo.
                              final podeSeguir = await ProvaDeEntrega
                                  .garantirFoto(context, order);
                              if (!podeSeguir || !mounted) return;
                              // Market orders: collect bag count before code.
                              if (order.serviceType ==
                                  OrderServiceType.storeShopping) {
                                final orderStoreLocal =
                                    context.read<OrderStore>();
                                final bagCount =
                                    await _showBagCountDialog(order);
                                if (bagCount == null) return;
                                if (bagCount > 0) {
                                  await orderStoreLocal.updateBagCount(
                                      order.id, bagCount);
                                }
                              }
                              // 03/12/2026 (pedido accc11c5, 100 % a
                              // dinheiro): o código só se pede quando o pedido
                              // o exige (parte paga online) — a mesma regra do
                              // mapa e do servidor (order_precisa_codigo). Antes
                              // pedia-o SEMPRE aqui; o dinheiro fecha pelo
                              // driver_finish_cash_order logo abaixo.
                              if (order.precisaCodigoEntrega) {
                                final codeOk =
                                    await _showDeliveryCodeDialog(order);
                                if (!codeOk) return;
                                // P6: o servidor JÁ fechou a entrega dentro do
                                // diálogo (finishOrderWithPin). NÃO chamar
                                // nextAction.execute() — duplicaria a transição.
                                if (mounted) {
                                  messenger.showSnackBar(SnackBar(
                                    content: Text(nextAction.successMessage),
                                    duration: const Duration(seconds: 4),
                                  ));
                                }
                                return;
                              }
                            }
                            // [Fix botão preso 2026-08-20] Antes: `add`,
                            // `await execute()`, `remove` — SEM try/finally e
                            // SEM tecto de tempo. Se o execute rebentasse, o
                            // `remove` nunca corria e o botão ficava morto até
                            // sair do ecrã; se pendurasse, ficava a girar para
                            // sempre. E a mensagem de falha era
                            // "Erro: desconhecido", que não diz nada a ninguém.
                            setState(() => _processingOrderIds.add(order.id));
                            var success = false;
                            Object? falha;
                            try {
                              success = await nextAction
                                  .execute()
                                  .timeout(kAcaoTimeout);
                            } catch (e) {
                              falha = e;
                            } finally {
                              if (mounted) {
                                setState(() =>
                                    _processingOrderIds.remove(order.id));
                              }
                            }
                            if (!mounted) return;
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  success
                                      ? nextAction.successMessage
                                      : mensagemDeFalhaDeAcao(
                                          falha ??
                                              orderStore.lastUpdateError ??
                                              '',
                                          trabalho: TrabalhoEmCurso.pedido),
                                ),
                                duration: Duration(seconds: success ? 4 : 6),
                              ),
                            );
                            // A verdade está no servidor: uma acção pode
                            // ter-se aplicado e só a resposta ter-se perdido.
                            if (!success) {
                              unawaited(orderStore.loadOrders(force: true));
                            }
                          },
                    child: _processingOrderIds.contains(order.id)
                        ? const SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(nextAction.label),
                  ),
                ],
                // Row 2.5: FAVORES — o botão da folha (recolha/compra/entrega)
                // vive no FavorPassosCard, acima (08/10).
                // Row 3: cancel delivery — only while order is driverAccepted
                if (order.status == OrderStatus.driverAccepted) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _processingOrderIds.contains(order.id)
                        ? null
                        : () async {
                            final confirmed =
                                await _confirmCancelDelivery(context);
                            if (!confirmed || !mounted) return;
                            setState(() => _processingOrderIds.add(order.id));
                            await _handleCancelDelivery(order, orderStore);
                            if (mounted) {
                              setState(
                                  () => _processingOrderIds.remove(order.id));
                            }
                          },
                    icon: const Icon(Icons.cancel_outlined),
                    label: Text('Cancelar entrega'.tr),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: context.tema.erroVivo,
                      side: BorderSide(color: context.tema.erroVivo),
                    ),
                  ),
                ],
                // Row 4: Driver Help — BR §5.2 (mercados/não-parceiros only)
                if (!order.isPartnerStore &&
                    (order.serviceType == OrderServiceType.storeShopping ||
                        order.serviceType ==
                            OrderServiceType.carryGroceries) &&
                    order.status == OrderStatus.driverAccepted) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final ok = await orderStore.requestDriverHelp(order);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(ok
                              ? 'Pedido de ajuda enviado. Quem vier ajudar ganha 4 €.'.tr
                              : 'Não foi possível pedir ajuda.'.tr),
                        ),
                      );
                    },
                    icon: const Icon(Icons.group_add_outlined),
                    label: Text('Preciso de ajuda'.tr),
                  ),
                ],
                // nota-90 B28 (06/12/2026): ajuda por IA com as regras do
                // Bora e este pedido. Some com feature_ajuda_ia_estafeta
                // desligado.
                BotaoAjudaEstafeta(orderId: order.id),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Pedido #{0}'.trArgs([order.id.length >= 6 ? order.id.substring(0, 6).toUpperCase() : order.id.toUpperCase()]),
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 6),
            // 25/10/2026 (Danilo): nome do cliente em destaque.
            // app-15-11: havia dois botões de ligar (o do nome e o "Ligar
            // cliente" de baixo). Fica só o de baixo; os números continuam à
            // vista para SMS/WhatsApp.
            ClienteNomeDestaque(nome: order.customerName, compacto: true),
            const SizedBox(height: 4),
            Text(
              'Telefone do cliente: {0}'.trArgs([(order.clientPhone ?? '').isNotEmpty ? order.clientPhone! : 'Não disponível'.tr]),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: (order.clientPhone ?? '').isEmpty
                        ? null
                        : () => _callPhone(order.clientPhone!),
                    icon: const Icon(Icons.call),
                    label: Text('Ligar cliente'.tr),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  // M11: botão de chat com badge de não-lidas (ChatBubbleButton).
                  // Seletor de destinatário: Cliente sempre; Restaurante só em
                  // pedido parceiro (loja não-parceira não tem interlocutor).
                  child: ChatBubbleButton(
                    order: order,
                    senderType: ChatSenderType.driver,
                    chatTarget: ChatTarget.client,
                    label: 'Chat · Cliente'.tr,
                  ),
                ),
              ],
            ),
            if (order.isPartnerStore) ...[
              const SizedBox(height: 4),
              ChatBubbleButton(
                order: order,
                senderType: ChatSenderType.driver,
                chatTarget: ChatTarget.partner,
                label: 'Chat · Restaurante'.tr,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _callPhone(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone);
    // On web, url_launcher routes tel: via window.open internally.
    // On mobile, it hands off to the system dialler.
    const mode = LaunchMode.externalApplication;
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: mode);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível iniciar a chamada.'.tr)),
      );
    }
  }

  Future<bool> _confirmCancelDelivery(BuildContext ctx) async {
    return await showDialog<bool>(
          context: ctx,
          builder: (_) => AlertDialog(
            title: Text('Cancelar entrega?'.tr),
            content: Text(
              'O pedido voltará para o sistema e outro estafeta poderá aceitá-lo.'.tr,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text('Não'.tr),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                style: TextButton.styleFrom(foregroundColor: context.tema.erroVivo),
                child: Text('Sim, cancelar'.tr),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _handleCancelDelivery(
      OrderModel order, OrderStore orderStore) async {
    final result = await orderStore.driverCancelAcceptedOrder(order);
    if (!mounted) return;

    // Sessão 7-UI-BUG004: pós-pickedUp o backend recusa com
    // `support_required:true`. Abrir bottom sheet de redirecção
    // ao suporte em vez do SnackBar genérico.
    if (result['support_required'] == true) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        shape: RoundedRectangleBorder(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(context.tema.raioXl)),
        ),
        builder: (_) => CancelBlockedPickupSheet(
          orderId: order.id,
          onContactSupport: () => _openSupportChatForBlockedCancel(order.id),
        ),
      );
      return;
    }

    final success = result['ok'] == true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success
              ? 'Entrega cancelada. Pedido devolvido ao sistema.'.tr
              : 'Não foi possível cancelar a entrega.'.tr,
        ),
      ),
    );
  }

  void _openSupportChatForBlockedCancel(String orderId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SupportChatScreen(
          orderId: orderId,
          initialMessage:
              'Preciso cancelar o pedido #$orderId (já recolhido). Motivo: ',
        ),
      ),
    );
  }

  Future<void> _handleAcceptOrder(
    OrderModel order,
    OrderStore orderStore,
    DriverStore driverStore,
    bool isDriverAvailable,
  ) async {
    if (!isDriverAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Fique online para aceitar pedidos.'.tr,
          ),
        ),
      );
      return;
    }

    final driver = driverStore.currentDriver;
    if (driver == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro: estafeta não configurado.'.tr),
        ),
      );
      return;
    }
    if (!driver.supportsService(order.serviceType,
        requiresCar: order.requiresCar)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Este pedido requer um veículo do tipo carro.'.tr,
          ),
        ),
      );
      return;
    }

    debugPrint('[DriverHome] Accept button tapped — order=${order.id}');
    final success = await orderStore.acceptOrder(order);
    if (!success) {
      debugPrint('[DriverHome] acceptOrder failed — order=${order.id}');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível aceitar este pedido.'.tr),
        ),
      );
      return;
    }

    if (!mounted) return;

    debugPrint('[DriverHome] acceptOrder success — order=${order.id}');
    unawaited(_soundService.stop());
    // Open map IMMEDIATELY without waiting for state updates.
    // DriverMapScreen renders instantly with driver.location fallback.
    // GPS and order data update in background via animateCamera.
    unawaited(_navigateToMap());
  }

  void _handleRejectOrder(OrderModel order, OrderStore orderStore) {
    orderStore.rejectAvailableOrder(order);
    unawaited(_soundService.stop());
    setState(() => _highlightedOrderId = null);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Pedido rejeitado.'.tr),
      ),
    );
  }

  OrderModel? _findOrderById(List<OrderModel> orders, String? id) {
    if (id == null) return null;
    for (final order in orders) {
      if (order.id == id) {
        return order;
      }
    }
    return null;
  }

  void _handleNewOrders(List<OrderModel> orders, OrderStore store) {
    // BUG H6 — Guard defensivo: filtra ofertas que chegam já vencidas do
    // backend (stale snapshot, lag >40s, cron 2-min ainda não limpou). Não
    // disparam som, não destacam, não criam card de countdown. Dispatch
    // backend re-atribui a outro driver; este device descarta localmente.
    final now = DateTime.now();
    final visibleOrders = orders.where((o) {
      if (_dismissedExpiredOrderIds.contains(o.id)) return false;
      final exp = o.driverOfferExpiresAt;
      if (exp != null &&
          o.status == OrderStatus.callingDriver &&
          exp.isBefore(now)) {
        _dismissedExpiredOrderIds.add(o.id);
        return false;
      }
      return true;
    }).toList();

    final currentIds = visibleOrders.map((o) => o.id).toSet();
    final newIds = currentIds.difference(_knownOrderIds);

    String? highlightCandidate = _highlightedOrderId;
    if (highlightCandidate != null &&
        !currentIds.contains(highlightCandidate)) {
      highlightCandidate = null;
    }

    // Exec6.4 (2026-05-25) — debug markers para identificar bug "laranja não aparece em FG".
    // ignore: avoid_print
    print('[BORA-OFFER-HOME] tick visibleOrders=${visibleOrders.length} '
        'callingDriver_count=${visibleOrders.where((o) => o.status == OrderStatus.callingDriver).length} '
        'processingOrderIds=${_processingOrderIds.length} '
        'lastOfferedOrderId=$_lastOfferedOrderId currentShowingOrderId=$_currentShowingOrderId '
        'isShowingDialog=$_isShowingDialog');

    // FIFO candidate selection — oldest eligible offer is shown first.
    // Excludes in-flight and duplicate dialogs so only ONE offer is surfaced
    // at any time.
    final candidates = visibleOrders
        .where((o) =>
            o.status == OrderStatus.callingDriver &&
            !_processingOrderIds.contains(o.id) &&
            _offerKey(o) != _lastOfferedKey &&
            o.id != _currentShowingOrderId)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    // ignore: avoid_print
    print('[BORA-OFFER-HOME] candidates=${candidates.length} '
        'ids=${candidates.map((o) => o.id).take(3).toList()}');

    if (candidates.isNotEmpty) {
      final next = candidates.first;
      highlightCandidate = next.id;
      // ignore: avoid_print
      print('[BORA-OFFER-HOME] next=${next.id} '
          'isNew=${newIds.contains(next.id)} '
          'alreadyAlerted=${_alreadyAlertedOrderIds.contains(next.id)} '
          'isShowingDialog=$_isShowingDialog currentShowing=$_currentShowingOrderId');

      final nextKey = _offerKey(next);
      // [07/10] Oferta nova do mesmo pedido (prazo novo) também toca.
      final ofertaRepetida = _alreadyAlertedOrderIds.contains(next.id) &&
          !_alertedOfferKeys.contains(nextKey);
      if ((newIds.contains(next.id) &&
              !_alreadyAlertedOrderIds.contains(next.id)) ||
          ofertaRepetida) {
        _alreadyAlertedOrderIds.add(next.id);
        _alertedOfferKeys.add(nextKey);
        unawaited(_triggerNewOrderFeedback(next));
        // Exec6.9 (2026-05-25) — som da laranja SÓ se a bonita full-screen
        // NÃO está activa para este orderId (gate marca SP em BG-unlocked).
        // Evita som DUPLICADO (bonita + in-app) reportado pelo dono.
        unawaited(_playSoundIfNotFullScreen(next.id));
      }

      if (!_isShowingDialog && _currentShowingOrderId == null) {
        // ignore: avoid_print
        print('[BORA-OFFER-HOME] → schedule _showNewOrderDialog(${next.id}) via postFrameCallback');
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _showNewOrderDialog(next, store);
        });
      } else {
        // ignore: avoid_print
        print('[BORA-OFFER-HOME] GUARD BLOCK — dialog NOT scheduled '
            '(isShowingDialog=$_isShowingDialog currentShowing=$_currentShowingOrderId)');
      }
    } else if (highlightCandidate == null && visibleOrders.isNotEmpty) {
      highlightCandidate = visibleOrders.first.id;
    }

    if (highlightCandidate != _highlightedOrderId && mounted) {
      setState(() {
        _highlightedOrderId = highlightCandidate;
      });
    }

    _knownOrderIds = currentIds;
    // Order saiu de callingDriver (aceite/rejeitado/expirado) → liberta o
    // guard para que possa voltar a alertar caso reapareça (improvável, mas
    // mantém Set bounded).
    final callingIds = visibleOrders
        .where((o) => o.status == OrderStatus.callingDriver)
        .map((o) => o.id)
        .toSet();
    _alreadyAlertedOrderIds.removeWhere((id) => !callingIds.contains(id));
    _alertedOfferKeys
        .removeWhere((k) => !callingIds.contains(k.split('|').first));
    // BUG H6 — mantém o set bounded: limpa entries cujos pedidos já saíram
    // de callingDriver (backend re-atribuiu ou cancelou).
    _dismissedExpiredOrderIds
        .removeWhere((id) => !callingIds.contains(id));

    // Stop sound as soon as there are no more available orders for this driver
    // (covers: order accepted, order expired, driver rejected last order).
    if (visibleOrders.isEmpty) {
      unawaited(_soundService.stop());
    }
    // Exec3 PIVOT (2026-05-24) — removido restart de playLoop. Canal notif
    // bora_orders_urgent_v3 + FLAG_INSISTENT cuida de manter o alerta audível
    // enquanto há oferta. Evita duplicação com canal notif.
  }

  /// Exec6.9 (2026-05-25) — toca o som in-app SÓ se a bonita full-screen
  /// NÃO está activa para este orderId. Evita som duplicado (laranja +
  /// bonita ao mesmo tempo quando ambas aparecem brevemente em transição
  /// BG→FG).
  Future<void> _playSoundIfNotFullScreen(String orderId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final fullScreenOrderId = prefs.getString('gate_fullscreen_orderid');
      if (fullScreenOrderId == orderId) {
        debugPrint('[BORA-OFFER] in-app sound SKIP — bonita full-screen activa p/ order=$orderId');
        return;
      }
    } catch (_) {}
    unawaited(_soundService.playLoop(som: SomBora.chamada));
  }

  Future<void> _triggerNewOrderFeedback(OrderModel order) async {
    if (order.status != OrderStatus.callingDriver) return;

    try {
      await SystemSound.play(SystemSoundType.alert);
    } catch (_) {}

    try {
      if (await Vibration.hasCustomVibrationsSupport()) {
        await Vibration.vibrate(pattern: [0, 500, 150, 500]);
        return;
      }
      if (await Vibration.hasVibrator()) {
        await Vibration.vibrate(duration: 800);
      }
    } catch (_) {}
  }

  Future<void> _showNewOrderDialog(OrderModel order, OrderStore store) async {
    if (order.status != OrderStatus.callingDriver) {
      return;
    }

    // 1º pedido único = sem popup. O card laranja inline (Aceitar/Recusar)
    // já está visível no body — não tapar com overlay branco.
    // Popup só aparece quando há ≥1 pedido activo (stacking 2+).
    final hasActiveOrders = store.myOrders.isNotEmpty;
    if (!hasActiveOrders) {
      return;
    }

    // [ronda 04/10 · #4] O ganho do pedido ADICIONAL vem do servidor
    // (`ganho_oferta_adicional`, o mesmo cálculo que
    // `recalc_driver_earnings_on_stack` grava ao aceitar). Antes a app tinha a
    // fórmula com constantes próprias (3,00 € / 1,00 €) — mudar o valor no
    // painel deixava a oferta a mostrar um número e o pedido a pagar outro.
    // Sem resposta do servidor (rede) não se inventa número: o botão diz só
    // "Aceitar" e o valor aparece no pedido depois de aceite.
    final double? stackedEarnings = await _ganhoOfertaAdicional(order.id);
    if (!mounted) return;

    // Double guard: multiple post-frame callbacks can queue before the first
    // flips _isShowingDialog. Re-check on entry so only ONE offer dialog is
    // ever visible. Second offer is DISCARDED (not queued) — the offers
    // stream will re-emit the pending order after the current dialog closes.
    if (_isShowingDialog) {
      unawaited(_soundService.stop());
      return;
    }
    if (_currentShowingOrderId != null) {
      unawaited(_soundService.stop());
      return;
    }

    // Dedupe stream re-emissions of the same order while the dialog is open.
    if (_lastOfferedKey == _offerKey(order)) return;

    _isShowingDialog = true;
    _currentShowingOrderId = order.id;
    _lastOfferedOrderId = order.id;
    _lastOfferedKey = _offerKey(order);

    if (!mounted) {
      _isShowingDialog = false;
      _currentShowingOrderId = null;
      _lastOfferedOrderId = null;
      _lastOfferedKey = null;
      unawaited(_soundService.stop());
      return;
    }

    // FAVORES (errand) — descrição própria do favor + badges FAVOR/EXPRESSO
    final isErrand = order.serviceType == OrderServiceType.errand;
    final isExpress = isErrand && (order.errandSpeed == 'express');
    final description = isErrand
        ? (order.errandDescription?.trim().isNotEmpty == true
            ? order.errandDescription!
            : 'Favor — {0}'.trArgs([order.errandLocation ?? 'ver mapa'.tr]))
        : (order.vendorName ?? order.serviceType.label.tr);
    final dropoffText = order.dropoffAddress ?? order.dropoffStreet ?? '';
    final paymentLabel = order.paymentMethod.label.tr;
    final driverLoc = context.read<DriverStore>().currentDriver?.location;

    // Auto-dismiss so the offer doesn't block the UI indefinitely. [ronda
    // 04/10 · #4] O tempo é o do SERVIDOR: até `driver_offer_expires_at` do
    // pedido; sem ele, `dispatch_offer_timeout_seconds` (era 40 s fixos na
    // app com o servidor a dar 60 s — a oferta fechava 20 s antes do tempo).
    // Uses the root navigator so the dialog overlays any screen on top
    // (notably DriverMapScreen when the driver is already on delivery).
    final totalOferta = await TempoDaOferta.segundos();
    if (!mounted) {
      _isShowingDialog = false;
      _currentShowingOrderId = null;
      _lastOfferedOrderId = null;
      _lastOfferedKey = null;
      return;
    }
    final expira = order.driverOfferExpiresAt;
    final duracaoOferta = expira != null
        ? Duration(
            seconds: expira
                .difference(DateTime.now())
                .inSeconds
                .clamp(1, totalOferta))
        : Duration(seconds: totalOferta);
    Timer? autoDismiss;
    final String? decision = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (dialogCtx) {
        autoDismiss = Timer(duracaoOferta, () {
          if (Navigator.of(dialogCtx, rootNavigator: true).canPop()) {
            Navigator.of(dialogCtx, rootNavigator: true).pop('timeout');
          }
        });
        return PopScope(
          canPop: false,
          child: AlertDialog(
            title: Text(
                hasActiveOrders ? 'Novo pedido adicional!'.tr : 'Novo pedido!'.tr),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Missão maiores-18: antes de aceitar, o estafeta sabe que
                // vai pedir documento de identificação.
                if (order.hasAgeRestricted)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(children: [
                const Maior18Badge(),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Pede documento de identificação na entrega.'.tr,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ]),
                  ),
                if (isErrand)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Wrap(spacing: 6, children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF14B8A6),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text('FAVOR'.tr,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800)),
                      ),
                      if (isExpress)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD97706),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text('EXPRESSO'.tr,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800)),
                        ),
                      if (order.errandHomeStop)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            border: Border.all(color: context.tema.pedra400),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text('PARAR EM CASA'.tr,
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.w700)),
                        ),
                    ]),
                  ),
                Text(
                  description,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                // 28/10/2026 (Bloco B): a morada da loja, como no cartão
                // laranja e na Glovo/Uber Eats — só o nome não diz qual loja.
                // Uma linha só: este diálogo não desliza.
                if (!isErrand &&
                    (order.pickupAddress ?? '').trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Recolha: {0}'.trArgs([order.pickupAddress!.trim()]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                // Favor: só a linha da rota — este diálogo não desliza e o
                // cartão inteiro empurrava o ganho para fora do ecrã.
                if (isErrand && FavorRota.de(order) != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    FavorRota.de(order)!.resumo,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, color: Color(0xFF0F766E)),
                  ),
                ] else if (dropoffText.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    // 28/10/2026: com a linha "Recolha:" por cima, esta diz
                    // o que é (igual ao cartão laranja).
                    'Entrega: {0}'.trArgs([dropoffText]),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: context.tema.avisoFundo,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: context.tema.avisoTraco),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.payments,
                          color: context.tema.avisoTextoForte, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        stackedEarnings != null
                            ? '+${_eurPt(stackedEarnings)}'
                            : 'Ganho a confirmar'.tr,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: context.tema.avisoTextoForte,
                        ),
                      ),
                      const Spacer(),
                      _offerLegsRow(order, driverLoc),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                // app-15-11: o ganho já está na caixa laranja de cima.
                OfertaResumoEstafeta(
                  order: order,
                  ganho: stackedEarnings,
                  driverLocation: driverLoc,
                  mostrarGanho: false,
                ),
                if (order.scheduledFor != null) ...[
                  const SizedBox(height: 8),
                  EntregaMarcadaEstafeta(order: order),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.account_balance_wallet, size: 16),
                    const SizedBox(width: 6),
                    Text(
                      'Pagamento: {0}'.trArgs([paymentLabel]),
                      style: const TextStyle(fontSize: 14),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // pagar-na-loja (10/11): na oferta, antes de aceitar —
                // "Pagas X na loja · Cobras Y" / "Já pago" / "Fazes a compra".
                LojaDinheiroResumo(order: order, approx: true, dense: true),
                // 25/10/2026: na oferta só o primeiro nome (ainda não é dele).
                if (ClienteNomeDestaque.limpo(order.customerName) != null) ...[
                  const SizedBox(height: 8),
                  ClienteNomeDestaque(nome: order.customerName, soPrimeiroNome: true, compacto: true),
                ],
                if (hasActiveOrders) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.tema.sucessoFundo,
                      borderRadius: BorderRadius.circular(context.tema.raioSm),
                      border: Border.all(color: context.tema.sucessoTraco),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.add_circle_outline,
                            color: context.tema.sucessoVivo, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            stackedEarnings != null
                                ? 'Pedido adicional: +{0}'.trArgs([_eurPt(stackedEarnings)])
                                : 'Pedido adicional'.tr,
                            style: TextStyle(
                              color: context.tema.sucessoVivo,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () =>
                    Navigator.of(dialogCtx, rootNavigator: true).pop('reject'),
                child: Text('Recusar'.tr),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: context.tema.sucessoVivo,
                  foregroundColor: Colors.white,
                ),
                onPressed: () =>
                    Navigator.of(dialogCtx, rootNavigator: true).pop('accept'),
                // app-15-11: o ganho já está em destaque por cima.
                child: Text('Aceitar'.tr),
              ),
            ],
          ),
        );
      },
    );
    autoDismiss?.cancel();

    _isShowingDialog = false;
    _currentShowingOrderId = null;
    _lastOfferedOrderId = order.id;
    _lastOfferedKey = _offerKey(order);

    if (!mounted) return;

    if (decision == 'accept') {
      // Dispatch only offers to online drivers, so isAvailable is implicit.
      await _handleAcceptOrder(
        order,
        store,
        context.read<DriverStore>(),
        true,
      );
    } else if (decision == 'reject') {
      _handleRejectOrder(order, store);
    }
    // 'timeout' or null → no-op; the offer will time out via DispatchEngine.
  }
}

// ─── Offer distance helpers ──────────────────────────────────────────────────
/// Returns (driver→restaurante, restaurante→cliente) in km. Each leg is null
/// when the required coords are missing.
({double? toPickupKm, double? toDropoffKm}) _offerLegDistances(
  OrderModel order,
  LatLng? driverLoc,
) {
  const d = Distance();
  double? a;
  double? b;
  if (driverLoc != null && order.pickupLocation != null) {
    a = d.as(LengthUnit.Kilometer, driverLoc, order.pickupLocation!);
  }
  if (order.pickupLocation != null && order.destination != null) {
    b = d.as(LengthUnit.Kilometer, order.pickupLocation!, order.destination!);
  }
  return (toPickupKm: a, toDropoffKm: b);
}

/// Builds the two-leg distance row used in the driver offer UIs.
/// Falls back to the legacy single total chip when legs are unavailable.
Widget _offerLegsRow(OrderModel order, LatLng? driverLoc, {Color? color}) {
  final legs = _offerLegDistances(order, driverLoc);
  final c = color ?? Colors.orange.shade900;
  final style = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
    color: c,
  );
  final hasBoth = legs.toPickupKm != null && legs.toDropoffKm != null;
  if (!hasBoth) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.social_distance, size: 16, color: c),
        const SizedBox(width: 4),
        Text('${order.distanceKm.toStringAsFixed(1)} km', style: style),
      ],
    );
  }
  return Wrap(
    spacing: 10,
    runSpacing: 4,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.storefront, size: 16, color: c),
          const SizedBox(width: 4),
          Text('${legs.toPickupKm!.toStringAsFixed(1)} km', style: style),
        ],
      ),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.place, size: 16, color: c),
          const SizedBox(width: 4),
          Text('${legs.toDropoffKm!.toStringAsFixed(1)} km', style: style),
        ],
      ),
    ],
  );
}

// ─── Token balance chip ───────────────────────────────────────────────────────
// Compact pill showing the driver's current token balance.
// Used in both the AppBar (active orders) and the idle map overlay.

class _TokenChip extends StatelessWidget {
  const _TokenChip({required this.balance});

  final int balance;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioXl),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.monetization_on, color: context.tema.ouro, size: 16),
          const SizedBox(width: 4),
          Text(
            // app-15-11: só o número confundia — diz o que é.
            '$balance tokens',
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

class _DriverOrderAlertCard extends StatefulWidget {
  const _DriverOrderAlertCard({
    super.key,
    required this.order,
    required this.isEnabled,
    required this.onAccept,
    required this.onReject,
    this.onDismissExpired,
    this.driverLocation,
  });

  final OrderModel order;
  final bool isEnabled;
  final Future<void> Function() onAccept;
  final VoidCallback onReject;
  // BUG H6 — Disparado quando o offer chega vencido. NÃO chama onReject
  // (evita loop dispatch). Caller deve remover o pedido do destaque local.
  final VoidCallback? onDismissExpired;
  final LatLng? driverLocation;

  @override
  State<_DriverOrderAlertCard> createState() => _DriverOrderAlertCardState();
}

class _DriverOrderAlertCardState extends State<_DriverOrderAlertCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _isLoading = false;
  // 04/12/2026: custo de balcão dos prémios do check-in (produto_id → cêntimos).
  Map<String, int> _premiosCusto = const {};
  Timer? _countdownTimer;
  // [ronda 04/10 · #4] total da barra = `dispatch_offer_timeout_seconds` do
  // servidor (era 40 fixo; o servidor dá 60).
  int _totalSeconds = TempoDaOferta.ultimoConhecido;
  late int _secondsLeft = _totalSeconds;
  // BUG H6 — true se a oferta já chega com driver_offer_expires_at < NOW
  // (stale subscription snapshot, lag de rede >40s, ou cron 2-min ainda
  // não limpou). Renderiza versão minimal e dispara onDismissExpired após 2s.
  bool _isExpiredOnArrival = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _startCountdown();
    // 04/12/2026: o prémio do check-in entra no "Pagar ao balcão" da oferta.
    if (widget.order.items
        .any((i) => ehLinhaPremioCheckin(i.name, productId: i.productId))) {
      unawaited(
          EstafetaPremiosService.custosDoPedido(widget.order.id).then((c) {
        if (mounted && c.isNotEmpty) setState(() => _premiosCusto = c);
      }));
    }
  }

  void _startCountdown() {
    final expiry = widget.order.driverOfferExpiresAt;

    // BUG H6 — Guard: oferta chega já vencida do backend. NÃO chamar
    // widget.onReject() (causaria loop dispatch→re-atribui→novo card vencido).
    // Mostra "Oferta expirada" 2s e dismiss silenciosamente via callback.
    if (expiry != null && expiry.isBefore(DateTime.now())) {
      _isExpiredOnArrival = true;
      _secondsLeft = 0;
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) widget.onDismissExpired?.call();
      });
      return; // NÃO inicia Timer.periodic — não há countdown a correr
    }

    // Lê o valor do servidor (fica em cache) e acerta a barra se mudou.
    unawaited(TempoDaOferta.segundos().then((t) {
      if (!mounted || t == _totalSeconds) return;
      setState(() {
        _totalSeconds = t;
        if (widget.order.driverOfferExpiresAt == null) _secondsLeft = t;
      });
    }));
    if (expiry != null) {
      _secondsLeft =
          expiry.difference(DateTime.now()).inSeconds.clamp(0, _totalSeconds);
    }
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final exp = widget.order.driverOfferExpiresAt;
      final secs = exp != null
          ? exp.difference(DateTime.now()).inSeconds.clamp(0, _totalSeconds)
          : (_secondsLeft - 1).clamp(0, _totalSeconds);
      setState(() => _secondsLeft = secs);
      if (_secondsLeft <= 0) {
        // [fecho-tudo E3 · 07/12/2026] O fim do contador NÃO recusa a oferta.
        // O contador usa o relógio do telemóvel; com o relógio do Danilo
        // ~54 s adiantado, o cartão chamava driver_reject_offer 3–8 s depois
        // de a oferta tocar (5 de 5 primeiras ofertas a 06–07/12 ficaram
        // "recusou" com o servidor a dar 60 s) — "tocava e ao carregar não
        // aceitava". Quem fecha a oferta é o servidor (expira e volta a
        // chamar); o cartão sai quando o pedido sai da lista. Igual ao
        // diálogo ('timeout') e à sobreposição ('expired'), que nunca recusam.
        _countdownTimer?.cancel();
      }
    });
  }

  @override
  void didUpdateWidget(covariant _DriverOrderAlertCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Nova oferta do mesmo pedido (o servidor voltou a chamar este estafeta):
    // o cartão fica montado (mesma chave), por isso o contador recomeça.
    if (widget.order.driverOfferExpiresAt != oldWidget.order.driverOfferExpiresAt) {
      _countdownTimer?.cancel();
      _isExpiredOnArrival = false;
      _startCountdown();
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final order = widget.order;

    // BUG H6 — Render minimal cinzento para oferta vencida-ao-chegar.
    // Mantém o card visível 2s para o estafeta perceber, depois o caller
    // remove via onDismissExpired. Sem som, sem botões, sem countdown.
    if (_isExpiredOnArrival) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.tema.pedra100,
          borderRadius: BorderRadius.circular(context.tema.raioLg),
          border: Border.all(color: context.tema.pedra400, width: 1),
        ),
        child: Row(
          children: [
            Icon(Icons.schedule, color: context.tema.pedra600),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Oferta expirada — a procurar outro pedido…'.tr,
                style: TextStyle(color: context.tema.pedra700, fontSize: 14),
              ),
            ),
          ],
        ),
      );
    }

    final baseColor = context.tema.avisoFundo;
    final highlightColor = Colors.orange.shade200.withValues(alpha: 0.9);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        final backgroundColor = Color.lerp(baseColor, highlightColor, t);
        final borderColor =
            Color.lerp(Colors.orange.shade400, context.tema.avisoVivo, t) ??
                Colors.orange.shade500;
        final shadowColor = Colors.orange.withValues(alpha: 0.25 + (0.25 * t));

        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(context.tema.raioXl),
            border: Border.all(color: borderColor, width: 2),
            boxShadow: [
              BoxShadow(
                color: shadowColor,
                blurRadius: 24,
                spreadRadius: 1,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: child,
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Missão m2 · bloco 5: pedido agendado que toca antes de estar
          // pronto — diz-se em grande a que horas fica pronto.
          if (textoPedidoAgendado(
                scheduledFor: order.scheduledFor,
                readyAtPromised: order.readyAtPromised,
                agora: DateTime.now(),
              ) case final agendado?)
            Container(
              key: const Key('oferta_pedido_agendado'),
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: context.tema.acao,
                borderRadius: BorderRadius.circular(context.tema.raioMd),
              ),
              child: Row(
                children: [
                  Icon(Icons.schedule, color: context.tema.sobreAcao, size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      agendado,
                      style: TextStyle(
                        color: context.tema.sobreAcao,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.notifications_active,
                          color: context.tema.avisoTexto,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Novo pedido disponível'.tr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: context.tema.avisoTextoForte,
                                ) ??
                                TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: context.tema.avisoTextoForte,
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      order.serviceType.label.tr,
                      style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ) ??
                          const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    if (order.vendorName != null &&
                        order.vendorName!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        order.vendorName!,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    // Favor (08/10): antes de aceitar, a rota toda — "Casa
                    // da cliente → Farmácia Tavares → Casa da cliente" — com
                    // morada, distância e Navegar de cada passo.
                    if (order.serviceType == OrderServiceType.errand) ...[
                      const SizedBox(height: 8),
                      FavorPassosCard(
                        order: order,
                        posicaoEstafeta: widget.driverLocation,
                        compacto: true,
                      ),
                    ],
                    if (order.serviceType != OrderServiceType.errand &&
                        order.pickupAddress != null &&
                        order.pickupAddress!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Recolha: {0}'.trArgs([order.pickupAddress!]),
                        style: theme.textTheme.bodyMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    if (order.serviceType != OrderServiceType.errand &&
                        order.dropoffAddress != null &&
                        order.dropoffAddress!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Entrega: {0}'.trArgs([order.dropoffAddress!]),
                        style: theme.textTheme.bodyMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    if (order.customerNotes != null &&
                        order.customerNotes!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Nota do cliente:'.tr,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(order.customerNotes!),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(Icons.account_balance_wallet,
                            size: 16, color: context.tema.avisoTexto),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Pagamento: {0}'.trArgs([order.paymentMethod.label.tr]),
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LojaDinheiroResumo(order: order),
                    // 28/10/2026 (C3): parte já paga com saldo/tokens.
                    // 15/12/2026 (estafeta-sem-total): na oferta, o RECEBER só
                    // depois de aceitar (salvo com o interruptor ligado).
                    if (estafetaVeTotalCliente())
                      ContaCurtaDinheiroTexto(order: order),
                    // [Bloco 6 · 04/10] Loja não-parceira (ex.: encomendada por
                    // telefone pela Bora): o estafeta paga ao balcão o preço
                    // da LOJA (sem os 15%). Só leitura — nada de preços muda.
                    if (!order.isPartnerStore &&
                        order.serviceType == OrderServiceType.restaurant &&
                        order.items.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        BoraLang.isEnglish
                            ? 'Pagar ao balcão: {0}'.trArgs([eur(totalBalcao(order.items) + EstafetaPremiosService.premioNoBalcao(order.items, _premiosCusto))])
                            : 'Pagar ao balcão: ${eur(totalBalcao(order.items) + EstafetaPremiosService.premioNoBalcao(order.items, _premiosCusto))}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: context.tema.avisoTextoForte),
                      ),
                    ],
                    if (order.apartmentDelivery) ...[
                      const SizedBox(height: 12),
                      const _ApartmentDeliveryBanner(),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 16),
              // Exec6.5 (2026-05-25) — Flexible evita overflow "RIGHT
              // OVERFLOWED BY xx PIXELS" quando legs+earnings juntos
              // ultrapassam o espaço lateral.
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        "+${eur(order.driverEarnings)}",
                        style: theme.textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: context.tema.avisoTextoForte,
                            ) ??
                            TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.bold,
                              color: context.tema.avisoTextoForte,
                            ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(context.tema.raioMd),
                      ),
                      child: _offerLegsRow(order, widget.driverLocation),
                    ),
                  ],
                ),
              ),
            ],
          ),
          // Adendo 4 · item 3 (29/10/2026): o que ganha, quantos km e quantas
          // paragens, antes de aceitar. Interruptor feature_oferta_ganho_visivel.
          const SizedBox(height: 12),
          // app-15-11: o ganho já está em número grande lá em cima.
          OfertaResumoEstafeta(
            order: order,
            ganho: order.driverEarnings,
            driverLocation: widget.driverLocation,
            mostrarGanho: false,
          ),
          // Pedido agendado (30/10/2026): a hora marcada antes de aceitar.
          if (order.scheduledFor != null) ...[
            const SizedBox(height: 8),
            EntregaMarcadaEstafeta(order: order),
          ],
          const SizedBox(height: 12),
          _CountdownBar(
              secondsLeft: _secondsLeft, totalSeconds: _totalSeconds),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: widget.onReject,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.tema.avisoTextoForte,
                    side: BorderSide(color: context.tema.avisoTextoForte),
                  ),
                  child: Text('Recusar'.tr),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: (widget.isEnabled && !_isLoading)
                      ? () async {
                          setState(() => _isLoading = true);
                          await widget.onAccept();
                          if (mounted) setState(() => _isLoading = false);
                        }
                      : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: context.tema.avisoVivo,
                    foregroundColor: Colors.white,
                  ),
                  child: _isLoading
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      // app-15-11: o ganho já está em número grande por cima.
                      : Text('Aceitar'.tr),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AvailableOrderCard extends StatefulWidget {
  final OrderModel order;
  final bool isEnabled;
  final Future<void> Function() onAccept;
  final VoidCallback onReject;
  final LatLng? driverLocation;

  const _AvailableOrderCard({
    super.key,
    required this.order,
    required this.isEnabled,
    required this.onAccept,
    required this.onReject,
    this.driverLocation,
  });



  @override
  State<_AvailableOrderCard> createState() => _AvailableOrderCardState();
}

class _AvailableOrderCardState extends State<_AvailableOrderCard> {
  bool _isLoading = false;

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // app-15-11 (Juiz): regra do ganho em número grande — o ganho vai
            // aqui, grande, e sai do botão Aceitar e do rótulo pequeno.
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    order.serviceType.label.tr,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '+${eur(order.driverEarnings)}',
                    key: const Key('oferta_lista_ganho'),
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: context.tema.avisoTextoForte,
                    ),
                  ),
                ),
              ],
            ),
            if (order.hasAgeRestricted) ...[
              const SizedBox(height: 4),
              Row(children: [
                const Maior18Badge(),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Pede documento de identificação na entrega.'.tr,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ]),
            ],
            if (order.vendorName != null) ...[
              const SizedBox(height: 4),
              Text(
                order.vendorName!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                // 15/12/2026 (estafeta-sem-total): na oferta o valor do
                // cliente já não aparece, nem em dinheiro — o chip
                // "Pagamento" abaixo diz "Dinheiro" (para levar troco) e o
                // valor a receber só aparece depois de aceitar, como na Uber.
                // Volta com o interruptor `estafeta_ve_total_cliente`.
                if (order.paymentMethod == PaymentMethod.cash &&
                    estafetaVeTotalCliente())
                  _InfoChip(
                    icon: Icons.euro,
                    label: 'Total'.tr,
                    value: eur(order.total),
                  ),
                _InfoChip(
                  icon: Icons.storefront,
                  label: 'Restaurante'.tr,
                  value: () {
                    final legs =
                        _offerLegDistances(order, widget.driverLocation);
                    return legs.toPickupKm != null
                        ? "${legs.toPickupKm!.toStringAsFixed(1)} km"
                        : "${order.distanceKm.toStringAsFixed(1)} km";
                  }(),
                ),
                _InfoChip(
                  icon: Icons.place,
                  label: 'Entrega'.tr,
                  value: () {
                    final legs =
                        _offerLegDistances(order, widget.driverLocation);
                    return legs.toDropoffKm != null
                        ? "${legs.toDropoffKm!.toStringAsFixed(1)} km"
                        : "—";
                  }(),
                ),
                _InfoChip(
                  icon: Icons.account_balance_wallet,
                  label: 'Pagamento'.tr,
                  value: order.paymentMethod.label.tr,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: LojaDinheiroResumo(order: order),
            ),
            // 28/10/2026 (C3): parte já paga com saldo/tokens.
            // 15/12/2026 (estafeta-sem-total): na oferta, o RECEBER só depois
            // de aceitar (salvo com o interruptor ligado).
            if (estafetaVeTotalCliente())
              ContaCurtaDinheiroTexto(order: order),
            // Favor (08/10): a rota toda, nunca o pickup_address herdado.
            if (order.serviceType == OrderServiceType.errand) ...[
              const SizedBox(height: 8),
              FavorPassosCard(
                order: order,
                posicaoEstafeta: widget.driverLocation,
                compacto: true,
              ),
            ],
            if (order.serviceType != OrderServiceType.errand &&
                order.pickupAddress != null &&
                order.pickupAddress!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Recolha: {0}'.trArgs([order.pickupAddress!]),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            if (order.serviceType != OrderServiceType.errand &&
                order.dropoffAddress != null &&
                order.dropoffAddress!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Entrega: {0}'.trArgs([order.dropoffAddress!]),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            if (order.customerNotes != null &&
                order.customerNotes!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Nota do cliente:'.tr,
                style: TextStyle(color: context.tema.pedra700),
              ),
              Text(order.customerNotes!),
            ],
            if (order.apartmentDelivery) ...[
              const SizedBox(height: 8),
              const _ApartmentDeliveryBanner(compact: true),
            ],
            // Pedido agendado (30/10/2026): a hora marcada na lista.
            if (order.scheduledFor != null) ...[
              const SizedBox(height: 8),
              EntregaMarcadaEstafeta(order: order, compacto: true),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: widget.onReject,
                    child: Text('Recusar'.tr),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: (widget.isEnabled && !_isLoading)
                        ? () async {
                            setState(() => _isLoading = true);
                            await widget.onAccept();
                            if (mounted) setState(() => _isLoading = false);
                          }
                        : null,
                    child: _isLoading
                        ? const SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        // app-15-11: o ganho já está em número grande no topo do cartão.
                        : Text('Aceitar'.tr),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CountdownBar extends StatelessWidget {
  const _CountdownBar({
    required this.secondsLeft,
    required this.totalSeconds,
  });

  final int secondsLeft;
  final int totalSeconds;

  @override
  Widget build(BuildContext context) {
    final progress =
        totalSeconds > 0 ? (secondsLeft / totalSeconds).clamp(0.0, 1.0) : 0.0;
    final isUrgent = secondsLeft <= 10;
    final color = isUrgent ? Colors.red.shade600 : context.tema.avisoVivo;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.timer_outlined, size: 16, color: color),
            const SizedBox(width: 6),
            Text(
              'Expira em {0}s'.trArgs([secondsLeft]),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: progress,
            backgroundColor: Colors.orange.shade100,
            valueColor: AlwaysStoppedAnimation<Color>(color),
            minHeight: 6,
          ),
        ),
      ],
    );
  }
}

class _ApartmentDeliveryBanner extends StatelessWidget {
  const _ApartmentDeliveryBanner({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final background = context.tema.avisoFundo;
    final borderColor = Colors.orange.shade200;
    final iconColor = Colors.orange.shade600;
    final textStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w600,
          color: context.tema.avisoTexto,
        );

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        vertical: compact ? 8 : 12,
        horizontal: compact ? 12 : 16,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Icon(Icons.apartment, color: iconColor),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Entrega em apartamento — bónus +€1'.tr,
              style: textStyle,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoChip({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: context.tema.pedra200,
        borderRadius: BorderRadius.circular(context.tema.raioXl),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: Colors.grey.shade800),
          const SizedBox(width: 6),
          Text(
            "$label: $value",
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// O ecrã que aparece quando a localização está recusada ou desligada.
///
/// Existe porque o que estava lá era um carregador a rodar, sem erro, sem
/// explicação e sem fim. Quem instalasse a app, recusasse o GPS e visse isto,
/// desinstalava — e com razão.
class _SemLocalizacao extends StatelessWidget {
  const _SemLocalizacao({
    required this.onTentarOutraVez,
    required this.onAbrirDefinicoes,
  });

  final Future<void> Function() onTentarOutraVez;
  final Future<void> Function() onAbrirDefinicoes;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.location_off_outlined,
                  size: 64, color: context.tema.textoSecundario),
              const SizedBox(height: 20),
              Text(
                'Precisamos de saber onde estás'.tr,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: context.tema.texto),
              ),
              const SizedBox(height: 12),
              Text(
                ('O mapa dos pedidos mostra o que está perto de ti, e sem a '
                        'localização não conseguimos saber o que te fica à mão.\n\n'
                        'Podes ligar a localização nas definições do telemóvel e '
                        'voltar aqui.')
                    .tr,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 15,
                    height: 1.5,
                    color: context.tema.textoSecundario),
              ),
              const SizedBox(height: 28),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: context.tema.acao,
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: onTentarOutraVez,
                icon: const Icon(Icons.refresh),
                label: Text('Tentar outra vez'.tr),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: onAbrirDefinicoes,
                icon: const Icon(Icons.settings_outlined),
                label: Text('Abrir as definições'.tr),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── [ronda 04/10 · #4] Tempo e ganho da oferta vindos do servidor ─────────

/// Tempo (s) que o estafeta tem para responder a uma oferta — o MESMO que o
/// servidor usa (`platform_settings.dispatch_offer_timeout_seconds`). Lido uma
/// vez por sessão (cache de 10 min); sem rede fica o último valor conhecido
/// (arranque: 60 s, o valor do servidor a 04/10/2026).
class TempoDaOferta {
  TempoDaOferta._();
  static int ultimoConhecido = 60;
  static DateTime? _lidoEm;
  static Future<int>? _emVoo;

  static Future<int> segundos() {
    final lido = _lidoEm;
    if (lido != null &&
        DateTime.now().difference(lido) < const Duration(minutes: 10)) {
      return Future.value(ultimoConhecido);
    }
    return _emVoo ??= _ler().whenComplete(() => _emVoo = null);
  }

  static Future<int> _ler() async {
    try {
      final v = await Supabase.instance.client
          .rpc('get_setting', params: {'p_key': 'dispatch_offer_timeout_seconds'})
          .timeout(const Duration(seconds: 4));
      final n = v is num ? v.toInt() : int.tryParse('$v');
      if (n != null && n >= 10 && n <= 600) ultimoConhecido = n;
      _lidoEm = DateTime.now();
    } catch (e) {
      debugPrint('[TempoDaOferta] get_setting: $e');
    }
    return ultimoConhecido;
  }
}

/// Ganho do pedido adicional calculado pelo servidor; null se não respondeu.
Future<double?> _ganhoOfertaAdicional(String orderId) async {
  try {
    final r = await Supabase.instance.client
        .rpc('ganho_oferta_adicional', params: {'p_order_id': orderId})
        .timeout(const Duration(seconds: 4));
    if (r is Map && r['ok'] == true) {
      return (r['driver_earnings'] as num?)?.toDouble();
    }
  } catch (e) {
    debugPrint('[Oferta] ganho_oferta_adicional: $e');
  }
  return null;
}

// M10 09/11/2026: formato de Portugal (2,50 €), o mesmo do cliente.
String _eurPt(double v) => eur(v);
