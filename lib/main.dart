import 'dart:async' show unawaited;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
// BUG #12 (2026-05-13) — delegates Material/Widgets/Cupertino + Locale PT-PT
// para o showDatePicker e outros widgets localizados funcionarem fora EN.
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'services/app_update_service.dart';
import 'services/floating_bubble_service.dart';
import 'utils/home_destino.dart' show abrirLojaPorId;
import 'utils/portao_releitura.dart';
import 'services/foreground_service.dart';
import 'services/incoming_job_alert.dart';
import 'services/convite_service.dart';
import 'services/link_universal.dart';
import 'services/interruptores_app.dart';
import 'services/notification_service.dart';
import 'services/pedido_ecra_bloqueado.dart';
import 'services/stripe_contas.dart';
import 'services/sound_service.dart';
import 'services/web_presence.dart';
import 'widgets/atalho_trabalho_em_curso.dart';
import 'services/push_token_service.dart';
import 'services/bloqueio_service.dart';
import 'services/remote_fees_service.dart';
import 'services/small_order_fee.dart';
import 'services/retoma_corrida_tvde.dart';
import 'services/retoma_pagamento_web.dart';
import 'services/tvde_reservation_ready_handler.dart';
import 'services/tvde_offer_action_handler.dart';
import 'services/tvde_visibilidade.dart';
import 'widgets/tvde/tvde_offer_overlay_host.dart';
import 'widgets/trabalho_oferta_overlay_host.dart';
import 'services/offer_presentation_gate.dart';
// Sessão 2026-05-21 — overlay system_alert_window. O import garante que o
// `@pragma('vm:entry-point') void overlayMain()` ali declarado fica vivo no
// build e o flutter_overlay_window consegue arrancar o isolate da overlay
// quando NotificationService dispara showOverlay() em background.
// ignore: unused_import
import 'widgets/driver_order_overlay.dart';
import 'auth/auth_store.dart';
import 'config/ios_launch_flags.dart';
import 'dispatch/dispatch_engine.dart';
import 'l10n/bora_lang.dart';
import 'screens/admin/admin_crosstalk_screen.dart';
import 'screens/admin/admin_espelho_fotos_screen.dart';
import 'screens/admin/admin_mbway_falhas_screen.dart';
import 'screens/admin/admin_whatsapp_screen.dart';
import 'screens/admin/admin_agentes_email_screen.dart';
import 'screens/admin/admin_decisoes_screen.dart';
import 'screens/admin/admin_caixa_guardados_screen.dart';
import 'screens/admin/admin_motores_screen.dart';
import 'screens/admin/admin_predio_screen.dart';
import 'screens/admin/admin_casos_screen.dart';
import 'screens/admin/admin_painel_novo_screen.dart';
import 'screens/admin/admin_ficha_screen.dart';
import 'screens/admin/admin_entregas_semanais_screen.dart';
import 'screens/admin/admin_autorizacoes_screen.dart';
import 'screens/admin/admin_sentinela_screen.dart';
import 'screens/admin/admin_licoes_robos_screen.dart';
import 'screens/admin/admin_maiores_18_screen.dart';
import 'screens/admin/admin_tvde_conformidade_screen.dart';
import 'screens/admin/admin_dashboard_screen.dart';
// PARTE A (2026-07-17) — deep links dos pushes admin persistentes
import 'screens/admin/admin_robot_suggestions_screen.dart';
import 'screens/admin/admin_driver_approval_screen.dart';
import 'screens/admin/admin_partners_pending_screen.dart';
import 'screens/admin/admin_tvde_access_requests_screen.dart';
import 'screens/admin/admin_tvde_noshows_screen.dart';
import 'screens/admin/admin_tvde_reservas_screen.dart';
import 'screens/admin/admin_cleaning_cleaners_screen.dart';
import 'screens/admin/admin_avaliacoes_lojas_screen.dart';
import 'screens/admin/admin_ratings_screen.dart';
import 'screens/admin/admin_skill_suggestions_metrics_screen.dart';
import 'screens/admin/admin_acertos_semana_screen.dart';
import 'screens/admin/admin_fecho_mensal_screen.dart';
import 'screens/admin/admin_order_detail_screen.dart';
import 'screens/admin/admin_marcacoes_confirmacao_screen.dart';
import 'screens/admin/admin_clients_screen.dart';
import 'screens/admin/admin_cleaning_bookings_screen.dart';
import 'screens/admin/admin_extrato_dono_screen.dart';
import 'screens/admin/admin_orders_screen.dart';
import 'screens/admin/admin_tvde_rides_screen.dart';
import 'screens/admin/admin_tvde_pagamentos_screen.dart';
import 'screens/admin/admin_pendencias_operacao_screen.dart';
import 'screens/admin/admin_web_health_screen.dart';
import 'screens/admin/admin_orphan_payments_screen.dart';
import 'screens/admin/admin_saude_chaves_screen.dart';
import 'screens/admin/admin_vigia_servidor_screen.dart';
import 'screens/admin/admin_lupa_sugestoes_screen.dart';
import 'screens/admin/admin_motoristas_documentos_screen.dart';
import 'screens/admin/admin_comprovativo_atividade_screen.dart';
import 'screens/admin/admin_codigos_atividade_screen.dart';
import 'screens/admin/admin_revisoes_screen.dart';
import 'screens/admin/admin_robo_documentos_screen.dart';
import 'screens/admin/admin_conformidade_legal_screen.dart';
import 'screens/admin/admin_receipts_screen.dart';
import 'screens/admin/admin_appointments_screen.dart';
import 'screens/admin/admin_bloqueios_screen.dart';
import 'screens/admin/admin_carwash_screen.dart';
import 'screens/admin/admin_encomendas_telefone_screen.dart';
import 'screens/admin/admin_reativacao_screen.dart';
import 'screens/admin/admin_cartoes_presente_screen.dart';
import 'screens/admin/admin_support_escalations_screen.dart';
import 'screens/admin/admin_support_tickets_screen.dart';
import 'screens/admin/admin_cancellations_screen.dart';
import 'screens/admin/admin_pending_actions_screen.dart';
import 'screens/admin/admin_suporte_conversas_screen.dart';
import 'screens/admin/admin_conversas_ao_vivo_screen.dart';
import 'screens/admin/admin_chamadas_voz_screen.dart';
import 'screens/admin/admin_tvde_chats_screen.dart';
import 'screens/admin/admin_tvde_pagos_sem_corrida_screen.dart';
import 'screens/admin/admin_tvde_roundtrips_screen.dart';
import 'screens/admin/admin_drivers_screen.dart';
import 'screens/admin/admin_estafetas_fila_screen.dart';
import 'screens/admin/admin_tvde_cancellations_screen.dart';
import 'screens/admin/admin_stuck_reservations_screen.dart';
import 'screens/admin/admin_platform_settings_screen.dart';
import 'screens/admin/admin_assistente_screen.dart';
import 'screens/admin/admin_partners_screen.dart';
import 'screens/admin/admin_send_notification_screen.dart';
import 'screens/restaurant_ratings_list_screen.dart';
import 'screens/cleaner/cleaner_home_screen.dart';
import 'screens/casa_aviso_destino.dart';
import 'screens/servico_aviso_destino.dart';
import 'screens/handyman/handyman_home_screen.dart';
import 'screens/shared/comprovativo_atividade_screen.dart';
import 'screens/washer/washer_home_screen.dart';
import 'screens/client/assistant/assistant_chat_screen.dart';
import 'screens/client/pedido_grupo/pedido_grupo_entrar_screen.dart';
import 'screens/client_login_screen.dart';
import 'screens/client_main_screen.dart';
import 'screens/driver_main_screen.dart';
import 'screens/driver/tvde/tvde_driver_home_screen.dart';
import 'screens/driver_login_screen.dart';
import 'screens/driver_signup_screen.dart';
import 'screens/login_screen.dart';
import 'screens/partner_entry_screen.dart';
import 'screens/deep_link_store_screen.dart';
import 'screens/cartao_presente/cartao_presente_resgatar_screen.dart';
import 'screens/qr_client_signup_screen.dart';
import 'screens/reset_password_screen.dart';
import 'screens/role_screen.dart';
import 'stores/cart_store.dart';
import 'stores/chat_store.dart';
import 'stores/driver_store.dart';
import 'stores/order_store.dart';
import 'stores/partner_product_store.dart';
import 'stores/partner_appointments_store.dart';
import 'stores/partner_reservas_store.dart';
import 'stores/reservation_store.dart';
import 'stores/restaurant_store.dart';
import 'stores/services_store.dart';
import 'stores/servicos_acabados_store.dart';
import 'stores/carwash_store.dart';
import 'stores/casa_store.dart';
import 'stores/cleaner_store.dart';
import 'stores/cleaning_chat_store.dart';
import 'stores/cleaning_store.dart';
import 'stores/handyman_store.dart';
import 'stores/washer_store.dart';
import 'stores/tvde_store.dart';
import 'stores/tvde_driver_store.dart';
import 'stores/tvde_chat_store.dart';
import 'models/driver_model.dart' show DriverStatus, VehicleType;
import 'models/pedido_grupo.dart' show PedidoGrupoLink;
import 'stores/favorite_store.dart';
import 'config/bora_tema.dart';
import 'services/aparencia.dart';
import 'providers/support_settings_provider.dart';
import 'stores/consent_store.dart';
import 'stores/session_store.dart';
import 'widgets/barra_pedido_ativo.dart';
import 'widgets/consent_banner.dart';
import 'widgets/portao_do_prestador.dart';
import 'widgets/terms_gate.dart';
import 'services/platform_tag_service.dart';
import 'services/fotos_falhadas.dart';
import 'services/memoria_fotos.dart';
import 'services/saida_app_service.dart';

// Injected at build time via --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
// or --dart-define-from-file=.dart_defines
// Never hardcode these values here.
const String _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const String _supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

// 5G — RouteObserver global para detectar regresso ao dashboard admin
// (refresh do badge contador propostas pendentes).
final RouteObserver<PageRoute<dynamic>> routeObserver =
    RouteObserver<PageRoute<dynamic>>();

// [F] 2026-06-30 — observer leve que regista o nome da rota actual para o
// logger de crash (debug_crash_logs.route). Complementa o `screen` vindo do
// FlutterError context. Rotas push sem `settings.name` ficam null (melhor do
// que o null fixo de antes).
String? _currentRouteName;
final NavigatorObserver crashRouteObserver = _CrashRouteObserver();

// 25/12/2026: no modo escuro o painel admin fica claro (senão não se lê).
final NavigatorObserver painelSempreClaro = PainelSempreClaro();

// [14/11/2026 estafeta-lento] Última conta vista pelo OrderStore no
// ProxyProvider: só se recarregam os pedidos quando ela muda.
final Expando<String> _orderStoreAuthKey = Expando<String>('orderStoreAuthKey');

