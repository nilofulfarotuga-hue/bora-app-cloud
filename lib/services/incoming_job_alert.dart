// MEGA-FIX 2026-07-18 Parte 6 — serviço reutilizável de alerta de "trabalho a chegar".
//
// Extrai o padrão persistente que o estafeta já usa (canal urgente `bora_orders_urgent_v3`,
// fullScreenIntent + som `bora_alert` em loop/FLAG_INSISTENT + BigText) num único ponto, para
// qualquer papel poder disparar o MESMO alerta insistente sem duplicar a mecânica.
//
// PORQUÊ um serviço novo e ADITIVO (em vez de refatorar o notification_service):
//   - O sistema de oferta do estafeta (offer_presentation_gate + os 6 blocos fullScreenIntent do
//     bg handler) é delicado, testado em device e a FUNCIONAR. Refatorá-lo às cegas (sem device
//     para validar som/heads-up/full-screen) arriscava regredir uma feature-core. Ver CLAUDE.md
//     "NEVER break existing working features".
//   - Este serviço reutiliza EXACTAMENTE o mesmo canal e flags provados, só parametrizado. Papéis
//     que hoje não têm alerta nenhum (ex.: profissional de limpeza — Parte 7) passam a ter, e
//     papéis que já apresentam oferta em foreground (estafeta, TVDE, parceiro) podem migrar para
//     aqui numa sessão de QA com device, sem pressa e sem risco.
//
// PROIBIDO (removido de vez): CallKit / CallStyle / FlutterOverlayWindow. Só notificação local
// fullScreenIntent — acorda o ecrã e, ao tocar, abre a app (o roteamento por `type` do payload é
// tratado pelo router de tap já existente no NotificationService).
//
// Ver .claude/.ai/knowledge/wiki/licoes/licao-notify-canal-errado.md

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Canal das OFERTAS de trabalho (10/10/2026): toca pelo volume do ALARME.
///
/// O canal antigo `bora_orders_urgent_v3` toca pelo volume da campainha — com o
/// telemóvel em Vibrar ou em modo noite só vibra (Favor d383a09e de 09/10 e
/// reserva TVDE 6f89ef6a de 10/10, Samsung A36 do Danilo). O áudio de um canal
/// não muda depois de criado, por isso é um id novo. O MainActivity cria-o com
/// os mesmos atributos (quem cria primeiro manda; os dois têm de ser iguais).
const String kCanalOfertasAlarme = 'bora_offers_alarm_v4';
const String kCanalOfertasAlarmeNome = 'Bora — Ofertas de trabalho (alarme)';

/// Definição única do canal das ofertas — usar SEMPRE esta (Dart e isolate de
/// fundo), nunca uma cópia.
const AndroidNotificationChannel canalOfertasAlarme = AndroidNotificationChannel(
  kCanalOfertasAlarme,
  kCanalOfertasAlarmeNome,
  description: 'Toca como um alarme até aceitares, recusares ou a oferta acabar.',
  importance: Importance.max,
  playSound: true,
  sound: RawResourceAndroidNotificationSound('bora_alert'),
  audioAttributesUsage: AudioAttributesUsage.alarm,
  enableVibration: true,
  showBadge: true,
);

/// Cria o canal das ofertas (idempotente). Serve qualquer isolate.
Future<void> garantirCanalOfertasAlarme(
    FlutterLocalNotificationsPlugin plugin) async {
  final androidImpl = plugin.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
  await androidImpl?.createNotificationChannel(canalOfertasAlarme);
}

// ── SONS DO BORA (05/12/2026 · missão sons-bora) ────────────────────────────
//
// Até aqui todos os avisos tocavam o mesmo bip (`bora_alert`) ou o som do
// sistema. Agora cada tipo de aviso tem o seu som. O som de um canal Android
// não muda depois de criado, por isso cada som tem um canal NOVO
// (`bora_<som>_v1`). Esta é a ÚNICA definição em Dart; o MainActivity.kt cria
// os mesmos 8 canais com os mesmos atributos (quem cria primeiro manda), e o
// servidor conhece os mesmos nomes em `supabase/functions/_shared/sons.ts`.
//
// O TVDE está fechado: continua no canal `bora_offers_alarm_v4` e no v3, com o
// `bora_alert`. Por isso esses dois canais antigos NÃO se apagam.

