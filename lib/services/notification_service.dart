import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
// Prefix `fln` para evitar colisão com flutter_foreground_task (também exporta
// NotificationVisibility). Usado só para AndroidNotificationDetails e enums.
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    as fln;
// Alias para evitar colisão de `NotificationVisibility` com flutter_local_notifications.
import 'package:flutter_overlay_window/flutter_overlay_window.dart' as fow;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_colors.dart';
import '../models/chat_message.dart';
import '../models/order_model.dart';
import '../screens/chat_screen.dart';
import '../screens/client/plano_casa_screen.dart';
import '../screens/farmacia/prescricao_estado_screen.dart';
import '../screens/partner/farmacia/parceiro_prescricoes_screen.dart';
import '../screens/notifications_screen.dart';
import '../screens/shared/documentos_em_falta_screen.dart';
import '../screens/order_details_screen.dart';
import '../screens/partner/services/partner_agenda_screen.dart';
import '../screens/partner/reservations/partner_reservations_screen.dart';
import 'ajustes_peso_service.dart';
import 'farmacia_chegada_service.dart' show kTipoFarmaciaChegada;
import 'pedido_ecra_bloqueado.dart';
import 'fcm_token_helper.dart';
import 'foreground_service.dart' show BoraForegroundService;
import 'incoming_job_alert.dart';
import 'offer_presentation_gate.dart';
import 'oferta_trabalho_aviso.dart';
import 'push_token_service.dart';
import 'sound_service.dart';

/// [iPhone 07/10/2026] Notificações LOCAIS de pedido/oferta no iOS: antes não
/// levavam detalhe nenhum de iOS e saíam com o som genérico do sistema. Agora
/// tocam o `bora_alert.wav` que vai no bundle (ios/Runner/bora_alert.wav,
/// ligado no project.pbxproj como recurso), o mesmo do Android e da web.
/// Só nas de pedido e oferta — chat, cancelamento e estado persistente ficam
/// com o som normal, de propósito.
const DarwinNotificationDetails kDetalhesIosPedido = DarwinNotificationDetails(
  sound: 'bora_alert.wav',
  presentAlert: true,
  presentSound: true,
);

/// Background message handler — must be a top-level function (not a closure).
///
/// Sessão 2026-05-22 (fullScreenIntent definitivo) — cadeia tripla de
/// redundância para garantir que o estafeta vê o pedido em qualquer estado:
///
///   1. Local notification com `fullScreenIntent: true` no canal
///      bora_orders_urgent_v2 (IMPORTANCE_MAX). Em Android <14, abre a
///      MainActivity (que tem showWhenLocked + turnScreenOn) por cima de
///      qualquer outra app/lockscreen. Em Android 14+ requer perm explícita
///      USE_FULL_SCREEN_INTENT — sem ela, downgraded para heads-up.
///   2. Ponte FCM→FGS→main isolate via `sendDataToTask` — quando o foreground
///      service está vivo, o main isolate pode chamar `showDriverOfferOverlay`
///      (SYSTEM_ALERT_WINDOW) por cima de outras apps com ecrã desbloqueado.
///   3. Heads-up automático pelo FCM SDK (bloco `notification` da msg) —
///      último fallback visual quando 1 e 2 falham.
///
/// Importa criar o canal aqui também: o BG isolate NÃO partilha estado com o
/// main, e Android exige que o canal exista no momento do show().
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // already initialized
  }
  final data = message.data;
  debugPrint('[FCM BG] received: type=${data['type']} '
      'orderId=${data['orderId']} '
      'notif=${message.notification?.title}');

  // [nota-90 B11 · 05/12/2026] Pedido no ecrã bloqueado: com a app fechada, o
  // aviso de estado do servidor tira o aviso fixo (entregue/cancelado) ou
  // atualiza o que lá estiver. Não corta o resto do tratamento deste push.
  await atualizarAvisoVivoPeloPush(data);

  // [10/10] "Testar o toque": o mesmo caminho de uma oferta (só dados → canal
  // v4 do alarme, em ciclo, ecrã inteiro), 30 s, sem botões nem pedido real.
  if (data['type'] == kTipoTesteToque) {
    await mostrarTesteDoToque(Map<String, dynamic>.from(data));
    return;
  }

  // [08/11/2026 · m1-dinheiro-favores] "Aprova o preço do teu Favor": com
  // ring='true' toca como uma oferta (IncomingJobAlert); um aviso sem toque
  // quer dizer que a aprovação acabou — cala o toque se ainda tocar.
  if (data['type'] == kTipoFavorAprovacao) {
    final orderId = data['orderId']?.toString() ?? '';
    if (favorAprovacaoPedeToque(data)) {
      await tocarFavorAprovacao(Map<String, dynamic>.from(data),
          titulo: message.notification?.title,
          corpo: message.notification?.body);
    } else if (orderId.isNotEmpty) {
      await IncomingJobAlert.dismiss(idAlertaFavorAprovacao(orderId));
    }
    return;
  }

  // ── Chat: nova mensagem em background (exec6.23) ───────────────────────
  // Antes: caía no default sound-only sem notificação visual → user perdia
  // mensagens. Agora rich notif c/ BigText + Responder + canal v3 + som.
  if (data['type'] == 'chat' || data['type'] == 'chat_message') {
    final orderId = data['order_id']?.toString() ?? data['orderId']?.toString() ?? '';
    final messageId = data['message_id']?.toString() ?? '';
    final senderType = data['sender_type']?.toString() ?? '';
    final senderName = data['sender_name']?.toString() ?? data['senderName']?.toString() ?? '';
    final bodyMsg = data['body']?.toString() ?? data['message']?.toString() ?? 'Nova mensagem';
    final title = data['title']?.toString() ?? '💬 Nova mensagem';
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      final androidImpl = plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      // [Sons 05/12] O chat sai do canal v3 (o bip das ofertas) e passa ao
      // canal das mensagens, com o som próprio.
      const somChat = SomBora.mensagem;
      await androidImpl?.createNotificationChannel(somChat.canal);
      final androidDetails = AndroidNotificationDetails(
        somChat.canalId,
        somChat.canalNome,
        channelDescription: 'Mensagem nova — tap para responder.',
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        sound: somChat.somAndroid,
        enableVibration: true,
        category: AndroidNotificationCategory.message,
        fullScreenIntent: false,
        ongoing: false,
        autoCancel: true,
        onlyAlertOnce: false,
        ticker: 'Mensagem de ${senderName.isNotEmpty ? senderName : "alguém"}',
        visibility: fln.NotificationVisibility.public,
        styleInformation: BigTextStyleInformation(
          bodyMsg,
          contentTitle: senderName.isNotEmpty ? '💬 $senderName' : title,
          summaryText: 'Bora chat',
        ),
      );
      await plugin.show(
        messageId.isNotEmpty ? messageId.hashCode : orderId.hashCode,
        senderName.isNotEmpty ? '💬 $senderName' : title,
        bodyMsg,
        NotificationDetails(
            android: androidDetails, iOS: somChat.detalhesIos),
        payload: jsonEncode({
          'orderId': orderId,
          'type': 'chat',
          'sender_type': senderType,
          'message_id': messageId,
          // Par da conversa — o tap abre a thread certa (threads separadas).
          'conversation_type': data['conversation_type']?.toString() ?? '',
        }),
      );
      debugPrint('[FCM BG] chat rich notif posted msg=$messageId order=$orderId');
    } catch (e) {
      debugPrint('[FCM BG] chat notif error: $e');
    }
    return;
  }

  // ── Parceiro: novo pedido em background ─────────────────────────────────
  if (data['type'] == 'new_order') {
    final orderId = data['orderId']?.toString() ?? '';
    final items = data['items']?.toString() ?? 'Novo pedido';
    final total = data['total']?.toString() ?? '0.00';
    final customer = data['customerName']?.toString() ?? '';
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      final androidImpl = plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      // Exec6.22 (2026-05-26) — partner alinhado com canal v3 unificado
      // (mesmo do driver). Notif PERSISTENTE c/ FLAG_INSISTENT (som loop) +
      // BigText (items + cliente + total) + actions Aceitar/Rejeitar via
      // RPCs partner_accept_order / partner_reject_order. Padrão Uber.
      // [10/10] toca pelo volume do alarme. [Sons 05/12] No canal próprio
      // da loja (`bora_chamada_parceiro_v1`): música em ciclo, sem voz.
      const somLoja = SomBora.chamadaParceiro;
      await androidImpl?.createNotificationChannel(somLoja.canal);
      final androidDetails = AndroidNotificationDetails(
        somLoja.canalId,
        somLoja.canalNome,
        channelDescription: 'Pedido novo — tap Aceitar ou Rejeitar.',
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        sound: somLoja.somAndroid,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        enableVibration: true,
        category: AndroidNotificationCategory.call,
        fullScreenIntent: true,
        ongoing: true,
        autoCancel: false,
        onlyAlertOnce: false,
        ticker: '🔔 Novo pedido — €$total',
        visibility: fln.NotificationVisibility.public,
        colorized: true,
        color: AppColors.primaryMid,
        styleInformation: BigTextStyleInformation(
          '$items${customer.isNotEmpty ? "\n👤 $customer" : ""}\n💰 Total: €$total',
          contentTitle: '🔔 Novo pedido!',
          summaryText: 'Bora — Loja',
        ),
        additionalFlags: Int32List.fromList(<int>[4]),
        actions: const <AndroidNotificationAction>[
          AndroidNotificationAction('accept_partner_order', '✅ Aceitar',
              showsUserInterface: false, cancelNotification: true),
          AndroidNotificationAction('reject_partner_order', '❌ Rejeitar',
              showsUserInterface: false, cancelNotification: true),
        ],
      );
      await plugin.show(
        orderId.isNotEmpty ? orderId.hashCode : 9999,
        '🔔 Novo pedido — €$total',
        '$items${customer.isNotEmpty ? " • $customer" : ""}',
        NotificationDetails(android: androidDetails, iOS: somLoja.detalhesIos),
        payload: jsonEncode({'orderId': orderId, 'type': 'new_order'}),
      );
      debugPrint('[FCM BG] partner rich notif posted order=$orderId');
    } catch (e) {
      debugPrint('[FCM BG] partner notif error: $e');
    }
    return;
  }

  // ── [Item K 2026-07-03] Oferta TVDE em BACKGROUND / ecrã bloqueado ────────
  // Sem isto, o handler caía no `return` só-delivery abaixo → a corrida NÃO
  // sobrepunha e o motorista perdia-a sem saber. O construtor full-screen do
  // TVDE (_showTvdeOfferNotification) só corria em foreground; aqui replicamos
  // a MESMA mecânica do estafeta (mesmo canal urgente v3, fullScreenIntent +
  // category.call para acordar o ecrã por cima de tudo, som em loop). Tocar
  // abre a app, que trata a oferta via realtime (ecrã de oferta).
  // [Fix 2026-08-21] Corrida cancelada por quem for. O servidor manda
  // kind='ride_cancelled' (trigger fn_tvde_notify_driver_on_cancel). Aqui:
  //  1. mata a persistente da oferta — era ela que ficava a tocar;
  //  2. avisa em PT-PT, SEM botoes (nao ha nada a decidir);
  //  3. manda o store recarregar, para a corrida sair do ecra.
  if (data['type'] == 'tvde_ride_cancelled') {
    final rideId = data['rideId']?.toString() ?? '';
    await cancelTvdeRideNotification(rideId);
    await _mostrarAvisoCorridaCancelada(data);
    NotificationService.tvdeOfferReload?.call();
    NotificationService.tvdeReservationReload?.call();
    return;
  }

  if (data['type'] == 'new_tvde_ride_offer') {
    final rideId = data['rideId']?.toString() ?? '';
    final title = data['title']?.toString() ?? '🚗 Nova corrida!';
    final origin = data['originLabel']?.toString() ?? 'Recolha';
    final dest = data['destLabel']?.toString() ?? 'Destino';
    // [Oferta sobreposta 20/09] corpo com o GANHO (regra de ouro), botões
    // Aceitar/Recusar e prazo da própria oferta.
    final body = tvdeOfferNotificationBody(Map<String, dynamic>.from(data));
    debugPrint('[BORA-TVDE] FCM BG RECEIVED new_tvde_ride_offer ride=$rideId '
        'origin=$origin dest=$dest');
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      final androidImpl = plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      // [10/10] canal das ofertas v4: toca pelo volume do alarme.
      await androidImpl?.createNotificationChannel(canalOfertasAlarme);
      // [Oferta fantasma 01/10] Respondida entretanto (noutro isolate ou
      // pelo botão da notificação)? Não se mostra.
      final prazo = DateTime.tryParse(data['offerExpiresAt']?.toString() ?? '');
      if (await ofertaTvdeJaTratadaPersistida(rideId, prazo: prazo)) {
        debugPrint('[BORA-TVDE] BG oferta já tratada, sem aviso ride=$rideId');
        return;
      }
      final androidDetails = AndroidNotificationDetails(
        kCanalOfertasAlarme,
        kCanalOfertasAlarmeNome,
        channelDescription: 'Oferta de corrida — tap para abrir e aceitar.',
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        sound: const RawResourceAndroidNotificationSound('bora_alert'),
        audioAttributesUsage: AudioAttributesUsage.alarm,
        enableVibration: true,
        category: AndroidNotificationCategory.call,
        fullScreenIntent: true,
        // [Fix persistência 2026-07-19] faltava ongoing:true/autoCancel:false
        // — sem isso a notif cai no comportamento swipeable/auto-cancel
        // normal do Android em vez de ficar presa até o motorista tocar,
        // igual ao padrão já correto do delivery (postWakeActivityNotification).
        ongoing: true,
        autoCancel: false,
        onlyAlertOnce: false,
        ticker: title,
        visibility: fln.NotificationVisibility.public,
        // Como o delivery: som em loop (FLAG_INSISTENT) para não perder a
        // corrida; timeoutAfter limpa a notif ~ao fim do TTL se for ignorada.
        additionalFlags: Int32List.fromList(<int>[4]),
        timeoutAfter:
            tvdeOfferNotificationTimeoutMs(Map<String, dynamic>.from(data)),
        styleInformation: BigTextStyleInformation(body, contentTitle: title),
        actions: tvdeOfferNotificationActions(reserva: false),
      );
      await plugin.show(
        rideId.isNotEmpty ? rideId.hashCode : title.hashCode,
        title,
        body,
        NotificationDetails(android: androidDetails, iOS: kDetalhesIosPedido),
        payload: jsonEncode({'type': 'new_tvde_ride_offer', 'rideId': rideId}),
      );
      debugPrint('[BORA-TVDE] BG full-screen offer notif posted ride=$rideId');
      // [Nada por cima · 04/10] Como em primeiro plano: respondeu durante o
      // próprio `show` (o cancelar correu antes de o aviso existir) → mata-se
      // agora, senão fica a tocar por cima da corrida já aceite.
      if (await ofertaTvdeJaTratadaPersistida(rideId, prazo: prazo)) {
        await plugin.cancel(rideId.hashCode);
      }
    } catch (e) {
      debugPrint('[BORA-TVDE] BG offer notif error: $e');
    }
    return;
  }

  // [Reserva agendada 2026-08-19] Lembretes/ofertas de reserva. O
  // `reservation_start_now` é o que não pode falhar: persistente + "A caminho".
  if (_kTvdeReservationTypes.contains(data['type'])) {
    await showTvdeReservationNotification(Map<String, dynamic>.from(data));
    return;
  }

  // ── [Fix notificações persistentes 2026-07-19] Categorias sem tratamento
  // explícito (auditoria Claude.ai) caíam no auto-display nativo do Android,
  // que não é persistente (some sozinho). Notificação local ongoing:true.
  if (_kPersistentCategoryTypes.contains(data['type'])) {
    await _showPersistentCategoryNotification(message);
    return;
  }

  if (data['type'] != 'new_order_offer') return;
  debugPrint('[BORA-OFFER] FCM BG handler RECEIVED new_order_offer payload=${jsonEncode(data)}');

  final orderId = data['orderId']?.toString() ?? '';
  final vendorName = data['vendorName']?.toString() ?? 'Novo pedido';
  final total = data['total']?.toString() ?? '0.00';
  final distanceKm = data['distanceKm']?.toString() ?? '0';
  final driverEarnings = data['driverEarnings']?.toString() ?? '0.00';
  final dropoffAddress = data['dropoffAddress']?.toString() ?? '';
  // pagar-na-loja (10/11/2026): a frase do dinheiro vem pronta do servidor.
  final lojaLinha = data['lojaLinha']?.toString() ?? '';

  // ── Exec6 GATE (2026-05-25) ─────────────────────────────────────────────
  // ANTIGO: bg handler disparava 3 UIs em paralelo (local notif fullScreenIntent
  // + CallKit + shareData overlay) → empilhamento, som duplicado, "Aceitar não
  // responde". REMOVIDO. Agora um SÓ gate central decide qual UI mostrar.
  //
  // 1) Persistir pending_offer (rehydrate consome quando app sobe ao FG).
  // 2) Chamar gate.present(fromBgIsolate=true) — gate decide CallKit
  //    (locked/dead, caminho seguro a partir do BG isolate).
  // 3) FGS bridge mantém-se como backup para garantir que main isolate
  //    é avisado quando estiver vivo.
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pending_offer', jsonEncode({
      'type': 'new_order_offer',
      'orderId': orderId,
      'vendorName': vendorName,
      'total': total,
      'distanceKm': distanceKm,
      'driverEarnings': driverEarnings,
      'dropoffAddress': dropoffAddress,
      'lojaLinha': lojaLinha,
      'paymentMethod': data['paymentMethod']?.toString() ?? '',
      'offerExpiresAt': data['offerExpiresAt']?.toString() ?? '',
      'ts': DateTime.now().millisecondsSinceEpoch,
    }));
    debugPrint('[BORA-OFFER] pending_offer SAVED order=$orderId');
  } catch (e) {
    debugPrint('[FCM BG] SharedPrefs error: $e');
  }

  // EXEC6 FIX (07:01): se FG handler já tratou este orderId nos últimos 8s,
  // SKIP CallKit (Samsung entrega data-only a ambos os caminhos em FG —
  // realtime broadcast + bg handler — sem isto, CallKit competia com laranja).
  // EXEC6.5: também verificar lista persistida de handled orderIds (cobre
  // BG-unlocked rejeitado/aceite — sem isto CallKit tocava após pop da bonita).
  try {
    final prefs = await SharedPreferences.getInstance();
    final fgOrder = prefs.getString('gate_fg_handled_orderId');
    final fgTs = prefs.getInt('gate_fg_handled_ts') ?? 0;
    if (fgOrder == orderId) {
      final age = DateTime.now().millisecondsSinceEpoch - fgTs;
      if (age < 8000) {
        debugPrint(
            '[FCM BG] FG-handled SKIP order=$orderId age=${age}ms');
        return;
      }
    }
    final handledList =
        prefs.getStringList('gate_handled_orderids') ?? const <String>[];
    // [07/10] Só salta se for a MESMA oferta (mesmo prazo). Oferta nova do
    // mesmo pedido volta a tocar em loop.
    if (handledList.contains(orderId) &&
        !OfferPresentationGate.isNewOfferFromPrefs(
            prefs, orderId, data['offerExpiresAt']?.toString())) {
      debugPrint('[FCM BG] HANDLED SKIP (SP persistent list) order=$orderId');
      return;
    }
  } catch (_) {}

  // Exec6.11 (2026-05-25) — FG heartbeat check.
  // OfferPresentationGate escreve 'bora_fg_heartbeat' a cada 30s enquanto
  // app está em foreground resumed; escreve 0 ao fazer pause.
  // Se age < 45s → app estava activa em FG → skip (main isolate trata via
  // realtime subscription → cartão laranja). Sem CallKit duplicado.
  // Se age ≥ 45s → app morta ou bloqueada → continuar para CallKit.
  try {
    final prefs = await SharedPreferences.getInstance();
    final int hb = prefs.getInt('bora_fg_heartbeat') ?? 0;
    final int hbAge = DateTime.now().millisecondsSinceEpoch - hb;
    debugPrint('[BORA-OFFER] FCM BG heartbeat_age=${hbAge}ms');
    if (hbAge < 45000) {
      debugPrint('[BORA-OFFER] FG activo (age=${hbAge}ms) → skip CallKit, main isolate trata');
      return;
    }
  } catch (e) {
    debugPrint('[BORA-OFFER] FCM BG heartbeat read error: $e — continua para CallKit');
  }

  // Exec6.20 (2026-05-26) S4 — overlay v0.4.5 não renderiza visualmente (bug
  // do plugin; shareData/listener silent). Pivot: a notificação É o cartão.
  // Rich notif com BigText + actions Aceitar/Rejeitar. User actua direct do
  // banner sem precisar de overlay. fullScreenIntent acorda ecrã também.
  try {
    final plugin = FlutterLocalNotificationsPlugin();
    // [10/10] toca pelo volume do alarme (o v3 só vibrava com o telemóvel
    // em Vibrar — Favor d383a09e de 09/10). [Sons 05/12] No canal da chamada
    // (`bora_chamada_v1`): igual ao v4, com o som novo em ciclo.
    const somOferta = SomBora.chamada;
    await garantirCanalDoSom(plugin, somOferta);
    final androidDetails = AndroidNotificationDetails(
      somOferta.canalId,
      somOferta.canalNome,
      channelDescription: 'Pedido novo — tap Aceitar ou Rejeitar.',
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      sound: somOferta.somAndroid,
      audioAttributesUsage: AudioAttributesUsage.alarm,
      enableVibration: true,
      category: AndroidNotificationCategory.call,
      fullScreenIntent: true,
      ongoing: true,
      autoCancel: false,
      // exec6.21 — Anti-swipe + sempre expandido + alarm-style
      onlyAlertOnce: false,
      // [10/10] toca até ao fim da oferta e cala-se sozinho quando ela acaba.
      timeoutAfter:
          msAteFimDaOferta(data['offerExpiresAt']?.toString(), semPrazo: 90000),
      ticker: '🛵 Novo pedido — €$driverEarnings',
      visibility: fln.NotificationVisibility.public,
      colorized: true,
      color: AppColors.accent,
      indeterminate: false,
      // FLAG_INSISTENT (Android Notification flag 0x4) → som toca EM LOOP
      // até user dismisses ou age na notif. Padrão Glovo/Uber.
      additionalFlags: Int32List.fromList(<int>[4]),
      styleInformation: BigTextStyleInformation(
        textosNotificacaoOferta(
          vendorName: vendorName,
          distanceKm: distanceKm,
          driverEarnings: driverEarnings,
          lojaLinha: lojaLinha,
        ).grande,
        contentTitle: '🛵 Novo pedido!',
        summaryText: 'Bora',
      ),
      actions: const <AndroidNotificationAction>[
        // Decisão Danilo 2026-06-10: os botões ABREM a app no pedido
        // (showsUserInterface: true) — nunca aceitar/recusar headless.
        // cancelNotification: false → a notif (e o som em loop) só morre
        // quando a oferta é tratada, via cancelDriverOfferNotification.
        AndroidNotificationAction('accept_order', '✅ Aceitar',
            showsUserInterface: true, cancelNotification: false),
        AndroidNotificationAction('reject_order', '❌ Rejeitar',
            showsUserInterface: true, cancelNotification: false),
      ],
    );
    await plugin.show(
      orderId.hashCode,
      '🛵 Novo pedido — €$driverEarnings',
      textosNotificacaoOferta(
        vendorName: vendorName,
        distanceKm: distanceKm,
        driverEarnings: driverEarnings,
        lojaLinha: lojaLinha,
      ).corpo,
      NotificationDetails(android: androidDetails, iOS: somOferta.detalhesIos),
      payload: jsonEncode({'orderId': orderId, 'type': 'new_order_offer'}),
    );
    debugPrint('[BORA-OFFER] rich offer notif posted order=$orderId');
  } catch (e) {
    debugPrint('[BORA-OFFER] rich offer notif error: $e');
  }

  // Exec6.18b — RESTRIÇÃO: shareData NÃO funciona no bg FCM isolate
  // (MethodChannel x-slayer/overlay não está registado → await trava).
  // Conclusão: este caminho está REMOVIDO daqui. Único caminho fiável é
  // via main isolate (rehydrate loop OU realtime broadcast OU FGS task
  // que envia sendDataToMain). Bg handler só persiste pending_offer.

  // 800ms delay + dedup overlay activa (caso main isolate já tenha tratado).
  await Future<void>.delayed(const Duration(milliseconds: 800));
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    if (prefs.getString('bora_overlay_active_orderid') == orderId) {
      debugPrint('[FCM BG] SKIP — overlay window activa para order=$orderId (main isolate tratou)');
      return;
    }
    final handledList =
        prefs.getStringList('gate_handled_orderids') ?? const <String>[];
    if (handledList.contains(orderId) &&
        !OfferPresentationGate.isNewOfferFromPrefs(
            prefs, orderId, data['offerExpiresAt']?.toString())) {
      debugPrint('[FCM BG] post-delay SKIP — main isolate já tratou order=$orderId');
      return;
    }
  } catch (_) {}

  // FGS bridge — forward para o task isolate que reencaminha ao main isolate
  // (via sendDataToMain → _onForegroundTaskData → gate.present → overlay).
  // Se main isolate morto, o FGS task detecta via bora_main_alive_ts e
  // dispara postWakeActivityNotification (fullScreenIntent acorda Activity).
  debugPrint('[FGS_BRIDGE] BG handler reached FGS forward block');
  try {
    final isRunning = await FlutterForegroundTask.isRunningService;
    debugPrint('[FGS_BRIDGE] isRunningService=$isRunning');
    if (isRunning) {
      debugPrint('[FGS_BRIDGE] about to call sendDataToTask order=$orderId');
      FlutterForegroundTask.sendDataToTask(<String, String>{
        'type': 'new_order_offer',
        'orderId': orderId,
        'vendorName': vendorName,
        'total': total,
        'distanceKm': distanceKm,
        'driverEarnings': driverEarnings,
        'dropoffAddress': dropoffAddress,
        'paymentMethod': data['paymentMethod']?.toString() ?? '',
        // [07/10] prazo da oferta: o gate distingue oferta nova do mesmo pedido.
        if ((data['offerExpiresAt']?.toString() ?? '').isNotEmpty)
          'expiresAt': data['offerExpiresAt'].toString(),
      });
      debugPrint('[FGS_BRIDGE] sendDataToTask returned (sync) order=$orderId');
    } else {
      debugPrint('[FGS_BRIDGE] SKIP — FGS service not running');
    }
  } catch (e, st) {
    debugPrint('[FGS_BRIDGE] FGS bridge EXCEPTION: $e');
    debugPrint('[FGS_BRIDGE] stack: ${st.toString().split("\n").take(5).join(" | ")}');
  }
}