class _CrashRouteObserver extends NavigatorObserver {
  void _set(Route<dynamic>? route) {
    final n = route?.settings.name;
    if (n != null && n.isNotEmpty) _currentRouteName = n;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _set(route);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _set(previousRoute);
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _set(newRoute);
}

// [F] Diagnóstico de aparelho (app_version, modelo, versão Android) via a
// bridge nativa já existente (pt.boraapp.bora/native) — sem dependências novas
// (package_info_plus/device_info_plus arriscariam o build de release no CI).
// Preenchido uma vez no arranque; usado pelo logger de crash.
const MethodChannel _diagBridge = MethodChannel('pt.boraapp.bora/native');
Map<String, String> _deviceDiag = const <String, String>{};
Future<void> _loadDeviceDiagnostics() async {
  if (kIsWeb) {
    // [Paridade 2026-09-21] A web não tem bridge nativa: a "versão" é o
    // commit carimbado pelo CI e o "modelo" é o browser. Antes ficava tudo
    // null e, pior, o crash ia marcado como `ios` (ver _logCrashToSupabase).
    _deviceDiag = _diagnosticoWeb();
    return;
  }
  try {
    final res = await _diagBridge
        .invokeMethod<Map<dynamic, dynamic>>('getDeviceDiagnostics');
    if (res != null) {
      _deviceDiag =
          res.map((k, v) => MapEntry(k.toString(), v.toString()));
    }
  } catch (e) {
    debugPrint('[main] getDeviceDiagnostics indisponível: $e');
  }
}

/// Sessão 2026-05-17 — Foreground service: regista os canais Android de alta
/// prioridade para que FCM consiga acordar a app com som + vibração mesmo
/// quando minimizada/fechada. Também inicializa o flutter_foreground_task.
/// [Estafeta web 2026-09-16] Firebase no navegador. As opções não vêm de
/// google-services.json: vêm de web/firebase-config.js (única fonte,
/// partilhada com o service worker firebase-messaging-sw.js) e são lidas em
/// runtime pela WebPresence. Sem config preenchida a web segue sem push —
/// exactamente o estado anterior a esta missão — e nunca rebenta.
Future<void> _initFirebaseWeb() async {
  if (!kIsWeb) return;
  try {
    final cfg = WebPresence.instance.firebaseConfig;
    if (cfg == null) {
      debugPrint('[main] Firebase web sem config — sem push web');
      return;
    }
    await Firebase.initializeApp(
      options: FirebaseOptions(
        apiKey: cfg['apiKey']!,
        appId: cfg['appId']!,
        messagingSenderId: cfg['messagingSenderId']!,
        projectId: cfg['projectId'] ?? 'boraapp-d2bea',
        authDomain: cfg['authDomain'],
        storageBucket: cfg['storageBucket'],
        measurementId: cfg['measurementId'],
      ),
    );
    await NotificationService.instance.initWeb();
    debugPrint('[main] Firebase web pronto (appId ${cfg['appId']})');
  } catch (e) {
    debugPrint('[main] Firebase web indisponível — a app segue sem push: $e');
  }
}

Future<void> _setupForegroundAndUrgentChannel() async {
  if (kIsWeb) return;
  try {
    // 1) Canal de alta prioridade para pedidos novos (Importance.max).
    //    Sessão 2026-05-25 (exec6.16) — alinhado com canal v3 que MainActivity
    //    cria nativamente (com setSound bora_alert + bypass DND). Edge Fn
    //    notify-driver usa 'bora_orders_urgent_v3'. Re-registar do Dart é
    //    idempotente — não sobrescreve setSound nativo.
    const urgentChannel = AndroidNotificationChannel(
      'bora_orders_urgent_v3',
      'Bora — Novos pedidos',
      description: 'Som contínuo + vibração para novos pedidos urgentes.',
      importance: Importance.max,
      playSound: true,
      sound: RawResourceAndroidNotificationSound('bora_alert'),
      enableVibration: true,
      showBadge: true,
    );
    final localPlugin = FlutterLocalNotificationsPlugin();
    final androidLocalPlugin = localPlugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await androidLocalPlugin?.createNotificationChannel(urgentChannel);

    // 1a) [10/10/2026] Canal das OFERTAS v4 — toca pelo volume do ALARME (o v3
    //     só vibrava com o telemóvel em Vibrar). Definição única em
    //     incoming_job_alert.dart, igual à que o MainActivity cria.
    await androidLocalPlugin?.createNotificationChannel(canalOfertasAlarme);

    // 1a-bis) [05/12/2026 · sons-bora] Os 8 canais dos sons do Bora
    //     (`bora_<som>_v1`), um por tipo de aviso. Definição única no enum
    //     SomBora (incoming_job_alert.dart), igual à do MainActivity.kt.
    await garantirCanaisDosSons(localPlugin);

    // 1b) PARTE A (2026-07-17) — canal de alta prioridade para AÇÕES PENDENTES
    //     do admin. A Edge Fn notify-admin-urgent envia channel_id
    //     'bora_admin_urgent'; sem este canal criado no device, o Android
    //     descartava/rebaixava o push. Importance.max = heads-up + som, e o
    //     push generic vem com sticky=true (server-side) → fica no ecrã.
    const adminUrgentChannel = AndroidNotificationChannel(
      'bora_admin_urgent',
      'Bora Admin — Ações pendentes',
      description: 'Aprovações e propostas que aguardam o admin.',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
      showBadge: true,
    );
    await androidLocalPlugin?.createNotificationChannel(adminUrgentChannel);

    // 1c) [Auditoria notificações 2026-07-31] Dois canais eram referenciados
    //     por Edge Functions mas NUNCA criados no arranque:
    //       • 'bora_orders'         — notify-client, notify-tvde-client,
    //                                 notify-purchase-finalized, notify-cleaner.
    //         Só nascia on-demand dentro de _showPersistentStatusNotification,
    //         ou seja: numa instalação nova ainda não existia quando o primeiro
    //         push chegava.
    //       • 'bora_partner_ratings' — notify-partner-low-rating. Não existia
    //         em lado nenhum (nem Dart nem Kotlin).
    //     Sem o canal, o push só aparecia por causa do fallback do Manifest
    //     (default_notification_channel_id = bora_orders_urgent_v3), o que
    //     dava a estas notificações o som/insistência do canal de OFERTAS.
    //     Criá-los aqui é idempotente e devolve-lhes o comportamento certo.
    const ordersChannel = AndroidNotificationChannel(
      'bora_orders',
      'Bora — Notificações',
      description: 'Estado das encomendas e avisos do Bora App.',
      importance: Importance.high,
      playSound: true,
      enableVibration: true,
      showBadge: true,
    );
    await androidLocalPlugin?.createNotificationChannel(ordersChannel);

    const partnerRatingsChannel = AndroidNotificationChannel(
      'bora_partner_ratings',
      'Bora — Avaliações',
      description: 'Avisos de avaliações baixas recebidas pelo parceiro.',
      importance: Importance.high,
      playSound: true,
      enableVibration: true,
      showBadge: true,
    );
    await androidLocalPlugin?.createNotificationChannel(partnerRatingsChannel);

    // 2) Init flutter_foreground_task — regista também o canal LOW
    //    'bora_service' para a notificação persistente.
    await BoraForegroundService.init();
  } catch (e) {
    debugPrint('[main] _setupForegroundAndUrgentChannel error: $e');
  }
}

// [Ponto 3, 2026-07-08] Erros de conectividade (sem internet/DNS instável)
// não são crash de código — poluíam debug_crash_logs (21 das 78 ocorrências
// analisadas). Filtrados aqui antes de chegar à tabela.
bool _isConnectivityError(Object error) {
  final msg = error.toString();
  return msg.contains('Failed host lookup') ||
      msg.contains('SocketException') ||
      msg.contains('AuthRetryableFetchException') ||
      msg.contains('Network is unreachable') ||
      msg.contains('Connection timed out') ||
      msg.contains('Connection refused');
}

/// [Paridade 2026-09-21] Diagnóstico da web para debug_crash_logs, no mesmo
/// formato do Android/iOS: app_version = commit do build (12 caracteres),
/// device_model = browser + versão, android_version = sistema (web_ios /
/// web_android / web_desktop + o que o user agent disser).
Map<String, String> _diagnosticoWeb() {
  final wp = WebPresence.instance;
  final ua = wp.userAgent ?? '';
  final commit = wp.buildCommit;
  String browser = 'browser';
  for (final par in const [
    ['Edg/', 'Edge'],
    ['OPR/', 'Opera'],
    ['SamsungBrowser/', 'Samsung'],
    ['CriOS/', 'Chrome iOS'],
    ['FxiOS/', 'Firefox iOS'],
    ['Chrome/', 'Chrome'],
    ['Firefox/', 'Firefox'],
    ['Version/', 'Safari'],
  ]) {
    final i = ua.indexOf(par[0]);
    if (i >= 0) {
      final resto = ua.substring(i + par[0].length);
      final versao = RegExp(r'^[\d.]+').stringMatch(resto) ?? '';
      browser = versao.isEmpty ? par[1] : '${par[1]} $versao';
      break;
    }
  }
  final so = RegExp(r'\((.*?)\)').firstMatch(ua)?.group(1) ?? '';
  return <String, String>{
    'app_version': commit == null
        ? 'web (sem carimbo)'
        : 'web ${commit.length > 12 ? commit.substring(0, 12) : commit}',
    'device_model': browser,
    'android_version': '${wp.plataforma}${so.isEmpty ? '' : ' · $so'}',
  };
}

/// 03/12/2026 (app-leve-sem-fechar, Bloco 2): fotos que não carregam já não
/// vão uma a uma — no máximo 1 resumo por domínio a cada 10 min.
final FotosFalhadas _fotosFalhadas = FotosFalhadas(
  enviar: (dominio, resumo) => unawaited(_gravarLinhaDiagnostico(
    screen: 'fotos_falhadas',
    mensagem: 'Fotos que nao carregaram: ${resumo['falhadas']} de $dominio '
        '(codigos ${resumo['codigos']})',
    extra: resumo,
  )),
);

/// Uma linha em `debug_crash_logs` que não é um erro do Dart (resumo de fotos,
/// saída da app). Mesmo contexto de aparelho que os crashes. Devolve `true`
/// quando o servidor confirmou a linha (achado-12: quem guarda a pista no
/// aparelho só a larga depois disto).
Future<bool> _gravarLinhaDiagnostico({
  required String screen,
  required String mensagem,
  Map<String, dynamic>? extra,
  String? rasto,
}) async {
  try {
    final supabase = Supabase.instance.client;
    String? uid;
    try {
      uid = supabase.auth.currentUser?.id;
    } catch (_) {/* sessão indisponível */}
    await supabase.rpc('log_client_crash', params: {
      'p_screen': screen,
      'p_route': _currentRouteName,
      'p_error_message': mensagem,
      'p_stack_trace': rasto,
      'p_platform': PlatformTagService.plataformaActual,
      'p_app_version': _deviceDiag['app_version'],
      'p_device_model': _deviceDiag['device_model'],
      'p_android_version': _deviceDiag['android_version'],
      'p_gms_status': NotificationService.fcmHealth,
      'p_user_id': uid,
      'p_extra': extra,
    });
    return true;
  } catch (_) {
    // Diagnóstico nunca rebenta a app; quem chama decide se tenta outra vez.
    return false;
  }
}

/// 03/12/2026 (app-leve-sem-fechar, Bloco 1): uma linha por fecho anormal.
/// 05/12/2026 (nota-90, B3): o rasto do fecho, quando vem, sai do `extra`
/// (que tem teto de tamanho) e vai para a coluna `stack_trace`.
Future<bool> _registarSaidaApp(String motivo, Map<String, dynamic> extra) {
  final linha = SaidaAppService.linhaParaRegisto(motivo, extra);
  return _gravarLinhaDiagnostico(
    screen: 'saida_app',
    mensagem: linha.mensagem,
    extra: linha.extra,
    rasto: linha.rasto,
  );
}

// TODO: remover após diagnóstico — grava crash na tabela debug_crash_logs.
void _logCrashToSupabase(Object error, StackTrace stack, {String? screen}) {
  if (_isConnectivityError(error)) return;
  if (_fotosFalhadas.registar(error)) return;
  try {
    final supabase = Supabase.instance.client;
    String? uid;
    try {
      uid = supabase.auth.currentUser?.id;
    } catch (_) {/* sessão indisponível */}
    supabase.rpc('log_client_crash', params: {
      'p_screen': screen,
      'p_route': _currentRouteName,
      'p_error_message': error.toString(),
      'p_stack_trace': stack.toString(),
      // [Paridade 2026-09-21] kIsWeb PRIMEIRO. `Platform.isAndroid` é falso
      // no browser (stub de io_compat_web), e a web inteira — não só o
      // Safari — ia parar à base marcada como `ios` (82 das 223 linhas
      // "ios" tinham stack de dart2js). A mesma fonte que users.platform.
      'p_platform': PlatformTagService.plataformaActual,
      // [F] contexto real (antes: tudo null em debug_crash_logs).
      'p_app_version': _deviceDiag['app_version'],
      'p_device_model': _deviceDiag['device_model'],
      'p_android_version': _deviceDiag['android_version'],
      'p_gms_status': NotificationService.fcmHealth,
      'p_user_id': uid,
    }).then((_) {}, onError: (_) {});
  } catch (_) {}
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: _supabaseUrl,
    anonKey: _supabaseAnonKey,
    // [Fix 2026-08-29] PKCE (o default do pacote) guarda o code_verifier só
    // no storage local de quem pediu a recuperação. Quando o link do email
    // abre noutro sítio — o browser do telemóvel, o navegador de outro
    // dispositivo — esse storage está vazio e a troca do código falha
    // sempre com "code challenge does not match previously saved code
    // verifier" (visto nos auth_logs: 100% dos pedidos reais falhavam).
    // O fluxo implícito manda o token já pronto no fragmento da URL
    // (#access_token=…&refresh_token=…), sem precisar de nenhum segredo
    // local — funciona em qualquer dispositivo. A app não usa OAuth nem
    // magic-link, só recuperação de senha e troca de email, por isso não há
    // nenhuma flow que dependesse da garantia extra do PKCE.
    authOptions: const FlutterAuthClientOptions(
      authFlowType: AuthFlowType.implicit,
    ),
  );

