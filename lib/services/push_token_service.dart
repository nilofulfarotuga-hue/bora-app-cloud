// 5G — PushTokenService
//
// Multi-device FCM token registration (Decisão A).
// Registers the current FCM token in `client_push_tokens` or
// `driver_push_tokens` via the `register_push_token` RPC (UPSERT).
//
// NÃO substitui `NotificationService` legacy (que escreve em
// `users.fcm_token`, `drivers.fcm_token`, `restaurants.fcm_token`) — corre
// em paralelo durante a transição. Ambos são idempotentes.
//
// Multi-device: re-registo nunca apaga tokens antigos (cada device tem
// linha própria). Edge Fns enviam para TODOS os tokens activos do user.
//
// Decisão C: tokens inválidos (FCM 4xx UNREGISTERED/INVALID_ARGUMENT) são
// marcados active=false após fail_count>=3 via RPC mark_token_failed
// (chamada server-side pelas Edge Fns; nunca pelo cliente).

import 'dart:async';
import '../utils/io_compat.dart' show Platform;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_update_service.dart';
import 'fcm_token_helper.dart';
import 'notification_service.dart';
import 'web_presence.dart';

class PushTokenService {
  PushTokenService._();

  /// Papéis que podem ter aparelho registado para receber avisos.
  ///
  /// Tem de bater certo com o que a RPC `register_push_token` aceita — se
  /// divergirem, um lado rejeita em silêncio e ninguém dá por isso. Foi
  /// exactamente o que aconteceu com o faxineiro durante meses.
  static const Set<String> papeisComPush = {
    'client',
    'driver',
    'partner',
    'cleaner',
    'washer',
    // CASA (31/10): o profissional da Casa e manutenção. A base aceita-o em
    // provider_push_tokens (CHECK da migração casa_01).
    'handyman',
  };

  /// Onde é que o token deste papel vai parar.
  ///
  /// Os três papéis antigos têm tabela própria, cada um com o seu nome de
  /// coluna de dono. Os papéis de prestador partilham `provider_push_tokens`,
  /// onde o papel é uma coluna — foi assim de propósito, para o papel seguinte
  /// não obrigar a mais uma tabela, mais políticas e mais um ramo em cada
  /// função que envia. Serve para o registo dizer a verdade.
  static String tabelaDoPapel(String role) => switch (role) {
        'cleaner' || 'washer' || 'handyman' =>
          'provider_push_tokens (role=$role)',
        _ => '${role}_push_tokens',
      };

  static StreamSubscription<String>? _refreshSub;
  static bool _registering = false;
  static String? _lastRegisteredToken;
  static String? _lastRegisteredRole;

  /// Todos os papéis já registados nesta sessão. É preciso um conjunto e não
  /// um só: quando o FCM renova o token do aparelho, TODOS os papéis da pessoa
  /// têm de receber o valor novo. Com uma variável única, quem acumulasse
  /// motorista e faxineiro ficava mudo num deles a partir da primeira
  /// renovação — e uma renovação não avisa ninguém.
  static final Set<String> _papeisRegistados = <String>{};

  /// [iPhone 2026-09-21] Papéis PEDIDOS nesta sessão, mesmo que o registo
  /// ainda não tenha conseguido token. No iOS o token FCM pode chegar
  /// depois de todas as tentativas (só nasce quando a Apple entrega o APNs);
  /// o `onTokenRefresh` apanha-o — mas só regista quem estiver aqui.
  static final Set<String> _papeisPedidos = <String>{};

  /// Papéis cujo registo foi pedido enquanto outro estava a decorrer.
  static final Set<String> _papeisEmEspera = <String>{};

  /// [Serviços 2026-07-28] BUG: o dedup de sessão era só (token, role). Num
  /// device partilhado — logout do parceiro A, login do parceiro B — o token
  /// FCM e o role são os mesmos, o UPSERT era saltado, e o parceiro B nunca
  /// chegava a `partner_push_tokens` (ficava sem pushes de marcação). A chave
  /// de dedup passa a incluir o utilizador autenticado.
  static String? _lastRegisteredUserId;

  /// BUG E (sessão exec 2026-05-12) — Log helper visível em release builds.
  /// debugPrint é stripped em release; usar print() para sair em logcat/Xcode.
  static void _log(String msg) {
    // ignore: avoid_print
    print('[PushTokenService] $msg');
  }