/// [10/10/2026] Tipo do push do botão "Testar o toque" (Edge `testar-toque`).
const String kTipoTesteToque = 'teste_toque_oferta';

/// [08/11/2026 · m6] Tipo do aviso diário "Restaurante do dia"
/// (`restaurante_do_dia_processar` → Edge `push-clientes-alvo`, com
/// `restaurant_id` no data). O toque abre essa loja.
const String kTipoRestauranteDoDia = 'restaurante_do_dia';

/// [31/10/2026 chaves-varredura] Fases do pedido em que o SERVIDOR avisa o
/// cliente sozinho (gatilho `trg_push_cliente_fase_pedido` em `orders` →
/// `notify-client` com a chave do servidor). A app não manda estas — só as
/// outras (ex.: `callingDriver`), com o token da sessão de quem está ligado.
const Set<String> fasesAvisadasPeloServidor = {
  'preparing',
  'readyForPickup',
  'driverAccepted',
  'pickedUp',
  'onTheWay',
  'delivered',
};

/// Mostra o teste do toque. Sem `som` no pedido (ou com uma das duas
/// chamadas) é exactamente a mecânica de uma oferta: canal a tocar pelo volume
/// do alarme, em ciclo, ecrã inteiro, durante o tempo que o servidor mandar
/// (30 s por defeito). Com um dos sons curtos (painel "Sons do app") sai um
/// aviso normal no canal desse som: toca uma vez e fica na barra.
/// Corre em qualquer isolate.
@pragma('vm:entry-point')
Future<void> mostrarTesteDoToque(Map<String, dynamic> data) async {
  try {
    final plugin = FlutterLocalNotificationsPlugin();
    final som = SomBora.daChave(data['som']) ?? SomBora.chamada;
    await garantirCanalDoSom(plugin, som);
    final title = data['title']?.toString() ?? '🔔 Teste do toque';
    final body = data['body']?.toString() ??
        (som.alarme
            ? 'É assim que uma oferta vai tocar. Pára sozinho daqui a 30 segundos.'
            : 'É assim que este aviso vai tocar.');
    final androidDetails = som.alarme
        ? AndroidNotificationDetails(
            som.canalId,
            som.canalNome,
            channelDescription: 'Teste do toque das ofertas.',
            importance: Importance.max,
            priority: Priority.max,
            playSound: true,
            sound: som.somAndroid,
            audioAttributesUsage: AudioAttributesUsage.alarm,
            enableVibration: true,
            category: AndroidNotificationCategory.call,
            fullScreenIntent: true,
            ongoing: true,
            autoCancel: true,
            onlyAlertOnce: false,
            additionalFlags: Int32List.fromList(<int>[4]),
            timeoutAfter: msAteFimDaOferta(data['offerExpiresAt']?.toString(),
                semPrazo: 30000),
            visibility: fln.NotificationVisibility.public,
            ticker: title,
            styleInformation:
                BigTextStyleInformation(body, contentTitle: title),
          )
        : AndroidNotificationDetails(
            som.canalId,
            som.canalNome,
            channelDescription: 'Teste dos sons do Bora.',
            importance: Importance.high,
            priority: Priority.high,
            playSound: true,
            sound: som.somAndroid,
            enableVibration: true,
            autoCancel: true,
            onlyAlertOnce: false,
            visibility: fln.NotificationVisibility.public,
            ticker: title,
            styleInformation:
                BigTextStyleInformation(body, contentTitle: title),
          );
    await plugin.show(
      kTipoTesteToque.hashCode,
      title,
      body,
      NotificationDetails(android: androidDetails, iOS: som.detalhesIos),
      payload: jsonEncode({'type': kTipoTesteToque}),
    );
    debugPrint('[BORA-TOQUE] teste do toque mostrado (canal ${som.canalId})');
  } catch (e) {
    debugPrint('[BORA-TOQUE] teste do toque falhou: $e');
  }
}

/// [08/11/2026 · m1-dinheiro-favores] Push "Aprova o preço do teu Favor"
/// (notify-client, type `errand_budget_request`, com orderId). Com
/// `ring='true'` toca como uma oferta durante `ring_seconds` (180 por defeito);
/// o cartão do pedido (ErrandBudgetBanner) cala-o quando o cliente responde.
const String kTipoFavorAprovacao = 'errand_budget_request';

/// O FCM só leva texto nos dados ('true'/'false'); aceita-se também o booleano.
bool favorAprovacaoPedeToque(Map<String, dynamic> data) {
  final r = '${data['ring'] ?? ''}'.trim().toLowerCase();
  return r == 'true' || r == '1';
}

/// Mostra o toque persistente da aprovação do Favor. Corre em qualquer isolate.
@pragma('vm:entry-point')
Future<void> tocarFavorAprovacao(Map<String, dynamic> data,
    {String? titulo, String? corpo}) async {
  final orderId = data['orderId']?.toString() ?? '';
  if (orderId.isEmpty) return;
  final segundos = int.tryParse('${data['ring_seconds'] ?? ''}') ?? 180;
  final t = (titulo ?? data['title']?.toString() ?? '').trim();
  final c = (corpo ?? data['body']?.toString() ?? '').trim();
  await IncomingJobAlert.show(
    id: idAlertaFavorAprovacao(orderId),
    type: kTipoFavorAprovacao,
    title: t.isNotEmpty ? t : 'Aprova o preço do teu Favor',
    body: c.isNotEmpty
        ? c
        : 'O estafeta está na loja e o preço é diferente. Abre a app para aprovar, comprar só até ao combinado ou cancelar.',
    extraPayload: {'orderId': orderId},
    timeoutMs: (segundos > 0 ? segundos : 180) * 1000,
  );
}

/// Tap na notificação local enquanto app em foreground ou background.
/// Traz a app para o primeiro plano — driver home screen já mostra o card
/// de aceitar/rejeitar via Realtime.
/// [11/11/2026 farmácias] Tipos de aviso da receita.
const Set<String> _kTiposFarmacia = <String>{
  'prescricao_nova',
  'prescricao_lembrete',
  'prescricao_confirmada',
  'prescricao_resposta',
  'prescricao_expirada',
  'farmacia_lembrete_mensal',
};

/// [11/11/2026 farmácias] Abre o ecrã certo a partir de um aviso da receita.
/// Devolve true se o tipo é da farmácia (mesmo que ainda não consiga abrir).
bool _abrirFarmaciaDoAviso(String? type, String id, String? restaurantId, [int tentativa = 0]) {
  if (type == null || !_kTiposFarmacia.contains(type)) return false;
  final nav = NotificationService.navigatorKey.currentState;
  if (nav == null) {
    if (tentativa < 5) {
      Future<void>.delayed(const Duration(seconds: 2),
          () => _abrirFarmaciaDoAviso(type, id, restaurantId, tentativa + 1));
    }
    return true;
  }
  final parceiro = type == 'prescricao_nova' || type == 'prescricao_lembrete' || type == 'prescricao_confirmada';
  if (id.isNotEmpty) {
    nav.push(MaterialPageRoute<void>(
      builder: (_) => parceiro
          ? ParceiroPrescricaoDetalheScreen(prescricaoId: id)
          : PrescricaoEstadoScreen(prescricaoId: id),
    ));
  } else if (restaurantId != null && restaurantId.isNotEmpty) {
    NotificationService.abrirLoja?.call(restaurantId);
  }
  return true;
}

/// [nota-90 B37] Avisos da Casa no automático (véspera do cabaz e resumo de
/// domingo, `_plano_casa_avisar`): o toque abre o calendário da casa.
bool ehAvisoPlanoCasa(String? type) =>
    type == 'plano_casa_vespera' || type == 'plano_casa_resumo';

/// Abre a Casa no automático a partir do aviso. Devolve true se o tipo é
/// deste aviso (mesmo que o navegador ainda não esteja pronto).
bool abrirPlanoCasaDoAviso(String? type, [int tentativa = 0]) {
  if (!ehAvisoPlanoCasa(type)) return false;
  final nav = NotificationService.navigatorKey.currentState;
  if (nav == null) {
    if (tentativa < 5) {
      Future<void>.delayed(const Duration(seconds: 2),
          () => abrirPlanoCasaDoAviso(type, tentativa + 1));
    }
    return true;
  }
  nav.push(MaterialPageRoute<void>(builder: (_) => const PlanoCasaScreen()));
  return true;
}

void _onLocalNotifTap(NotificationResponse response) {
  // ignore: avoid_print
  print('[NOTIF TAP] FG actionId=${response.actionId} payload=${response.payload} type=${response.notificationResponseType}');
  // Decisão Danilo 2026-06-10: Aceitar/Recusar do estafeta NUNCA são
  // headless — tal como o tap no corpo da notif, ABREM a app e a decisão
  // acontece no cartão/ecrã da oferta (rehydrate + OrderStore). As actions
  // do parceiro (showsUserInterface:false) nunca chegam a este callback.
  FlutterForegroundTask.launchApp('/');
  // Chat: o tap tem de ABRIR A CONVERSA (padrão Glovo/Uber) — antes só
  // trazia a app para a home e a mensagem ficava perdida.
  try {
    final payload = response.payload;
    if (payload == null || payload.isEmpty) return;
    final data = jsonDecode(payload) as Map<String, dynamic>;
    // [11/11/2026 farmácias] receita: abre o pedido (cliente) ou o detalhe (farmácia).
    if (_abrirFarmaciaDoAviso(data['type']?.toString(), data['orderId']?.toString() ?? '',
        data['restaurantId']?.toString())) {
      return;
    }
    if (abrirPlanoCasaDoAviso(data['type']?.toString())) return;
    // [Oferta sobreposta 20/09 · Bloco 3] Botões Aceitar/Recusar da oferta
    // TVDE (imediata ou de reserva): a decisão é tratada ao nível da app.
    const accoesTvde = {
      kTvdeOfferAcceptAction,
      kTvdeOfferRejectAction,
      kTvdeReservationAcceptAction,
      kTvdeReservationRejectAction,
    };
    final accao = response.actionId;
    if (accao != null && accoesTvde.contains(accao)) {
      NotificationService.tvdeOfferAction
          ?.call(data['rideId']?.toString() ?? '', accao);
      return;
    }
    // [TVDE P0] Tocar na oferta de corrida → recarrega o store → o cartão
    // global (ou a tela de oferta, na home) aparece com aceitar/recusar.
    if (data['type'] == 'new_tvde_ride_offer') {
      NotificationService.tvdeOfferReload?.call();
      return;
    }
    // [Sobreposição 14/09] Tocar no aviso da fila abre a app já com a
    // corrida (a activa ou a da fila) no sítio certo.
    if (data['type'] == 'tvde_queue_update') {
      NotificationService.tvdeOfferReload?.call();
      return;
    }
    // [Reserva agendada 2026-08-19] "A caminho" no lembrete dos 10 minutos.
    // O botão e o corpo da notificação levam ao mesmo sítio: a app abre, a
    // RPC `tvde_reservation_ready` é chamada e a navegação para a recolha
    // arranca. Sem esta confirmação o servidor dá a reserva a outro aos 5 min.
    if (_kTvdeReservationTypes.contains(data['type'])) {
      final rideId = data['rideId']?.toString() ?? '';
      if (response.actionId == kTvdeReservationReadyAction &&
          rideId.isNotEmpty) {
        NotificationService.tvdeReservationReadyTap?.call(rideId);
      } else {
        NotificationService.tvdeReservationReload?.call();
      }
      return;
    }
    // [Fecho semanal 2026-09-07] Tocar no aviso do fecho abre os "Acertos da
    // semana" NA SEMANA DO AVISO. Antes caía aqui sem tratamento e a app só
    // vinha para a frente na home — o Danilo tinha de procurar o ecrã à mão.
    // O gancho vive no main.dart, ao nível da app (cicatriz de 2026-08-20:
    // preso ao initState de um ecrã, ficava a null com outro ecrã por cima).
    // [Estafeta web 2026-09-16] Tocar no aviso de pedido atribuído/reservado/
    // retirado (ou "ficaste desligado") abre a app e manda o ecrã do estafeta
    // reler os pedidos — o pedido novo aparece sem esperar pelo polling.
    if (_kDriverAssignmentTypes.contains(data['type']) ||
        kTiposAvisoNovoEstafeta.contains(data['type'])) {
      NotificationService.driverOrdersReload
          ?.call(data['orderId']?.toString() ?? '');
      return;
    }
    // [08/11/2026 · m6] "Restaurante do dia" com a app aberta: abre a loja.
    if (data['type'] == kTipoRestauranteDoDia) {
      NotificationService.abrirLoja
          ?.call(data['restaurant_id']?.toString() ?? '');
      return;
    }
    if (data['type'] == 'admin_generic' || data['type'] == 'crosstalk_critical') {
      final rota = data['route']?.toString() ?? '/admin';
      final ref = data['ref']?.toString() ?? '';
      NotificationService.abrirAdmin?.call(rota, ref);
      return;
    }
    // [17/10/2026 · cancelamento tardio] Mensagem do painel / compensação ao
    // motorista: abre o ecrã de notificações (o sino), onde está a linha.
    // A notificação é persistente (padrão das categorias): sai ao tocar.
    if (data['type'] == 'admin_message') {
      final id = response.id;
      if (id != null) unawaited(FlutterLocalNotificationsPlugin().cancel(id));
      // [20/10/2026] "Falta o comprovativo de atividade": abre o ecrã de envio
      // pelo gancho único (PADRAO §1.14), não o sino.
      if (data['kind'] == kKindComprovativoAtividade) {
        unawaited(NotificationService.abrirComprovativoDoAviso());
      } else if (data['kind'] == kKindDocumentosEmFalta) {
        unawaited(NotificationService.abrirDocumentosEmFaltaDoAviso(
            data['relatedId']?.toString() ?? 'driver'));
      } else {
        unawaited(NotificationService.instance.openInboxFromNotification());
      }
      return;
    }
    // [Serviços 2026-07-28] Tocar num push de marcação abre a AGENDA do
    // parceiro (não só a home) — padrão do delivery, que abre o pedido.
    const apptTypes = {
      'appointment_new',
      'appointment_cancelled',
      'appointment_rescheduled',
      // [Marcações 2026-09-14] "foi feita ou faltou?" e "falta revertida":
      // tocar abre a agenda, onde estão os dois botões.
      'appointment_confirm_needed',
      'appointment_no_show_reverted',
    };
    if (apptTypes.contains(data['type'])) {
      NotificationService.instance.openPartnerAgendaFromNotification();
      return;
    }
    // [02/12/2026] Tocar no aviso de reserva abre as reservas da loja.
    if (_kTiposReservaParceiro.contains(data['type'])) {
      NotificationService.instance.openPartnerReservationsFromNotification(
          data['restaurantId']?.toString() ?? '');
      return;
    }
    // [09/10 · Mayra] Botões Aceitar/Recusar da oferta de limpeza/lavagem. O
    // Aceitar abre a app e chega aqui; o Recusar normalmente vai pelo isolate
    // de fundo, mas se o sistema o entregar aqui (app viva) trata-se igual.
    final categoriaAccao = categoriaDaOfertaDeTrabalho(data['type']?.toString());
    if (categoriaAccao != null &&
        (accao == kTrabalhoAceitarAction || accao == kTrabalhoRecusarAction)) {
      final bookingId = data['bookingId']?.toString() ?? '';
      unawaited(_entregarAccaoTrabalho(categoriaAccao, bookingId, accao!));
      return;
    }
    // Limpeza e lavagem: abrir o ecrã da categoria certa, no trabalho certo.
    const ofertasDeCategoria = <String, String>{
      'cleaning_offer': 'limpeza',
      'cleaning_status': 'limpeza',
      'carwash_offer': 'lavagem',
      'carwash_status': 'lavagem',
      'casa_offer': 'casa',
      'casa_status': 'casa',
    };
    final categoria = ofertasDeCategoria[data['type']?.toString()];
    if (categoria != null) {
      NotificationService.abrirTrabalho
          ?.call(categoria, data['bookingId']?.toString() ?? '');
      return;
    }
    // [08/11/2026 · m1-dinheiro-favores] Toque "Aprova o preço do teu Favor":
    // abre o pedido, onde está o cartão Aprovar / Comprar só até / Cancelar.
    // [14/11/2026 farmácias] "Um produto só chega às HH:MM": abre o pedido, onde
    // está o cartão Esperar / Tirar / Cancelar sem custo.
    if (data['type'] == kTipoFavorAprovacao ||
        data['type'] == kTipoFarmaciaChegada) {
      final orderId = data['orderId']?.toString() ?? '';
      if (orderId.isNotEmpty) {
        unawaited(NotificationService.instance
            .openClientOrderFromNotification(orderId));
      }
      return;
    }
    // [nota-90 B11 · 05/12/2026] Toque no aviso fixo do pedido em curso (ecrã
    // bloqueado): abre o seguimento desse pedido.
    if (data['type'] == kTipoPedidoEcraBloqueado) {
      unawaited(PedidoEcraBloqueadoService.abrirPeloToque(
          data['orderId']?.toString() ?? ''));
      return;
    }
    if (data['type'] != 'chat') return;
    final orderId = data['orderId']?.toString() ?? '';
    if (orderId.isEmpty) return;
    final conv = data['conversation_type']?.toString();
    NotificationService.instance.openChatFromNotification(
        orderId, (conv == null || conv.isEmpty) ? null : conv);
  } catch (e) {
    debugPrint('[NOTIF TAP] chat payload parse error: $e');
  }
}

/// Chama uma RPC do Supabase a partir do isolate de background — sem cliente
/// Supabase (que não existe aqui), só HTTP cru com o token guardado em prefs.
/// Mesmo padrão do `accept_order`. Devolve false em qualquer falha; nunca
/// levanta — uma acção de notificação não pode rebentar o isolate.
@pragma('vm:entry-point')
Future<bool> _rpcHeadless(String rpc, Map<String, dynamic> params) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final accessToken = prefs.getString('bora_access_token') ?? '';
    if (accessToken.isEmpty) {
      debugPrint('[RPC HEADLESS] bora_access_token vazio — $rpc ignorada');
      return false;
    }
    var supabaseUrl = const String.fromEnvironment('SUPABASE_URL');
    var anonKey = const String.fromEnvironment('SUPABASE_ANON_KEY');
    if (supabaseUrl.isEmpty) {
      supabaseUrl = prefs.getString('bora_supabase_url') ?? '';
      anonKey = prefs.getString('bora_supabase_anon_key') ?? '';
    }
    if (supabaseUrl.isEmpty) {
      debugPrint('[RPC HEADLESS] supabaseUrl vazio — $rpc ignorada');
      return false;
    }
    final res = await http
        .post(
          Uri.parse('$supabaseUrl/rest/v1/rpc/$rpc'),
          headers: {
            'apikey': anonKey,
            'Authorization': 'Bearer $accessToken',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(params),
        )
        .timeout(const Duration(seconds: 5));
    return res.statusCode >= 200 && res.statusCode < 300;
  } catch (e) {
    debugPrint('[RPC HEADLESS] $rpc erro: $e');
    return false;
  }
}