  // De onde vem esta conta: android, ios ou web (missão ios-lancamento).
  // Fire-and-forget de propósito — é telemetria para o painel, nunca deve
  // atrasar nem partir o arranque. Escreve só em `users.platform`; quem
  // preenche `orders.platform` é um gatilho na base de dados, para esta
  // camada nunca poder tocar num pedido.
  unawaited(PlatformTagService.registar());
  Supabase.instance.client.auth.onAuthStateChange.listen((estado) {
    if (estado.event == AuthChangeEvent.signedIn &&
        estado.session?.user.email != 'guest@bora.com') {
      unawaited(PlatformTagService.registar());
    }
  });

  // Recuperação de palavra-passe — o link do email abre o deep link
  // pt.boraapp.bora://reset-password, o Supabase cria uma sessão de
  // recovery e emite AuthChangeEvent.passwordRecovery. AuthStore ignora
  // este evento de propósito (não "loga" o utilizador); aqui é onde se
  // abre de facto o ecrã para definir a nova palavra-passe.
  Supabase.instance.client.auth.onAuthStateChange.listen((state) {
    // [16/11/2026] Só abre se ainda não houver um ecrã destes. O próprio ecrã
    // (link da web com `token_hash`) emite este evento ao fazer o verifyOTP;
    // o segundo ecrã que se empurrava por cima fechava a sessão de
    // recuperação antes de a palavra-passe ser gravada (Farmácia Teixeira).
    if (state.event == AuthChangeEvent.passwordRecovery &&
        !ResetPasswordScreen.estaAberto) {
      NotificationService.navigatorKey.currentState?.push(
        MaterialPageRoute(builder: (_) => const ResetPasswordScreen()),
      );
    }

    // Registar o aparelho em TODOS os papéis da pessoa, a cada entrada.
    //
    // Isto faltava por inteiro. O `registerCurrentDeviceAutoDetect` existia
    // mas **não tinha um único chamador** — era casca sem fio. Quem registava
    // eram os ecrãs, cada um a fixar o seu papel à mão: o ecrã do motorista
    // registava 'driver', o do parceiro 'partner'. Os ecrãs do faxineiro e do
    // lavador não registavam nada, e por isso a limpeza, que está no ar,
    // nunca conseguiu chamar ninguém.
    //
    // Aqui apanha-se toda a gente, seja qual for o papel e sejam quantos
    // forem. Os registos dos ecrãs ficam — são idempotentes e servem de rede
    // para quem entra sem passar por aqui.
    if (state.event == AuthChangeEvent.signedIn ||
        state.event == AuthChangeEvent.initialSession ||
        state.event == AuthChangeEvent.tokenRefreshed) {
      // 26/10: a conta partilhada de convidado não regista aparelhos —
      // juntaria os tokens de todos os visitantes num só utilizador.
      if (state.session?.user.email != 'guest@bora.com') {
        unawaited(PushTokenService.registerCurrentDeviceAutoDetect());
      }

      // Reler as taxas **agora que ha sessao** (2026-09-08).
      //
      // `platform_settings` so se le autenticado. A leitura do arranque
      // acontece antes de entrar e devolve vazio, sem erro. Sem esta segunda
      // leitura a app ficava presa aos valores de recurso durante toda a
      // sessao, e uma mudanca feita no painel admin nao chegava ao cliente.
      unawaited(RemoteFeesService.carregar(forcar: true));

      // Mesma cicatriz, terceira e última vez: a TAXA DE PEDIDO PEQUENO vive
      // nas mesmas `platform_settings` e a leitura do arranque acontece antes
      // de haver sessão, logo devolve `[]` sem erro nenhum. O servidor cobra
      // 1,39 € abaixo de 12 € (gatilho `orders_aa_small_order_fee`, ligado) e
      // o cliente não a via — o total do ecrã ficava abaixo do que se cobra,
      // e em dinheiro é o total do ecrã que o estafeta pede à porta.
      unawaited(SmallOrderFeeService.carregarGlobal(forcar: true));

      // Reler o interruptor 5.2.1 **agora que há sessão** (2026-09-08, missão
      // ios-lancamento): sem esta segunda leitura ficava desligado para sempre.
      unawaited(carregarIosHideNonPartnerLogos(forcar: true));

      // A lista de quem esta pessoa bloqueou também vive atrás da RLS: sem
      // sessão a leitura devolve `[]` sem erro, e o bloqueio ficaria sem
      // efeito depois de entrar. Mesma cicatriz das linhas acima.
      unawaited(BloqueioService.carregar(forcar: true));
    }
  });

  // [Fix 2026-08-20] O "A caminho" da notificação de reserva é tratado AQUI, ao
  // nível da app — não dentro de um ecrã. Estava no initState/dispose da
  // TvdeDriverHomeScreen, e com o ecrã de corrida por cima o gancho ficava a
  // null: a RPC corria pelo caminho headless mas a navegação nunca abria.
  // 04/11/2026 (fechar-bora-motorista): com `tvde_app_visivel` fechado os
  // três ganchos TVDE abaixo não fazem nada (um aviso antigo de corrida não
  // abre ecrã nenhum; a app fica onde estava).
  NotificationService.tvdeReservationReadyTap = (rideId) {
    if (!TvdeVisibilidade.aberto) return;
    unawaited(tvdeConfirmarACaminhoGlobal(rideId));
  };

  // [Oferta sobreposta 20/09 · C6] Os ganchos de RELER a oferta (imediata e
  // de reserva) também vivem aqui, ao nível da app. Estavam no initState/
  // dispose da TvdeDriverHomeScreen — o mesmo padrão que já tinha queimado o
  // "A caminho" acima — e só funcionavam por acidente, porque a home sobrevive
  // por baixo dos outros ecrãs. O push chega, o store relê, e o cartão global
  // (`TvdeOfferOverlayHost`, no builder do MaterialApp) desenha a oferta por
  // cima do que quer que esteja aberto.
  void relerOfertasTvde() {
    if (!TvdeVisibilidade.aberto) return;
    final ctx = NotificationService.navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    unawaited(ctx.read<TvdeDriverStore>().reloadOffers());
  }

  NotificationService.tvdeOfferReload = relerOfertasTvde;
  NotificationService.tvdeReservationReload = relerOfertasTvde;

  // [Oferta sobreposta 20/09 · Bloco 3] Aceitar/Recusar carregados na própria
  // notificação de oferta. Mesmo sítio, mesma razão: ao nível da app.
  NotificationService.tvdeOfferAction = (rideId, actionId) {
    if (!TvdeVisibilidade.aberto) return;
    unawaited(tvdeResponderOfertaGlobal(rideId, actionId));
  };

  // Tocar num aviso de limpeza, de lavagem ou da Casa abre o ecrã dessa
  // categoria.
  //
  // Fica AQUI, ao nível da app, e não dentro de um ecrã — é a lição de
  // 2026-08-20 com o "A caminho" da reserva, que estava preso ao initState de
  // um ecrã e ficava a null com outro ecrã por cima. A pessoa que acumula
  // papéis recebe o aviso estando onde estiver, e tem de poder abri-lo.
  NotificationService.abrirTrabalho = (categoria, bookingId) {
    final nav = NotificationService.navigatorKey.currentState;
    if (nav == null) return;
    // [15/12/2026 · casa-chat-aviso] Aviso da Casa com id de pedido (nova
    // mensagem, estado…): abre o PEDIDO do lado de quem tocou, não só a casa
    // do profissional (o cliente caía lá).
    final ctxCasa = NotificationService.navigatorKey.currentContext;
    if (categoria == 'casa' && bookingId.isNotEmpty && ctxCasa != null) {
      unawaited(abrirCasaPeloAviso(ctxCasa, bookingId));
      return;
    }
    // [23/12/2026] Limpeza e lavagem: o mesmo — o cliente vai ao pedido dele
    // (mensagens e telefone), não à casa do profissional.
    if ((categoria == 'limpeza' || categoria == 'lavagem') &&
        bookingId.isNotEmpty &&
        ctxCasa != null) {
      unawaited(abrirServicoDoPush(ctxCasa, categoria, bookingId));
      return;
    }
    nav.push(MaterialPageRoute<void>(
      builder: (_) => switch (categoria) {
        'limpeza' => const CleanerHomeScreen(),
        // [31/10/2026] CASA: caso explícito — o ramo por omissão é a Lavagem
        // e um aviso da Casa não pode cair lá.
        'casa' => const HandymanHomeScreen(),
        // [20/10/2026] Push "Falta o comprovativo de atividade" → ecrã de envio.
        'atividade' => const ComprovativoAtividadeScreen(),
        _ => const WasherHomeScreen(),
      },
    ));
  };

  // [09/10 · Mayra] Oferta de LIMPEZA/LAVAGEM: Aceitar/Recusar carregado na
  // notificação, e o push com a app aberta a pedir releitura. Ao nível da
  // app, pela mesma razão dos ganchos acima.
  NotificationService.trabalhoOfertaAction = (categoria, bookingId, accao) {
    unawaited(responderOfertaDeTrabalhoGlobal(categoria, bookingId, accao));
  };
  NotificationService.trabalhoOfertaReload = releituraDasOfertasDeTrabalho;