/// Os 8 sons do Bora. Ficheiros em `assets/toque/` (mp3: app aberta e web),
/// `android/app/src/main/res/raw/` (ogg) e `ios/Runner/` (caf).
enum SomBora {
  /// Ofertas a estafetas e prestadores (24 s, em ciclo, voz "Bora!").
  chamada('chamada', 'Bora — Chamadas de trabalho',
      'Entregas, Favores e serviços a chegar. Toca como um alarme até responderes.',
      alarme: true),

  /// Pedido, reserva, marcação ou receita nova na loja (24 s, só música).
  chamadaParceiro('chamada_parceiro', 'Bora — Pedidos novos da loja',
      'Pedidos, reservas e marcações novas. Toca como um alarme até abrires.',
      alarme: true),

  /// Pedido ou oferta retirado ou cancelado.
  cancelado('cancelado', 'Bora — Cancelamentos',
      'Pedidos, ofertas e marcações cancelados ou retirados.'),

  /// Chat e mensagens do admin.
  mensagem('mensagem', 'Bora — Mensagens', 'Mensagens do chat e da equipa Bora.'),

  /// Estafeta: pedido pronto na loja. Parceiro: estafeta a chegar/chegou.
  pronto('pronto', 'Bora — Pedido pronto',
      'Pedido pronto na loja e estafeta a chegar.'),

  /// Gorjeta recebida, recibo semanal pago, extrato do parceiro.
  gorjeta('gorjeta', 'Bora — Gorjetas e pagamentos',
      'Gorjetas recebidas e pagamentos da semana.'),

  /// Todos os outros avisos.
  aviso('aviso', 'Bora — Avisos', 'Estado dos pedidos, lembretes e novidades.'),

  /// Cliente: pedido entregue (voz "Já está!").
  jaEsta('ja_esta', 'Bora — Pedido entregue', 'O teu pedido chegou.');

  const SomBora(this.chave, this.canalNome, this.canalDescricao,
      {this.alarme = false});

  /// Nome curto, igual ao do servidor (`_shared/sons.ts`).
  final String chave;
  final String canalNome;
  final String canalDescricao;

  /// Toca pelo volume do ALARME e em ciclo (as duas chamadas).
  final bool alarme;

  /// Nome do recurso Android (`res/raw`) — sem extensão.
  String get recurso => 'bora_$chave';

  /// Canal Android deste som.
  String get canalId => 'bora_${chave}_v1';

  /// Ficheiro no bundle do iPhone.
  String get caf => 'bora_$chave.caf';

  /// Caminho para o `AssetSource` (app aberta e web).
  String get mp3 => 'toque/bora_$chave.mp3';

  RawResourceAndroidNotificationSound get somAndroid =>
      RawResourceAndroidNotificationSound(recurso);

  AudioAttributesUsage get usoAndroid =>
      alarme ? AudioAttributesUsage.alarm : AudioAttributesUsage.notification;

  /// O canal Android deste som (definição única).
  AndroidNotificationChannel get canal => AndroidNotificationChannel(
        canalId,
        canalNome,
        description: canalDescricao,
        importance: alarme ? Importance.max : Importance.high,
        playSound: true,
        sound: somAndroid,
        audioAttributesUsage: usoAndroid,
        enableVibration: true,
        showBadge: true,
      );

  /// Notificação local do iPhone com este som.
  DarwinNotificationDetails get detalhesIos => DarwinNotificationDetails(
        sound: caf,
        presentAlert: true,
        presentSound: true,
      );

  /// 'chamada', 'bora_chamada' ou 'bora_chamada_v1' → [SomBora.chamada].
  static SomBora? daChave(Object? valor) {
    var v = (valor ?? '').toString().trim().toLowerCase();
    if (v.isEmpty) return null;
    if (v.startsWith('bora_')) v = v.substring(5);
    if (v.endsWith('_v1')) v = v.substring(0, v.length - 3);
    for (final s in SomBora.values) {
      if (s.chave == v) return s;
    }
    return null;
  }
}

/// Cria os 8 canais dos sons (idempotente). Serve qualquer isolate.
Future<void> garantirCanaisDosSons(
    FlutterLocalNotificationsPlugin plugin) async {
  final androidImpl = plugin.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
  if (androidImpl == null) return;
  for (final s in SomBora.values) {
    await androidImpl.createNotificationChannel(s.canal);
  }
}