/// Acção nos botões da notificação quando app em background/terminada.
/// Executa aceitar/rejeitar sem abrir a app (raw HTTP — sem Supabase client).
@pragma('vm:entry-point')
Future<void> onBackgroundNotificationAction(NotificationResponse response) async {
  // ignore: avoid_print
  print('[NOTIF ACTION] ENTRY actionId=${response.actionId} payload=${response.payload} input=${response.input} notificationResponseType=${response.notificationResponseType}');
  final actionId = response.actionId;
  final payload = response.payload;
  if (actionId == null || payload == null) {
    // ignore: avoid_print
    print('[NOTIF ACTION] SKIP — actionId or payload null');
    return;
  }
  try {
    final data = jsonDecode(payload) as Map<String, dynamic>;

    // [Reserva agendada 2026-08-19] "A caminho" — confirma JÁ, sem esperar a
    // app abrir. A app abre à mesma (showsUserInterface) e trata da navegação,
    // mas o servidor não pode ficar à espera do arranque: aos 5 minutos da
    // hora a reserva passa a outro motorista. A RPC é idempotente, por isso
    // esta chamada e a do ecrã podem coexistir sem estragar nada.
    if (actionId == kTvdeReservationReadyAction) {
      final rideId = data['rideId']?.toString() ?? '';
      if (rideId.isEmpty) return;
      final ok = await _rpcHeadless(
        'tvde_reservation_ready',
        {'p_ride_id': rideId},
      );
      // ignore: avoid_print
      print('[BORA-RESERVA] a_caminho headless ride=$rideId ok=$ok');
      return;
    }

    // [Oferta sobreposta 20/09 · Bloco 3] RECUSAR sem abrir a app: a RPC de
    // sempre por HTTP cru; o servidor roda para o motorista seguinte. A
    // notificação já morreu (cancelNotification: true) — cancela-se outra vez
    // por garantia, para o som em ciclo não ficar preso. O isolate principal,
    // se estiver vivo, relê a oferta ao voltar ao primeiro plano.
    if (actionId == kTvdeOfferRejectAction ||
        actionId == kTvdeReservationRejectAction) {
      final rideId = data['rideId']?.toString() ?? '';
      if (rideId.isEmpty) return;
      final rpc = actionId == kTvdeOfferRejectAction
          ? 'tvde_reject_ride'
          : 'tvde_reservation_reject';
      // [Oferta fantasma 01/10] Fica marcada para a app (outro isolate) não
      // voltar a mostrar o aviso desta roda.
      await marcarOfertaTvdeTratada(rideId);
      final ok = await _rpcHeadless(rpc, {'p_ride_id': rideId});
      try {
        await FlutterLocalNotificationsPlugin().cancel(rideId.hashCode);
      } catch (_) {}
      // ignore: avoid_print
      print('[BORA-TVDE] recusar headless $rpc ride=$rideId ok=$ok');
      return;
    }

    // [09/10 · Mayra] RECUSAR a oferta de limpeza/lavagem sem abrir a app: a
    // RPC de sempre por HTTP cru; o servidor passa à profissional seguinte.
    // Marca-se "já respondida" ANTES, para a repetição do minuto seguinte
    // (cron cleaning-offer-reping) não voltar a tocar neste telemóvel.
    if (actionId == kTrabalhoRecusarAction) {
      final categoria = categoriaDaOfertaDeTrabalho(data['type']?.toString());
      final bookingId = data['bookingId']?.toString() ?? '';
      if (categoria == null || bookingId.isEmpty) return;
      await marcarOfertaTrabalhoTratada(bookingId);
      // A Casa recebe `p_pedido_id`; limpeza e lavagem `p_booking_id`.
      final ok = await _rpcHeadless(rpcRecusarOfertaDeTrabalho(categoria),
          paramsRecusarOfertaDeTrabalho(categoria, bookingId));
      try {
        await FlutterLocalNotificationsPlugin().cancel(bookingId.hashCode);
      } catch (_) {}
      // ignore: avoid_print
      print('[BORA-TRABALHO] recusar headless $categoria booking=$bookingId ok=$ok');
      return;
    }
    // Aceitar abre a app (showsUserInterface: true) e é tratado lá.
    if (actionId == kTrabalhoAceitarAction) return;

    final orderId = data['orderId']?.toString() ?? '';
    if (orderId.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final accessToken = prefs.getString('bora_access_token') ?? '';
    if (accessToken.isEmpty) {
      debugPrint('[NOTIF ACTION] bora_access_token vazio — ação ignorada');
      return;
    }

    var supabaseUrl = const String.fromEnvironment('SUPABASE_URL');
    var anonKey = const String.fromEnvironment('SUPABASE_ANON_KEY');
    if (supabaseUrl.isEmpty) {
      supabaseUrl = prefs.getString('bora_supabase_url') ?? '';
      anonKey = prefs.getString('bora_supabase_anon_key') ?? '';
    }
    if (supabaseUrl.isEmpty) {
      debugPrint('[NOTIF ACTION] supabaseUrl vazio — ação ignorada');
      return;
    }

    final headers = <String, String>{
      'apikey': anonKey,
      'Authorization': 'Bearer $accessToken',
      'Content-Type': 'application/json',
      'Prefer': 'return=minimal',
    };

    if (actionId == 'accept_order') {
      // Sessão 2026-05-24 (exec2 FIX D) — usar RPC atómica em vez de PATCH
      // raw. A RPC valida `current_driver_offer_id = auth.uid()` ATÓMICAMENTE
      // e devolve {ok:false, error:'offer_expired_or_taken'} se já tiver
      // expirado/sido tomada — em vez de PATCH bloqueado em silêncio pela RLS.
      final res = await http
          .post(
            Uri.parse('$supabaseUrl/rest/v1/rpc/driver_accept_offer'),
            headers: {
              ...headers,
              'Prefer': 'return=representation',
            },
            body: jsonEncode({'p_order_id': orderId}),
          )
          .timeout(const Duration(seconds: 5));
      // Parse defensivo: a RPC devolve jsonb. Se 4xx/5xx, status já reflecte.
      String? rpcError;
      try {
        final body = res.body;
        if (body.isNotEmpty) {
          final parsed = jsonDecode(body);
          if (parsed is Map && parsed['ok'] == false) {
            rpcError = parsed['error']?.toString();
          }
        }
      } catch (_) {}
      await prefs.remove('pending_offer');
      if (rpcError == 'offer_expired_or_taken') {
        debugPrint(
            '[NOTIF ACTION] accept_order EXPIRED order=$orderId — closing notif');
        // Limpa notif e overlay; main isolate (se vivo) verá via realtime
        // que current_driver_offer_id mudou. Não há snackbar no bg isolate.
        try {
          await FlutterLocalNotificationsPlugin().cancel(orderId.hashCode);
        } catch (_) {}
      } else if (res.statusCode >= 400) {
        debugPrint(
            '[NOTIF ACTION] accept_order HTTP ${res.statusCode} order=$orderId body=${res.body}');
      } else {
        debugPrint('[NOTIF ACTION] accept_order OK order=$orderId');
      }
    } else if (actionId == 'reject_order') {
      await http
          .post(
            Uri.parse('$supabaseUrl/rest/v1/rpc/driver_reject_offer'),
            headers: headers,
            body: jsonEncode({'p_order_id': orderId}),
          )
          .timeout(const Duration(seconds: 5));
      await prefs.remove('pending_offer');
      debugPrint('[NOTIF ACTION] reject_order OK order=$orderId');
    } else if (actionId == 'accept_partner_order') {
      // Exec6.22 — RPC partner_accept_order (SECURITY DEFINER, atomic).
      // Valida status='created' antes de transitar p/ 'preparing'.
      final res = await http
          .post(
            Uri.parse('$supabaseUrl/rest/v1/rpc/partner_accept_order'),
            headers: {...headers, 'Prefer': 'return=representation'},
            body: jsonEncode({'p_order_id': orderId}),
          )
          .timeout(const Duration(seconds: 5));
      debugPrint('[NOTIF ACTION] partner_accept_order ${res.statusCode} body=${res.body}');
      try { await FlutterLocalNotificationsPlugin().cancel(orderId.hashCode); } catch (_) {}
    } else if (actionId == 'reject_partner_order') {
      final res = await http
          .post(
            Uri.parse('$supabaseUrl/rest/v1/rpc/partner_reject_order'),
            headers: {...headers, 'Prefer': 'return=representation'},
            body: jsonEncode({'p_order_id': orderId}),
          )
          .timeout(const Duration(seconds: 5));
      debugPrint('[NOTIF ACTION] partner_reject_order ${res.statusCode} body=${res.body}');
      try { await FlutterLocalNotificationsPlugin().cancel(orderId.hashCode); } catch (_) {}
    }
  } catch (e) {
    debugPrint('[NOTIF ACTION] error: $e');
  }
}

/// Cancela a notificação persistente de uma oferta quando:
///   • o estafeta aceitou via UI
///   • o backend revogou (timeout / outro driver aceitou / cliente cancelou)
///   • realtime detectou `current_driver_offer_id != myDriverId`
///
/// Idempotente — chamar duas vezes não dá erro. Usado por OrderStore no
/// realtime handler (sessão 2026-05-20).
/// [Fix persistente que nao para — 2026-08-21] O gemeo TVDE do
/// [cancelDriverOfferNotification].
///
/// O Danilo viveu isto as 06:41: RECUSOU a oferta e o telemovel continuou a
/// tocar. A notificacao do TVDE nasce com `ongoing: true`, `autoCancel: false`
/// e FLAG_INSISTENT (som em loop) — de proposito, para nao se perder uma
/// corrida. So que no delivery havia quem a matasse quando a oferta era
/// tratada, e no TVDE **nao havia ninguem**. Ficava a tocar ate ele a limpar a
/// mao.
///
/// As duas persistentes do TVDE (oferta de corrida e reserva) usam o MESMO id
/// — `rideId.hashCode` — por isso este cancelador serve as duas.
///
/// Idempotente: chamar duas vezes nao da erro.
/// [Fix 2026-08-21] Aviso de corrida cancelada. Simples de proposito: sem
/// `ongoing`, sem som em loop e sem botoes — a corrida acabou, nao ha decisao
/// nenhuma para o motorista tomar.
Future<void> _mostrarAvisoCorridaCancelada(Map<String, dynamic> data) async {
  try {
    final plugin = FlutterLocalNotificationsPlugin();
    final title = data['title']?.toString() ?? 'Corrida cancelada';
    final body = data['body']?.toString() ??
        'A corrida foi cancelada. Nao precisas de ir.';
    const androidDetails = AndroidNotificationDetails(
      'bora_orders_urgent_v3',
      'Bora — Novos pedidos',
      channelDescription: 'Aviso de corrida cancelada.',
      importance: Importance.high,
      priority: Priority.high,
      playSound: true,
      ongoing: false,
      autoCancel: true,
      category: AndroidNotificationCategory.message,
    );
    await plugin.show(
      ('cancel_${data['rideId'] ?? ''}').hashCode,
      title,
      body,
      const NotificationDetails(android: androidDetails),
      payload: jsonEncode({'type': 'tvde_ride_cancelled'}),
    );
  } catch (e) {
    debugPrint('[BORA-TVDE] erro no aviso de cancelamento');
  }
}

/// [03/10 · reserva b4d4b703] Ao abrir a app, apaga os avisos TVDE que ficaram
/// na barra de corridas que já acabaram (finalizada, cancelada, sem motorista).
/// Antes, um "a caminho" de uma reserva concluída de manhã voltava a aparecer.
/// Só Android (é o único que lista os avisos ativos). Nunca rebenta.
DateTime? _ultimaLimpezaAvisosTvde;
Future<void> limparAvisosTvdeTerminados() async {
  final agora = DateTime.now();
  final ultima = _ultimaLimpezaAvisosTvde;
  if (ultima != null && agora.difference(ultima) < const Duration(minutes: 1)) {
    return;
  }
  _ultimaLimpezaAvisosTvde = agora;
  try {
    final plugin = FlutterLocalNotificationsPlugin();
    final ativos = await plugin.getActiveNotifications();
    final ids = <String>{};
    final avisosDe = <String, List<int>>{};
    for (final n in ativos) {
      final p = n.payload;
      if (p == null || p.isEmpty) continue;
      try {
        final data = jsonDecode(p);
        if (data is! Map) continue;
        final tipo = data['type']?.toString() ?? '';
        final rideId = data['rideId']?.toString() ?? '';
        if (tipo.startsWith('tvde') && rideId.isNotEmpty) {
          ids.add(rideId);
          if (n.id != null) (avisosDe[rideId] ??= <int>[]).add(n.id!);
        }
      } catch (_) {/* payload que não é JSON */}
    }
    if (ids.isEmpty) return;
    final rows = await Supabase.instance.client
        .from('tvde_rides')
        .select('id,status,reservation_status')
        .inFilter('id', ids.toList());
    const finais = {
      'finalizada', 'cancelada_cliente', 'cancelada_motorista',
      'no_show', 'sem_motorista',
    };
    for (final r in rows) {
      final st = r['status']?.toString();
      if (finais.contains(st) || r['reservation_status'] == 'cancelada') {
        final id = r['id'].toString();
        for (final nid in avisosDe[id] ?? const <int>[]) {
          await plugin.cancel(nid);
        }
        // Só o aviso — não o cancelTvdeRideNotification, que fecha também a
        // janela sobreposta (podia ser de outra oferta viva).
        await plugin.cancel(id.hashCode);
      }
    }
  } catch (e) {
    debugPrint('[BORA-TVDE] limparAvisosTvdeTerminados: $e');
  }
}

Future<void> cancelTvdeRideNotification(String rideId) async {
  if (rideId.isEmpty) return;
  try {
    await FlutterLocalNotificationsPlugin().cancel(rideId.hashCode);
    debugPrint('[BORA-TVDE] notif cancelada ride=$rideId');
  } catch (e) {
    debugPrint('[BORA-TVDE] erro a cancelar notif: $e');
  }
  // Fecha o overlay, se estiver aberto (mesmo cuidado do delivery).
  try {
    final active = await fow.FlutterOverlayWindow.isActive();
    if (active) await fow.FlutterOverlayWindow.closeOverlay();
  } catch (_) {/* silent */}
}

// ── [Oferta fantasma · 01/10/2026] Ofertas TVDE já tratadas ────────────────
// O Danilo aceitou uma oferta 1 s depois do push e, com a corrida já a
// decorrer, ficou-lhe um aviso "Nova corrida" preso em cima. A notificação
// local espera a criação do canal antes do `show`; se o aceite cancela nesse
// intervalo, o cancelar não encontra nada e o aviso nasce DEPOIS, sem ninguém
// para o matar. Este registo diz "esta oferta já foi respondida": quem a
// aceita ou recusa marca-a aqui, e quem vai mostrar o aviso pergunta primeiro
// (e outra vez logo a seguir ao `show`).
//
// Uma corrida recusada pode voltar a ser oferecida ao mesmo motorista numa
// roda nova, e essa oferta é legítima. Por isso a marca vale só para a MESMA
// roda:
//  - uma janela curta a seguir à resposta. Tem de ser MENOR do que a pausa
//    do servidor antes de voltar a oferecer (`tvde_reoffer_pause_seconds`,
//    35 s): dentro dela nenhuma roda nova pode ter nascido. Cobre também o
//    prazo que a Edge do push re-ancora para mais tarde na mesma roda;
//  - passada a janela, só o que tiver prazo igual ou anterior ao da oferta
//    tratada (uma leitura muito atrasada). Compara-se ao milissegundo, que é
//    o que fica gravado para o outro isolate.
const Duration kTvdeOfertaTratadaJanela = Duration(seconds: 25);
const String _kTvdeTratadasPrefs = 'bora_tvde.ofertas_tratadas';

class _OfertaTratada {
  const _OfertaTratada(this.quando, this.prazo);
  final DateTime quando;
  final DateTime? prazo;

  bool cobre(DateTime? prazoDaOferta, DateTime agora) {
    if (agora.difference(quando) < kTvdeOfertaTratadaJanela) return true;
    final meu = prazo;
    return prazoDaOferta != null &&
        meu != null &&
        prazoDaOferta.millisecondsSinceEpoch <= meu.millisecondsSinceEpoch;
  }
}

final Map<String, _OfertaTratada> _tvdeOfertasTratadas =
    <String, _OfertaTratada>{};

/// Marca a oferta [rideId] como respondida (aceite ou recusada). A memória
/// fica marcada JÁ (síncrono); a gravação em SharedPreferences serve o
/// isolate de segundo plano, que não partilha memória com a app.
Future<void> marcarOfertaTvdeTratada(String rideId,
    {DateTime? prazo, @visibleForTesting DateTime? quando}) async {
  if (rideId.isEmpty) return;
  final agora = quando ?? DateTime.now();
  _tvdeOfertasTratadas[rideId] = _OfertaTratada(agora, prazo);
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // o outro isolate pode ter gravado marcas suas
    final corte = agora.subtract(const Duration(minutes: 10));
    final linhas = <String>[
      for (final l in prefs.getStringList(_kTvdeTratadasPrefs) ?? const [])
        if (!l.startsWith('$rideId|') &&
            (_lerTratada(l)?.value.quando.isAfter(corte) ?? false))
          l,
      '$rideId|${agora.millisecondsSinceEpoch}|'
          '${prazo?.millisecondsSinceEpoch ?? ''}',
    ];
    await prefs.setStringList(_kTvdeTratadasPrefs, linhas);
  } catch (e) {
    debugPrint('[BORA-TVDE] oferta tratada não gravada: $e');
  }
}

/// O aceite falhou por uma razão que não mata a oferta (rede): deixa de
/// contar como respondida, para a rede de segurança a poder trazer de volta.
void desmarcarOfertaTvdeTratada(String rideId) {
  _tvdeOfertasTratadas.remove(rideId);
  unawaited(() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final linhas = (prefs.getStringList(_kTvdeTratadasPrefs) ?? const [])
          .where((l) => !l.startsWith('$rideId|'))
          .toList();
      await prefs.setStringList(_kTvdeTratadasPrefs, linhas);
    } catch (_) {/* best-effort */}
  }());
}

/// Esta oferta já foi respondida nesta roda? Só memória — síncrono.
bool ofertaTvdeJaTratada(String rideId, {DateTime? prazo, DateTime? agora}) {
  final t = _tvdeOfertasTratadas[rideId];
  return t != null && t.cobre(prazo, agora ?? DateTime.now());
}

/// O mesmo, mas lê também o que o outro isolate gravou.
Future<bool> ofertaTvdeJaTratadaPersistida(String rideId,
    {DateTime? prazo}) async {
  if (rideId.isEmpty) return false;
  if (ofertaTvdeJaTratada(rideId, prazo: prazo)) return true;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    for (final l in prefs.getStringList(_kTvdeTratadasPrefs) ?? const []) {
      final e = _lerTratada(l);
      if (e != null && e.key == rideId) {
        return e.value.cobre(prazo, DateTime.now());
      }
    }
  } catch (_) {/* sem prefs: decide a memória */}
  return false;
}

MapEntry<String, _OfertaTratada>? _lerTratada(String linha) {
  final p = linha.split('|');
  if (p.length != 3) return null;
  final quando = int.tryParse(p[1]);
  if (quando == null) return null;
  final prazo = int.tryParse(p[2]);
  return MapEntry(
    p[0],
    _OfertaTratada(
      DateTime.fromMillisecondsSinceEpoch(quando),
      prazo == null ? null : DateTime.fromMillisecondsSinceEpoch(prazo),
    ),
  );
}

/// Só para testes: esquece todas as marcas em memória.
@visibleForTesting
void debugLimparOfertasTvdeTratadas() => _tvdeOfertasTratadas.clear();

Future<void> cancelDriverOfferNotification(String orderId) async {
  if (orderId.isEmpty) return;
  try {
    await FlutterLocalNotificationsPlugin().cancel(orderId.hashCode);
    debugPrint('[NotificationService] cancelled offer notif order=$orderId');
  } catch (e) {
    debugPrint('[NotificationService] cancel error: $e');
  }
  // Limpar bridge SharedPreferences para o FGS não re-enviar oferta cancelada.
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('pending_offer');
  } catch (_) {}
  // Fecha o overlay system_alert_window (sessão 2026-05-21).
  try {
    final active = await fow.FlutterOverlayWindow.isActive();
    if (active) await fow.FlutterOverlayWindow.closeOverlay();
  } catch (_) {/* silent */}
}

Future<void> cancelPartnerOrderNotification(String orderId) async {
  if (orderId.isEmpty) return;
  try {
    await FlutterLocalNotificationsPlugin().cancel(orderId.hashCode);
    debugPrint('[NotificationService] cancelled partner notif order=$orderId');
  } catch (e) {
    debugPrint('[NotificationService] cancel partner error: $e');
  }
}

/// Exec6.16 (2026-05-25) — Wake Activity via fullScreenIntent local notif.
/// Usado pelo FGS task isolate quando detecta oferta E o main isolate não
/// responde (bora_main_alive_ts stale). A notificação tem fullScreenIntent:true
/// + category: call → Android acorda o ecrã e lança MainActivity, que ao
/// resumir consome pending_offer SP via rehydrate → gate.present → overlay.
///
/// IMPORTANTE: isto NÃO é CallStyle visual (sem layout Atender/Decline).
/// É só o mecanismo Android para acordar ecrã + lançar Activity. O utilizador
/// vê é o overlay (SOBREPOSIÇÃO) depois da Activity boot.
///
/// Top-level: callable de MAIN, BG e FGS isolates (flutter_local_notifications
/// está registado em todos). Reusa canal v3 (IMPORTANCE_HIGH + sound bora_alert
/// + bypass DND). Acções 'accept_order' / 'reject_order' têm handler em
/// onBackgroundNotificationAction.
/// pagar-na-loja (10/11/2026): os textos da notificação de oferta. A frase do
/// dinheiro ("Pagas 13,80 € na loja · Cobras 19,71 €" / "Já pago — …" /
/// "Fazes a compra") vem PRONTA do servidor (notify-driver, campo `lojaLinha`)
/// — a app não a calcula. Sem ela (servidor antigo, pedido sem loja) fica o
/// texto de sempre. Pura, para o teste.
///
/// 15/12/2026 (estafeta-sem-total, decisão do Danilo): o total do cliente
/// saiu do texto — o estafeta vê o que GANHA, a loja e a distância.
({String grande, String corpo}) textosNotificacaoOferta({
  required String vendorName,
  required String distanceKm,
  required String driverEarnings,
  String lojaLinha = '',
}) {
  if (lojaLinha.trim().isEmpty) {
    return (
      grande:
          '$vendorName\n📍 ${distanceKm}km\n✅ Ganho: €$driverEarnings',
      corpo: '$vendorName • Ganhas €$driverEarnings • ${distanceKm}km',
    );
  }
  return (
    grande:
        '$vendorName\n💵 $lojaLinha\n📍 ${distanceKm}km  •  ✅ Ganho: €$driverEarnings',
    corpo: '$vendorName • $lojaLinha • ${distanceKm}km',
  );
}

@pragma('vm:entry-point')
Future<void> postWakeActivityNotification({
  required String orderId,
  required String vendorName,
  required String distanceKm,
  required String driverEarnings,
  String lojaLinha = '',
  String? offerExpiresAt,
}) async {
  try {
    final plugin = FlutterLocalNotificationsPlugin();
    // [10/10] volume do alarme. [Sons 05/12] canal da chamada.
    const somOferta = SomBora.chamada;
    await garantirCanalDoSom(plugin, somOferta);
    final androidDetails = AndroidNotificationDetails(
      SomBora.chamada.canalId,
      somOferta.canalNome,
      channelDescription: 'Wake Activity para mostrar SOBREPOSIÇÃO.',
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      sound: somOferta.somAndroid,
      audioAttributesUsage: AudioAttributesUsage.alarm,
      enableVibration: true,
      // fullScreenIntent: acorda ecrã + lança MainActivity (não é CallStyle).
      category: AndroidNotificationCategory.call,
      fullScreenIntent: true,
      ongoing: true,
      autoCancel: false,
      onlyAlertOnce: false,
      // [10/10] Esta notificação usa o MESMO id da oferta que o handler de
      // fundo pôs a tocar em ciclo. Sem FLAG_INSISTENT trocava o ciclo por um
      // toque só (defeito apanhado na varredura de 10/10). Agora mantém o ciclo
      // e cala-se sozinha no fim da oferta.
      additionalFlags: Int32List.fromList(<int>[4]),
      timeoutAfter: msAteFimDaOferta(offerExpiresAt, semPrazo: 90000),
      visibility: fln.NotificationVisibility.public,
      ticker: 'Novo pedido — €$driverEarnings',
      actions: const <AndroidNotificationAction>[
        // Decisão Danilo 2026-06-10: os botões ABREM a app no pedido
        // (showsUserInterface: true) — nunca aceitar/recusar headless.
        // cancelNotification: false → a notif (e o som em loop) só morre
        // quando a oferta é tratada, via cancelDriverOfferNotification.
        AndroidNotificationAction('accept_order', '✅ Aceitar',
            showsUserInterface: true, cancelNotification: false),
        AndroidNotificationAction('reject_order', '❌ Rejeitar',
            showsUserInterface: true, cancelNotification: false),
      ],
    );
    await plugin.show(
      orderId.hashCode,
      '🛵 Novo pedido — €$driverEarnings',
      textosNotificacaoOferta(
        vendorName: vendorName,
        distanceKm: distanceKm,
        driverEarnings: driverEarnings,
        lojaLinha: lojaLinha,
      ).corpo,
      NotificationDetails(android: androidDetails, iOS: somOferta.detalhesIos),
      payload: jsonEncode({'orderId': orderId, 'type': 'new_order_offer'}),
    );
    debugPrint('[BORA-OFFER] postWakeActivityNotification posted order=$orderId');
  } catch (e) {
    debugPrint('[BORA-OFFER] postWakeActivityNotification error: $e');
  }
}

// ── [Fix notificações persistentes 2026-07-19] ──────────────────────────────
// Auditoria Claude.ai (2026-07-19, confirmada ao vivo pelo Danilo): várias
// categorias de push não tinham NENHUM tratamento em notification_service.dart
// — caíam no auto-display nativo do Android (background, não-persistente,
// desaparece sozinho) ou no catch-all `_sound.playOnce()` silencioso em
// foreground. Dispatcher único (usado pelo handler BG e pelo listener FG)
// que gera uma notificação local ongoing:true/autoCancel:false — fica presa
// até o utilizador tocar, igual ao padrão já correto do delivery/TVDE-oferta.