  // [Fecho semanal 2026-09-07] Tocar no aviso do painel abre o ecrã certo, no
  // assunto certo — um toque, sem procurar nada. Mesmo sítio e mesma razão do
  // gancho acima: ao nível da app, para não ficar a null com um ecrã por cima.
  NotificationService.abrirAdmin = (rota, ref) {
    final nav = NotificationService.navigatorKey.currentState;
    if (nav == null) return;
    // `weekly_closeout_2026-08-30` → abre já nessa semana.
    const marca = 'weekly_closeout_';
    final semana = ref.startsWith(marca) ? ref.substring(marca.length) : null;
    nav.pushNamed(rota, arguments: semana);
  };

  // [08/11/2026 · m6] Tocar no aviso "Restaurante do dia" abre essa loja pelo
  // mesmo caminho das listas (abrirLojaPorId). Ao nível da app, pela mesma
  // razão dos ganchos acima. Com a app a arrancar do zero (getInitialMessage)
  // o Navigator pode ainda não existir: tenta outra vez daqui a 2 s, uma vez.
  NotificationService.abrirLoja = (restaurantId) {
    if (restaurantId.isEmpty) return;
    void abrir() {
      final ctx = NotificationService.navigatorKey.currentContext;
      if (ctx != null) unawaited(abrirLojaPorId(ctx, restaurantId));
    }

    if (NotificationService.navigatorKey.currentContext != null) {
      abrir();
    } else {
      Future<void>.delayed(const Duration(seconds: 2), abrir);
    }
  };

  // TODO: remover após diagnóstico — handlers globais de crash.
  final originalOnError = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    originalOnError?.call(details);
    _logCrashToSupabase(
      details.exception,
      details.stack ?? StackTrace.empty,
      screen: details.context?.toDescription(),
    );
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    _logCrashToSupabase(error, stack);
    return false;
  };

  // TODO: remover após diagnóstico — mostra aviso em vez de tela branca.
  ErrorWidget.builder = (FlutterErrorDetails details) {
    // [C/adenda 2026-06-30] Em DEBUG mostra o erro REAL no ecrã (em vez de
    // branco) para apanhar excepções de build silenciosas que pintam o body em
    // branco. Em release mantém a mensagem amigável.
    if (kDebugMode) {
      return Material(
        color: Colors.white,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Text(
            'ERRO DE BUILD NESTA TELA\n\n'
            '${details.exceptionAsString()}\n\n'
            '${details.stack ?? ''}',
            style: const TextStyle(color: Colors.red, fontSize: 12),
          ),
        ),
      );
    }
    return Material(
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.all(16),
        child: const Center(
          child: Text(
            'Ocorreu um erro neste ecrã', // app-15-11: PT-PT (era "tela")
            style: TextStyle(color: Colors.red, fontSize: 16),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  };

  // [F] Carrega o diagnóstico de aparelho para o logger de crash. Não bloqueia
  // o arranque (fire-and-forget); se a bridge falhar, os campos ficam null.
  // Bloco 1 (03/12/2026): só depois do diagnóstico, para as linhas levarem
  // o modelo e a versão do aparelho.
  // Bloco 4 (03/12/2026): limite da memória das fotos já no arranque e
  // afinado (mais baixo em telemóveis com pouca RAM) quando se sabe a RAM.
  MemoriaFotos.aplicar(const <String, String>{});
  unawaited(_loadDeviceDiagnostics().then((_) {
    MemoriaFotos.aplicar(_deviceDiag);
    return SaidaAppService.iniciar(
      _registarSaidaApp,
      rastoLigado: () =>
          InterruptoresApp.instance.ligado(InterruptoresApp.rastoSaidaApp),
    );
  }));

  // RGPD (04/10/2026): o consentimento lê-se ANTES de arrancar as
  // notificações. Sem resposta ao aviso de privacidade, o NotificationService
  // fica à espera e o pedido de permissão do sistema só aparece depois de a
  // pessoa responder (ver ConsentStore.load / applyNotificationConsent).
  final consentStore = ConsentStore();
  await consentStore.load();

  if (!kIsWeb) {
    // BUG 13 — Stripe mode toggle. Default = live (safety).
    // For QA com cartões 4242…: pass --dart-define=BORA_STRIPE_MODE=test
    //   AND --dart-define=STRIPE_TEST_PUBLISHABLE_KEY=pk_test_...
    // Edge Fn create-payment-intent + create-mbway-payment-intent leem o
    // BORA_STRIPE_MODE da Edge Fn env (configurada no Supabase Secrets) e
    // escolhem STRIPE_TEST_SECRET_KEY ou STRIPE_SECRET_KEY em conformidade.
    const stripeMode =
        String.fromEnvironment('BORA_STRIPE_MODE', defaultValue: 'live');
    const stripeLivePublishableKey =
        String.fromEnvironment('STRIPE_PUBLISHABLE_KEY');
    const stripeTestPublishableKey =
        String.fromEnvironment('STRIPE_TEST_PUBLISHABLE_KEY');
    const stripePublishableKey = stripeMode == 'test'
        ? stripeTestPublishableKey
        : stripeLivePublishableKey;
    if (stripePublishableKey.isEmpty) {
      throw StateError(
        'Stripe publishable key missing (mode=$stripeMode). '
        'Run with: flutter run --dart-define-from-file=.dart_defines '
        '${stripeMode == "test" ? "--dart-define=BORA_STRIPE_MODE=test --dart-define=STRIPE_TEST_PUBLISHABLE_KEY=..." : ""}',
      );
    }
    Stripe.publishableKey = stripePublishableKey;
    // Duas contas Stripe (02/11/2026): esta é a chave da conta PESSOAL (TVDE e
    // recurso). A folha do cartão troca para a chave que o servidor devolver
    // com cada pagamento (lib/services/stripe_contas.dart).
    StripeContas.chaveDeArranque = stripePublishableKey;
    // nota-90 b1 (06/12/2026): o Merchant ID real, criado na Apple a 06/12
    // (era 'merchant.com.boraapp.app', que nunca existiu).
    Stripe.merchantIdentifier = kAppleMerchantId;
    // 2026-09-07 (missão ios-lancamento) — esquema de retorno do 3DS.
    //
    // Nunca esteve definido. No Android o Stripe safariviewcontroller não é
    // usado e o 3DS volta sozinho, por isso ninguém deu pela falta; no iOS o
    // banco abre o desafio fora da app e, sem esquema registado, o utilizador
    // fica preso no Safari e o pagamento nunca confirma.
    //
    // TEM de ser exactamente igual ao CFBundleURLSchemes do ios/Runner/
    // Info.plist, que é `pt.boraapp.bora` (não `bora`). O mesmo esquema já
    // serve o deep link de recuperação de palavra-passe.
    Stripe.urlScheme = 'pt.boraapp.bora';
    // 2026-05-14 perf: Stripe.applySettings + Firebase chain correm em paralelo
    // (eram em serie). NotificationService depende do Firebase, por isso fica
    // encadeado dentro da mesma future.
    // NOTE: Requires google-services.json (Android) and GoogleService-Info.plist (iOS).
    await Future.wait([
      Stripe.instance.applySettings(),
      // FALHAR AQUI NÃO PODE MATAR O ARRANQUE (2026-09-08).
      //
      // Estava `Firebase.initializeApp().then(...)` cru dentro do `Future.wait`:
      // qualquer erro rebentava o `main()` inteiro e a app não abria de todo.
      // Medido na corrida 34209823345, no simulador iPhone 17 Pro Max: o
      // arranque morria com `[core/not-initialized] Firebase has not been
      // correctly initialized` (main.dart:467) porque no iOS ainda não existe
      // `GoogleService-Info.plist` — está por registar no Firebase, e a chave
      // APNs depende da conta Apple. 937 segundos de gravação com o ecrã
      // inicial do iOS e nem uma captura.
      //
      // No release seria pior do que um teste falhado: um plist em falta ou
      // corrompido no IPA dava uma app que fecha ao abrir, ou seja reprovação
      // certa por 2.1 logo na primeira tentativa do revisor. Sem Firebase a
      // app corre — só não há notificações, que é exactamente o estado de hoje
      // no iPhone.
      () async {
        try {
          await Firebase.initializeApp();
          await NotificationService.instance.init();
        } catch (e) {
          debugPrint('[main] Firebase indisponível — a app segue sem '
              'notificações: $e');
        }
      }(),
      // Sessão 2026-05-17 — foreground service config + canal urgente Android.
      _setupForegroundAndUrgentChannel(),
    ]);

    // Exec6.16 (2026-05-25) — CAMADA 3 support: main isolate alive heartbeat
    // (escreve bora_main_alive_ts a cada 3s). FGS task isolate lê para saber
    // se main está vivo. Stale > 5s → FGS dispara postWakeActivityNotification.
    OfferPresentationGate.bootstrapMainAlive();
  } else {
    // [Estafeta web 2026-09-16] Push na WEB (PWA do estafeta). Até hoje o
    // Firebase só arrancava dentro do `if (!kIsWeb)` acima — no navegador
    // nunca existiu, e por isso nenhum estafeta na web tinha token de push.
    // Fire-and-forget: carrega o SDK da Google pela rede e não pode atrasar
    // o primeiro fotograma nem, falhando, travar o arranque.
    unawaited(_initFirebaseWeb());
  }

  // 2026-05-14 perf: SessionStore.load + ConsentStore.load em paralelo.
  // 2026-09-01: junta-se o idioma escolhido pelo cliente. Tem de estar lido
  // ANTES do runApp, senão o primeiro fotograma sai em português e pisca para
  // inglês à frente de quem escolheu inglês.
  final sessionStore = SessionStore();
  // nota-90 B0.1 (05/12/2026): o conjunto visual (v1 / v2 claro / v2 escuro)
  // também se lê antes do runApp, para a app não abrir num desenho e piscar
  // para outro. Do aparelho vem o último estado conhecido; o servidor
  // confirma logo a seguir, sem travar o arranque.
  await Future.wait([
    sessionStore.load(),
    BoraLang.load(),
    Aparencia.instance.carregarDoAparelho(),
  ]);
  unawaited(Aparencia.instance.atualizarInterruptores());

  Provider.debugCheckInvalidValueType = null;

  // Taxa de pedido pequeno (2026-08-27): le as definicoes uma vez por sessao.
  // Fire-and-forget de proposito — falhar aqui NUNCA pode travar o arranque;
  // sem leitura fica o estado seguro (taxa nenhuma).
  unawaited(SmallOrderFeeService.carregarGlobal());

  // Taxa de serviço do não-parceiro (2026-09-08): 2,50 € → 0,99 €. Mesmo
  // desenho — fire-and-forget, e sem leitura ficam os valores de recurso, que
  // são exactamente os que o servidor tem hoje.
  unawaited(RemoteFeesService.carregar());

  // Interruptor 5.2.1 (missão ios-lancamento): esconder logótipo de loja
  // não-parceira só no iOS. Fire-and-forget — sem leitura, mostra-se o
  // logótipo (estado seguro, igual ao que já acontece hoje).
  unawaited(carregarIosHideNonPartnerLogos());

  // Recuperação de palavra-passe: rede de segurança do arranque.
  //
  // Provado ao vivo a 2026-08-28: o Supabase **substitui** o fragmento do
  // `redirectTo` em vez de lhe acrescentar o token. A ligação do email chega
  // como `https://app.boraguarda.com/#access_token=…&type=recovery`, portanto
  // a rota `/#/redefinir-palavra-passe` NUNCA aparece e nem `routes` nem
  // `onGenerateRoute` a apanham. O cliente aterrava no ecrã de escolha de
  // perfil e não acontecia nada.
  //
  // O ouvinte de `AuthChangeEvent.passwordRecovery` lá em cima também não
  // chega sozinho: o evento pode ser emitido dentro do `initialize()`, antes
  // de alguém estar a ouvir — e `onAuthStateChange` é um stream de difusão,
  // quem chega tarde não recebe o que já passou.
  //
  // Por isso olha-se directamente para o endereço de arranque. Os dois
  // caminhos coexistem de propósito: seja qual for o que dispara primeiro, o
  // ecrã abre. [16/11/2026] O `push` repetido NÃO era inofensivo (dois ecrãs,
  // um a fechar a sessão do outro): só se empurra quando ainda não há nenhum.
  if (arranqueEmRecuperacao(Uri.base)) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ResetPasswordScreen.estaAberto) return;
      NotificationService.navigatorKey.currentState?.push(
        MaterialPageRoute(builder: (_) => const ResetPasswordScreen()),
      );
    });
  }

  // Pagamento que saiu da app pelo mesmo separador (Safari do iPhone bloqueia
  // a janela nova). A app morreu a meio; ao voltar tem de perguntar ao servidor
  // se ficou pago e dizer ao cliente o que aconteceu. Ver
  // `services/retoma_pagamento_web.dart` — cicatriz de 22/09/2026.
  //
  // Fire-and-forget: não há pendente na esmagadora maioria dos arranques, e
  // falhar aqui nunca pode travar a app.
  if (kIsWeb) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(retomarPagamentoWebPendente());
    });
  }

  // nota-90 A2 (05/12/2026): convite por link. Guarda o código que veio no
  // endereço (web: `?c=<código>`) ou no link que abre a app no telemóvel
  // (`pt.boraapp.bora://convite/<código>`, 06/12: sem o pacote do referrer
  // da Play Store) até ser aplicado. Com conta aberta, aplica o que estiver
  // guardado (tenta outra vez com espera crescente se a rede falhar) e volta
  // a tentar sempre que alguém entra na conta. Nunca lança nem trava o
  // arranque.
  unawaited(ConviteEntrada.instance.capturarAoArrancar(
    naWeb: kIsWeb,
    plataforma: defaultTargetPlatform,
    temConta: Supabase.instance.client.auth.currentUser != null,
    url: Uri.base,
  ));
  if (!kIsWeb) {
    ConviteEntrada.instance.ouvirLinks(
      fonte: FonteLinksApp(),
      plataforma: defaultTargetPlatform,
      temConta: () => Supabase.instance.client.auth.currentUser != null,
    );
    // 14/12/2026: https://app.boraguarda.com/l/loja/<id>?… (site do Guarda FC)
    // abre a app instalada na mesma rota dos links /#/loja/<id>?… — com a
    // sessão que a pessoa já tem. Ver services/link_universal.dart. Só no
    // iPhone: lá o FlutterDeepLinkingEnabled está desligado (Info.plist); no
    // Android o Flutter já entrega o link como rota (onGenerateRoute tira o /l).
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      ouvirLinksDaApp(
        fonte: FonteLinksApp(),
        abrir: (rota) {
          void tentar(int n) {
            final nav = NotificationService.navigatorKey.currentState;
            if (nav != null) {
              unawaited(nav.pushNamed(rota));
            } else if (n < 30) {
              Future<void>.delayed(
                  const Duration(milliseconds: 300), () => tentar(n + 1));
            }
          }

          WidgetsBinding.instance.addPostFrameCallback((_) => tentar(0));
        },
      );
    }
  }
  if (Supabase.instance.client.auth.currentUser != null) {
    unawaited(ConviteEntrada.instance.aplicarPendente());
  }
  Supabase.instance.client.auth.onAuthStateChange.listen((estado) {
    if (estado.event == AuthChangeEvent.signedIn) {
      unawaited(ConviteEntrada.instance
          .aplicarPendente(atraso: const Duration(seconds: 20)));
    }
  }, onError: (Object e) => debugPrint('[Convite] auth: $e'));

  // Corrida TVDE a decorrer quando a app (re)arranca: volta sozinha para o
  // ecrã da corrida. Ver `services/retoma_corrida_tvde.dart` — 04/10/2026.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(retomarCorridaTvdeViva());
  });

  // [Web 07/10/2026] O leitor de áudio partilhado da web desbloqueia-se no
  // PRIMEIRO toque em qualquer sítio da página (o Safari só deixa tocar o
  // elemento que já tocou dentro de um gesto). Fora da web não faz nada.
  SoundService.instalarDesbloqueioWeb();

  runApp(MyApp(
    sessionStore: sessionStore,
    consentStore: consentStore,
  ));
}