/// Cria só o canal de [som] (idempotente).
Future<void> garantirCanalDoSom(
    FlutterLocalNotificationsPlugin plugin, SomBora som) async {
  final androidImpl = plugin.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
  await androidImpl?.createNotificationChannel(som.canal);
}

/// Tipos de aviso que pertencem ao TVDE (fechado: o som não muda).
bool tipoEDoTvde(String tipo) =>
    tipo.startsWith('tvde') || tipo == 'new_tvde_ride_offer';

const Set<String> _tiposChamada = <String>{
  'new_order_offer',
  'cleaning_offer',
  'carwash_offer',
  'casa_offer',
  'order_preassigned',
  'order_reassigned',
  'teste_toque_oferta',
  // "Aprova o preço do teu Favor" já tocava em ciclo como uma oferta.
  'errand_budget_request',
};

const Set<String> _tiposChamadaParceiro = <String>{
  'new_order',
  'scheduled_prep_reminder',
  'reservation_new_pending',
  'reservation_pending_alert',
  'appointment_new',
  'prescricao_nova',
  'prescricao_lembrete',
  'impressao_nova',
  'personalizado_novo',
};

const Set<String> _tiposCancelado = <String>{
  'order_unassigned',
  'appointment_cancelled',
  'reservation_cancelled',
  'reservation_late_cancel',
  'cancellation',
  'order_cancelled',
};

const Set<String> _tiposGorjeta = <String>{
  'tip_received',
  'settlement_receipt',
  'partner_statement',
};

final RegExp _cheiraACancelado = RegExp(
    r'cancel|unassign|retirad|recusad|rejeit|reject|expired|expirad|no_show',
    caseSensitive: false);

/// A TABELA do pedido do Danilo (05/12/2026): tipo de aviso → som.
///
/// [tipo] é o `type` do push; [kind] e [status] vêm do `data` quando existem
/// (ex.: `order_status` + `delivered`). Devolve `null` para o TVDE (fechado:
/// fica como está) — quem chama mantém o comportamento antigo.
SomBora? somDoAviso(String? tipo, {Object? kind, Object? status}) {
  final t = (tipo ?? '').trim();
  if (tipoEDoTvde(t)) return null;
  final k = (kind ?? '').toString();
  final st = (status ?? '').toString();

  if (t == 'chat' || t == 'chat_message') return SomBora.mensagem;
  if (t == 'admin_message') {
    if (k.startsWith('tvde')) return null;
    if (k == 'tip_received') return SomBora.gorjeta;
    if (k == 'order_ready') return SomBora.pronto;
    return SomBora.mensagem;
  }
  if (_tiposChamada.contains(t)) return SomBora.chamada;
  if (_tiposChamadaParceiro.contains(t)) return SomBora.chamadaParceiro;
  if (_tiposCancelado.contains(t)) return SomBora.cancelado;
  if (_tiposGorjeta.contains(t) || _tiposGorjeta.contains(k)) {
    return SomBora.gorjeta;
  }
  if (t == 'order_ready' ||
      k == 'order_ready' ||
      t == 'driver_arriving' ||
      t == 'driver_arrived' ||
      k == 'driver_arriving' ||
      k == 'driver_arrived' ||
      t == 'farmacia_chegada') {
    return SomBora.pronto;
  }
  if (t == 'order_status' || t.isEmpty) {
    if (st == 'delivered') return SomBora.jaEsta;
    if (_cheiraACancelado.hasMatch(st) || _cheiraACancelado.hasMatch(k)) {
      return SomBora.cancelado;
    }
    return SomBora.aviso;
  }
  // Estado de limpeza, lavagem, casa, marcação, reserva: cancelamento ou aviso.
  if (_cheiraACancelado.hasMatch(k) ||
      _cheiraACancelado.hasMatch(st) ||
      _cheiraACancelado.hasMatch(t)) {
    return SomBora.cancelado;
  }
  return SomBora.aviso;
}

/// O som de um push: o que o servidor mandar em `data.som` (a tabela dele,
/// `_shared/sons.ts`, manda) e, sem isso, a tabela da app pelo `type`.
/// `null` = TVDE (fechado), fica como estava.
SomBora? somDoPush(Map<String, dynamic> dados, {String? tipo}) {
  final t = (tipo ?? dados['type'] ?? '').toString();
  if (tipoEDoTvde(t)) return null;
  if (t == 'admin_message' && (dados['kind'] ?? '').toString().startsWith('tvde')) {
    return null;
  }
  return SomBora.daChave(dados['som']) ??
      somDoAviso(t, kind: dados['kind'], status: dados['status']);
}