const Set<String> _kPersistentCategoryTypes = <String>{
  // [11/11/2026 farmácias] Receita nova / sem resposta (parceiro, toca até abrir);
  // confirmação (parceiro) e respostas/lembrete mensal (cliente).
  ..._kTiposFarmacia,
  'tvde_ride_status',
  // [Sobreposição 14/09] O admin meteu uma corrida na fila do motorista, deu-lhe
  // uma directamente, ou tirou-lhe a que tinha (notify-tvde-driver v16, kinds
  // queued_added / ride_assigned / ride_reassigned_away). Data-only: é aqui
  // que a persistente nasce e o store é mandado reler.
  'tvde_queue_update',
  'cleaning_offer',
  'cleaning_status',
  // [2026-08-28] A lavagem de carros é nova e faltava por inteiro aqui: os
  // avisos dela caíam no auto-display do Android, que some sozinho. O lavador
  // tem de ser chamado com a mesma insistência do faxineiro e do parceiro.
  'carwash_offer',
  'carwash_status',
  // [31/10/2026] Casa e manutenção (papel 'handyman'): oferta/convite para
  // orçar (data-only) e mudanças de estado — mesma insistência da limpeza.
  'casa_offer',
  'casa_status',
  'tvde_chat',
  'admin_generic',
  'crosstalk_critical',
  'appointment_new',
  // [Serviços 2026-07-28] `_appt_notify_partner()` emite também
  // `appointment_cancelled` (cliente cancela) e `appointment_rescheduled`
  // (BLOCO E). Sem estas entradas o push caía no auto-display nativo do
  // Android (some sozinho) ou no beep silencioso em foreground.
  'appointment_cancelled',
  'appointment_rescheduled',
  // [Marcações 2026-09-14] pergunta ao parceiro e falta revertida.
  'appointment_confirm_needed',
  'appointment_no_show_reverted',
  'low_rating',
  'purchase_finalized',
  // [Aviso ao parceiro · 07/10] notify-partner kind `status_change`: o admin
  // forçou a loja aberta/fechada ou mudou o horário. O servidor passou a
  // mandá-lo a 07/10 (antes nunca saía); sem esta entrada o Android, que
  // recebe só dados, não mostrava nada.
  'status_change',
  // [17/10/2026 · cancelamento tardio] Edge `notify-admin-message` (data-only:
  // type `admin_message`, kind, title, body, relatedId). É por aqui que o
  // motorista recebe "Corrida cancelada · recebes 3,75 €" (kind
  // `tvde_cancel_compensation`) e as mensagens livres do painel. Sem esta
  // entrada o fundo descartava o push e a app aberta só tocava um som.
  'admin_message',
  // Backend emite `admin_reimbursement`; `reimbursement` fica como alias
  // defensivo caso alguma Edge Function envie o nome curto.
  'admin_reimbursement',
  'reimbursement',
  // [Estafeta web 2026-09-16] Edge notify-driver-assigned (data-only): o
  // suporte/agente passou-lhe um pedido, reservou-lho para quando ficar
  // pronto, tirou-lho, ou o sistema pô-lo desligado por falta de sinal.
  // Antes disto o estafeta não era avisado de nada (notify-driver respondia
  // stale_offer) — foi assim que um pedido ficou 10 min preso a 16/09.
  'order_reassigned',
  'order_preassigned',
  'order_unassigned',
  'driver_offline',
  // [24/10/2026] Ligado mas sem sinal: religa o serviço de fundo (ver o
  // `case 'driver_wake'` em _showPersistentCategoryNotification).
  'driver_wake',
  // [02/12/2026 jyosmi-parceiro] Reservas de mesa ao parceiro
  // (_reservas_pro_notify_partner_push → notify-partner, type = kind).
  // Antes não estavam aqui (PADRAO_BORA §7.4 ponto 2): com a app em segundo
  // plano o pedido de reserva não aparecia. A nova toca em ciclo como um pedido.
  ..._kTiposReservaParceiro,
  // [03/12/2026 pedido-agendado-pronto] Lembrete à loja na hora de começar a
  // preparar um pedido agendado (pedido_agendado_lembrar_lojas → notify-partner,
  // type = kind). Toca em ciclo como um pedido novo, até a loja abrir.
  kTipoLembretePreparoAgendado,
};

/// [03/12/2026] `kind` do lembrete "Começa agora o pedido #X: ter PRONTO às …".
const String kTipoLembretePreparoAgendado = 'scheduled_prep_reminder';

const Set<String> _kTiposReservaParceiro = <String>{
  'reservation_new_pending',
  'reservation_pending_alert',
  'reservation_cancelled',
  'reservation_late_cancel',
  // [02/12/2026 reserva-sugerir-horario] O cliente aceitou, recusou ou deixou
  // caducar a hora sugerida pela loja (_reserva_proposta_fechar). Informativo.
  'reservation_proposal_answer',
};

/// [20/10/2026] `kind` do push "Falta o comprovativo de atividade" (enviado
/// pela base através da Edge `notify-admin-message`, type `admin_message`).
const String kKindComprovativoAtividade = 'provider_atividade';

/// Espera até [pronto] (no máximo [tentativas] × [intervalo]) e chama [abrir];
/// se nunca ficar pronto, chama [recurso]. Função pura (o tempo vem de
/// [esperar]), testada em `test/atividade_service_test.dart`.
Future<void> abrirComprovativoQuandoHouverNavegador({
  required bool Function() pronto,
  required void Function() abrir,
  required Future<void> Function() recurso,
  Future<void> Function(Duration)? esperar,
  int tentativas = 6,
  Duration intervalo = const Duration(milliseconds: 900),
}) async {
  final dorme = esperar ?? (Duration d) => Future<void>.delayed(d);
  for (var i = 0; i < tentativas; i++) {
    if (pronto()) {
      abrir();
      return;
    }
    await dorme(intervalo);
  }
  if (pronto()) {
    abrir();
    return;
  }
  debugPrint('[NotificationService] comprovativo a frio: navegador nunca ficou '
      'pronto — abre o sino');
  await recurso();
}

/// Tipos que a Edge `notify-driver-assigned` emite (bloco 4, 16/09).
const Set<String> _kDriverAssignmentTypes = <String>{
  'order_reassigned',
  'order_preassigned',
  'order_unassigned',
  'driver_offline',
  'driver_wake',
};

/// [Sons 05/12/2026 · B6] Avisos novos ao estafeta pela mesma Edge
/// (`notify-driver-assigned`): pedido pronto na loja e gorjeta recebida. Vêm
/// com bloco `notification`: em segundo plano é o sistema que os mostra (por
/// isso NÃO entram em `_kPersistentCategoryTypes` — ficavam a dobrar); com a
/// app aberta ninguém os mostra e desenham-se aqui, com o som da tabela.
@visibleForTesting
const Set<String> kTiposAvisoNovoEstafeta = <String>{
  'order_ready',
  'tip_received',
};

// ══ RESERVA AGENDADA (2026-08-19) ═══════════════════════════════════════════
// Tipos que vêm da Edge Fn `notify-tvde-driver` (v8), sempre DATA-ONLY. Sem
// bloco `notification` o Android não auto-mostra nada: é ESTE handler que corre
// e posta a notificação — foi essa a lição de 28/07 e 31/07.
const String kTvdeReservationReadyAction = 'tvde_reservation_ready';

// ══ OFERTA SOBREPOSTA (2026-09-20 · Bloco 3) ═══════════════════════════════
// Botões na própria notificação de oferta TVDE (imediata e de reserva). Com o
// Waze/Maps por cima a app não desenha nada — a notificação é a única coisa
// accionável e até aqui só dizia "toca para abrir".
//  - Aceitar ABRE a app (showsUserInterface: true) → `_onLocalNotifTap` →
//    `NotificationService.tvdeOfferAction` (registado no main.dart) → aceita
//    pelo store e leva ao ecrã certo. A notificação morre quando o store
//    consome a oferta (cancelTvdeRideNotification), não antes.
//  - Recusar NÃO abre a app (showsUserInterface: false) → isolate de segundo
//    plano (`onBackgroundNotificationAction`) → RPC por HTTP cru → o servidor
//    roda para o seguinte. `cancelNotification: true` cala o telemóvel já.
const String kTvdeOfferAcceptAction = 'tvde_accept_ride';
const String kTvdeOfferRejectAction = 'tvde_reject_ride';
const String kTvdeReservationAcceptAction = 'tvde_reservation_accept';
const String kTvdeReservationRejectAction = 'tvde_reservation_reject';

/// [Nada por cima · 04/10] As acções da notificação de oferta TVDE, para o
/// arranque a frio (ver `getNotificationAppLaunchDetails` no `init()`).
const Set<String> _kTvdeOfferActionIds = <String>{
  kTvdeOfferAcceptAction,
  kTvdeOfferRejectAction,
  kTvdeReservationAcceptAction,
  kTvdeReservationRejectAction,
};
bool _accaoTvdeAFrioEntregue = false;

/// [nota-90 B11 · 05/12/2026] O toque a frio no aviso do pedido em curso (ecrã
/// bloqueado) já abriu o seguimento neste processo.
bool _pedidoVivoAFrioAberto = false;

/// Entrega a acção ao gancho global (`NotificationService.tvdeOfferAction`,
/// registado no `main.dart`). Num arranque a frio o gancho pode ainda não
/// existir quando o `init()` corre: espera-se por ele uns segundos. O próprio
/// gancho já espera pelo navegador e pela sessão.
Future<void> _entregarAccaoTvdeAFrio(String rideId, String accao) async {
  if (rideId.isEmpty) return;
  for (var tentativa = 0; tentativa < 20; tentativa++) {
    final gancho = NotificationService.tvdeOfferAction;
    if (gancho != null) {
      debugPrint('[BORA-TVDE] arranque a frio pela acção $accao ride=$rideId');
      gancho(rideId, accao);
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
  debugPrint('[BORA-TVDE] acção $accao a frio sem gancho — ignorada');
}

/// [09/10 · Mayra] Toque num push de limpeza/lavagem aberto pelo sistema (iOS
/// ou Android com o aviso do próprio FCM): abre o trabalho dessa categoria.
void _abrirTrabalhoDoPush(RemoteMessage msg) {
  final type = msg.data['type']?.toString();
  // [11/11/2026 farmácias] receita (o lembrete mensal traz a loja em restaurantId/kind).
  if (_abrirFarmaciaDoAviso(type, msg.data['orderId']?.toString() ?? '',
      msg.data['restaurantId']?.toString() ?? msg.data['kind']?.toString())) {
    return;
  }
  if (abrirPlanoCasaDoAviso(type)) return;
  // [08/11/2026 · m6] "Restaurante do dia" (push-clientes-alvo com
  // restaurant_id): o toque abre a loja sugerida.
  if (type == kTipoRestauranteDoDia) {
    NotificationService.abrirLoja
        ?.call(msg.data['restaurant_id']?.toString() ?? '');
    return;
  }
  // [31/10/2026] Toque no push "Preço ajustado ao peso" (notify-client,
  // `order_weight_adjusted`, com orderId): abre o pedido do cliente.
  if (type == kTipoAjustePeso) {
    final orderId = msg.data['orderId']?.toString() ?? '';
    if (orderId.isNotEmpty) {
      AjustesPesoService.avisarNovoAjuste(orderId);
      unawaited(NotificationService.instance
          .openClientOrderFromNotification(orderId));
    }
    return;
  }
  // [08/11/2026 · m1-dinheiro-favores] Toque no push "Aprova o preço do teu
  // Favor" mostrado pelo sistema: abre o pedido com o cartão de aprovação.
  // [14/11/2026 farmácias] O mesmo para "um produto só chega às HH:MM".
  if (type == kTipoFavorAprovacao || type == kTipoFarmaciaChegada) {
    final orderId = msg.data['orderId']?.toString() ?? '';
    if (orderId.isNotEmpty) {
      unawaited(NotificationService.instance
          .openClientOrderFromNotification(orderId));
    }
    return;
  }
  // [20/10/2026] Toque no push "Falta o comprovativo de atividade" aberto pelo
  // sistema: abre o ecrã de envio, pelo mesmo gancho.
  if (type == 'admin_message' &&
      msg.data['kind']?.toString() == kKindComprovativoAtividade) {
    unawaited(NotificationService.abrirComprovativoDoAviso());
    return;
  }
  // [18/11/2026] Toque no push "Faltam documentos" aberto pelo sistema (app em
  // segundo plano; no iPhone é sempre este caminho): a lista do que falta.
  if (type == 'admin_message' &&
      msg.data['kind']?.toString() == kKindDocumentosEmFalta) {
    unawaited(NotificationService.abrirDocumentosEmFaltaDoAviso(
        msg.data['relatedId']?.toString() ?? 'driver'));
    return;
  }
  final categoria = categoriaDaOfertaDeTrabalho(type) ??
      switch (type) {
        'cleaning_status' => 'limpeza',
        'carwash_status' => 'lavagem',
        'casa_status' => 'casa',
        _ => null,
      };
  if (categoria == null) return;
  NotificationService.trabalhoOfertaReload?.call();
  NotificationService.abrirTrabalho
      ?.call(categoria, msg.data['bookingId']?.toString() ?? '');
}

/// [09/10 · Mayra] Entrega Aceitar/Recusar da oferta de limpeza/lavagem ao
/// gancho global (`NotificationService.trabalhoOfertaAction`, no main.dart).
/// Num arranque a frio o gancho pode ainda não existir: espera-se por ele.
/// A marca "já respondida" só fica quando o servidor responde (é o gancho /
/// o store que a põem) — um aceite perdido não cala a repetição do toque.
bool _accaoTrabalhoAFrioEntregue = false;

/// O toque a frio num aviso de serviço abre uma vez por processo.
bool _avisoServicoAFrioEntregue = false;
Future<void> _entregarAccaoTrabalho(
    String categoria, String bookingId, String accao) async {
  if (bookingId.isEmpty) return;
  for (var tentativa = 0; tentativa < 20; tentativa++) {
    final gancho = NotificationService.trabalhoOfertaAction;
    if (gancho != null) {
      debugPrint('[BORA-TRABALHO] acção $accao $categoria booking=$bookingId');
      gancho(categoria, bookingId, accao);
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
  debugPrint('[BORA-TRABALHO] acção $accao sem gancho — ignorada');
}

/// As duas acções da notificação de oferta. Pura (sem plugin) para se poder
/// testar: [reserva] escolhe os ids da reserva agendada.
List<AndroidNotificationAction> tvdeOfferNotificationActions(
    {required bool reserva}) {
  return <AndroidNotificationAction>[
    AndroidNotificationAction(
      reserva ? kTvdeReservationAcceptAction : kTvdeOfferAcceptAction,
      '✅ Aceitar',
      showsUserInterface: true,
      cancelNotification: false,
    ),
    AndroidNotificationAction(
      reserva ? kTvdeReservationRejectAction : kTvdeOfferRejectAction,
      '❌ Recusar',
      showsUserInterface: false,
      cancelNotification: true,
    ),
  ];
}

/// Corpo da notificação de oferta imediata. Regra de ouro do motorista: o
/// número que aparece é o que ele GANHA; o total do cliente só como lembrete
/// de cobrança, e só em dinheiro. Cai no `body` da Edge quando ela ainda não
/// manda `driverEarn` (Edge antiga) — nunca fica vazio.
String tvdeOfferNotificationBody(Map<String, dynamic> data) {
  final origin = data['originLabel']?.toString() ?? 'Recolha';
  final dest = data['destLabel']?.toString() ?? 'Destino';
  final km = data['distanceKm']?.toString() ?? '0';
  final earn = data['driverEarn']?.toString() ?? '';
  final cobra = data['collectCash']?.toString() ?? '';
  if (earn.isEmpty || earn == '0.00') {
    final fare = data['fare']?.toString() ?? '0.00';
    final kmTxt = km != '0' ? ' • ${km}km' : '';
    return data['body']?.toString() ?? '$origin → $dest • €$fare$kmTxt';
  }
  final b = StringBuffer('Ganhas €$earn · $origin → $dest');
  if (km != '0') b.write(' · ${km}km');
  if (cobra.isNotEmpty) b.write(' · cobras €$cobra ao cliente');
  return b.toString();
}

/// Quanto tempo a notificação de oferta vive sozinha (ms). Com o prazo da
/// oferta no push usa-se o prazo; senão os 45 s de sempre.
int tvdeOfferNotificationTimeoutMs(Map<String, dynamic> data,
    {DateTime? agora}) {
  final raw = data['offerExpiresAt']?.toString() ?? '';
  final exp = raw.isEmpty ? null : DateTime.tryParse(raw);
  if (exp == null) return 45000;
  final ms = exp.difference(agora ?? DateTime.now()).inMilliseconds;
  return ms < 5000 ? 5000 : ms;
}

const Set<String> _kTvdeReservationTypes = <String>{
  'tvde_reservation_offer',
  // [2026-08-20] O admin atribuiu a reserva a este motorista à mão. NÃO é
  // oferta: não leva botões de aceitar/recusar nem alerta insistente — a
  // reserva já é dele, isto é só o aviso. Cai no ramo não-insistente abaixo.
  'tvde_reservation_assigned',
  'tvde_reservation_reminder',
  'tvde_reservation_start_now',
  'tvde_reservation_cancelled',
  'tvde_reservation_lost',
  // [12/10/2026] O cliente mudou a HORA da reserva e o motorista fica com ela
  // (notify-tvde-driver v22, kind 'reservation_rescheduled'). Aviso simples,
  // sem botões — a reserva já é dele, só mudou a hora. Quando a perde por
  // conflito o servidor usa o type 'tvde_reservation_lost' já tratado.
  'tvde_reservation_rescheduled',
};

/// Posta o alerta de reserva. Corre tanto no isolate de background como em
/// foreground — por isso é top-level e não toca em nada do widget tree.
///
/// `tvde_reservation_start_now` (lembrete dos 10 min) é o caso crítico:
/// notificação PERSISTENTE, mesmo canal urgente do estafeta
/// (`bora_orders_urgent_v3`), som em loop via FLAG_INSISTENT, e botão
/// "A caminho". Se o motorista não confirmar, o servidor dá a reserva a outro
/// aos 5 minutos — daí o alerta ser tão insistente como uma oferta de corrida.
@pragma('vm:entry-point')
Future<void> showTvdeReservationNotification(Map<String, dynamic> data) async {
  final type = data['type']?.toString() ?? '';
  if (!_kTvdeReservationTypes.contains(type)) return;

  final rideId = data['rideId']?.toString() ?? '';
  final title = data['title']?.toString() ?? 'Reserva';
  final body = data['body']?.toString() ?? '';
  final hora = data['scheduledTime']?.toString() ?? '';

  // Só o lembrete dos 10 min é persistente-insistente. Os outros informam.
  final ehComecarAgora = type == 'tvde_reservation_start_now';
  final ehOferta = type == 'tvde_reservation_offer';
  final insistente = ehComecarAgora || ehOferta;

  try {
    final plugin = FlutterLocalNotificationsPlugin();
    final androidImpl = plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    // [10/10] O "A caminho" e a oferta de reserva (os insistentes) vão no
    // canal das ofertas v4, a tocar pelo volume do ALARME: a 10/10 às 04:48 o
    // "A caminho" só vibrou com o telemóvel em descanso. Os avisos simples
    // (lembrete, atribuída, cancelada, perdida) ficam no v3, a tocar uma vez.
    await androidImpl?.createNotificationChannel(
      const AndroidNotificationChannel(
        'bora_orders_urgent_v3',
        'Bora — Novos pedidos',
        description: 'Som contínuo + vibração para novos pedidos urgentes.',
        importance: Importance.max,
        playSound: true,
        sound: RawResourceAndroidNotificationSound('bora_alert'),
        enableVibration: true,
        showBadge: true,
      ),
    );
    if (insistente) await garantirCanalOfertasAlarme(plugin);

    final androidDetails = AndroidNotificationDetails(
      insistente ? kCanalOfertasAlarme : 'bora_orders_urgent_v3',
      insistente ? kCanalOfertasAlarmeNome : 'Bora — Novos pedidos',
      channelDescription: ehComecarAgora
          ? 'Reserva a começar — confirma "A caminho".'
          : 'Reserva agendada.',
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      sound: const RawResourceAndroidNotificationSound('bora_alert'),
      audioAttributesUsage: insistente
          ? AudioAttributesUsage.alarm
          : AudioAttributesUsage.notification,
      enableVibration: true,
      category: insistente
          ? AndroidNotificationCategory.call
          : AndroidNotificationCategory.reminder,
      fullScreenIntent: ehComecarAgora,
      // Persistente: fica presa até o motorista responder — igual à oferta.
      ongoing: insistente,
      autoCancel: !insistente,
      onlyAlertOnce: false,
      ticker: title,
      visibility: fln.NotificationVisibility.public,
      // Som em loop (FLAG_INSISTENT) — mesmo padrão da oferta de corrida.
      additionalFlags:
          insistente ? Int32List.fromList(<int>[4]) : null,
      // O lembrete vive os 10 minutos até à hora; a oferta vive o TTL.
      timeoutAfter: ehComecarAgora ? 600000 : (ehOferta ? 300000 : null),
      styleInformation: BigTextStyleInformation(body, contentTitle: title),
      actions: ehComecarAgora
          ? <AndroidNotificationAction>[
              const AndroidNotificationAction(
                kTvdeReservationReadyAction,
                '🚗 A caminho',
                // ABRE a app: a seguir ao "A caminho" há navegação para
                // abrir. Mesma decisão do estafeta (2026-06-10) — o botão
                // não é headless, a acção completa-se no ecrã.
                showsUserInterface: true,
                cancelNotification: true,
              ),
            ]
          // [Oferta sobreposta 20/09] A oferta de reserva ganha Aceitar e
          // Recusar na própria notificação — é o caso que falhou a 20/09,
          // com o motorista a meio de outra corrida e o Maps por cima.
          : (ehOferta ? tvdeOfferNotificationActions(reserva: true) : null),
    );

    await plugin.show(
      rideId.isNotEmpty ? rideId.hashCode : title.hashCode,
      title,
      body,
      NotificationDetails(android: androidDetails, iOS: kDetalhesIosPedido),
      payload: jsonEncode({
        'type': type,
        'rideId': rideId,
        if (hora.isNotEmpty) 'scheduledTime': hora,
      }),
    );
    debugPrint('[BORA-RESERVA] notif posta type=$type ride=$rideId '
        'persistente=$insistente');
  } catch (e) {
    debugPrint('[BORA-RESERVA] erro a postar notif ($type): $e');
  }
}

/// [17/10/2026 · cancelamento tardio] O que a notificação de `admin_message`
/// mostra (função pura, testada em `test/aviso_mensagem_admin_test.dart`).
/// Título e texto vêm do `data` (push data-only); `notification` só como
/// recurso. O id junta `kind` + `relatedId`: a mesma mensagem repetida
/// substitui a anterior em vez de empilhar duas, e mensagens diferentes não
/// se apagam umas às outras.
({String title, String body, int notificationId, Map<String, String> payload})
    avisoDaMensagemDoAdmin(Map<String, dynamic> data,
        {String? notifTitle, String? notifBody}) {
  String? texto(Object? v) {
    final s = v?.toString().trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  final kind = texto(data['kind']) ?? 'admin_message';
  final relatedId = texto(data['relatedId']) ?? '';
  final title = texto(data['title']) ?? texto(notifTitle) ?? 'Bora';
  final body = texto(data['body']) ?? texto(notifBody) ?? '';
  final chave = relatedId.isNotEmpty
      ? 'admin_message:$kind:$relatedId'
      : 'admin_message:$kind:$title:$body';
  return (
    title: title,
    body: body,
    notificationId: chave.hashCode,
    payload: {'kind': kind, 'relatedId': relatedId},
  );
}

@pragma('vm:entry-point')
Future<void> _showPersistentCategoryNotification(RemoteMessage message) async {
  final data = message.data;
  final type = data['type']?.toString() ?? '';
  final notif = message.notification;
  // [11/11/2026 farmácias] Receita nova / sem resposta: toca em ciclo (alarme) até abrir.
  if (type == 'prescricao_nova' || type == 'prescricao_lembrete') {
    final id = data['orderId']?.toString() ?? '';
    await IncomingJobAlert.show(
      id: id.isEmpty ? type : id,
      type: type,
      title: data['title']?.toString() ?? notif?.title ?? 'Nova receita para aviar',
      body: data['body']?.toString() ?? notif?.body ?? 'Toque para responder: tem ou não tem.',
      extraPayload: {'orderId': id},
      timeoutMs: 10 * 60 * 1000,
    );
    return;
  }
  if (_kTiposFarmacia.contains(type)) {
    final id = data['orderId']?.toString() ?? '';
    await _showPersistentStatusNotification(
      type: type,
      dados: data,
      title: data['title']?.toString() ?? notif?.title ?? 'Farmácia',
      body: data['body']?.toString() ?? notif?.body ?? '',
      notificationId: (id.isEmpty ? type : id).hashCode,
      payload: {'type': type, 'orderId': id, 'restaurantId': data['kind']?.toString() ?? ''},
    );
    return;
  }
  switch (type) {
    case 'tvde_ride_status':
      final rideId = data['rideId']?.toString() ?? '';
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: data['title']?.toString() ?? notif?.title ?? '🚗 Corrida',
        body: data['body']?.toString() ?? notif?.body ?? '',
        notificationId: rideId.isNotEmpty ? rideId.hashCode : type.hashCode,
        payload: {'rideId': rideId},
      );
      return;
    case 'tvde_queue_update':
      final rideId = data['rideId']?.toString() ?? '';
      final kind = data['kind']?.toString() ?? '';
      if (kind == 'ride_reassigned_away') {
        // A corrida deixou de ser dele: a persistente da oferta/corrida morre.
        await cancelTvdeRideNotification(rideId);
      }
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: data['title']?.toString() ?? '🚗 Corrida',
        body: data['body']?.toString() ?? '',
        // id próprio (≠ do da oferta) para não apagar nem ser apagada por ela.
        notificationId: rideId.isNotEmpty ? (rideId + kind).hashCode : type.hashCode,
        payload: {'rideId': rideId, 'kind': kind},
        urgent: kind != 'ride_reassigned_away',
      );
      return;
    case 'cleaning_offer':
    case 'cleaning_status':
      final bookingId = data['bookingId']?.toString() ?? '';
      // [09/10 · Mayra] O push de oferta é data-only: o texto vem no `data`.
      final textoLimpeza = textoDoAvisoDeTrabalho(
        data: data,
        notifTitle: notif?.title,
        notifBody: notif?.body,
        tituloDeRecurso: '🧹 Bora Limpeza',
      );
      // A oferta toca como a do estafeta: ecrã inteiro, som em ciclo e os
      // botões Aceitar/Recusar na própria notificação.
      if (type == 'cleaning_offer') {
        await mostrarOfertaDeTrabalho(
          categoria: 'limpeza',
          bookingId: bookingId,
          titulo: textoLimpeza.titulo,
          corpo: textoLimpeza.corpo,
        );
        return;
      }
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: textoLimpeza.titulo,
        body: textoLimpeza.corpo,
        notificationId: bookingId.isNotEmpty ? bookingId.hashCode : type.hashCode,
        payload: {'bookingId': bookingId},
      );
      return;
    // [2026-08-28] A lavagem faltava aqui por inteiro. Sem este ramo o aviso
    // caía no auto-display do Android — sem som insistente, sem ecrã aceso, e
    // ao tocar não levava a lado nenhum. O Danilo apanhou-o com um pedido de
    // vinte euros que ficou parado seis horas.
    case 'carwash_offer':
    case 'carwash_status':
      final bookingId = data['bookingId']?.toString() ?? '';
      // [09/10 · 4.C] O `notify-washer` é SEMPRE data-only: lia-se só o
      // `notification` (nulo) e o aviso chegava sem texto.
      final textoLavagem = textoDoAvisoDeTrabalho(
        data: data,
        notifTitle: notif?.title,
        notifBody: notif?.body,
        tituloDeRecurso: '🚿 Bora Lavagem',
      );
      if (type == 'carwash_offer') {
        await mostrarOfertaDeTrabalho(
          categoria: 'lavagem',
          bookingId: bookingId,
          titulo: textoLavagem.titulo,
          corpo: textoLavagem.corpo,
        );
        return;
      }
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: textoLavagem.titulo,
        body: textoLavagem.corpo,
        notificationId: bookingId.isNotEmpty ? bookingId.hashCode : type.hashCode,
        payload: {'bookingId': bookingId},
      );
      return;
    // [31/10/2026] Casa e manutenção (papel 'handyman', Edge `notify-handyman`,
    // sempre data-only: {type, title, body, bookingId = id do pedido, kind}).
    // A oferta (ou o convite para orçar) toca como a da limpeza.
    case 'casa_offer':
    case 'casa_status':
      final bookingId = data['bookingId']?.toString() ?? '';
      final textoCasa = textoDoAvisoDeTrabalho(
        data: data,
        notifTitle: notif?.title,
        notifBody: notif?.body,
        tituloDeRecurso: '🔧 Bora Casa',
      );
      if (type == 'casa_offer') {
        await mostrarOfertaDeTrabalho(
          categoria: 'casa',
          bookingId: bookingId,
          titulo: textoCasa.titulo,
          corpo: textoCasa.corpo,
        );
        return;
      }
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: textoCasa.titulo,
        body: textoCasa.corpo,
        notificationId: bookingId.isNotEmpty ? bookingId.hashCode : type.hashCode,
        payload: {'bookingId': bookingId},
      );
      return;
    case 'tvde_chat':
      // Mensagem de chat da corrida — antes caía no beep silencioso. Notif
      // local persistente (canal normal, sem som em loop) com o nome do
      // remetente no título. O tap abre a app (launchApp em _onLocalNotifTap).
      final rideId =
          data['rideId']?.toString() ?? data['ride_id']?.toString() ?? '';
      final sender = data['sender_name']?.toString() ?? '';
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: sender.isNotEmpty
            ? '💬 $sender'
            : notif?.title ?? '💬 Mensagem da corrida',
        body: data['body']?.toString() ?? notif?.body ?? '',
        notificationId: rideId.isNotEmpty ? rideId.hashCode : type.hashCode,
        payload: {
          'rideId': rideId,
          'conversation_type': data['conversation_type']?.toString() ?? '',
        },
      );
      return;
    case 'settlement_receipt':
    case 'settlement_reminder':
      // [Fecho semanal 2026-09-07] Comprovativo de pagamento e lembrete de
      // acerto por regularizar. Data-only (a Edge não manda bloco
      // `notification`), por isso o título e o corpo vêm dentro de `data`.
      // Canal normal: é informação, não é uma oferta de trabalho a expirar.
      final semana = data['week_start']?.toString() ?? '';
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: data['title']?.toString() ??
            (type == 'settlement_receipt'
                ? 'Acerto da semana'
                : 'Acerto por regularizar'),
        body: data['body']?.toString() ?? '',
        notificationId:
            semana.isNotEmpty ? '$type$semana'.hashCode : type.hashCode,
        payload: {'type': type, 'week_start': semana},
      );
      return;
    case 'admin_generic':
    case 'crosstalk_critical':
      // [Admin push 2026-07-31] notify-admin-urgent v15 passou a DATA-ONLY.
      // Com bloco `notification`, o Android desenhava a notif efémera pelo
      // tray e o handler Flutter não corria — a notificação sumia sozinha
      // (mesma causa raiz já apanhada no notify-service-provider v3).
      // `title`/`body` vêm agora dentro de `data`; `notif?.*` fica como
      // fallback defensivo para versões antigas da Edge Function.
      final ref =
          data['ref']?.toString() ?? data['crosstalk_id']?.toString() ?? '';
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: data['title']?.toString() ?? notif?.title ?? '🔴 Bora Admin',
        body: data['body']?.toString() ?? notif?.body ?? '',
        notificationId: ref.isNotEmpty ? ref.hashCode : type.hashCode,
        // [Fecho semanal 2026-09-07] O `ref` passa a viajar no payload. Sem
        // ele, tocar no aviso do fecho abria a lista na semana errada — o
        // aviso é de uma semana concreta (`weekly_closeout_<data>`).
        payload: {
          'type': type,
          'route': data['route']?.toString() ?? '/admin',
          'ref': ref,
        },
        channelOverride: 'bora_admin_urgent',
        channelNameOverride: 'Bora Admin — Ações pendentes',
      );
      return;
    case kTipoLembretePreparoAgendado:
      // [03/12/2026] Pedido agendado: hora de a loja começar a preparar. Mesmo
      // toque insistente do pedido novo; o texto vem pronto do servidor
      // (PT-PT ou inglês conforme o painel da loja).
      final pedidoLembrete = data['orderId']?.toString() ?? '';
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: data['title']?.toString() ??
            notif?.title ??
            'Hora de começar o pedido',
        body: data['body']?.toString() ?? notif?.body ?? '',
        notificationId: ('lembrete-$pedidoLembrete').hashCode,
        payload: {
          'orderId': pedidoLembrete,
          'restaurantId': data['restaurantId']?.toString() ?? '',
        },
        urgent: true,
      );
      return;
    case 'reservation_new_pending':
    case 'reservation_pending_alert':
    case 'reservation_cancelled':
    case 'reservation_late_cancel':
    case 'reservation_proposal_answer':
      // [02/12/2026] Reserva de mesa nova (ou à espera há muito): toca em
      // ciclo até o parceiro abrir, como um pedido. Cancelamento: informativo.
      final urgenteReserva =
          type == 'reservation_new_pending' || type == 'reservation_pending_alert';
      final reservaId = data['orderId']?.toString() ?? '';
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: data['title']?.toString() ??
            notif?.title ??
            (urgenteReserva ? '🔔 Nova reserva de mesa' : 'Reserva cancelada'),
        body: data['body']?.toString() ?? notif?.body ?? '',
        notificationId:
            reservaId.isNotEmpty ? reservaId.hashCode : type.hashCode,
        payload: {
          'reservationId': reservaId,
          'restaurantId': data['restaurantId']?.toString() ?? '',
        },
        urgent: urgenteReserva,
      );
      return;
    case 'appointment_new':
    case 'appointment_cancelled':
    case 'appointment_rescheduled':
    case 'appointment_confirm_needed':
    case 'appointment_no_show_reverted':
      // [Serviços 2026-07-28] notify-service-provider v3 passou a DATA-ONLY
      // (foi essa a causa raiz do parceiro não receber nada: com bloco
      // `notification`, o Android desenhava a notif efémera e o handler
      // Flutter nunca corria). `title`/`body` vêm agora dentro de `data`;
      // notif?.* fica como fallback defensivo para versões antigas da Edge.
      final isNew = type == 'appointment_new';
      final appointmentId = data['appointmentId']?.toString() ??
          data['appointment_id']?.toString() ??
          '';
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: data['title']?.toString() ??
            notif?.title ??
            switch (type) {
              'appointment_new' => '🔔 Nova marcação',
              'appointment_rescheduled' => '🔄 Marcação reagendada',
              'appointment_confirm_needed' => '❓ A marcação foi feita?',
              'appointment_no_show_reverted' => '✅ Falta revertida',
              _ => '❌ Marcação cancelada',
            },
        body: data['body']?.toString() ?? notif?.body ?? '',
        notificationId:
            appointmentId.isNotEmpty ? appointmentId.hashCode : type.hashCode,
        payload: {
          'appointmentId': appointmentId,
          'providerId': data['providerId']?.toString() ??
              data['provider_id']?.toString() ??
              '',
        },
        // Marcação nova é oferta de trabalho a chegar → canal insistente v3
        // (som em loop), igual ao delivery. Cancelamento é informativo.
        urgent: isNew,
      );
      return;
    case 'driver_wake':
      // [24/10/2026] O servidor não recebe sinal deste telemóvel há 10 min ou
      // mais (o serviço de fundo morreu: bateria, Samsung a "adormecer" a
      // app). O push de alta prioridade dá licença ao Android para arrancar o
      // serviço outra vez, aqui mesmo, sem abrir a app. No Android o aviso vem
      // como notificação do sistema (o servidor manda-a para as apps antigas
      // também) — só se desenha uma local quando vem só com dados.
      // `await`: o handler de fundo acaba quando esta função acaba — sem
      // esperar, o arranque ficava fora da janela que o push dá ao Android.
      await BoraForegroundService.retomarSeLigado();
      if (notif == null) {
        await _showPersistentStatusNotification(
          type: type,
          dados: data,
          title: data['title']?.toString() ?? 'Estás ligado, mas sem sinal',
          body: data['body']?.toString() ?? '',
          notificationId: type.hashCode,
          payload: {
            'type': type,
            'orderId': '',
            'route': data['route']?.toString() ?? '/driver',
          },
        );
      }
      return;
    case 'order_reassigned':
    case 'order_preassigned':
    case 'order_unassigned':
    case 'driver_offline':
    // [Sons 05/12/2026 · B6] Pedido pronto na loja e gorjeta recebida: só
    // chegam aqui com a app aberta (ver `kTiposAvisoNovoEstafeta`).
    case 'order_ready':
    case 'tip_received':
      // [Estafeta web 2026-09-16] Data-only (título e corpo em `data`).
      // Atribuição e reserva usam o canal urgente v3 (é trabalho a chegar);
      // "retirado" e "ficaste desligado" são informação — canal normal.
      final orderId = data['orderId']?.toString() ?? '';
      final urgente = type == 'order_reassigned' || type == 'order_preassigned';
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: data['title']?.toString() ??
            notif?.title ??
            (type == 'driver_offline' ? 'Ficaste desligado' : 'Pedido'),
        body: data['body']?.toString() ?? notif?.body ?? '',
        notificationId: orderId.isNotEmpty ? '$type$orderId'.hashCode : type.hashCode,
        payload: {
          'type': type,
          'orderId': orderId,
          'route': data['route']?.toString() ?? '/driver',
        },
        urgent: urgente,
      );
      return;
    case 'low_rating':
      final ratingId = data['rating_id']?.toString() ?? '';
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: notif?.title ?? '⭐ Avaliação baixa',
        body: notif?.body ?? '',
        notificationId: ratingId.isNotEmpty ? ratingId.hashCode : type.hashCode,
        payload: {'restaurantId': data['restaurant_id']?.toString() ?? ''},
      );
      return;
    // [17/10/2026 · cancelamento tardio] Mensagem do painel / compensação ao
    // motorista (notify-admin-message, data-only). Padrão do `admin_generic`:
    // título e texto vêm do `data`; o toque abre o ecrã de notificações.
    case 'admin_message':
      final aviso = avisoDaMensagemDoAdmin(data,
          notifTitle: notif?.title, notifBody: notif?.body);
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: aviso.title,
        body: aviso.body,
        notificationId: aviso.notificationId,
        payload: aviso.payload,
      );
      return;
    // [Aviso ao parceiro · 07/10] Loja forçada aberta/fechada ou horário mudado
    // pelo admin (notify-partner, data-only com title/body nos dados).
    case 'status_change':
      final restaurantId = data['restaurantId']?.toString() ?? '';
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: data['title']?.toString() ?? notif?.title ?? '🏪 A tua loja',
        body: data['body']?.toString() ?? notif?.body ?? '',
        notificationId: ('status_change:$restaurantId').hashCode,
        payload: {'restaurantId': restaurantId},
      );
      return;
    case 'purchase_finalized':
      final orderId = data['order_id']?.toString() ?? '';
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: notif?.title ?? '✅ Compra finalizada',
        body: notif?.body ?? '',
        notificationId: orderId.isNotEmpty ? orderId.hashCode : type.hashCode,
        payload: {'orderId': orderId},
      );
      return;
    case 'admin_reimbursement':
    case 'reimbursement':
      final orderId = data['order_id']?.toString() ?? '';
      await _showPersistentStatusNotification(
        type: type,
        dados: data,
        title: notif?.title ?? '💶 Reembolso pendente',
        body: notif?.body ?? '',
        notificationId: orderId.isNotEmpty ? orderId.hashCode : type.hashCode,
        payload: {
          'orderId': orderId,
          'driverId': data['driver_id']?.toString() ?? '',
        },
      );
      return;
  }
}