/// A app arrancou a partir de uma ligação de recuperação de palavra-passe?
///
/// Procura-se o texto em bruto em vez de decompor o fragmento porque ele chega
/// em duas formas conforme o caminho: `#access_token=…&type=recovery` quando o
/// Supabase substitui tudo, e `#/rota#access_token=…&type=recovery` nos links
/// antigos que ainda trazem a rota à frente. A procura simples apanha as duas.
bool arranqueEmRecuperacao(Uri uri) =>
    uri.fragment.contains('type=recovery') ||
    uri.queryParameters['type'] == 'recovery';

class MyApp extends StatefulWidget {
  const MyApp({
    super.key,
    required this.sessionStore,
    required this.consentStore,
  });

  final SessionStore sessionStore;
  final ConsentStore consentStore;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  late final SupportSettingsProvider _supportSettings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _supportSettings = SupportSettingsProvider()..load();
    // Idioma do cliente (2026-09-01): redesenha o MaterialApp inteiro quando a
    // pessoa toca no "PT | EN", para que o `locale` abaixo mude com ele.
    BoraLang.notifier.addListener(_onLangChanged);
    // nota-90 B0.1: redesenha o MaterialApp quando o conjunto visual muda
    // (interruptores do painel ou a escolha em Perfil → Aparência).
    Aparencia.instance.addListener(_onLangChanged);
  }

  void _onLangChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    BoraLang.notifier.removeListener(_onLangChanged);
    Aparencia.instance.removeListener(_onLangChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _supportSettings.load();
      // Exec6.16 CAMADA 4 — força re-subscribe do WebSocket Supabase
      // (Samsung pode tê-lo morto em BG).
      DriverStore.instance?.forceResubscribeIfStale();
      // nota-90 B0.1: o admin ligou/desligou o visual novo entretanto?
      unawaited(Aparencia.instance.atualizarInterruptores());
    }
    BoraBubbleService.onAppLifecycleChange(state);
    SaidaAppService.mudouCicloDeVida(state);
    // Exec6 GATE — alimenta o gate com lifecycle (FG heartbeat).
    OfferPresentationGate.updateLifecycle(state);
  }

  SessionStore get sessionStore => widget.sessionStore;
  ConsentStore get consentStore => widget.consentStore;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<SessionStore>.value(value: sessionStore),
        ChangeNotifierProvider<ConsentStore>.value(value: consentStore),
        ChangeNotifierProvider<SupportSettingsProvider>.value(
          value: _supportSettings,
        ),
        ChangeNotifierProvider<AuthStore>(
          create: (_) => AuthStore(),
        ),
        ChangeNotifierProvider<CartStore>(
          create: (_) => CartStore(),
        ),
        ChangeNotifierProvider<FavoriteStore>(
          create: (_) => FavoriteStore(),
        ),
        ChangeNotifierProvider<ChatStore>(
          create: (_) => ChatStore(),
        ),
        ChangeNotifierProvider<DriverStore>(
          create: (_) => DriverStore(),
        ),
        ChangeNotifierProvider<RestaurantStore>(
          create: (context) {
            final store = RestaurantStore();
            // 27/11/2026: o carrinho de Festas sabe se leva encomenda de festa
            // pela prateleira dos produtos.
            context.read<CartStore>().categoriaDoProduto =
                store.productCategoryById;
            return store;
          },
        ),
        ChangeNotifierProvider<ReservationStore>(
          create: (_) => ReservationStore(),
        ),
        ChangeNotifierProvider<ServicesStore>(
          create: (_) => ServicesStore(),
        ),
        ChangeNotifierProvider<TvdeStore>(
          create: (_) => TvdeStore(),
        ),
        ChangeNotifierProvider<TvdeDriverStore>(
          create: (_) => TvdeDriverStore(),
        ),
        ChangeNotifierProvider<TvdeChatStore>(
          create: (_) => TvdeChatStore(),
        ),
        ChangeNotifierProvider<CleaningStore>(
          create: (_) => CleaningStore(),
        ),
        ChangeNotifierProvider<CleanerStore>(
          create: (_) => CleanerStore(),
        ),
        ChangeNotifierProvider<CleaningChatStore>(
          create: (_) => CleaningChatStore(),
        ),
        ChangeNotifierProvider<ServicosAcabadosStore>(
          create: (_) => ServicosAcabadosStore(),
        ),
        ChangeNotifierProvider<CarwashStore>(
          create: (_) => CarwashStore(),
        ),
        ChangeNotifierProvider<WasherStore>(
          create: (_) => WasherStore(),
        ),
        // CASA (31/10): o cliente (CasaStore) e o profissional (HandymanStore)
        // da Casa e manutenção, no molde da limpeza e da lavagem.
        ChangeNotifierProvider<CasaStore>(
          create: (_) => CasaStore(),
        ),
        ChangeNotifierProvider<HandymanStore>(
          create: (_) => HandymanStore(),
        ),
        ChangeNotifierProvider<PartnerReservasStore>(
          create: (_) => PartnerReservasStore(),
        ),
        ChangeNotifierProvider<PartnerAppointmentsStore>(
          create: (_) => PartnerAppointmentsStore(),
        ),
        ChangeNotifierProxyProvider<RestaurantStore, PartnerProductStore>(
          create: (_) => PartnerProductStore(),
          update: (_, RestaurantStore restaurantStore,
              PartnerProductStore? partnerProductStore) {
            partnerProductStore ??= PartnerProductStore();
            partnerProductStore.updateRestaurantStore(restaurantStore);
            return partnerProductStore;
          },
        ),
        ChangeNotifierProxyProvider3<AuthStore, DriverStore, RestaurantStore,
            OrderStore>(
          create: (context) => OrderStore(
            driverStore: context.read<DriverStore>(),
          ),
          update: (_, AuthStore authStore, DriverStore driverStore,
              RestaurantStore restaurantStore, OrderStore? orderStore) {
            // [14/11/2026 estafeta-lento] Este update corre a cada aviso do
            // AuthStore, do DriverStore (cada posição GPS do estafeta) e do
            // RestaurantStore. updateAuthStore recarrega TODOS os pedidos, por
            // isso só se chama quando a conta muda — antes saíam até 59 GET
            // /orders por minuto durante uma entrega.
            final authKey = '${authStore.userId}|'
                '${authStore.currentClient != null}|'
                '${authStore.currentDriver != null}|'
                '${authStore.currentPartner != null}';
            if (_orderStoreAuthKey[orderStore!] != authKey) {
              _orderStoreAuthKey[orderStore] = authKey;
              orderStore.updateAuthStore(authStore);
            }
            orderStore.updateDriverStore(driverStore);
            orderStore.updateRestaurantStore(restaurantStore);
            return orderStore;
          },
        ),
        ProxyProvider2<DriverStore, OrderStore, DispatchEngine>(
          create: (_) => DispatchEngine(),
          update: (_, DriverStore driverStore, OrderStore orderStore,
              DispatchEngine? engine) {
            engine ??= DispatchEngine();
            engine.attach(
              orderStore: orderStore,
              driverStore: driverStore,
            );
            orderStore.updateDispatchEngine(engine);
            return engine;
          },
          dispose: (_, DispatchEngine engine) => engine.dispose(),
        ),
        // [nota-90 B11 · 05/12/2026] Pedido no ecrã bloqueado (Android): escuta
        // o armazém de pedidos por fora e mantém um aviso fixo por pedido em
        // curso do cliente. Depois do OrderStore (depende dele) e sem esperar
        // que alguém o leia (lazy: false). Interruptor do painel:
        // feature_pedido_ecra_bloqueado.
        ProxyProvider2<AuthStore, OrderStore, PedidoEcraBloqueadoService>(
          lazy: false,
          create: (_) => PedidoEcraBloqueadoService(),
          update: (_, AuthStore authStore, OrderStore orderStore,
              PedidoEcraBloqueadoService? servico) {
            servico ??= PedidoEcraBloqueadoService();
            servico.attach(
              escutar: orderStore,
              pedidos: () => orderStore.ordersForCurrentClient(
                phone: authStore.currentClient?.phone,
                userId: authStore.userId,
              ),
              aCarregar: () => orderStore.isLoading,
            );
            return servico;
          },
          dispose: (_, PedidoEcraBloqueadoService servico) =>
              servico.dispose(),
        ),
      ],
      child: MaterialApp(
        navigatorKey: NotificationService.navigatorKey,
        debugShowCheckedModeBanner: false,
        title: 'BORA APP',
        // nota-90 B0.1 (05/12/2026): com `feature_visual_v2` e
        // `feature_modo_escuro` desligados isto é o AppTheme.lightTheme de
        // sempre (conjunto v1), sem tema escuro e preso ao claro.
        theme: temaDados(Aparencia.instance.claro),
        darkTheme: Aparencia.instance.escuro == null
            ? null
            : temaDados(Aparencia.instance.escuro!),
        themeMode: Aparencia.instance.modo,
        // BUG #12 (2026-05-13) — localizations PT-PT/BR/EN. Sem delegates,
        // showDatePicker crashava silencioso em Android (calendario em
        // branco). Default locale PT-PT.
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [
          Locale('pt', 'PT'),
          Locale('pt', 'BR'),
          Locale('en'),
          // 28/12/2026: chinês no painel do parceiro (Fuku Sushi).
          Locale('zh', 'CN'),
        ],
        // 2026-09-01: segue o alternador PT|EN do cliente. Arranca sempre em
        // PT-PT — `BoraLang.load()` ignora o idioma do aparelho de propósito.
        locale: BoraLang.locale,
        // Quando o idioma muda, a chave muda e o Navigator é reconstruído de
        // raiz. Sem isto, um ecrã que já esteja empilhado guarda o texto antigo:
        // o Flutter reaproveita a página construída e não volta a chamar o
        // build dela só porque um antecessor foi redesenhado.
        // [Oferta sobreposta 20/09] `TvdeOfferOverlayHost` envolve o Navigator
        // inteiro: a oferta TVDE (imediata ou de reserva) desenha-se por cima
        // de QUALQUER ecrã — corrida activa, chat, agenda, ganhos, entregas,
        // outro papel. Foi a falta disto que deixou o Danilo sem cartão a
        // 20/09, com a oferta da reserva a tocar e o ecrã da corrida por cima.
        // [09/10 · Mayra] `TrabalhoOfertaOverlayHost`: a oferta de LIMPEZA e
        // de LAVAGEM em ecrã inteiro, com som em ciclo, por cima de qualquer
        // ecrã e de qualquer papel — o mesmo princípio da oferta TVDE.
        // nota-90 B0.1 (06/12/2026): Perfil → Tamanho da letra. Com o
        // interruptor `feature_letra_grande` desligado `aplicarLetra` devolve
        // a árvore tal e qual (a letra é a do telemóvel, como sempre).
        builder: (context, child) => Aparencia.instance.aplicarLetra(
          context,
          KeyedSubtree(
            key: ValueKey<AppLang>(BoraLang.current),
            child: TvdeOfferOverlayHost(
              child: TrabalhoOfertaOverlayHost(
                key: trabalhoOfertaHostKey,
                // [29/10/2026 · adendo 4, item 1] barra do pedido ativo por cima de
                // todos os ecrãs do cliente (interruptor feature_barra_pedido_ativo).
                child:
                    BarraPedidoAtivoHost(child: child ?? const SizedBox.shrink()),
              ),
            ),
          ),
        ),
        navigatorObservers: [
          routeObserver,
          crashRouteObserver,
          painelSempreClaro,
        ],
        routes: {
          '/role': (_) => const RoleScreen(),
          '/login': (_) => const LoginScreen(),
          '/admin': (_) => const AdminDashboardScreen(),
          // 5F-β — deep link de notificação push crosstalk_critical
          '/admin/crosstalk': (_) => const AdminCrosstalkScreen(),
          // Missão 02/09/2026 — WhatsApp da loja (bot que resolve)
          '/admin/whatsapp': (_) => const AdminWhatsappScreen(),
          // Missão agentes-email-2026-10-21 — caixa de e-mail de cada agente @boraguarda.com
          '/admin/agentes-email': (_) => const AdminAgentesEmailScreen(),
          // Missão 02/09/2026 (noite) — Motores: o roteador Motor Bora (quota, latência, pausar)
          '/admin/motores': (_) => const AdminMotoresScreen(),
          // Missão predio-bora-2026-12-23 — o prédio dos agentes (andares, salas acesas, RH).
          '/admin/predio': (_) => const AdminPredioScreen(),
          // Missão vigias-painel-2026-12-23 — casos do vigia, painel de empresa grande e fichas (argumento = id).
          '/admin/casos': (_) => const AdminCasosScreen(),
          '/admin/painel-novo': (_) => const AdminPainelNovoScreen(),
          '/admin/ficha-estafeta': (ctx) => AdminFichaScreen.estafeta(id: '${ModalRoute.of(ctx)?.settings.arguments ?? ''}'),
          '/admin/ficha-loja': (ctx) => AdminFichaScreen.loja(id: '${ModalRoute.of(ctx)?.settings.arguments ?? ''}'),
          // Missão hermes-diretor-2026-11-20 (B10) — o Danilo vê e manda no Hermes (o robô diretor):
          // autorizações (o Hermes manda o link /admin/autorizacoes/<id>, tratado no onGenerateRoute),
          // sentinela (o vigia) e lições dos robôs.
          '/admin/autorizacoes': (_) => const AdminAutorizacoesScreen(),
          '/admin/sentinela': (_) => const AdminSentinelaScreen(),
          '/admin/licoes-robos': (_) => const AdminLicoesRobosScreen(),
          // Missão jev-decisor-2026-09-23 — Decisor (Jev/Gemini): lista, custo do dia, sombra/ativo.
          '/admin/decisoes': (_) => const AdminDecisoesScreen(),
          // Missão sistema-conteudo-14-11 (bloco 5.3) — Caixa de guardados + "Correr agora" do agente de segunda.
          '/admin/caixa-guardados': (_) => const AdminCaixaGuardadosScreen(),
          // Missão loja-semanal-terca-2026-12-13 — os avisos (push/Telegram) das entregas semanais apontam para aqui.
          '/admin/entregas-semanais': (_) => const AdminEntregasSemanaisScreen(),
          // Missão tvde-conformidade-lei-59-2026 — avisos de conformidade/queixas/SOS apontam para aqui.
          '/admin/tvde-conformidade': (_) => const AdminTvdeConformidadeScreen(),
          // 5G — métricas detalhadas das propostas IA
          '/admin/suggestions/metrics': (_) =>
              const AdminSkillSuggestionsMetricsScreen(),
          // Sessão 6 §44 — Avaliações
          '/admin/ratings': (_) => const AdminRatingsScreen(),
          // nota-90 (achado-9): destino do aviso `mbway_falhas_dia`.
          '/admin/mbway-falhas': (_) => const AdminMbwayFalhasScreen(),
          '/admin/fotos-nosso-servidor': (_) => const AdminEspelhoFotosScreen(),
          // nota-90 · B6: é AQUI que abre o aviso "avaliação denunciada"
          // (deep_link gravado por denunciar_avaliacao).
          '/admin/avaliacoes-lojas': (_) => const AdminAvaliacoesLojasScreen(),
          // Acertos da semana (2026-09-07) — é AQUI que o aviso do fecho abre.
          // Faltava esta linha: o push do digest mandava '/admin/acertos-semana'
          // e, como a rota não existia, tocar no aviso não abria nada. O ecrã
          // já estava construído e ligado ao painel; só ninguém lhe deu morada.
          // O argumento é a semana (YYYY-MM-DD), para abrir já na semana certa.
          '/admin/acertos-semana': (ctx) => AdminAcertosSemanaScreen(
                semanaInicial:
                    ModalRoute.of(ctx)?.settings.arguments as String?,
              ),
          // Fechos Semanais (2026-06-12) — ecrã antigo. Mantido porque o push
          // de versões já instaladas ainda aponta para cá; reencaminha para os
          // Acertos da semana em vez de mostrar duas verdades (PADRÃO 2.5).
          '/admin/settlements': (_) => const AdminAcertosSemanaScreen(),
          // Fecho mensal (2026-09-29) — o email do dia 1 e o aviso dos recibos
          // verdes (dia 10) apontam para aqui. Argumento opcional: 'YYYY-MM'.
          '/admin/fecho-mensal': (ctx) => AdminFechoMensalScreen(
                mesInicial: ModalRoute.of(ctx)?.settings.arguments as String?,
              ),
          // Marcações (2026-09-14, painel-admin-limpo) — a falta deixou de ser
          // automática; o cron e o parceiro mandam avisos para estas duas
          // rotas, que abrem o mesmo ecrã no separador certo.
          '/admin/marcacoes-por-confirmar': (_) =>
              const AdminMarcacoesConfirmacaoScreen(),
          '/admin/dinheiro-retido-falta': (_) =>
              const AdminMarcacoesConfirmacaoScreen(abaInicial: 1),
          // Missão maiores-18 (07/10/2026) — tabaco/álcool, verificação de idade.
          '/admin/maiores-18': (_) => const AdminMaiores18Screen(),
          // PARTE A (2026-07-17) — deep links dos 5 pushes admin persistentes
          '/admin/robot': (_) => const AdminRobotSuggestionsScreen(),
          '/admin/drivers/approval': (_) => const AdminDriverApprovalScreen(),
          '/admin/partners/pending': (_) => const AdminPartnersPendingScreen(),
          '/admin/tvde/access-requests': (_) =>
              const AdminTvdeAccessRequestsScreen(),
          '/admin/tvde/noshows': (_) => const AdminTvdeNoShowsScreen(),
          // [Reserva agendada 2026-08-19] O backend já manda os alertas de
          // reserva para esta rota (notify_admin_urgent_push em
          // tvde_schedule_ride e tvde_reservation_redispatch).
          '/admin/tvde/reservas': (_) => const AdminTvdeReservasScreen(),
          '/admin/cleaning/cleaners': (_) => const AdminCleaningCleanersScreen(),
          // [Paridade 2026-09-21] Os deep_link mais usados pela caixa de
          // avisos do admin (admin_notifications) NÃO tinham rota: tocar no
          // aviso rebentava com "Null check operator" em _onUnknownRoute
          // (4× no build 608, 19/09). Contados na base: /admin/users 122,
          // /admin/tvde 62, /admin/orders 31, /admin/robot-suggestions 29,
          // /admin/ledger 4, /admin/limpeza/{id} 3.
          '/admin/users': (_) => const AdminClientsScreen(),
          '/admin/tvde': (_) => const AdminTvdeRidesScreen(),
          '/admin/tvde/pagamentos': (_) =>
              const AdminTvdePagamentosScreen(),
          // [ronda-fecho 2026-09-23] E/D4: Pendências de operação e Conformidade
          // legal, mais as rotas que os RPCs devolvem em accao.rota / itens.rota
          // e que nunca tinham sido registadas (os ecrãs já existiam).
          '/admin/pendencias': (_) => const AdminPendenciasOperacaoScreen(),
          // [14/10] deep link do alarme "cliente não consegue pedir".
          '/admin/saude-web': (_) => const AdminWebHealthScreen(),
          // [02/11, chaves-varredura] deep links dos avisos "PAGOU E NÃO TEM PEDIDO"
          // (vigia_pago_sem_pedido) e "CHAVE RECUSADA" (vigia diário das chaves):
          // não estavam registados — tocar no aviso não abria nada.
          '/admin/orphans': (_) => const AdminOrphanPaymentsScreen(),
          '/admin/system-health': (_) => const AdminSaudeChavesScreen(),
          // [16/11, servidor-nao-travar] deep link do aviso "SERVIDOR CARREGADO".
          '/admin/vigia-servidor': (_) => const AdminVigiaServidorScreen(),
          // [17/11 · lupa-sugestoes] o que a lupa sugere com 1-2 letras.
          '/admin/lupa-sugestoes': (_) => const AdminLupaSugestoesScreen(),
          // [Ficha legal · 23/09] deep link do aviso diário de documentos.
          '/admin/motoristas-documentos': (_) =>
              const AdminMotoristasDocumentosScreen(),
          '/admin/conformidade': (_) => const AdminConformidadeLegalScreen(),
          // [01/11/2026 · B8] "Painel > Revisões" dos avisos de revisão pedida.
          '/admin/revisoes': (_) => const AdminRevisoesScreen(),
          // [20/10/2026] deep link do aviso "Comprovativo de atividade para analisar".
          '/admin/comprovativo-atividade': (_) =>
              const AdminComprovativoAtividadeScreen(),
          // [29/10/2026 · adendo 3] robô fiscal de documentos (deep link do aviso "tem tudo certo").
          '/admin/documentos-robo': (_) => const AdminRoboDocumentosScreen(),
          // [08/12/2026 · cae-cadastro] deep link dos avisos do código de atividade e dos prazos.
          '/admin/codigos-atividade': (_) => const AdminCodigosAtividadeScreen(abaInicial: 1),
          '/admin/reembolsos': (_) => const AdminReceiptsScreen(),
          '/admin/tvde/ida-e-volta': (_) => const AdminTvdeRoundtripsScreen(),
          '/admin/tvde/pagos-sem-corrida': (_) =>
              const AdminTvdePagosSemCorridaScreen(),
          '/admin/drivers': (_) => const AdminDriversScreen(),
          // [08/11/2026 · missão m2] fila de espera + semáforo da conta.
          '/admin/estafetas': (_) => const AdminEstafetasFilaScreen(),
          '/admin/tvde/cancelamentos': (_) =>
              const AdminTvdeCancellationsScreen(),
          '/admin/reservas/presas': (_) => const AdminStuckReservationsScreen(),
          '/admin/configuracoes': (_) => const AdminPlatformSettingsScreen(),
          // Bora Assistente (07/10/2026): painel do assistente de compras.
          '/admin/assistente': (_) => const AdminAssistenteScreen(),
          // Bora Assistente — ecrã do cliente. No web aceita
          // /#/assistente?proposta=<uuid> (link do e-mail/push) e enche logo
          // o carrinho dessa proposta.
          '/assistente': (_) => AssistantChatScreen(
                propostaInicial: propostaDaUrl(Uri.base),
              ),
          '/admin/parceiros': (_) => const AdminPartnersScreen(),
          '/admin/notificacoes': (_) => const AdminSendNotificationScreen(),
          '/admin/orders': (_) => const AdminOrdersScreen(),
          // 27/12/2026: o painel novo e o robô do painel mandam '/admin/pedidos';
          // sem isto abria "Página não encontrada".
          '/admin/pedidos': (_) => const AdminOrdersScreen(),
          '/admin/robot-suggestions': (_) => const AdminRobotSuggestionsScreen(),
          '/admin/ledger': (_) => const AdminExtratoDonoScreen(),
          // [ronda 04/10/2026 · admin-geral] Avisos que abriam "Página não
          // encontrada": contados em admin_notifications.deep_link —
          // /admin/appointments 10, /admin/support-escalations 2,
          // /admin/receipts 2, /admin/carwash 1 — e os alertas das lojas por
          // telefone (/admin/encomendas-telefone, criados a 04/10).
          '/admin/appointments': (_) => const AdminAppointmentsScreen(),
          '/admin/receipts': (_) => const AdminReceiptsScreen(),
          '/admin/support-escalations': (_) =>
              const AdminSupportEscalationsScreen(),
          // [app-15-11 · auditoria S5] Três links que os avisos usam e que
          // abriam "Página não encontrada": o pedido de ajuda sem conversa
          // (notify_support_ticket_admin → lista de pedidos, a entrada
          // "Suporte — Tickets" do menu), o reembolso de pedido cancelado
          // pelo sistema (order_refund_needed/_auto → "Cancelamentos") e o
          // reembolso de corrida que falhou (tvde_reembolso_falhou →
          // "Corridas" do Bora Motorista).
          '/admin/support': (_) => const AdminSupportTicketsScreen(),
          '/admin/cancellations': (_) => const AdminCancellationsScreen(),
          // 30/11/2026: destino do alerta "cancelamento há mais de 10 min por
          // aprovar" (_cron_alerta_cancelamento_por_aprovar).
          '/admin/pending-actions': (_) => const AdminPendingActionsScreen(),
          '/admin/tvde/corridas': (_) => const AdminTvdeRidesScreen(),
          // Adendo 1 m4 (08/11/2026): todas as conversas do chat do suporte.
          // A conversa de uma sessão (/admin/support/sessions/<id>) está no
          // onGenerateRoute: é o link dos avisos e do push do admin.
          '/admin/support/conversas': (_) =>
              const AdminSuporteConversasScreen(),
          // Conversas ao vivo (15/11/2026): os 3 robôs numa lista só. A
          // conversa (/admin/conversas/<origem>/<id>) está no onGenerateRoute.
          '/admin/conversas': (_) => const AdminConversasAoVivoScreen(),
          // Atendente de voz do telefone (25/11/2026): lista das chamadas.
          kRotaChamadasVoz: (_) => const AdminChamadasVozScreen(),
          '/admin/carwash': (_) => const AdminCarwashScreen(),
          '/admin/encomendas-telefone': (_) =>
              const AdminEncomendasTelefoneScreen(),
          // Ecrãs novos da mesma ronda (bloqueios, chat TVDE, reativação).
          '/admin/bloqueios': (_) => const AdminBloqueiosScreen(),
          '/admin/tvde/chats': (_) => const AdminTvdeChatsScreen(),
          '/admin/reativacao': (_) => const AdminReativacaoScreen(),
          // nota-90 B14: destino dos avisos de cartão-presente (por rever,
          // devolução por fechar).
          '/admin/cartoes-presente': (_) => const AdminCartoesPresenteScreen(),
          // BLOCO D (2026-07-28) — QR codes impressos apontam para
          // https://bora-app-web.pages.dev/#/registo-cliente. URL CANÓNICA:
          // não renomear. Cai directo no registo de cliente (quem lê o cartaz
          // é cliente); com sessão activa, redirecciona para a home.
          QrClientSignupScreen.routeName: (_) => const QrClientSignupScreen(),
          // Recuperação de palavra-passe — destino do `redirectTo` do email.
          // URL CANÓNICA: https://bora-app-web.pages.dev/#/redefinir-palavra-passe
          // (fonte única em lib/config/auth_links.dart). Não renomear: está
          // gravada nas Redirect URLs do Supabase e nos emails já enviados.
          ResetPasswordScreen.routeName: (_) => const ResetPasswordScreen(),
        },
        onGenerateRoute: (settings) {
          // O Supabase acrescenta o token DEPOIS do fragmento que já vem no
          // redirectTo, pelo que a rota chega suja
          // (`/redefinir-palavra-passe#access_token=…` ou `…?code=…`).
          // O ecrã lê o token de `Uri.base` — aqui só é preciso reconhecê-la.
          var name = settings.name ?? '';
          // 14/12/2026: link sem # que abre a app instalada,
          // https://app.boraguarda.com/l/loja/<id>?… — no Android o Flutter
          // entrega-o como rota /l/loja/<id>?…; é a mesma rota sem o /l.
          if (name.startsWith(kPrefixoLinkApp)) {
            name = name.substring(kPrefixoLinkApp.length - 1);
          }
          // Links vindos de fora (site, QR, WhatsApp) para uma ficha concreta:
          //   /#/loja/{restaurant_id}      /#/servico/{service_provider_id}
          // URLs CANÓNICAS — o bora-site aponta para aqui. Não renomear.
          for (final par in const [
            (DeepLinkStoreScreen.prefixoLoja, 'loja'),
            (DeepLinkStoreScreen.prefixoServico, 'servico'),
          ]) {
            if (name.startsWith(par.$1)) {
              final id = Uri.decodeComponent(
                  name.substring(par.$1.length).split(RegExp(r'[?#]')).first);
              if (id.isNotEmpty) {
                final q = name.indexOf('?');
                return MaterialPageRoute<void>(
                  builder: (_) => DeepLinkStoreScreen(
                      tipo: par.$2,
                      id: id,
                      // 13/12/2026: ?add=…&tam=… (carrinho) e &demo=… .
                      query: q < 0 ? null : name.substring(q + 1)),
                  settings: settings,
                );
              }
            }
          }
          // nota-90 B13: link de um pedido em grupo, /#/grupo/{codigo}.
          // URL CANÓNICA (vai nas mensagens partilhadas). Não renomear.
          if (name.startsWith(PedidoGrupoLink.prefixo)) {
            final codigo = PedidoGrupoLink.codigoDe(name);
            if (codigo != null) {
              return MaterialPageRoute<void>(
                builder: (_) => PedidoGrupoEntrarScreen(codigo: codigo),
                settings: settings,
              );
            }
          }
          // nota-90 B14 (05/12/2026): link de um cartão-presente,
          //   /#/cartao/{código}   — URL CANÓNICA, está nos links já enviados.
          if (name.startsWith(CartaoPresenteResgatarScreen.prefixo)) {
            final codigo = Uri.decodeComponent(name
                .substring(CartaoPresenteResgatarScreen.prefixo.length)
                .split(RegExp(r'[?#]'))
                .first);
            if (codigo.isNotEmpty) {
              return MaterialPageRoute<void>(
                builder: (_) =>
                    CartaoPresenteResgatarScreen(codigoInicial: codigo),
                settings: settings,
              );
            }
          }
          if (name.startsWith(ResetPasswordScreen.routeName)) {
            return MaterialPageRoute<void>(
              builder: (_) => const ResetPasswordScreen(),
              settings: settings,
            );
          }
          // 2026-09-21 (contas claras C2): o aviso "pedido no vermelho"
          // (admin_notifications.deep_link) aponta para /admin/orders/{id};
          // sem isto, tocar no aviso rebentava com rota desconhecida.
          if (name.startsWith('/admin/orders/')) {
            final id = Uri.decodeComponent(
                name.substring('/admin/orders/'.length).split(RegExp(r'[?#]')).first);
            if (id.isNotEmpty) {
              return MaterialPageRoute<void>(
                builder: (_) => AdminOrderDetailScreen(orderId: id),
                settings: settings,
              );
            }
          }
          // hermes-diretor B10: /admin/autorizacoes/<id> abre a lista com esse pedido em destaque.
          if (name.startsWith('/admin/autorizacoes/')) {
            final id = int.tryParse(Uri.decodeComponent(
                name.substring('/admin/autorizacoes/'.length).split(RegExp(r'[?#]')).first));
            return MaterialPageRoute<void>(
              builder: (_) => AdminAutorizacoesScreen(destacarId: id),
              settings: settings,
            );
          }
          // Adendo 1 m4 (08/11/2026): o aviso "cliente escreveu ao suporte"
          // (e o push do admin) abre logo a conversa dessa sessão.
          final sessaoSuporte = sessaoDoLink(name);
          if (sessaoSuporte != null) {
            return MaterialPageRoute<void>(
              builder: (_) =>
                  AdminSuporteConversaScreen(sessionId: sessaoSuporte),
              settings: settings,
            );
          }
          // Conversas ao vivo (15/11/2026): o aviso e o push de cada mensagem
          // de cliente (suporte da app, Amigo, lojas no WhatsApp) abrem logo
          // a conversa: /admin/conversas/<origem>/<id>.
          // Atendente de voz (25/11/2026): o aviso e o push de cada chamada
          // abrem logo a chamada: /admin/chamadas/<id>.
          final chamadaVoz = chamadaVozDoLink(name);
          if (chamadaVoz != null) {
            return MaterialPageRoute<void>(
              builder: (_) => AdminChamadaVozScreen(chamadaId: chamadaVoz),
              settings: settings,
            );
          }
          final conversaAoVivo = conversaDoLink(name);
          if (conversaAoVivo != null) {
            return MaterialPageRoute<void>(
              builder: (_) => AdminConversaAoVivoScreen(
                origem: conversaAoVivo.origem,
                conversaId: conversaAoVivo.conversaId,
              ),
              settings: settings,
            );
          }
          // [Paridade 2026-09-21] avisos de limpeza apontam para
          // /admin/limpeza/{id}; cai na lista de reservas de limpeza.
          if (name.startsWith('/admin/limpeza/')) {
            return MaterialPageRoute<void>(
              builder: (_) => const AdminCleaningBookingsScreen(),
              settings: settings,
            );
          }
          // §44 — deep link da push low_rating: /partner/ratings precisa
          // restaurant_id + restaurant_name nos arguments.
          if (settings.name == '/partner/ratings' ||
              settings.name == '/restaurant/ratings') {
            final args = settings.arguments;
            if (args is Map) {
              final id = args['restaurant_id']?.toString();
              final name = args['restaurant_name']?.toString() ?? 'Restaurante';
              if (id != null) {
                return MaterialPageRoute<void>(
                  builder: (_) => RestaurantRatingsListScreen(
                    restaurantId: id,
                    restaurantName: name,
                  ),
                );
              }
            }
          }
          if (settings.name == '/driver/ratings') {
            final args = settings.arguments;
            if (args is Map) {
              final id = args['driver_id']?.toString();
              final name = args['driver_name']?.toString() ?? 'Estafeta';
              if (id != null) {
                return MaterialPageRoute<void>(
                  builder: (_) => DriverRatingsListScreen(
                    driverId: id,
                    driverName: name,
                  ),
                );
              }
            }
          }
          return null;
        },
        // [Paridade 2026-09-21] Rede de segurança: uma rota que ninguém
        // conhece (um deep_link novo num aviso, um link velho) abre uma
        // página simples com "Voltar" em vez de rebentar a app inteira com
        // "Null check operator used on a null value" dentro do Flutter
        // (_WidgetsAppState._onUnknownRoute exige este callback).
        onUnknownRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (ctx) => Scaffold(
            appBar: AppBar(title: const Text('Página não encontrada')),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.link_off, size: 44),
                    const SizedBox(height: 12),
                    Text(
                      'Este atalho já não existe (${settings.name ?? ''}).',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).maybePop(),
                      child: const Text('Voltar'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        // Adendo3 (2026-08-16): AppUpdateGate — aviso/bloqueio de atualização
        // (padrão Glovo/Uber) no arranque e ao voltar ao foreground.
        home: const AppUpdateGate(
            child: ConsentBanner(
                child: _BackToBackgroundWrapper(
                    child: _ServerMirrorOnResume(
                        // 2026-08-29 — o trabalho aceite manda no ecra.
                        // Envolve TUDO: a barra de voltar ao trabalho
                        // aparece esteja a pessoa no ecra que estiver, e
                        // ao abrir a app cai-se dentro do trabalho a meio
                        // em vez de no ecra de motorista.
                        child: AtalhoTrabalhoEmCurso(
                            child: _RootNavigator()))))),
      ),
    );
  }
}