/// Milissegundos até ao fim da oferta (para o `timeoutAfter`). Sem prazo
/// conhecido usa [semPrazo]; nunca menos de 5 s.
int msAteFimDaOferta(String? prazoIso, {int semPrazo = 60000}) {
  final prazo = DateTime.tryParse((prazoIso ?? '').trim());
  if (prazo == null) return semPrazo;
  final ms = prazo.difference(DateTime.now()).inMilliseconds;
  return ms < 5000 ? 5000 : ms;
}

/// [08/11/2026 · m1-dinheiro-favores] Id do toque "Aprova o preço do teu
/// Favor" (push `errand_budget_request` com ring='true'). O mesmo id no show
/// (NotificationService) e no dismiss (cartão do pedido, ao responder).
String idAlertaFavorAprovacao(String orderId) => 'favor-aprovacao-$orderId';

/// Mantido para quem já o importa (TVDE): o canal das ofertas v4.
const String kIncomingJobChannelId = kCanalOfertasAlarme;
const String kIncomingJobChannelName = kCanalOfertasAlarmeNome;

/// Alerta insistente e reutilizável para "trabalho a chegar" (pedido de parceiro,
/// oferta de limpeza, corrida TVDE, favor…). Um único ponto para a mecânica provada.
class IncomingJobAlert {
  IncomingJobAlert._();

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static final Set<SomBora> _canaisProntos = <SomBora>{};

  static Future<void> _ensureChannel(SomBora som) async {
    if (_canaisProntos.contains(som)) return;
    await garantirCanalDoSom(_plugin, som);
    _canaisProntos.add(som);
  }

  /// Mostra o alerta persistente. `id` deve ser estável por trabalho (ex.: bookingId)
  /// para dedup/cancelamento. `type` entra no payload para o router de tap saber para
  /// onde abrir (ex.: 'cleaning_offer', 'new_order', 'new_tvde_ride_offer').
  ///
  /// `extraPayload` acrescenta chaves ao payload (ex.: {'bookingId': id}).
  static Future<void> show({
    required String id,
    required String type,
    required String title,
    required String body,
    Map<String, dynamic> extraPayload = const {},
    // 10/10/2026 — o toque dura até ao fim da oferta (antes eram 45 s fixos).
    int timeoutMs = 45000,
    // 05/12/2026 — sons do Bora: por omissão o som vem do [type] (tabela
    // [somDoAviso]); quem chama pode impor um dos dois toques de chamada.
    SomBora? som,
  }) async {
    if (id.isEmpty) return;
    try {
      // Um alerta insistente toca sempre uma das duas chamadas (em ciclo).
      final pedido = som ?? somDoAviso(type);
      final toque = (pedido != null && pedido.alarme) ? pedido : SomBora.chamada;
      await _ensureChannel(toque);
      final androidDetails = AndroidNotificationDetails(
        toque.canalId,
        toque.canalNome,
        channelDescription: 'Trabalho a chegar — toca para abrir e responder.',
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        sound: toque.somAndroid,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        enableVibration: true,
        category: AndroidNotificationCategory.call,
        fullScreenIntent: true,
        autoCancel: true,
        onlyAlertOnce: false,
        ticker: title,
        visibility: NotificationVisibility.public,
        // Como o estafeta: som em loop (FLAG_INSISTENT) para não perder o trabalho.
        additionalFlags: Int32List.fromList(<int>[4]),
        timeoutAfter: timeoutMs < 5000 ? 5000 : timeoutMs,
        styleInformation: BigTextStyleInformation(body, contentTitle: title),
      );
      await _plugin.show(
        id.hashCode,
        title,
        body,
        NotificationDetails(android: androidDetails, iOS: toque.detalhesIos),
        payload: jsonEncode({'type': type, 'id': id, ...extraPayload}),
      );
    } catch (_) {
      // Nunca deixar um alerta falhado quebrar o fluxo que o disparou.
    }
  }

  /// Cancela o alerta (aceite/expirado/tratado) — mesmo `id` usado no [show].
  static Future<void> dismiss(String id) async {
    if (id.isEmpty) return;
    try {
      await _plugin.cancel(id.hashCode);
    } catch (_) {}
  }
}