/// Notificação local genérica e PERSISTENTE (ongoing:true + autoCancel:false)
/// para categorias sem UI dedicada. `urgent` reusa o canal insistente v3
/// (ofertas); as restantes usam o canal 'bora_orders' (importance high, sem
/// som em loop).
@pragma('vm:entry-point')
Future<void> _showPersistentStatusNotification({
  required String type,
  required String title,
  required String body,
  required int notificationId,
  required Map<String, String> payload,
  bool urgent = false,
  // [Admin push 2026-07-31] Canal dedicado do admin (`bora_admin_urgent`):
  // Importance.max + som, sem o loop insistente do canal de ofertas v3.
  String? channelOverride,
  String? channelNameOverride,
  // [Sons 05/12] Os dados do push (`som`, `kind`, `status`) para escolher o
  // som da tabela. Sem eles decide-se só pelo `type`.
  Map<String, dynamic>? dados,
}) async {
  // [Sons 05/12/2026] Cada aviso no canal do seu som. O TVDE (fechado) e o
  // canal próprio do admin devolvem `null` e seguem pelo caminho antigo.
  final somDaTabela = channelOverride != null
      ? null
      : somDoPush(dados ?? const <String, dynamic>{}, tipo: type);
  if (somDaTabela != null) {
    await _mostrarEstadoComSom(
      som: somDaTabela,
      urgent: urgent,
      type: type,
      title: title,
      body: body,
      notificationId: notificationId,
      payload: payload,
    );
    return;
  }
  // [10/10] `urgent` (trabalho a chegar: marcação nova, estafeta pré-atribuído)
  // vai no canal das ofertas v4, a tocar pelo volume do alarme, EM CICLO e com
  // ecrã inteiro — antes dizia "som em loop" mas tocava uma vez só.
  final alarme = urgent && channelOverride == null;
  final channelId =
      channelOverride ?? (alarme ? kCanalOfertasAlarme : 'bora_orders');
  final channelName = channelNameOverride ??
      (alarme ? kCanalOfertasAlarmeNome : 'Bora — Notificações');
  // Canal próprio do admin também é heads-up de prioridade máxima.
  final maxImportance = urgent || channelOverride == 'bora_admin_urgent';
  try {
    final plugin = FlutterLocalNotificationsPlugin();
    final androidImpl = plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (alarme) {
      await garantirCanalOfertasAlarme(plugin);
    } else {
      await androidImpl?.createNotificationChannel(
        AndroidNotificationChannel(
          channelId,
          channelName,
          description: urgent
              ? 'Som contínuo + vibração para novos pedidos urgentes.'
              : 'Notificações do Bora App.',
          importance: maxImportance ? Importance.max : Importance.high,
          playSound: true,
          sound: urgent
              ? const RawResourceAndroidNotificationSound('bora_alert')
              : null,
          enableVibration: true,
          showBadge: true,
        ),
      );
    }
    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: 'Toca para abrir.',
      importance: maxImportance ? Importance.max : Importance.high,
      priority: maxImportance ? Priority.max : Priority.high,
      playSound: true,
      sound: urgent
          ? const RawResourceAndroidNotificationSound('bora_alert')
          : null,
      audioAttributesUsage: alarme
          ? AudioAttributesUsage.alarm
          : AudioAttributesUsage.notification,
      enableVibration: true,
      category: alarme
          ? AndroidNotificationCategory.call
          : AndroidNotificationCategory.status,
      fullScreenIntent: alarme,
      additionalFlags: alarme ? Int32List.fromList(<int>[4]) : null,
      timeoutAfter: alarme ? 90000 : null,
      ongoing: true,
      autoCancel: false,
      onlyAlertOnce: false,
      visibility: fln.NotificationVisibility.public,
      styleInformation: BigTextStyleInformation(body, contentTitle: title),
    );
    await plugin.show(
      notificationId,
      title,
      body,
      NotificationDetails(android: androidDetails),
      payload: jsonEncode({'type': type, ...payload}),
    );
    debugPrint(
        '[NotificationService] persistent notif posted type=$type id=$notificationId');
  } catch (e) {
    debugPrint('[NotificationService] persistent notif error type=$type: $e');
  }
}

/// [Sons 05/12/2026] O toque de um aviso persistente: `urgent` (trabalho a
/// chegar) toca sempre uma das duas chamadas, em ciclo; os outros tocam o som
/// curto da tabela, uma vez. Uma chamada nunca toca em ciclo sem `urgent`.
SomBora toqueDoAvisoPersistente(SomBora som, {required bool urgent}) {
  if (urgent) return som.alarme ? som : SomBora.chamada;
  return som.alarme ? SomBora.aviso : som;
}

/// [Sons 05/12/2026] O mesmo aviso persistente de sempre, no canal do som da
/// tabela (`bora_<som>_v1`) e com o `.caf` certo no iPhone.
@pragma('vm:entry-point')
Future<void> _mostrarEstadoComSom({
  required SomBora som,
  required bool urgent,
  required String type,
  required String title,
  required String body,
  required int notificationId,
  required Map<String, String> payload,
}) async {
  final toque = toqueDoAvisoPersistente(som, urgent: urgent);
  final alarme = toque.alarme;
  try {
    final plugin = FlutterLocalNotificationsPlugin();
    await garantirCanalDoSom(plugin, toque);
    final androidDetails = AndroidNotificationDetails(
      toque.canalId,
      toque.canalNome,
      channelDescription: 'Toca para abrir.',
      importance: alarme ? Importance.max : Importance.high,
      priority: alarme ? Priority.max : Priority.high,
      playSound: true,
      sound: toque.somAndroid,
      audioAttributesUsage: toque.usoAndroid,
      enableVibration: true,
      category: alarme
          ? AndroidNotificationCategory.call
          : AndroidNotificationCategory.status,
      fullScreenIntent: alarme,
      additionalFlags: alarme ? Int32List.fromList(<int>[4]) : null,
      timeoutAfter: alarme ? 90000 : null,
      ongoing: true,
      autoCancel: false,
      onlyAlertOnce: false,
      visibility: fln.NotificationVisibility.public,
      styleInformation: BigTextStyleInformation(body, contentTitle: title),
    );
    await plugin.show(
      notificationId,
      title,
      body,
      NotificationDetails(android: androidDetails, iOS: toque.detalhesIos),
      payload: jsonEncode({'type': type, ...payload}),
    );
    debugPrint('[NotificationService] aviso posto type=$type '
        'canal=${toque.canalId} id=$notificationId');
  } catch (e) {
    debugPrint('[NotificationService] aviso com som falhou type=$type: $e');
  }
}