/// CAMADA 2 (Stuart pattern, exec6.16 2026-05-25) — back button intercept.
/// Em vez de destruir MainActivity (default), chama moveTaskToBack(true) via
/// MethodChannel nativo. Resultado: app vai a background (igual ao HOME)
/// MAS Activity sobrevive → main isolate + WebSocket Supabase continuam vivos.
/// Sem isto, BACK no driver_home → MaterialApp pop → Activity finish → main
/// isolate morre → realtime morre → ofertas perdidas.
/// Espelho do servidor ao voltar ao foreground (2026-08-16, corrida d947b446):
/// o realtime pode morrer em background sem disparar onError/onDone (Samsung
/// mata o WebSocket) e as telas de acompanhamento ficavam presas num estado
/// velho. Ao retomar, rebusca do SERVIDOR os pedidos e a corrida TVDE ativa —
/// a tela nunca assume o estado local como verdade.
class _ServerMirrorOnResume extends StatefulWidget {
  const _ServerMirrorOnResume({required this.child});
  final Widget child;

  @override
  State<_ServerMirrorOnResume> createState() => _ServerMirrorOnResumeState();
}

class _ServerMirrorOnResumeState extends State<_ServerMirrorOnResume>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // [16/11/2026 servidor-nao-travar] Só relê se a app esteve mesmo em
  // segundo plano e no máximo de 15 em 15 s (regras em PortaoReleitura).
  final PortaoReleitura _portao = PortaoReleitura();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (!_portao.deveReler(state, DateTime.now())) return;
    context.read<OrderStore>().loadOrders();
    // 04/11/2026: o interruptor do Bora Motorista relê-se ao voltar à app.
    unawaited(TvdeVisibilidade.refresh());
    context.read<TvdeStore>().refreshActiveRide();
    context.read<CleaningStore>().refreshTracked();
    context.read<CarwashStore>().refreshTracked();
    context.read<CasaStore>().refreshTracked();
    // Lei da casa (varredura 2026-08-17): reservas e marcações não têm canal
    // realtime — sem este refetch, quem esperava a confirmação só a via ao
    // navegar à mão. Best-effort: as duas re-buscam do servidor no foreground.
    context.read<ReservationStore>().fetchMyReservations();
    context.read<ServicesStore>().fetchMyAppointments();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _BackToBackgroundWrapper extends StatelessWidget {
  const _BackToBackgroundWrapper({required this.child});
  final Widget child;

  static const _native = MethodChannel('pt.boraapp.bora/native');

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        try {
          await _native.invokeMethod<bool>('moveTaskToBack');
        } catch (e) {
          debugPrint('[BackToBackground] moveTaskToBack error: $e');
        }
      },
      child: child,
    );
  }
}