  /// Registers the current device for the given [role]
  /// ('client' | 'driver' | 'partner').
  /// Idempotent: safe to call multiple times. Re-uses the FCM token from
  /// [NotificationService.instance.fcmToken] when available.
  ///
  /// BUG E — retry 3x com backoff (1s, 3s, 9s) quando getToken() retorna null
  /// ou RPC falha por race condition (auth não settled).
  ///
  /// B2 (2026-06-11): 'partner' aceite — o RPC register_push_token sempre
  /// suportou partner_push_tokens (partner_id = auth.uid()), mas este guard
  /// rejeitava o role e a tabela ficava vazia → notify-service-provider
  /// (push de marcação nova à barbearia) não tinha tokens para enviar.
  ///
  /// [2026-08-28] 'cleaner' e 'washer' aceites. Antes desta data este guarda
  /// rejeitava-os e a RPC também — resultado: a limpeza estava no ar e **nunca
  /// conseguiu chamar ninguém**, porque nenhum faxineiro tinha token guardado.
  /// Não havia sequer caminho antigo: ao contrário de `drivers`, as tabelas
  /// `cleaners` e `washers` não têm coluna `fcm_token`. Ver a migration
  /// `20260828120000_push_tokens_faxineiro_lavador.sql`.
  ///
  /// Skips silently se:
  ///   • Not authenticated (após retries)
  ///   • Role fora de [papeisComPush]
  ///   • No FCM token available após 3 retries
  static Future<void> registerForRole(String role) async {
    if (!papeisComPush.contains(role)) {
      _log('skip — invalid role: $role');
      return;
    }
    // [02/10/2026] Um pedido que chega com outro registo a meio NÃO se deita
    // fora: fica à espera e corre a seguir. Antes saía aqui em silêncio, e
    // quem acumula papéis podia ficar sem aparelho num deles — bastava o
    // registo do estafeta estar a decorrer quando chegava a vez da limpeza.
    if (_registering) {
      _papeisEmEspera.add(role);
      return;
    }

    final client = Supabase.instance.client;
    if (client.auth.currentUser == null) {
      _log('skip — not authenticated');
      return;
    }

    _registering = true;
    _papeisPedidos.add(role);
    try {
      // [iPhone 2026-09-21] O refresh liga-se ANTES da primeira tentativa e
      // regista todos os papéis pedidos: se o token só nascer depois das
      // tentativas (iOS à espera do APNs), ainda assim fica guardado.
      // Em try/catch: sem Firebase inicializado (o main() engole essa falha e
      // "a app segue sem notificações") o `instance` lança [core/no-app], e
      // isto não pode rebentar quem chamou — antes o getToken já era engolido.
      try {
        _refreshSub ??= FirebaseMessaging.instance.onTokenRefresh.listen(
          (newToken) async {
            for (final papel in {..._papeisPedidos, ..._papeisRegistados}) {
              await _registerRpc(role: papel, token: newToken);
            }
          },
        );
      } catch (e) {
        _log('onTokenRefresh indisponível (Firebase por inicializar?): $e');
        return;
      }

      // BUG E — retry getToken com backoff 1s/3s/9s.
      String? token = NotificationService.instance.fcmToken;
      const delays = [Duration(seconds: 1), Duration(seconds: 3), Duration(seconds: 9)];
      var attempt = 0;
      while ((token == null || token.isEmpty) && attempt < delays.length) {
        try {
          // [iPhone 2026-09-21] No iOS o helper espera primeiro pelo token
          // APNs (60 s na 1.ª tentativa, 10 s nas seguintes) — chamar
          // getToken() antes disso lança apns-token-not-set e nunca há
          // token. Android/web: é o getToken() de sempre.
          token = await FcmTokenHelper.getToken(
            FirebaseMessaging.instance,
            // Web (PWA do estafeta, 16/09): sem a chave VAPID o FCM não dá
            // token nenhum. Lida de web/firebase-config.js.
            vapidKey: kIsWeb ? WebPresence.instance.firebaseVapidKey : null,
            maxEsperaApns: attempt == 0
                ? const Duration(seconds: 60)
                : const Duration(seconds: 10),
          );
          if (token != null && token.isNotEmpty) break;
        } catch (e) {
          _log('getToken() attempt ${attempt + 1} failed: $e');
        }
        _log('token null — waiting ${delays[attempt].inSeconds}s (attempt ${attempt + 1}/3)');
        await Future.delayed(delays[attempt]);
        attempt++;
      }
      if (token == null || token.isEmpty) {
        _log('no FCM token after 3 retries — skipping '
            '(o onTokenRefresh regista se chegar mais tarde)');
        return;
      }

      await _registerRpc(role: role, token: token);
    } finally {
      _registering = false;
      if (_papeisEmEspera.isNotEmpty) {
        final seguinte = _papeisEmEspera.first;
        _papeisEmEspera.remove(seguinte);
        unawaited(registerForRole(seguinte));
      }
    }
  }