/// Wraps Firebase Cloud Messaging for BORA APP.
///
/// Responsibilities:
///   • Request notification permission (iOS / Android 13+)
///   • Obtain and persist FCM token to `drivers.fcm_token` in Supabase
///   • Obtain and persist FCM token to `restaurants.fcm_token` in Supabase
///   • Handle foreground, background, and terminated notification events
///   • Provide HTTP helpers for notify-driver / notify-partner / notify-client endpoints
///
/// To activate after adding google-services.json / GoogleService-Info.plist:
///   1. Place google-services.json → android/app/
///   2. Place GoogleService-Info.plist → ios/Runner/
///   3. Uncomment Firebase.initializeApp() + this service's init() in main.dart
///   4. Run: flutter pub get
///   See README_FIREBASE_SETUP.md for full instructions.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  /// [TVDE P0 2026-07-02] Chamado sempre que chega/toca uma oferta de corrida
  /// (`new_tvde_ride_offer`) para forçar `TvdeDriverStore.loadCurrent()` — a
  /// oferta aparece mesmo que o realtime tenha caído. Belt-and-suspenders por
  /// cima do canal realtime.
  /// [20/09] Registado no `main.dart`, ao nível da app — já NÃO pela
  /// TvdeDriverHomeScreen (preso ao initState de um ecrã só funcionava por
  /// acidente, porque a home sobrevive por baixo; cicatriz de 20/08).
  static VoidCallback? tvdeOfferReload;

  /// [Reserva agendada 2026-08-19] Força `TvdeDriverStore.loadAgenda()` quando
  /// chega push de reserva — mesma lógica belt-and-suspenders do
  /// `tvdeOfferReload`. [20/09] Também global, no `main.dart`.
  static VoidCallback? tvdeReservationReload;

  /// Chamado quando o motorista carrega "A caminho" na notificação dos 10 min.
  /// A HomeScreen do motorista liga-se aqui para: confirmar via RPC
  /// (`tvde_reservation_ready`) e abrir a navegação para a recolha.
  static void Function(String rideId)? tvdeReservationReadyTap;

  /// [Oferta sobreposta 20/09 · Bloco 3] Botão Aceitar/Recusar carregado na
  /// notificação de oferta TVDE (imediata ou de reserva). `actionId` é um
  /// dos `kTvdeOffer*Action`/`kTvdeReservation*Action`. Registado no
  /// `main.dart` (`tvdeResponderOfertaGlobal`), nunca dentro de um ecrã.
  static void Function(String rideId, String actionId)? tvdeOfferAction;

  /// [09/10 · Mayra] Aceitar/Recusar carregado na notificação de oferta de
  /// LIMPEZA ou de LAVAGEM. `categoria` = 'limpeza' | 'lavagem'; `accao` =
  /// [kTrabalhoAceitarAction] | [kTrabalhoRecusarAction]. Registado no
  /// `main.dart`, ao nível da app (nunca dentro de um ecrã).
  static void Function(String categoria, String bookingId, String accao)?
      trabalhoOfertaAction;

  /// [09/10 · Mayra] Push de oferta de limpeza/lavagem com a app aberta:
  /// manda os stores reler (o cartão global mostra a oferta). No `main.dart`.
  static VoidCallback? trabalhoOfertaReload;

  /// Tocar num aviso de LIMPEZA ou de LAVAGEM abre o ecrã dessa categoria.
  ///
  /// Um gancho só para as duas, com a categoria no argumento — não um por
  /// categoria, que era como se chegava a quatro cópias da mesma coisa.
  /// Antes disto o toque só trazia a app à home e o trabalho ficava perdido;
  /// o Danilo apanhou-o a 2026-08-28 com a lavagem. Registado uma vez no
  /// `main.dart`, para responder mesmo com a pessoa noutro papel.
  static void Function(String categoria, String bookingId)? abrirTrabalho;

  /// [20/10/2026 · ronda 1 da revisão do Bloco C] Toque no aviso "Falta o
  /// comprovativo de atividade": abre o ecrã de envio pelo gancho único
  /// [abrirTrabalho] ('atividade'). No arranque a frio o toque chega antes do
  /// `runApp` — espera pelo navegador e pelo gancho (6 × 900 ms, como
  /// [openInboxFromNotification]) e, se desistir, abre o sino como o caminho
  /// antigo. Nunca fica pior do que antes.
  static Future<void> abrirComprovativoDoAviso() =>
      abrirComprovativoQuandoHouverNavegador(
        pronto: () => navigatorKey.currentState != null && abrirTrabalho != null,
        abrir: () => abrirTrabalho?.call('atividade', ''),
        recurso: () => instance.openInboxFromNotification(),
      );

  /// [18/11/2026] Toque no aviso "Faltam documentos" (painel → Pedir
  /// documentos em falta): abre a lista do que falta desse papel, onde a
  /// pessoa envia cada documento. Mesma espera do arranque a frio; se
  /// desistir, abre o sino (onde o aviso também abre o ecrã).
  static Future<void> abrirDocumentosEmFaltaDoAviso(String papel) =>
      abrirComprovativoQuandoHouverNavegador(
        pronto: () => navigatorKey.currentState != null,
        abrir: () => navigatorKey.currentState?.push(MaterialPageRoute<void>(
            builder: (_) => DocumentosEmFaltaScreen(papel: papel))),
        recurso: () => instance.openInboxFromNotification(),
      );

  /// Tocar num aviso do painel abre o ecrã certo, já no assunto certo.
  /// `ref` traz o assunto (ex.: `weekly_closeout_2026-08-30` → a semana).
  /// Registado no `main.dart`, ao nível da app — nunca dentro de um ecrã.
  static void Function(String rota, String ref)? abrirAdmin;

  /// [08/11/2026 · m6] Tocar no aviso "Restaurante do dia" abre essa loja.
  /// Registado no `main.dart`, ao nível da app — nunca dentro de um ecrã.
  static void Function(String restaurantId)? abrirLoja;

  /// [Estafeta web 2026-09-16] O ecrã do estafeta liga aqui um "relê os
  /// pedidos" — chamado quando chega (ou é tocado) um aviso da Edge
  /// notify-driver-assigned: pedido atribuído, reservado, retirado ou
  /// "ficaste desligado". Se ninguém estiver ligado, o polling apanha.
  static void Function(String orderId)? driverOrdersReload;

  final _sound = SoundService();
  bool _initialized = false;
  bool _consentGranted = true;
  String? _fcmToken;

  /// Tracks last saved binding so we can clear on logout.
  /// _boundRole ∈ {'client','driver','partner'}.
  String? _boundRole;
  String? _boundId;

  String? get fcmToken => _fcmToken;

  /// [B] Saúde do GMS/FCM inferida da última tentativa de getToken.
  /// 'unknown' | 'ok' | 'gms_unavailable' | 'error'. Consumido pelo logger de
  /// crash ([F]) para tornar diagnosticáveis os bugs específicos de aparelho
  /// (telemóveis fracos com Play Services degradado). NÃO usa a API nativa
  /// GoogleApiAvailability de propósito — evita uma dependência Gradle nova
  /// que arriscaria o build de release no CI; o sinal vem do erro do getToken.
  static String _fcmHealth = 'unknown';
  static String get fcmHealth => _fcmHealth;

  /// getToken() resiliente: backoff curto→longo, NUNCA lança. Devolve o token
  /// ou null. Em erro de GMS (MISSING_INSTANCEID_SERVICE / SERVICE_NOT_AVAILABLE)
  /// pára cedo — não vale a pena martelar — e deixa o onTokenRefresh apanhar o
  /// token quando o Play Services recuperar.
  Future<String?> _fetchTokenResilient(FirebaseMessaging messaging) async {
    const delays = [
      Duration(seconds: 2),
      Duration(seconds: 5),
      Duration(seconds: 15),
    ];
    for (var attempt = 0; attempt <= delays.length; attempt++) {
      try {
        // [iPhone 2026-09-21] No iOS espera primeiro pelo token APNs (60 s na
        // 1.ª tentativa, 10 s nas seguintes); antes disso getToken() lança
        // apns-token-not-set e nunca havia token. Android: getToken() igual.
        final token = await FcmTokenHelper.getToken(
          messaging,
          maxEsperaApns: attempt == 0
              ? const Duration(seconds: 60)
              : const Duration(seconds: 10),
        );
        if (token != null && token.isNotEmpty) {
          _fcmHealth = 'ok';
          return token;
        }
      } catch (e) {
        final msg = e.toString();
        final gmsDown = msg.contains('MISSING_INSTANCEID_SERVICE') ||
            msg.contains('SERVICE_NOT_AVAILABLE') ||
            msg.contains('PHONE_REGISTRATION_ERROR') ||
            msg.contains('TOO_MANY_REGISTRATIONS');
        _fcmHealth = gmsDown ? 'gms_unavailable' : 'error';
        debugPrint('[NotificationService] getToken tentativa ${attempt + 1} '
            'falhou (health=$_fcmHealth): $e');
        if (gmsDown) return null; // GMS degradado — onTokenRefresh trata.
      }
      if (attempt < delays.length) {
        await Future<void>.delayed(delays[attempt]);
      }
    }
    return null;
  }

  // ── Consent enforcement ───────────────────────────────────────────────────

  /// Called by [ConsentStore] whenever the user saves their GDPR preferences.
  /// If [allowed] is false: clears the FCM token from DB, resets the token
  /// in memory, and marks the service as uninitialised so that a future
  /// consent grant can re-initialise FCM cleanly.
  void applyNotificationConsent(bool allowed) {
    final estavaAEspera = _consentPending;
    _consentPending = false;
    _consentGranted = allowed;
    if (!allowed) {
      clearTokenForCurrentUser().ignore();
      _fcmToken = null;
      _initialized = false;
      debugPrint('[NotificationService] consent revoked — FCM disabled');
      return;
    }
    // RGPD (04/10/2026): o pedido de permissão do sistema só aparece DEPOIS
    // de a pessoa responder ao aviso de privacidade. Se o arranque ficou à
    // espera da resposta, arranca-se agora.
    if (estavaAEspera && !_initialized && !kIsWeb) {
      unawaited(_initDepoisDoConsentimento());
    }
  }

  /// True enquanto o aviso de privacidade ainda não foi respondido.
  bool _consentPending = false;

  /// [nota-90 B11 · 05/12/2026] A pessoa aceitou notificações no aviso de
  /// privacidade? Sem isso o aviso do pedido no ecrã bloqueado não aparece.
  bool get consentimentoDado => _consentGranted;

  /// Chamado no arranque quando o aviso RGPD ainda não teve resposta: não se
  /// pede permissão de notificações nem se regista o telemóvel até lá. Não
  /// apaga tokens já guardados (quem já tinha notificações não as perde por
  /// uma mudança de versão do aviso).
  void aguardarConsentimento() {
    _consentPending = true;
    _consentGranted = false;
    debugPrint('[NotificationService] à espera do consentimento RGPD');
  }

  Future<void> _initDepoisDoConsentimento() async {
    try {
      if (Firebase.apps.isEmpty) return; // sem Firebase não há notificações
      await init();
    } catch (e) {
      debugPrint('[NotificationService] init depois do consentimento: $e');
    }
  }

  // ── Broadcast deep-link ───────────────────────────────────────────────────

  static bool _broadcastDeepLinkWired = false;

  /// Routes admin_broadcast / admin_message FCM taps to NotificationsScreen.
  /// Idempotent — safe to call from build().
  static void setupBroadcastDeepLink(BuildContext context) {
    if (_broadcastDeepLinkWired) return;
    // CICATRIZ (varredura, corrida 96, 2026-09-10): isto corre dentro do
    // `build()` do painel do parceiro e `FirebaseMessaging.instance` LANCA
    // quando o Firebase nao esta inicializado -- o painel rebentava a
    // construir. Sem Firebase nao ha deep link de push para ligar: sai-se
    // em silencio e fica por ligar, para tentar outra vez quando houver.
    if (Firebase.apps.isEmpty) return;
    _broadcastDeepLinkWired = true;
    final navigator = Navigator.of(context);
    void openInbox() => navigator.push(
          MaterialPageRoute(builder: (_) => const NotificationsScreen()),
        );
    FirebaseMessaging.onMessageOpenedApp.listen((msg) {
      final t = msg.data['type'];
      if (t == 'admin_broadcast' || t == 'admin_message') openInbox();
    });
    FirebaseMessaging.instance.getInitialMessage().then((msg) {
      if (msg == null) return;
      final t = msg.data['type'];
      if (t == 'admin_broadcast' || t == 'admin_message') openInbox();
    });
  }

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  bool _webInitialized = false;

  /// [Estafeta web 2026-09-16] Arranque de push NA WEB (PWA). O `init()`
  /// normal sai logo na web (canais Android, FGS, overlay — nada disso existe
  /// no navegador). Aqui só o que a web tem: mensagens em foreground.
  /// Em segundo plano é o service worker `web/firebase-messaging-sw.js` que
  /// desenha a notificação. A permissão NÃO se pede aqui — o navegador só a
  /// concede a partir de um toque (botão "Ativar notificações" do ecrã do
  /// estafeta → DriverStore.registarPushAposToque).
  Future<void> initWeb() async {
    if (!kIsWeb || _webInitialized) return;
    _webInitialized = true;
    try {
      FirebaseMessaging.onMessage.listen((RemoteMessage msg) {
        final type = msg.data['type']?.toString() ?? '';
        debugPrint('[NotificationService WEB FG] type=$type data=${msg.data}');
        if (type == 'new_order_offer') {
          // O ecrã do estafeta já faz polling à oferta e abre o cartão com
          // contagem e som; aqui só se garante que nunca chega em silêncio.
          _tocarCurto(msg.data);
          driverOrdersReload?.call(msg.data['orderId']?.toString() ?? '');
          return;
        }
        if (_kDriverAssignmentTypes.contains(type) ||
            kTiposAvisoNovoEstafeta.contains(type)) {
          _tocarCurto(msg.data);
          driverOrdersReload?.call(msg.data['orderId']?.toString() ?? '');
          final ctx = navigatorKey.currentContext;
          if (ctx != null) {
            final title = msg.data['title']?.toString() ?? 'Bora';
            final body = msg.data['body']?.toString() ?? '';
            ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(SnackBar(
              content: Text(body.isEmpty ? title : '$title — $body'),
              duration: const Duration(seconds: 8),
            ));
          }
          return;
        }
      });
      FirebaseMessaging.instance.onTokenRefresh.listen((token) {
        _fcmToken = token;
        _fcmHealth = 'ok';
        final id = _boundId;
        if (_boundRole == 'driver' && id != null) saveTokenForDriver(id);
      });
    } catch (e) {
      debugPrint('[NotificationService] initWeb: $e');
    }
  }

  Future<void> init() async {
    if (_initialized) return;
    if (kIsWeb) return;
    if (!_consentGranted) {
      debugPrint('[NotificationService] init skipped — notifications consent not granted');
      return;
    }

    // Inicializar flutter_local_notifications para registar o callback de tap.
    // Sem este initialize(), onDidReceiveNotificationResponse nunca é chamado
    // e tocar na notificação persistente não abre o ecrã de aceitar/rejeitar.
    final localPlugin = FlutterLocalNotificationsPlugin();
    await localPlugin.initialize(
      // CICATRIZ (corrida 100, 2026-09-10): sem as definicoes de iOS o
      // plugin lanca "iOS settings must be set when targeting iOS platform",
      // o init() inteiro abortava e a app seguia "sem notificacoes" em todos
      // os iPhones -- so' se viu no dia em que o Firebase passou a
      // inicializar. As permissoes NAO se pedem aqui (pede-as o
      // FirebaseMessaging.requestPermission mais abaixo), senao havia dois
      // pedidos ao sistema.
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: _onLocalNotifTap,
      onDidReceiveBackgroundNotificationResponse: onBackgroundNotificationAction,
    );

    // Cold start via notificação de CHAT: com a app terminada o callback de
    // tap não dispara — o payload vem nos launch details. Abrir a conversa
    // assim que role+navigator estiverem prontos (openChatFromNotification
    // já faz os retries).
    try {
      final launch = await localPlugin.getNotificationAppLaunchDetails();
      final payload = launch?.notificationResponse?.payload;
      if ((launch?.didNotificationLaunchApp ?? false) &&
          payload != null &&
          payload.isNotEmpty) {
        final data = jsonDecode(payload) as Map<String, dynamic>;
        // [Nada por cima · 04/10] App MORTA + botão Aceitar da notificação de
        // oferta TVDE: o callback de toque não dispara num arranque a frio —
        // a acção vem só nos launch details. Sem isto o Aceitar perdia-se: a
        // app abria, o aviso continuava a tocar (`cancelNotification: false`)
        // e a oferta voltava a aparecer como se ele não tivesse respondido.
        // Uma vez por processo (os launch details não mudam entre `init()`s).
        final accaoFrio = launch?.notificationResponse?.actionId;
        if (accaoFrio != null &&
            _kTvdeOfferActionIds.contains(accaoFrio) &&
            !_accaoTvdeAFrioEntregue) {
          _accaoTvdeAFrioEntregue = true;
          unawaited(_entregarAccaoTvdeAFrio(
              data['rideId']?.toString() ?? '', accaoFrio));
        }
        // [09/10 · Mayra] O mesmo para a oferta de limpeza/lavagem: app morta
        // + Aceitar na notificação → a acção vem só nos launch details.
        final categoriaFrio =
            categoriaDaOfertaDeTrabalho(data['type']?.toString());
        if (accaoFrio != null &&
            categoriaFrio != null &&
            (accaoFrio == kTrabalhoAceitarAction ||
                accaoFrio == kTrabalhoRecusarAction) &&
            !_accaoTrabalhoAFrioEntregue) {
          _accaoTrabalhoAFrioEntregue = true;
          unawaited(_entregarAccaoTrabalho(categoriaFrio,
              data['bookingId']?.toString() ?? '', accaoFrio));
        } else if (categoriaFrio != null) {
          // Toque no corpo do aviso com a app morta: abre o trabalho.
          final categoria = categoriaFrio;
          final bookingId = data['bookingId']?.toString() ?? '';
          unawaited(Future<void>.delayed(const Duration(seconds: 1), () {
            NotificationService.abrirTrabalho?.call(categoria, bookingId);
          }));
        }
        // [23/12/2026] App morta + toque em "Nova mensagem" ou mudança de
        // estado (casa/limpeza/lavagem): o toque só vem aqui e perdia-se.
        final categoriaEstado = switch (data['type']) {
          'cleaning_status' => 'limpeza',
          'carwash_status' => 'lavagem',
          'casa_status' => 'casa',
          _ => null,
        };
        final idEstado = data['bookingId']?.toString() ?? '';
        if (categoriaEstado != null &&
            idEstado.isNotEmpty &&
            !_avisoServicoAFrioEntregue) {
          _avisoServicoAFrioEntregue = true;
          unawaited(abrirComprovativoQuandoHouverNavegador(
            pronto: () =>
                navigatorKey.currentContext != null &&
                NotificationService.abrirTrabalho != null,
            abrir: () => NotificationService.abrirTrabalho
                ?.call(categoriaEstado, idEstado),
            recurso: () => openInboxFromNotification(),
          ));
        }
        // [17/10/2026] App morta + toque na mensagem do painel (ex.:
        // compensação de cancelamento): abre o ecrã de notificações.
        if (data['type'] == 'admin_message') {
          // A notificação é persistente: sai também quando abre a frio.
          final id = launch?.notificationResponse?.id;
          if (id != null) unawaited(localPlugin.cancel(id));
          // [20/10/2026] O comprovativo de atividade abre o ecrã de envio.
          // Ronda 1 da revisão: isto corre dentro do init(), ANTES do runApp —
          // o navegador ainda não existe; abrirComprovativoDoAviso espera por
          // ele (como o sino) e, se desistir, abre o sino como antes.
          if (data['kind'] == kKindComprovativoAtividade) {
            unawaited(NotificationService.abrirComprovativoDoAviso());
          } else if (data['kind'] == kKindDocumentosEmFalta) {
            // [18/11/2026] "Faltam documentos": a lista do que falta.
            unawaited(NotificationService.abrirDocumentosEmFaltaDoAviso(
                data['relatedId']?.toString() ?? 'driver'));
          } else {
            unawaited(openInboxFromNotification());
          }
        }
        if (data['type'] == 'chat') {
          final orderId = data['orderId']?.toString() ?? '';
          final conv = data['conversation_type']?.toString();
          if (orderId.isNotEmpty) {
            debugPrint('[NotificationService] cold start de notif chat → '
                'abrir conversa order=$orderId');
            openChatFromNotification(
                orderId, (conv == null || conv.isEmpty) ? null : conv);
          }
        }
        // [Serviços 2026-07-28] Mesmo caminho para as marcações: app morta +
        // tap na notif persistente → abre a agenda do parceiro.
        if (data['type'] == 'appointment_new' ||
            data['type'] == 'appointment_cancelled' ||
            data['type'] == 'appointment_rescheduled' ||
            data['type'] == 'appointment_confirm_needed' ||
            data['type'] == 'appointment_no_show_reverted') {
          debugPrint('[NotificationService] cold start de notif de marcação → '
              'abrir agenda do parceiro');
          openPartnerAgendaFromNotification();
        }
        if (_kTiposReservaParceiro.contains(data['type'])) {
          openPartnerReservationsFromNotification(
              data['restaurantId']?.toString() ?? '');
        }
        // [nota-90 B11 · 05/12/2026] App morta + toque no aviso fixo do pedido
        // em curso: abre o seguimento quando os pedidos tiverem chegado.
        // Uma vez por processo (os launch details não mudam entre `init()`s).
        if (data['type'] == kTipoPedidoEcraBloqueado &&
            !_pedidoVivoAFrioAberto) {
          _pedidoVivoAFrioAberto = true;
          unawaited(PedidoEcraBloqueadoService.abrirPeloToque(
              data['orderId']?.toString() ?? ''));
        }
      }
    } catch (e) {
      debugPrint('[NotificationService] launch details error: $e');
    }

    // Persiste access token sempre que a sessão Supabase muda — o background
    // notification action handler precisa dele para fazer HTTP autenticado.
    try {
      Supabase.instance.client.auth.onAuthStateChange.listen((data) {
        final token = data.session?.accessToken;
        if (token != null && token.isNotEmpty) {
          SharedPreferences.getInstance().then(
            (prefs) => prefs.setString('bora_access_token', token),
          );
        }
      });
    } catch (_) {}

    // Register background handler BEFORE any other FCM call.
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

    final messaging = FirebaseMessaging.instance;

    // Request permission (required on iOS; Android 13+ shows a dialog too).
    //
    // NAO AGUARDAR (2026-09-10, corrida 104): init() e' aguardado no
    // Future.wait do main() ANTES do runApp. No iOS o pedido abre um alerta
    // NATIVO e so' devolve quando a pessoa responde -- a app ficava sem
    // desenhar um unico fotograma ate ai. Nunca se tinha visto porque, ate
    // hoje, o Firebase nem inicializava no iOS. O resultado so' servia para
    // um debugPrint; o token continua a chegar pelo onTokenRefresh.
    // CAPTURA PARA A APP STORE (2026-09-11): o simctl nao consegue conceder
    // a permissao de notificacoes, e o alerta nativo ficava em cima de todos
    // os fotogramas do video para a Apple. Sob a bandeira de captura (so' o
    // CI a liga, nunca a app de producao) nao se pede a permissao do sistema.
    const capturaAppStore =
        bool.fromEnvironment('CAPTURA_APP_STORE', defaultValue: false);
    if (!capturaAppStore) {
      unawaited(messaging
          .requestPermission(alert: true, badge: true, sound: true)
          .then((settings) => debugPrint(
              '[NotificationService] permission: ${settings.authorizationStatus}'))
          .catchError((Object e) => debugPrint(
              '[NotificationService] permission request failed: $e')));
    }

    // [B] FCM resiliente (2026-06-30) — em GMS degradado (telemóveis fracos /
    // Play Services antigo) getToken() lança MISSING_INSTANCEID_SERVICE. Antes
    // esse throw abortava TODO o init() (o onTokenRefresh nunca era ligado e o
    // erro repetia-se a cada arranque → ×61 em debug_crash_logs). Agora:
    //   (1) onTokenRefresh é registado PRIMEIRO e independente — apanha o token
    //       assim que o GMS recuperar;
    //   (2) getToken corre com backoff curto→longo, em try/catch, e NUNCA
    //       rebenta o init;
    //   (3) sem token a app continua a funcionar (sem push) — nunca há hang.
    // NÃO toca no envio/recepção do dispatch.

    // (1) Refresh token (device re-registers, reinstall, recuperação do GMS).
    //     Registado ANTES do getToken de propósito.
    messaging.onTokenRefresh.listen((token) {
      _fcmToken = token;
      _fcmHealth = 'ok';
      debugPrint('[NotificationService] token refreshed: $token');
      // Re-persist for the currently bound user so DB stays in sync.
      final role = _boundRole;
      final id = _boundId;
      if (role != null && id != null) {
        switch (role) {
          case 'client':
            saveTokenForClient(id);
            break;
          case 'driver':
            saveTokenForDriver(id);
            break;
          case 'partner':
            saveTokenForPartner(id);
            break;
        }
      }
    });

    // (2) Fetch inicial resiliente em BACKGROUND — NÃO aguardar aqui. init() é
    //     aguardado dentro de Future.wait ANTES do runApp (main.dart); se o
    //     backoff fosse awaited, um aparelho com GMS lento atrasaria o arranque
    //     /splash até ~22s. O token chega depois e o onTokenRefresh (registado
    //     acima) persiste-o; o PushTokenService também volta a tentar.
    unawaited(_fetchTokenResilient(messaging).then((t) {
      if (t != null) {
        _fcmToken = t;
        debugPrint('[NotificationService] FCM token: $t');
      } else {
        debugPrint('[NotificationService] sem FCM token (health=$_fcmHealth) — '
            'notificações degradadas; onTokenRefresh apanha ao recuperar.');
      }
    }));

    // Foreground messages: show in-app sound; UI already shows via Realtime.
    // new_order is handled by _handleNewOrders (realtime stream) — skip to
    // avoid double-sound when MBWay payment is confirmed.
    FirebaseMessaging.onMessage.listen((RemoteMessage msg) {
      debugPrint(
        '[NotificationService FG] data=${msg.data}',
      );
      final type = msg.data['type'];
      // new_order: o realtime channel já renderiza o card + som via UI.
      if (type == 'new_order') return;
      // [A2 2026-07-04] new_order_offer em FOREGROUND: antes era `return`
      // silencioso porque "o card do delivery dispara o som via UI". Mas esse
      // som só toca no ECRÃ do delivery — um motorista "everything" no mapa
      // TVDE (ou noutro ecrã) recebia a oferta de ENTREGA em SILÊNCIO. Agora
      // alerta sempre ao chegar (som curto), independente do ecrã. No ecrã do
      // delivery pode sobrepor levemente o som do card (aceitável — o objetivo
      // é NUNCA silêncio; um beep curto sobre o loop é imperceptível).
      if (type == 'new_order_offer') {
        _tocarCurto(msg.data);
        return;
      }
      if (type == 'chat') {
        _showChatBanner(msg);
        return;
      }
      // [TVDE P0 2026-07-02] Oferta de corrida em FOREGROUND: sem isto o push
      // caía no som genérico curto e o motorista fora do ecrã TVDE não via
      // nada. Notificação local heads-up com som contínuo (canal urgente).
      // [Fix 2026-08-21] Cancelamento com a app aberta: mata a persistente,
      // avisa e manda reler. Antes disto, recusar ou cancelar deixava o som
      // em loop preso — foi o que aconteceu ao Danilo as 06:41.
      // [10/10] "Testar o toque" com a app aberta: toca igual (canal v4).
      if (type == kTipoTesteToque) {
        unawaited(mostrarTesteDoToque(Map<String, dynamic>.from(msg.data)));
        return;
      }
      if (type == 'tvde_ride_cancelled') {
        final rideId = msg.data['rideId']?.toString() ?? '';
        unawaited(cancelTvdeRideNotification(rideId));
        unawaited(_mostrarAvisoCorridaCancelada(
            Map<String, dynamic>.from(msg.data)));
        tvdeOfferReload?.call();
        tvdeReservationReload?.call();
        return;
      }

      if (type == 'new_tvde_ride_offer') {
        unawaited(_showTvdeOfferNotification(msg));
        // Força o store a reler a oferta do servidor — não depende só do
        // realtime; a tela de oferta abre via _syncNav mal offeredRide muda.
        tvdeOfferReload?.call();
        return;
      }
      // [Reserva agendada 2026-08-19] Em foreground o Android não mostra nada
      // sozinho — sem isto o lembrete dos 10 min era só um beep e o motorista
      // perdia a reserva por não ter onde carregar "A caminho".
      if (_kTvdeReservationTypes.contains(type)) {
        unawaited(showTvdeReservationNotification(Map<String, dynamic>.from(msg.data)));
        tvdeReservationReload?.call();
        return;
      }
      // [Sobreposição 14/09] Fila mexida pelo admin com a app aberta: posta
      // a persistente E manda o store reler — o realtime normalmente já
      // trouxe a corrida, mas o push é a rede de segurança.
      if (type == 'tvde_queue_update') {
        unawaited(_showPersistentCategoryNotification(msg));
        tvdeOfferReload?.call();
        return;
      }
      // [Estafeta web 2026-09-16] Pedido passado/reservado/retirado com a app
      // aberta: posta a persistente E manda o ecrã do estafeta reler já.
      if (_kDriverAssignmentTypes.contains(type) ||
          kTiposAvisoNovoEstafeta.contains(type)) {
        unawaited(_showPersistentCategoryNotification(msg));
        driverOrdersReload?.call(msg.data['orderId']?.toString() ?? '');
        return;
      }
      // [Fix notificações persistentes 2026-07-19] Sem isto, estas categorias
      // caíam no catch-all `_sound.playOnce()` — em foreground o utilizador
      // só ouvia um beep e nunca via nada (a msg.notification do FCM não é
      // auto-exibida pelo sistema quando a app está aberta).
      // [09/10 · Mayra] Oferta de limpeza/lavagem com a app ABERTA: o cartão
      // global (`TrabalhoOfertaOverlayHost`) mostra-a em ecrã inteiro com som
      // em ciclo — não se põe também a notificação insistente (som a dobrar).
      // Manda-se só reler o store. Na web e com a app em segundo plano a
      // notificação continua a ser posta (abaixo / isolate de fundo).
      if (categoriaDaOfertaDeTrabalho(type?.toString()) != null &&
          (kIsWeb ||
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed)) {
        trabalhoOfertaReload?.call();
        return;
      }
      // [31/10/2026] Ajuste ao peso com a app aberta: a tabela não está no
      // realtime, por isso os ecrãs do pedido abertos voltam a ler já. O
      // sino (in_app_notifications) já traz a linha; aqui só o som curto.
      if (type == kTipoAjustePeso) {
        AjustesPesoService.avisarNovoAjuste(
            msg.data['orderId']?.toString() ?? '');
        _tocarCurto(msg.data);
        return;
      }
      // [08/11/2026 · m1-dinheiro-favores] "Aprova o preço do teu Favor" com a
      // app aberta: toca como uma oferta até o cliente responder no cartão do
      // pedido. Sem toque (aviso de fim), cala o toque e segue o som curto.
      if (type == kTipoFavorAprovacao) {
        final dados = Map<String, dynamic>.from(msg.data);
        if (favorAprovacaoPedeToque(dados)) {
          unawaited(tocarFavorAprovacao(dados,
              titulo: msg.notification?.title,
              corpo: msg.notification?.body));
          return;
        }
        final orderId = dados['orderId']?.toString() ?? '';
        if (orderId.isNotEmpty) {
          unawaited(IncomingJobAlert.dismiss(idAlertaFavorAprovacao(orderId)));
        }
      }
      if (_kPersistentCategoryTypes.contains(type)) {
        unawaited(_showPersistentCategoryNotification(msg));
        return;
      }
      _tocarCurto(msg.data);
    });

    // Notification tap while app was in background.
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage msg) {
      debugPrint('[NotificationService opened] ${msg.notification?.title}');
      if (msg.data['type'] == 'new_tvde_ride_offer') tvdeOfferReload?.call();
      // [09/10 · Mayra] iPhone: tocar no aviso de limpeza/lavagem (o iOS mostra
      // o alerta do APNs sozinho) abre o trabalho e relê a oferta.
      _abrirTrabalhoDoPush(msg);
    });

    // Notification tap while app was terminated.
    //
    // NAO AGUARDAR (2026-09-10, corrida 107): no iOS getInitialMessage() so'
    // devolve depois de o registo no APNs fechar -- no simulador nunca, e num
    // iPhone so' depois de a pessoa responder ao alerta de permissao. Como
    // init() e' aguardado no Future.wait do main() ANTES do runApp, a app
    // ficava sem desenhar um unico fotograma ("main-alive heartbeat" nunca
    // aparecia no log). A mensagem inicial trata-se quando chegar.
    unawaited(messaging.getInitialMessage().then((initial) {
      if (initial == null) return;
      debugPrint(
          '[NotificationService initial] ${initial.notification?.title}');
      if (initial.data['type'] == 'new_tvde_ride_offer') {
        tvdeOfferReload?.call();
      }
      _abrirTrabalhoDoPush(initial);
    }).catchError((Object e) =>
        debugPrint('[NotificationService] getInitialMessage failed: $e')));

    // Sessão 2026-05-21 — overlay system_alert_window: o isolate da overlay
    // envia `{action: accept|reject|expired, orderId: ...}` quando o estafeta
    // decide. O som contínuo + ofertas reais são tratados pela local
    // notification + realtime channel; aqui apenas logamos a decisão.
    fow.FlutterOverlayWindow.overlayListener.listen((dynamic d) {
      if (d is! Map) return;
      final action = d['action']?.toString();
      final orderId = d['orderId']?.toString() ?? '';
      if (action == null) return;
      debugPrint(
          '[NotificationService] overlay action=$action order=$orderId');
      // Cancelar notificação persistente após decisão do driver.
      if (action == 'accept' || action == 'reject' || action == 'expired') {
        cancelDriverOfferNotification(orderId).ignore();
        // Fix #2 (2026-05-24) — libertar dedup para permitir re-oferta
        // futura do mesmo orderId (cycle reset do dispatch-engine).
        resetOfferDedup();
        // Exec6.12 (2026-05-25) — liberta o gate central. Sem isto,
        // próximo pedido fica HANDLED forever e overlay não re-dispara.
        OfferPresentationGate.markActionCompleted(orderId);
      }
      // Sessão 2026-05-24 (exec2 FIX D) — overlay isolate NÃO tem Supabase;
      // o accept/reject só era cancelar a notif, NÃO chamava as RPCs ⇒
      // pedido ficava preso. Agora o main isolate (que tem Supabase) chama
      // a RPC quando recebe a acção do overlay.
      if (action == 'accept' && orderId.isNotEmpty) {
        _invokeAcceptOffer(orderId);
      } else if (action == 'reject' && orderId.isNotEmpty) {
        _invokeRejectOffer(orderId);
      }
    });

    // Bridge FCM→FGS→main: recebe payload new_order_offer que o
    // _BoraTaskHandler reencaminhou via sendDataToMain.
    FlutterForegroundTask.addTaskDataCallback(_onForegroundTaskData);

    // Exec4 (2026-05-24): rehydrate pending_offer (caso app morta arrancada
    // por fullScreenIntent — realtime perdeu o UPDATE que aconteceu antes).
    _startRehydrateLoop();

    _initialized = true;
    debugPrint('[NotificationService] initialized.');
  }

  void _onForegroundTaskData(Object data) {
    // Exec6.15 FASE 1 DIAGNÓSTICO.
    debugPrint('[FGS_BRIDGE] [_onForegroundTaskData] ENTRY (main isolate) data=$data');
    if (data is! Map) {
      debugPrint('[FGS_BRIDGE] [_onForegroundTaskData] SKIP — não é Map');
      return;
    }
    final type = data['type']?.toString();
    if (type != 'new_order_offer') {
      debugPrint('[FGS_BRIDGE] [_onForegroundTaskData] SKIP — type=$type');
      return;
    }
    final orderId = data['orderId']?.toString() ?? '';
    if (orderId.isEmpty) {
      debugPrint('[FGS_BRIDGE] [_onForegroundTaskData] SKIP — orderId vazio');
      return;
    }
    // Exec6 GATE (2026-05-25) — gate central decide UI por estado.
    debugPrint('[FGS_BRIDGE] [_onForegroundTaskData] → gate.present order=$orderId');
    OfferPresentationGate.present(
      orderId: orderId,
      vendorName: data['vendorName']?.toString() ?? 'Novo pedido',
      total: data['total']?.toString() ?? '0.00',
      distanceKm: data['distanceKm']?.toString() ?? '0',
      driverEarnings: data['driverEarnings']?.toString() ?? '0.00',
      dropoffAddress: data['dropoffAddress']?.toString() ?? '',
      offerExpiresAt: data['expiresAt']?.toString(),
      paymentMethod: data['paymentMethod']?.toString() ?? '',
    );
  }

  // ── Overlay (system_alert_window) helpers ─────────────────────────────────

  /// Sessão 2026-05-21 — pede permissão ao Android para desenhar por cima de
  /// outras apps. Idempotente: devolve true se já estiver garantida. Quando
  /// abre o picker do sistema, devolve o estado actual sem esperar pelo
  /// resultado (o utilizador pode cancelar — chama de novo da próxima vez).
  Future<bool> ensureOverlayPermission() async {
    if (kIsWeb) return false;
    try {
      final granted = await fow.FlutterOverlayWindow.isPermissionGranted();
      if (granted) return true;
      await fow.FlutterOverlayWindow.requestPermission();
      return await fow.FlutterOverlayWindow.isPermissionGranted();
    } catch (e) {
      debugPrint('[NotificationService] ensureOverlayPermission error: $e');
      return false;
    }
  }

  /// Fecha o overlay activo (estafeta abriu o app e está a tratar da oferta
  /// pelo card normal, ou backend revogou a oferta). Idempotente.
  Future<void> closeOverlayIfActive() async {
    try {
      final active = await fow.FlutterOverlayWindow.isActive();
      if (active) await fow.FlutterOverlayWindow.closeOverlay();
    } catch (_) {/* silent */}
  }

  /// Pre-inicializa o overlay em standby quando driver vai Online.
  /// Chamado em FOREGROUND para que showOverlay() funcione sem restrições.
  /// O overlay fica activo mas invisível (flag=clickThrough) até que
  /// showDriverOfferOverlay() actualize o flag para defaultFlag.
  /// Quando chega a próxima oferta, shareData() é suficiente — sem
  /// necessidade de outro showOverlay() (que pode falhar em background).
  Future<void> initDriverStandbyOverlay() async {
    if (kIsWeb) return;
    try {
      final granted = await fow.FlutterOverlayWindow.isPermissionGranted();
      if (!granted) {
        debugPrint('[NotificationService] initDriverStandbyOverlay: sem permissão');
        return;
      }
      final alreadyActive = await fow.FlutterOverlayWindow.isActive();
      if (alreadyActive) {
        // Já activo — garantir que está em standby (click-through).
        // Exec6.13 — updateFlag pode falhar em v0.4.5; capturar silenciosamente.
        try {
          await fow.FlutterOverlayWindow.updateFlag(fow.OverlayFlag.clickThrough);
        } catch (e) {
          debugPrint('[NotificationService] updateFlag(clickThrough) falhou no plugin v0.4.5: $e');
        }
        return;
      }
      await fow.FlutterOverlayWindow.showOverlay(
        enableDrag: false,
        overlayTitle: '',
        overlayContent: '',
        flag: fow.OverlayFlag.clickThrough,
        visibility: fow.NotificationVisibility.visibilityPublic,
        positionGravity: fow.PositionGravity.auto,
        height: 420,
        width: fow.WindowSize.matchParent,
      );
      debugPrint('[NotificationService] initDriverStandbyOverlay: standby ready');
    } catch (e) {
      debugPrint('[NotificationService] initDriverStandbyOverlay error: $e');
    }
  }

  // ── Rehydrate pending offer (Exec4, 2026-05-24) ─────────────────────────
  //
  // Caso típico: app morta → FCM chega → bg handler escreve `pending_offer`
  // em SharedPreferences + mostra notif fullScreenIntent → Android lança
  // MainActivity → Flutter boota. Quando o NotificationService.init() corre,
  // o navigatorKey ainda não tem state (MaterialApp ainda não montou).
  // Este loop espera pelo navigator e empurra o dialog assim que existe.
  // Janela 60s (oferta tem TTL 40s).
  void _startRehydrateLoop() {
    Timer.periodic(const Duration(milliseconds: 600), (t) async {
      try {
        // Exec6.17 (2026-05-25) — REMOVIDO cap de 60s. O rehydrate loop é o
        // único caminho fiável para consumir pending_offer escrito pelo FCM bg
        // handler ou FGS task isolate. Sempre vivo. Custo: 1 SP read a cada 600ms.
        // Exec6.18 (2026-05-25) — REMOVIDO guard `navigatorKey.currentState == null`:
        // em BG o navigator pode parecer null mas FlutterOverlayWindow.showOverlay
        // (caminho do _showOverlay) NÃO precisa de navigator — só do plugin
        // registado no main isolate. Guard estava a bloquear consume em BG.
        final prefs = await SharedPreferences.getInstance();
        // Exec6.18c — CRÍTICO: reload força refresh do cache. bg isolate
        // escreve pending_offer mas main isolate tem cache stale → sem
        // reload() este loop NUNCA via o write. Causa-raiz do "rehydrate
        // não consome" em todos os testes anteriores.
        await prefs.reload();
        final pending = prefs.getString('pending_offer');
        if (pending == null || pending.isEmpty) {
          // Sem oferta pendente — espera mais um pouco. Não cancelar:
          // o utilizador pode receber uma oferta dentro da janela.
          return;
        }
        final data = jsonDecode(pending) as Map<String, dynamic>;
        final ts = data['ts'];
        // [10/10] Com prazo do servidor, vale o prazo (a oferta dura 60 s e
        // quem acorda com o toque pode demorar mais de 45 s a abrir a app).
        final prazoOferta =
            DateTime.tryParse(data['offerExpiresAt']?.toString() ?? '');
        if (prazoOferta != null) {
          if (prazoOferta.isBefore(DateTime.now())) {
            debugPrint('[BORA-OFFER] rehydrate skip — oferta expirada (prazo=$prazoOferta)');
            await prefs.remove('pending_offer');
            return;
          }
        } else if (ts is int) {
          final age = DateTime.now().millisecondsSinceEpoch - ts;
          if (age > 45000) {
            debugPrint('[BORA-OFFER] rehydrate skip — oferta expirada (age=${age}ms)');
            await prefs.remove('pending_offer');
            return;
          }
        }
        final orderId = data['orderId']?.toString() ?? '';
        if (orderId.isEmpty) {
          await prefs.remove('pending_offer');
          return;
        }
        debugPrint('[BORA-OFFER] REHYDRATE pending_offer order=$orderId → gate.present');
        await prefs.remove('pending_offer');
        // Exec6 GATE (2026-05-25) — empurra para o gate. Não passa fromBgIsolate=true
        // porque rehydrate corre no main isolate (já depois de Flutter resumed).
        await OfferPresentationGate.present(
          orderId: orderId,
          vendorName: data['vendorName']?.toString() ?? 'Novo pedido',
          total: data['total']?.toString() ?? '0.00',
          distanceKm: data['distanceKm']?.toString() ?? '0',
          driverEarnings: data['driverEarnings']?.toString() ?? '0.00',
          dropoffAddress: data['dropoffAddress']?.toString() ?? '',
          offerExpiresAt: data['offerExpiresAt']?.toString(),
          paymentMethod: data['paymentMethod']?.toString() ?? '',
        );
      } catch (e) {
        debugPrint('[BORA-OFFER] rehydrate error: $e');
      }
    });
  }

  // ── Accept/Reject RPCs (Fix D, 2026-05-24) ──────────────────────────────
  //
  // Chamadas a partir do overlayListener (acção vinda do overlay isolate),
  // do _onForegroundTaskData (ponte FGS→main) e directamente pelo card
  // in-app do estafeta. Centraliza tratamento de offer_expired_or_taken
  // para nunca deixar o pedido preso em silêncio.

  Future<void> _invokeAcceptOffer(String orderId) async {
    try {
      final res = await Supabase.instance.client
          .rpc('driver_accept_offer', params: {'p_order_id': orderId});
      // RPC devolve jsonb {ok:bool, ...}
      if (res is Map && res['ok'] == false) {
        final err = res['error']?.toString() ?? 'unknown';
        debugPrint(
            '[NotificationService] accept_offer FAILED order=$orderId error=$err');
        if (err == 'offer_expired_or_taken') {
          _sound.stop();
          cancelDriverOfferNotification(orderId).ignore();
          await closeOverlayIfActive();
        }
        return;
      }
      debugPrint('[NotificationService] accept_offer OK order=$orderId');
      _sound.stop();
      await closeOverlayIfActive();
    } catch (e) {
      debugPrint('[NotificationService] _invokeAcceptOffer error: $e');
    }
  }

  Future<void> _invokeRejectOffer(String orderId) async {
    try {
      await Supabase.instance.client
          .rpc('driver_reject_offer', params: {'p_order_id': orderId});
      debugPrint('[NotificationService] reject_offer OK order=$orderId');
      _sound.stop();
      await closeOverlayIfActive();
    } catch (e) {
      debugPrint('[NotificationService] _invokeRejectOffer error: $e');
    }
  }

  /// Sessão 2026-05-24 (Fix #2) — dedup cross-path. Os 3 caminhos do híbrido
  /// (FCM data-only BG, realtime broadcast `driver-offer:{driverId}`, FGS REST
  /// polling fallback) podem disparar quase ao mesmo tempo para o MESMO
  /// orderId. Sem esta guarda, o overlay reabriria + som tocaria 2-3x.
  /// Janela 10s cobre a corrida; após isso, mesma orderId pode reentrar
  /// (cenário cycle-reset do dispatch-engine v56 que re-oferece o mesmo
  /// pedido ao mesmo estafeta).
  static String? _lastShownOfferId;
  static DateTime? _lastShownOfferAt;
  static const Duration _offerDedupWindow = Duration(seconds: 10);

  /// Reset manual da janela de dedup. Chamar quando o overlay reporta uma
  /// acção (accept/reject/expired) — assim um eventual re-oferta posterior
  /// não é silenciada por engano.
  void resetOfferDedup() {
    _lastShownOfferId = null;
    _lastShownOfferAt = null;
  }

  /// Mostra o overlay de oferta de pedido por cima de outras apps.
  /// Quando o overlay já está em standby (initDriverStandbyOverlay chamado
  /// ao ir Online), usa updateFlag + shareData — funciona em background
  /// porque comunicar com um service já activo não requer foreground.
  Future<void> showDriverOfferOverlay({
    required String orderId,
    String vendorName = 'Novo pedido',
    String distanceKm = '0',
    String driverEarnings = '0.00',
    // 15/12/2026 (estafeta-sem-total): o total do cliente já não vai para a
    // sobreposição; vai só o meio de pagamento (etiqueta "Dinheiro").
    String paymentMethod = '',
  }) async {
    if (kIsWeb) return;
    // Dedup cross-path (FCM ↔ realtime ↔ FGS polling) — janela 10s.
    final now = DateTime.now();
    if (_lastShownOfferId == orderId &&
        _lastShownOfferAt != null &&
        now.difference(_lastShownOfferAt!) < _offerDedupWindow) {
      debugPrint(
          '[NotificationService] showDriverOfferOverlay: dedup HIT order=$orderId');
      return;
    }
    _lastShownOfferId = orderId;
    _lastShownOfferAt = now;
    final payload = <String, dynamic>{
      'orderId': orderId, 'vendorName': vendorName,
      'distanceKm': distanceKm, 'driverEarnings': driverEarnings,
      'paymentMethod': paymentMethod,
    };
    try {
      final granted = await fow.FlutterOverlayWindow.isPermissionGranted();
      if (!granted) {
        debugPrint('[NotificationService] showDriverOfferOverlay: sem permissão SYSTEM_ALERT_WINDOW');
        return;
      }
      // Exec6.19 (2026-05-26) — ABANDONADO o caminho "standby + shareData".
      // shareData estava a chegar ao plugin nativo mas o widget overlay não
      // recebia (listener silencioso, sem [OVERLAY] _onData logs). Causa
      // provável: widget unmounted após ciclo anterior, isActive=true mas
      // sem listener vivo. Solução: close + showOverlay fresh sempre.
      final alreadyActive = await fow.FlutterOverlayWindow.isActive();
      debugPrint('[OVERLAY-MAIN] isActive=$alreadyActive');
      // CRITICAL exec6.19d (2026-05-26): NÃO fazer close+reopen quando isActive.
      // Close DESTRÓI o widget + listener mounted (initDriverStandbyOverlay).
      // Reabrir cria isolate fresco mas shareData chega ANTES do listener
      // resubscrever → evento perdido → overlay nunca renderiza.
      // Solução: se isActive, REUTILIZAR overlay existente (listener já vivo)
      // + shareData fire-and-forget direto.
      if (!alreadyActive) {
        debugPrint('[OVERLAY-MAIN] not active → showOverlay() to create');
        try {
          await fow.FlutterOverlayWindow.showOverlay(
            enableDrag: false,
            overlayTitle: 'Novo pedido!',
            overlayContent: vendorName,
            flag: fow.OverlayFlag.defaultFlag,
            visibility: fow.NotificationVisibility.visibilityPublic,
            positionGravity: fow.PositionGravity.auto,
            height: 420,
            width: fow.WindowSize.matchParent,
          );
          debugPrint('[OVERLAY-MAIN] showOverlay returned OK');
        } catch (e) {
          debugPrint('[OVERLAY-MAIN] showOverlay EXCEPTION: $e');
          rethrow;
        }
        // Wait widget mount + listener subscribe (overlayListener stream).
        await Future<void>.delayed(const Duration(milliseconds: 1200));
      } else {
        debugPrint('[OVERLAY-MAIN] already active → reusing existing widget+listener');
      }
      debugPrint('[OVERLAY-MAIN] about to call shareData (fire-and-forget)');
      fow.FlutterOverlayWindow.shareData(payload).then((res) {
        debugPrint('[OVERLAY-MAIN] shareData completed (async): $res');
      }).catchError((e) {
        debugPrint('[OVERLAY-MAIN] shareData EXCEPTION (async): $e');
      });
      debugPrint('[OVERLAY-MAIN] shareData fired (não await)');
    } catch (e) {
      debugPrint('[NotificationService] showDriverOfferOverlay error: $e');
    }
  }

  // ── Token persistence ─────────────────────────────────────────────────────

  /// Saves the FCM token to `drivers.fcm_token` for the given [driverId].
  /// Call this after a driver successfully logs in.
  Future<void> saveTokenForDriver(String driverId) async {
    if (!_consentGranted) return;
    // Bind ANTES do null check: onTokenRefresh precisa do _boundRole/_boundId
    // mesmo que o token ainda não esteja disponível agora.
    _boundRole = 'driver';
    _boundId = driverId;
    // PushTokenService tem retry próprio (1s/3s/9s) — chamar mesmo se
    // _fcmToken ainda é null; ele vai buscar o token por conta própria.
    PushTokenService.registerForRole('driver').ignore();

    final token = _fcmToken;
    if (token == null) {
      debugPrint('[NotificationService] saveTokenForDriver: FCM token null — PushTokenService will retry');
      return;
    }

    try {
      // IDENTIDADE DO ESTAFETA (16/08, 16/09): `driverId` é o auth uid =
      // drivers.user_id. Por `id` dava 0 linhas em quem tem id ≠ user_id
      // (Ney, Erika, Valdemir…) e a RLS drivers_update_own é por user_id.
      await Supabase.instance.client
          .from('drivers')
          .update({'fcm_token': token}).eq('user_id', driverId);
      debugPrint('[NotificationService] FCM token saved for driver $driverId');
    } catch (e) {
      debugPrint('[NotificationService] saveTokenForDriver error: $e');
    }
  }

  /// Saves the FCM token to `users.fcm_token` for the given [clientId].
  /// Call this after a client successfully logs in.
  Future<void> saveTokenForClient(String clientId) async {
    if (!_consentGranted) return;
    final token = _fcmToken;
    if (token == null) {
      debugPrint('[NotificationService] saveTokenForClient: no FCM token yet');
      return;
    }
    _boundRole = 'client';
    _boundId = clientId;

    // BUG 2 fix — multi-device PRIMEIRO (independente de users.upsert).
    PushTokenService.registerForRole('client').ignore();

    try {
      await Supabase.instance.client.from('users').upsert({
        'id': clientId,
        'fcm_token': token,
      });
      debugPrint('[NotificationService] FCM token saved for client $clientId');
    } catch (e) {
      debugPrint('[NotificationService] saveTokenForClient error: $e');
    }
  }

  /// Saves the FCM token for the given [restaurantId] partner.
  /// B2 (2026-06-11): parceiro SÓ-serviços (barbearia) — não tem restaurante,
  /// por isso não pode usar [saveTokenForPartner]. Regista apenas o token
  /// multi-device em partner_push_tokens (RPC usa auth.uid() server-side);
  /// é daí que a Edge notify-service-provider lê os destinos do push de
  /// marcação nova. Refresh de token coberto pelo listener interno do
  /// PushTokenService.
  ///
  /// [Serviços 2026-07-28] Passou a ligar `_boundRole='partner'`: sem isso o
  /// parceiro só-serviços ficava com role nulo e os deep links que dependem
  /// dele (chat) desistiam nos retries. `_boundId` fica null de propósito —
  /// não há linha em `restaurants` para limpar no logout.
  Future<void> savePushTokenForServicePartner() async {
    if (!_consentGranted) return;
    _boundRole = 'partner';
    await PushTokenService.registerForRole('partner');
  }

  /// Call this after a partner successfully logs in.
  ///
  /// Writes to both:
  ///   • partner_push_tokens via register_push_token RPC (auth.uid() server-side)
  ///   • restaurants.fcm_token (legacy — mantido durante transição)
  Future<void> saveTokenForPartner(String restaurantId) async {
    if (!_consentGranted) return;
    final token = _fcmToken;
    if (token == null) {
      debugPrint(
          '[NotificationService] saveTokenForPartner: no FCM token yet');
      return;
    }
    // Set binding BEFORE try blocks so onTokenRefresh re-registers correctly.
    _boundRole = 'partner';
    _boundId = restaurantId;

    // Multi-device UPSERT via RPC register_push_token (usa auth.uid() server-side).
    PushTokenService.registerForRole('partner').ignore();

    try {
      await Supabase.instance.client
          .from('restaurants')
          .update({'fcm_token': token}).eq('id', restaurantId);
      debugPrint(
          '[NotificationService] FCM token saved for partner $restaurantId');
    } catch (e) {
      debugPrint('[NotificationService] saveTokenForPartner error: $e');
    }
  }

  /// Clears the FCM token from DB for the currently bound user.
  /// Call this BEFORE logout so the device stops receiving push notifications
  /// targeted at the previous session. Safe no-op if nothing is bound.
  Future<void> clearTokenForCurrentUser() async {
    final role = _boundRole;
    final id = _boundId;
    if (role == null || id == null) {
      debugPrint('[NotificationService] clearTokenForCurrentUser: no bound user');
      return;
    }
    try {
      final client = Supabase.instance.client;
      switch (role) {
        case 'client':
          await client.from('users').update({'fcm_token': null}).eq('id', id);
          break;
        case 'driver':
          // user_id manda (id ≠ user_id em contas registadas pela app).
          await client.from('drivers').update({'fcm_token': null}).eq('user_id', id);
          break;
        case 'partner':
          await client
              .from('restaurants')
              .update({'fcm_token': null})
              .eq('id', id);
          break;
      }
      debugPrint('[NotificationService] FCM token cleared for $role $id');
    } catch (e) {
      debugPrint('[NotificationService] clearTokenForCurrentUser error: $e');
    } finally {
      _boundRole = null;
      _boundId = null;
    }
  }

  // ── Send helpers (HTTP → Supabase Edge Functions) ─────────────────────────

  /// Notifies the partner restaurant of a new incoming order via FCM push.
  /// [items] is a short human-readable summary, e.g. "2x Sushi, 1x Ramen".
  Future<void> notifyPartnerNewOrder({
    required String orderId,
    required String restaurantId,
    required String items,
    required double total,
  }) async {
    await _post('notify-partner', {
      'orderId': orderId,
      'restaurantId': restaurantId,
      'items': items,
      'total': total,
    });
  }

  // 15/12/2026 (estafeta-sem-total): o aviso aos estafetas já não leva o
  // total do cliente (hoje ninguém chama esta função; fica certa se voltar).
  Future<void> notifyDriversNewOrder({
    required String orderId,
    required String vendorName,
  }) async {
    await _post('notify-drivers', {
      'orderId': orderId,
      'title': 'Novo pedido disponível',
      'body': vendorName,
    });
  }

  /// Aviso livre ao cliente de um pedido (código de entrega, encomenda aceite).
  /// 31/10/2026: mandava `clientPhone`, que a notify-client nunca leu — dava
  /// sempre 400 e o cliente não recebia nada. Vai o id do cliente e do pedido.
  Future<void> notifyClient({
    required String clientId,
    required String orderId,
    required String title,
    required String body,
  }) async {
    await _post('notify-client', {
      'clientId': clientId,
      'orderId': orderId,
      'title': title,
      'body': body,
    });
  }

  /// Notifies the client that the driver added carrier bags to a market order.
  /// [bagCount] is the number of bags; [bagFee] is the total fee (count × €0.10).
  /// Fire-and-forget — call with `.ignore()`.
  Future<void> notifyClientBagCount({
    required String clientId,
    required String orderId,
    required int bagCount,
    required double bagFee,
  }) async {
    final unit = bagCount == 1 ? 'saco' : 'sacos';
    final feeFormatted = bagFee.toStringAsFixed(2);
    await _post('notify-client', {
      'clientId': clientId,
      'orderId': orderId,
      'title': 'Sacos adicionados',
      'body': '🛍️ $bagCount $unit × €0.10 = €$feeFormatted',
    });
  }

  /// Sends a status-specific push to the client for a given order.
  /// Messages mirror Uber Eats tone: specific, short, action-oriented.
  ///
  /// [status] must be one of: preparing, callingDriver, driverAccepted,
  /// pickedUp, onTheWay, delivered. Unknown statuses are no-ops.
  Future<void> notifyClientOrderStatus({
    required String clientId,
    required String orderId,
    required String status,
    String? vendorName,
    String? driverName,
    int? etaMinutes,
    String? serviceType, // BUG 3 — 'restaurant' | 'storeShopping' | etc
  }) async {
    // 31/10/2026 (chaves-varredura): estas fases são avisadas pelo SERVIDOR
    // (gatilho trg_push_cliente_fase_pedido em orders, com a chave do servidor).
    // Mandá-las também daqui dava push a dobrar — e com a chave pública dava 401.
    if (fasesAvisadasPeloServidor.contains(status)) return;
    final msg = _statusMessageForClient(
      status: status,
      vendorName: vendorName,
      driverName: driverName,
      serviceType: serviceType,
      etaMinutes: etaMinutes,
    );
    if (msg == null) return;
    await _post('notify-client', {
      'clientId': clientId,
      'orderId': orderId,
      'status': status,
      'title': msg.$1,
      'body': msg.$2,
    });
  }

  /// Returns (title, body) for the given order status, or null if the status
  /// does not warrant a client push.
  (String, String)? _statusMessageForClient({
    required String status,
    String? vendorName,
    String? driverName,
    int? etaMinutes,
    String? serviceType,
  }) {
    final vendor = (vendorName ?? '').trim();
    final driver = (driverName ?? '').trim();
    // BUG 3 — texto dinâmico por service_type
    final isStore = serviceType == 'storeShopping';
    final pickupNoun = isStore ? 'loja' : 'restaurante';
    final pickupArticle = isStore ? 'A' : 'O';
    switch (status) {
      case 'preparing':
        return (
          'Pedido aceite',
          vendor.isEmpty
              ? '👨‍🍳 $pickupArticle $pickupNoun está a preparar o seu pedido'
              : '👨‍🍳 $vendor está a preparar o seu pedido',
        );
      case 'callingDriver':
        return (
          'À procura de estafeta',
          '🛵 A procurar o melhor estafeta para o seu pedido…',
        );
      case 'driverAccepted':
        return (
          'Estafeta a caminho d${isStore ? "a loja" : "o restaurante"}',
          driver.isEmpty
              ? '✅ Um estafeta aceitou o seu pedido'
              : '✅ $driver aceitou o seu pedido',
        );
      case 'pickedUp':
        return (
          'Pedido recolhido',
          '📦 O seu pedido foi recolhido e está a caminho',
        );
      case 'onTheWay':
        return (
          'A caminho!',
          etaMinutes == null || etaMinutes <= 0
              ? '🛵 O seu pedido está a caminho'
              : '🛵 A caminho! Chega em ~$etaMinutes min',
        );
      case 'delivered':
        return (
          'Entregue 🎉',
          'Como foi a sua experiência? Avalie o pedido e ajude outros clientes.',
        );
      default:
        return null;
    }
  }

  // Injected at build time via --dart-define-from-file=.dart_defines.
  // Must match the values passed to Supabase.initialize(...) in main.dart.
  static const String _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Chama uma Edge Function de aviso em nome de QUEM ESTÁ LIGADO.
  ///
  /// 31/10/2026 (chaves-varredura): mandava a chave pública da app como
  /// `Authorization: Bearer` — desde a troca de chaves (16/10) as funções
  /// recusam-na (401: o cliente ficava sem "estafeta a caminho"). Agora vai o
  /// token da SESSÃO do utilizador; a chave pública fica só no `apikey`. Sem
  /// sessão não se chama nada (o servidor avisa o cliente sozinho nas fases do
  /// pedido — gatilho trg_push_cliente_fase_pedido).
  Future<void> _post(String functionName, Map<String, dynamic> payload) async {
    const supabaseUrl = _supabaseUrl;
    const anonKey = _anonKey;
    final sessao = Supabase.instance.client.auth.currentSession?.accessToken;
    if (sessao == null || sessao.isEmpty) {
      debugPrint('[NotificationService] _post($functionName) sem sessão — não enviado');
      return;
    }
    try {
      final r = await http.post(
        Uri.parse('$supabaseUrl/functions/v1/$functionName'),
        headers: {
          'Content-Type': 'application/json',
          'apikey': anonKey,
          'Authorization': 'Bearer $sessao',
        },
        body: jsonEncode(payload),
      );
      if (r.statusCode >= 400) {
        debugPrint('[NotificationService] _post($functionName) HTTP ${r.statusCode}');
      }
    } catch (e) {
      debugPrint('[NotificationService] _post($functionName) error: $e');
    }
  }

  // ── Foreground chat banner ────────────────────────────────────────────────

  /// [TVDE P0 2026-07-02] Heads-up local para oferta de corrida com o app em
  /// foreground (o payload `notification` do FCM só é mostrado pelo sistema
  /// em background). Mesmo canal urgente v3 dos pedidos (som bora_alert).
  Future<void> _showTvdeOfferNotification(RemoteMessage message) async {
    final data = message.data;
    final rideId = data['rideId']?.toString() ?? '';
    final title = data['title']?.toString() ?? '🚗 Nova corrida!';
    // [Oferta sobreposta 20/09] ganho em vez do total do cliente + botões.
    final body = tvdeOfferNotificationBody(Map<String, dynamic>.from(data));
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      final androidImpl = plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      // [10/10] canal das ofertas v4 (volume do alarme).
      await androidImpl?.createNotificationChannel(canalOfertasAlarme);
      // [Oferta fantasma 01/10] O `await` de cima dá tempo ao motorista de
      // aceitar (1 s depois do push, a 01/10). Se já respondeu, não se mostra.
      final prazo = DateTime.tryParse(data['offerExpiresAt']?.toString() ?? '');
      if (ofertaTvdeJaTratada(rideId, prazo: prazo)) {
        debugPrint('[NotificationService FG] oferta já tratada ride=$rideId');
        return;
      }
      final androidDetails = AndroidNotificationDetails(
        kCanalOfertasAlarme,
        kCanalOfertasAlarmeNome,
        channelDescription: 'Oferta de corrida — tap para abrir e aceitar.',
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        sound: const RawResourceAndroidNotificationSound('bora_alert'),
        audioAttributesUsage: AudioAttributesUsage.alarm,
        enableVibration: true,
        category: AndroidNotificationCategory.call,
        fullScreenIntent: true,
        // [Fix persistência 2026-07-19] ver nota igual no handler BG — sem
        // ongoing/autoCancel:false a notif desaparecia sozinha em vez de
        // ficar presa até o motorista tocar.
        ongoing: true,
        autoCancel: false,
        onlyAlertOnce: false,
        ticker: title,
        visibility: fln.NotificationVisibility.public,
        // [Fix 2026-08-21] Rede de seguranca: se a app nao estiver viva para
        // cancelar, o Android limpa a notif ao fim do TTL da oferta. Sem
        // isto, uma app morta deixava o som em loop preso no telemovel.
        timeoutAfter:
            tvdeOfferNotificationTimeoutMs(Map<String, dynamic>.from(data)),
        styleInformation: BigTextStyleInformation(body, contentTitle: title),
        actions: tvdeOfferNotificationActions(reserva: false),
      );
      await plugin.show(
        rideId.isNotEmpty ? rideId.hashCode : title.hashCode,
        title,
        body,
        NotificationDetails(android: androidDetails, iOS: kDetalhesIosPedido),
        payload: jsonEncode({'type': 'new_tvde_ride_offer', 'rideId': rideId}),
      );
      debugPrint('[NotificationService FG] TVDE offer notif posted ride=$rideId');
      // Respondeu durante o próprio `show`: o cancelar dele correu antes de
      // o aviso existir. Mata-se agora.
      if (ofertaTvdeJaTratada(rideId, prazo: prazo)) {
        await cancelTvdeRideNotification(rideId);
      }
    } catch (e) {
      debugPrint('[NotificationService FG] TVDE offer notif error: $e');
      _sound.playOnce();
    }
  }

  /// [Sons 05/12/2026] Som curto de um aviso com a app aberta, pela tabela.
  /// As duas chamadas (24 s) nunca tocam por aqui: quem as toca em ciclo é o
  /// cartão da oferta ou a notificação — aqui sairiam por cima, sem ninguém
  /// para as parar. O TVDE (fechado) fica com o bip de sempre.
  void _tocarCurto(Map<String, dynamic> dados) {
    final som = somDoPush(dados);
    _sound.playOnce(
        som: som == null ? null : (som.alarme ? SomBora.aviso : som));
  }

  void _showChatBanner(RemoteMessage message) {
    final overlayState = navigatorKey.currentState?.overlay;
    if (overlayState == null) return;

    // O push de chat é DATA-ONLY (notify-chat-message v10+) — o conteúdo vem
    // em data, não em notification (que chega null em foreground).
    final senderName = (message.data['sender_name'] as String?) ?? '';
    final title = senderName.isNotEmpty
        ? '💬 $senderName'
        : message.notification?.title ?? '💬 Nova mensagem';
    final body = (message.data['body'] as String?) ??
        message.notification?.body ??
        '';
    final orderId = message.data['order_id'] as String?;
    final conversationType = message.data['conversation_type'] as String?;

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => _ChatBannerWidget(
        title: title,
        body: body,
        onTap: () {
          entry.remove();
          if (orderId != null) _openChat(orderId, conversationType);
        },
        onDismiss: () => entry.remove(),
      ),
    );
    overlayState.insert(entry);
    // [Sons 05/12] O chat tem som próprio (antes era o clique do sistema).
    _sound.playOnce(som: SomBora.mensagem);
  }

  /// Abre a conversa a partir do TAP numa notificação de chat (app em
  /// background ou morta). Retries: ao voltar de background o navigator e o
  /// _boundRole podem demorar a estar prontos; em cold start ainda mais.
  /// [Serviços 2026-07-28] Abre a AGENDA do parceiro depois do tap num push de
  /// marcação (`appointment_new` / `_cancelled` / `_rescheduled`). Espera pelo
  /// navigator (cold start pode demorar) com os mesmos retries do chat.
  /// Idempotente: nunca empilha duas agendas seguidas.
  Future<void> openPartnerAgendaFromNotification() async {
    if (_openingPartnerAgenda) return;
    _openingPartnerAgenda = true;
    try {
      for (var attempt = 0; attempt < 6; attempt++) {
        final ctx = navigatorKey.currentContext;
        if (ctx != null && ctx.mounted) {
          Navigator.of(ctx).push(MaterialPageRoute<void>(
            builder: (_) => const PartnerAgendaScreen(),
          ));
          return;
        }
        await Future.delayed(const Duration(milliseconds: 900));
      }
      debugPrint('[NotificationService] openPartnerAgenda DESISTIU — '
          'navigator nunca ficou pronto');
    } finally {
      _openingPartnerAgenda = false;
    }
  }

  bool _openingPartnerAgenda = false;

  /// [02/12/2026] Toque num aviso de reserva de mesa: abre as reservas da
  /// loja (separador Pendentes). Sem id da loja, não abre nada.
  Future<void> openPartnerReservationsFromNotification(String restaurantId) async {
    if (restaurantId.isEmpty || _openingPartnerReservas) return;
    _openingPartnerReservas = true;
    try {
      for (var attempt = 0; attempt < 6; attempt++) {
        final ctx = navigatorKey.currentContext;
        if (ctx != null && ctx.mounted) {
          Navigator.of(ctx).push(MaterialPageRoute<void>(
            builder: (_) => PartnerReservationsScreen(
              restaurantId: restaurantId,
              restaurantName: '',
            ),
          ));
          return;
        }
        await Future.delayed(const Duration(milliseconds: 900));
      }
    } finally {
      _openingPartnerReservas = false;
    }
  }

  bool _openingPartnerReservas = false;

  /// [17/10/2026 · cancelamento tardio] Toque numa mensagem do painel
  /// (`admin_message`): abre o ecrã de notificações quando já houver sessão e
  /// navegador (arranque a frio: espera como o chat; desiste ao fim de ~5 s).
  Future<void> openInboxFromNotification() async {
    for (var attempt = 0; attempt < 6; attempt++) {
      final nav = navigatorKey.currentState;
      if (_boundRole != null && nav != null) {
        nav.push(MaterialPageRoute<void>(
            builder: (_) => const NotificationsScreen()));
        return;
      }
      await Future.delayed(const Duration(milliseconds: 900));
    }
    debugPrint('[NotificationService] openInboxFromNotification DESISTIU — '
        'role/navigator nunca ficaram prontos');
  }

  /// [31/10/2026] Toque num push de pedido do cliente (hoje:
  /// `order_weight_adjusted`): abre o pedido (`OrderDetailsScreen`, o mesmo
  /// ecrã que o sino abre para as notificações de pedido). Arranque a frio:
  /// espera pelo papel e pelo navegador como o chat (~5 s) e desiste calado.
  Future<void> openClientOrderFromNotification(String orderId) async {
    if (orderId.isEmpty) return;
    for (var attempt = 0; attempt < 6; attempt++) {
      if (_boundRole != null && navigatorKey.currentState != null) {
        try {
          final data = await Supabase.instance.client
              .from('orders')
              .select()
              .eq('id', orderId)
              .maybeSingle();
          final nav = navigatorKey.currentState;
          if (data == null || nav == null) return;
          final order = OrderModel.fromSupabase(data);
          nav.push(MaterialPageRoute<void>(
              builder: (_) => OrderDetailsScreen(order: order)));
        } catch (e) {
          debugPrint(
              '[NotificationService] openClientOrderFromNotification error: $e');
        }
        return;
      }
      await Future.delayed(const Duration(milliseconds: 900));
    }
    debugPrint('[NotificationService] openClientOrderFromNotification '
        'DESISTIU — role/navigator nunca ficaram prontos (order=$orderId)');
  }

  Future<void> openChatFromNotification(
      String orderId, String? conversationType) async {
    for (var attempt = 0; attempt < 6; attempt++) {
      if (_boundRole != null && navigatorKey.currentContext != null) {
        debugPrint('[NotificationService] openChatFromNotification → '
            'order=$orderId conv=$conversationType (attempt $attempt)');
        _openChat(orderId, conversationType);
        return;
      }
      await Future.delayed(const Duration(milliseconds: 900));
    }
    debugPrint('[NotificationService] openChatFromNotification DESISTIU — '
        'role/navigator nunca ficaram prontos (order=$orderId)');
  }

  /// Devolve o interlocutor do [senderType] dentro do par [conversationType]
  /// — abre o chat certo a partir do payload do push (threads separadas).
  ChatTarget? _targetFor(ChatSenderType senderType, String? conversationType) {
    return switch (conversationType) {
      'client_driver' => senderType == ChatSenderType.client
          ? ChatTarget.driver
          : ChatTarget.client,
      'client_partner' => senderType == ChatSenderType.client
          ? ChatTarget.partner
          : ChatTarget.client,
      'driver_partner' => senderType == ChatSenderType.driver
          ? ChatTarget.partner
          : ChatTarget.driver,
      _ => null,
    };
  }

  void _openChat(String orderId, [String? conversationType]) async {
    final senderType = switch (_boundRole) {
      'client' => ChatSenderType.client,
      'driver' => ChatSenderType.driver,
      'partner' => ChatSenderType.partner,
      _ => null,
    };
    if (senderType == null) return;

    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;

    try {
      final data = await Supabase.instance.client
          .from('orders')
          .select()
          .eq('id', orderId)
          .maybeSingle();
      if (data == null || !ctx.mounted) return;
      final order = OrderModel.fromSupabase(data);
      // Par explícito do payload; fallback: o push de chat vem sempre do
      // interlocutor direto (cliente↔estafeta) — nunca adivinhar por status.
      final target = _targetFor(senderType, conversationType) ??
          (senderType == ChatSenderType.client
              ? ChatTarget.driver
              : ChatTarget.client);
      Navigator.of(ctx).push(MaterialPageRoute<void>(
        builder: (_) => ChatScreen(
          order: order,
          senderType: senderType,
          chatTarget: target,
          conversationType:
              resolveConversationType(senderType, order.status, target),
        ),
      ));
    } catch (e) {
      debugPrint('[NotificationService] _openChat error: $e');
    }
  }

  // ── Dispose ───────────────────────────────────────────────────────────────

  void dispose() {
    _sound.dispose();
  }
}