class _RootNavigator extends StatelessWidget {
  const _RootNavigator();

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionStore>();
    final auth = context.watch<AuthStore>();

    final role = session.role;
    final client = auth.currentClient;
    final driver = auth.currentDriver;

    if (!session.isInitialized) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (role == null) {
      return const RoleScreen();
    }

    switch (role) {
      case UserRole.client:
        // Termos de 01/10/2026 (fecho-mensal): aceitação obrigatória no arranque.
        if (client != null) {
          return const TermsGate(audience: 'cliente', child: ClientMainScreen());
        }
        // Visitante (26/10): vê a app sem conta; a conta pede-se ao finalizar.
        if (auth.isVisitante) return const ClientMainScreen();
        return const ClientLoginScreen();

      case UserRole.driver:
        if (driver != null) {
          final Widget estafeta;
          if (session.hasDriverSignupDraft) {
            estafeta = const DriverSignupScreen();
          } else if (driver.vehicleType == VehicleType.carPassengers) {
            // TVDE — motorista de passageiros entra no modo passageiros (Plano §4).
            // O próprio ecrã gateia pending/rejected, igual ao DriverHomeScreen.
            // 04/11/2026 (fechar-bora-motorista): com `tvde_app_visivel`
            // fechado entra na home normal do estafeta (os 4 motoristas de
            // carro aprovados fazem também entregas: work_mode 'everything').
            estafeta = ValueListenableBuilder<bool>(
              valueListenable: TvdeVisibilidade.visivel,
              builder: (_, aberto, __) => aberto
                  ? const TvdeDriverHomeScreen()
                  : const TermsGate(
                      audience: 'estafeta', child: DriverMainScreen()),
            );
          } else {
            // Bloco F (10/11/2026): a casa do estafeta tem barra de baixo
            // (Início · Ganhos · Pedidos · Conta). O Início é o
            // DriverHomeScreen de sempre, montado dentro do DriverMainScreen.
            estafeta =
                const TermsGate(audience: 'estafeta', child: DriverMainScreen());
          }
          // PORTÃO POR PAPEL (02/10/2026): perfil de estafeta por aprovar não
          // prende quem já tem a limpeza ou a lavagem aprovada.
          // [09/10 · Mayra] E quem tem vários papéis aprovados entra no papel
          // com trabalho à espera ou no ÚLTIMO modo usado — por isso o portão
          // passa a envolver também o estafeta aprovado (abre já no modo
          // guardado, sem roda; ver PortaoDoPrestador).
          return PortaoDoPrestador(
            semOutroPapel: estafeta,
            estafetaAprovado:
                auth.currentDriverStatus == DriverStatus.approved,
          );
        }
        return const DriverLoginScreen();

      case UserRole.partner:
        // Termos do parceiro de 28/10/2026 (Regulamento UE 2019/1150): como no
        // cliente e no estafeta, só com a conta já aberta — antes de entrar o
        // TermsGate não tem a quem perguntar e não voltaria a perguntar.
        if (auth.currentPartner != null) {
          return const TermsGate(
              audience: 'parceiro', child: PartnerEntryScreen());
        }
        return const PartnerEntryScreen();
    }
  }
}

/// `?proposta=<uuid>` da URL do web, quer venha antes quer depois do `#`
/// (`/?proposta=x#/assistente` ou `/#/assistente?proposta=x`).
String? propostaDaUrl(Uri base) {
  final directa = base.queryParameters['proposta'];
  if (directa != null && directa.isNotEmpty) return directa;
  final frag = base.fragment;
  final q = frag.indexOf('?');
  if (q < 0) return null;
  final v = Uri.splitQueryString(frag.substring(q + 1))['proposta'];
  return (v == null || v.isEmpty) ? null : v;
}