  /// Regista este aparelho em TODOS os papéis que a pessoa tem.
  ///
  /// Antes lia-se `userMetadata['bora_role']`, que guarda **um** valor só. Quem
  /// é motorista e faxineiro ao mesmo tempo ficava registado num papel e mudo
  /// no outro — e a regra do Danilo é que os papéis se acumulam e que a pessoa
  /// tem de ser chamada esteja no ecrã em que estiver.
  ///
  /// A verdade sobre quem acumula o quê está em `user_roles`, que é o que a
  /// RPC `meus_papeis()` lê. O metadata fica como recurso para as contas
  /// antigas que ainda não têm linha em `user_roles` — há-as, e ficar sem
  /// registo nenhum era pior do que registar um papel.
  static Future<void> registerCurrentDeviceAutoDetect() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) {
      _log('autodetect skip — no auth user');
      return;
    }

    final papeis = <String>{};
    try {
      final res = await Supabase.instance.client.rpc('meus_papeis');
      if (res is List) {
        papeis.addAll(res
            .map((e) => e.toString().toLowerCase())
            .where(papeisComPush.contains));
      }
    } catch (e) {
      // Não engolir em silêncio: se a RPC falhar queremos saber, senão
      // voltamos a ter avisos que não tocam e ninguém percebe porquê.
      _log('autodetect — meus_papeis() falhou: $e');
    }

    if (papeis.isEmpty) {
      final meta = user.userMetadata ?? <String, dynamic>{};
      final doMeta = (meta['bora_role'] as String?)?.toLowerCase();
      if (doMeta != null && papeisComPush.contains(doMeta)) {
        _log('autodetect — sem user_roles, a usar o metadata: $doMeta');
        papeis.add(doMeta);
      }
    }

    if (papeis.isEmpty) {
      _log('autodetect skip — a pessoa não tem papel nenhum com push');
      return;
    }

    _log('autodetect → ${papeis.length} papel(is): ${papeis.join(", ")}');
    for (final papel in papeis) {
      await registerForRole(papel);
    }
  }

  static Future<void> _registerRpc({
    required String role,
    required String token,
  }) async {
    // Skip duplicate registration if same user+role+token within session.
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (_lastRegisteredToken == token &&
        _lastRegisteredRole == role &&
        _lastRegisteredUserId == uid) {
      return;
    }
    try {
      await Supabase.instance.client.rpc(
        'register_push_token',
        params: {
          'p_role':         role,
          'p_fcm_token':    token,
          'p_device_label': _deviceLabel(),
          'p_platform':     _platform(),
        },
      );
      _lastRegisteredToken = token;
      _lastRegisteredRole = role;
      _papeisRegistados.add(role);
      _lastRegisteredUserId = Supabase.instance.client.auth.currentUser?.id;
      _log('✓ token registado para $role '
          '(tabela: ${tabelaDoPapel(role)})');
      await _gravarBuild(token);
      unawaited(_pedirAlertaCriticoSeLigado(role));
    } catch (e) {
      _log('✗ register_push_token RPC failed for role=$role: $e');
    }
  }

  /// [05/12/2026 · sons-bora] O número do build que se grava junto do token
  /// (`app_build`). É por ele que o servidor sabe que este aparelho já tem os
  /// canais e os ficheiros dos sons novos; sem ele, manda o aviso antigo.
  /// `null` = não gravar: a web não tem canais nem `.caf`, e um build local
  /// (sem `BORA_VERSION_CODE`) não tem número.
  @visibleForTesting
  static int? buildParaGravar({required bool web, required int versionCode}) {
    if (web || versionCode <= 0) return null;
    return versionCode;
  }

  /// [05/12/2026 · sons-bora B7] Chave do interruptor do alerta crítico do
  /// iPhone (`platform_settings`, nasce desligado).
  static const String chaveAlertaCriticoIos = 'ios_alerta_critico_ativo';

  /// Pede-se a licença de alerta crítico? Só no iPhone, só a quem é chamado
  /// para trabalhar (nunca ao cliente) e só com o interruptor ligado.
  /// Sem a licença da Apple no binário o iOS ignora o pedido — por isso o
  /// interruptor só se liga depois de a Apple aprovar
  /// (docs/sons-bora/ALERTA_CRITICO_IPHONE.md).
  @visibleForTesting
  static bool devePedirAlertaCritico({
    required String? plataforma,
    required String papel,
    required Object? interruptor,
  }) {
    if (plataforma != 'ios') return false;
    if (papel == 'client' || !papeisComPush.contains(papel)) return false;
    return interruptor == true || interruptor == 'true' || interruptor == 1;
  }

  static bool _alertaCriticoPedido = false;

  /// Com o interruptor ligado, pede ao iPhone a permissão de alertas críticos
  /// (uma vez por sessão). Qualquer falha fica só no registo: o aviso normal
  /// continua a tocar.
  static Future<void> _pedirAlertaCriticoSeLigado(String papel) async {
    if (_alertaCriticoPedido) return;
    final plataforma = _platform();
    if (plataforma != 'ios') return;
    try {
      final linha = await Supabase.instance.client
          .from('platform_settings')
          .select('value')
          .eq('key', chaveAlertaCriticoIos)
          .maybeSingle();
      if (!devePedirAlertaCritico(
          plataforma: plataforma, papel: papel, interruptor: linha?['value'])) {
        return;
      }
      _alertaCriticoPedido = true;
      final r = await FirebaseMessaging.instance.requestPermission(
          alert: true, badge: true, sound: true, criticalAlert: true);
      _log('alerta crítico pedido: ${r.criticalAlert}');
    } catch (e) {
      _log('pedido de alerta crítico falhou (segue o aviso normal): $e');
    }
  }

  /// Grava o build deste aparelho (RPC `push_token_gravar_build`). Falhar aqui
  /// nunca estraga o registo do token: o aparelho fica só com o aviso antigo.
  static Future<void> _gravarBuild(String token) async {
    final build = buildParaGravar(
        web: kIsWeb, versionCode: AppUpdateService.installedVersionCode);
    if (build == null) return;
    try {
      await Supabase.instance.client.rpc(
        'push_token_gravar_build',
        params: {'p_fcm_token': token, 'p_app_build': build},
      );
      _log('✓ build $build gravado no token');
    } catch (e) {
      _log('✗ push_token_gravar_build falhou (segue com o aviso antigo): $e');
    }
  }

  /// [fecho-tudo 07/12/2026 · E2] Chamada da RPC de saída; o teste troca-a.
  @visibleForTesting
  static Future<dynamic> Function(String fcmToken)? sairRpcParaTeste;

  /// [fecho-tudo 07/12/2026 · E2] Token deste aparelho; o teste troca-o.
  @visibleForTesting
  static String? Function()? tokenParaTeste;

  /// [fecho-tudo 07/12/2026 · E2] Terminar sessão desliga ESTE aparelho em
  /// todos os papéis da conta que sai (RPC `push_token_sair`, só auth.uid()).
  ///
  /// Caso: o telemóvel do Danilo entrou a 28/10 com a conta do dono da
  /// Boom! Burger para montar a loja; ao sair, o aparelho ficou inscrito na
  /// loja e a 07/12 tocava a chamada do PARCEIRO no telemóvel dele. A regra
  /// dele: a chamada de pedido novo da loja toca só nos aparelhos da loja.
  /// O servidor também se protege sozinho (gatilho trg_push_token_um_dono: o
  /// aparelho é da última conta que entrou), por isso uma falha aqui só se
  /// regista e a saída segue. Chamar ANTES do signOut (precisa do JWT).
  /// Os outros aparelhos da mesma conta não são tocados.
  static Future<void> sairDoAparelho() async {
    final token = (tokenParaTeste ??
        () => NotificationService.instance.fcmToken ?? _lastRegisteredToken)();
    try {
      if (token == null || token.isEmpty) return;
      final teste = sairRpcParaTeste;
      if (teste != null) {
        await teste(token);
      } else {
        if (Supabase.instance.client.auth.currentUser == null) return;
        await Supabase.instance.client
            .rpc('push_token_sair', params: {'p_fcm_token': token})
            .timeout(const Duration(seconds: 4));
      }
      _log('✓ aparelho desligado da conta que saiu');
    } catch (e) {
      _log('✗ push_token_sair falhou (o servidor desliga na próxima entrada): $e');
    } finally {
      // Quem entrar a seguir (mesmo a mesma conta) volta a registar o
      // aparelho — sem isto o dedup de sessão saltava o registo.
      resetSessionState();
    }
  }

  /// Decisão A — Multi-device: os OUTROS aparelhos da conta continuam ativos.
  /// Desde 07/12/2026 (E2) o aparelho que termina sessão desliga-se pelo
  /// [sairDoAparelho]; aqui é só o reset local.
  static void resetSessionState() {
    _lastRegisteredToken = null;
    _lastRegisteredRole = null;
    _lastRegisteredUserId = null;
    _papeisRegistados.clear();
    _papeisPedidos.clear();
    _papeisEmEspera.clear();
    _alertaCriticoPedido = false;
  }

  static String? _deviceLabel() {
    // [Web 16/09] web_ios / web_android / web_desktop — o painel admin mostra
    // "como usa a Bora" e a Edge notify-driver-assigned distingue tokens web.
    if (kIsWeb) return WebPresence.instance.plataforma;
    try {
      return '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
    } catch (_) {
      return null;
    }
  }

  static String? _platform() {
    // A coluna `platform` tem CHECK ('android','ios','web'); o detalhe
    // (web_ios/web_android/web_desktop) vai no device_label e no heartbeat.
    if (kIsWeb) return 'web';
    try {
      if (Platform.isAndroid) return 'android';
      if (Platform.isIOS) return 'ios';
    } catch (_) {/* fall through */}
    return null;
  }
}