// ── Chat banner widget ────────────────────────────────────────────────────────

class _ChatBannerWidget extends StatefulWidget {
  const _ChatBannerWidget({
    required this.title,
    required this.body,
    required this.onTap,
    required this.onDismiss,
  });

  final String title;
  final String body;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  @override
  State<_ChatBannerWidget> createState() => _ChatBannerWidgetState();
}

class _ChatBannerWidgetState extends State<_ChatBannerWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<Offset> _slide;
  late final Animation<double> _fade;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, -1),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
    _fade = CurvedAnimation(parent: _ctrl, curve: Curves.easeIn);
    _ctrl.forward();
    Future.delayed(const Duration(seconds: 4), _dismiss);
  }

  void _dismiss() async {
    if (_dismissed || !mounted) return;
    _dismissed = true;
    await _ctrl.reverse();
    widget.onDismiss();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    return Positioned(
      top: topPadding + 8,
      left: 16,
      right: 16,
      child: SlideTransition(
        position: _slide,
        child: FadeTransition(
          opacity: _fade,
          child: GestureDetector(
            onTap: widget.onTap,
            onVerticalDragEnd: (d) {
              if (d.velocity.pixelsPerSecond.dy < 0) _dismiss();
            },
            child: Material(
              elevation: 8,
              borderRadius: BorderRadius.circular(16),
              color: const Color(0xFF1C1C1E).withValues(alpha: 0.93),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    const Icon(Icons.chat_bubble_rounded,
                        color: AppColors.primaryMid, size: 26),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          if (widget.body.isNotEmpty)
                            Text(
                              widget.body,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
