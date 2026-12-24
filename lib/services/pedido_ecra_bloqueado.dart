// nota-90 · B11 (05/12/2026) — Pedido no ecrã bloqueado (Android).
//
// O cliente com um pedido em curso vê-o no ecrã bloqueado: um aviso VIVO, fixo
// enquanto o pedido anda, com barra de progresso pelos passos do pedido, a hora
// prevista de chegada e um toque que abre o seguimento.
//
//  * Atualiza-se em silêncio (canal próprio de importância baixa, sem som nem
//    vibração, `onlyAlertOnce`).
//  * Um aviso por pedido, com um número estável tirado do id do pedido: a app
//    pode morrer e voltar que atualiza o mesmo aviso em vez de criar outro.
//  * Nunca fica órfão: sai na entrega, no cancelamento, ao terminar a sessão e
//    ao desligar o interruptor; ao reabrir a app varre o que tiver sobrado; com
//    a app morta, o aviso de estado do servidor (push) tira-o ou atualiza-o; e
//    em último caso o próprio Android tira-o ao fim do prazo (`timeoutAfter`).
//  * Permissão de notificações: não se pede aqui. Sem ela o Android simplesmente
//    não mostra nada.
//  * iPhone e web: nada (ver docs/propostas/nota-90-2026-12-05/b11/).
//
// `lib/stores/order_store.dart` é zona protegida: este serviço liga-se a ele
// por fora (addListener), criado no `main.dart` depois do armazém de pedidos.
// Interruptor: `feature_pedido_ecra_bloqueado` (nasce desligado na app).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_colors.dart';
import '../l10n/bora_lang.dart';
import '../l10n/tr.dart';
import '../models/order_model.dart';
import '../screens/order_tracking_screen.dart';
import '../utils/hora_lisboa.dart';
import '../widgets/barra_pedido_ativo.dart'
    show BarraPedidoAtivoEstado, tituloDoEstadoSemPedido;
import 'agendar_pedido.dart';
import 'cliente_viagem_eta.dart';
import 'interruptores_app.dart';
import 'notification_service.dart';
import 'order_eta_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Lógica pura (testada sem aparelho)
// ─────────────────────────────────────────────────────────────────────────────

/// Canal Android só para este aviso: importância baixa (aparece no ecrã
/// bloqueado e na gaveta, sem som, sem vibração e sem saltar para cima).
const String kCanalPedidoEcraBloqueado = 'bora_pedido_em_curso';

/// `type` que vai na carga do aviso: é por ele que o toque abre o seguimento.
const String kTipoPedidoEcraBloqueado = 'pedido_ecra_bloqueado';

/// Um pedido parado há mais do que isto já não é "em curso": o aviso sai, para
/// não ficar preso no telemóvel por um pedido que ninguém fechou.
const Duration kPedidoVivoIdadeMaxima = Duration(hours: 12);

/// Número do aviso deste pedido: sempre o mesmo para o mesmo pedido, em
/// qualquer arranque da app (FNV-1a de 32 bits sobre o id, positivo). Não se
/// usa `String.hashCode`, que o Dart não promete igual entre arranques, nem o
/// mesmo número dos avisos de oferta do estafeta (`orderId.hashCode`).
int idDoAvisoDoPedido(String orderId) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode('bora_pedido_vivo:$orderId')) {
    h ^= b;
    // h × 16777619 sem passar dos 53 bits (16777619 = 2^24 + 0x193).
    h = (h * 0x193 + ((h & 0xff) << 24)) & 0xffffffff;
  }
  return h & 0x7fffffff;
}

/// O que o aviso diz: título do estado, uma linha de texto e a barra.
@immutable
class AvisoPedidoVivo {
  const AvisoPedidoVivo({
    required this.titulo,
    required this.texto,
    required this.passo,
    required this.passos,
  });

  /// O estado em palavras de pessoa (as mesmas da barra do pedido ativo).
  final String titulo;

  /// A hora prevista, ou o convite a abrir o pedido quando não há hora.
  final String texto;

  /// Em que passo vai ([passo] de [passos]); o último passo é a entrega, e aí o
  /// aviso já saiu, por isso a barra nunca aparece cheia.
  final int passo;
  final int passos;

  @override
  bool operator ==(Object other) =>
      other is AvisoPedidoVivo &&
      other.titulo == titulo &&
      other.texto == texto &&
      other.passo == passo &&
      other.passos == passos;

  @override
  int get hashCode => Object.hash(titulo, texto, passo, passos);

  @override
  String toString() => 'AvisoPedidoVivo($titulo · $texto · $passo/$passos)';
}

String _horaDeLisboa(DateTime instante) {
  final l = paredeLisboa(instante);
  String dd(int n) => n.toString().padLeft(2, '0');
  return '${dd(l.hour)}:${dd(l.minute)}';
}

/// A DECISÃO: que aviso mostrar para um pedido neste [estado], ou `null` para
/// o retirar.
///
/// * Entregue, cancelado ou recusado: retira.
/// * [aEsperaDaHora]: pedido agendado (ou prometido pela loja para daqui a
///   horas) que ainda não começou a andar: retira. Um aviso fixo durante horas
///   ou dias só incomodava; aparece quando o pedido arranca.
/// * [desde] há mais de [kPedidoVivoIdadeMaxima]: retira (pedido esquecido).
/// * [horaPrevista] só se diz se ainda for futura; sem ela não se inventa
///   número nenhum.
/// * [levantar]: "ir buscar à loja" tem 4 passos em vez de 7.
AvisoPedidoVivo? decidirAvisoDoPedido({
  required OrderStatus estado,
  required DateTime agora,
  DateTime? horaPrevista,
  bool compras = false,
  bool levantar = false,
  bool aEsperaDaHora = false,
  DateTime? desde,
}) {
  if (aEsperaDaHora) return null;
  if (desde != null && agora.difference(desde) > kPedidoVivoIdadeMaxima) {
    return null;
  }
  final int passo;
  switch (estado) {
    case OrderStatus.delivered:
    case OrderStatus.rejected:
    case OrderStatus.cancelled:
      return null;
    case OrderStatus.created:
      passo = 1;
    case OrderStatus.preparing:
      passo = 2;
    case OrderStatus.readyForPickup:
    case OrderStatus.callingDriver:
      passo = 3;
    case OrderStatus.driverAccepted:
      passo = 4;
    case OrderStatus.pickedUp:
      passo = 5;
    case OrderStatus.onTheWay:
      passo = 6;
  }
  final hora =
      horaPrevista != null && horaPrevista.isAfter(agora) ? horaPrevista : null;
  final String texto;
  if (levantar && estado == OrderStatus.readyForPickup) {
    texto = 'Toca para veres o código de levantamento'.tr;
  } else if (hora != null) {
    texto = levantar
        ? 'Pronto às {0}'.trArgs([_horaDeLisboa(hora)])
        : 'Chegada prevista: {0}'.trArgs([_horaDeLisboa(hora)]);
  } else {
    texto = 'Toca para acompanhares o teu pedido'.tr;
  }
  return AvisoPedidoVivo(
    titulo: tituloDoEstadoSemPedido(estado, compras: compras).tr,
    texto: texto,
    passo: passo,
    passos: levantar ? 4 : 7,
  );
}

/// [decidirAvisoDoPedido] com o que se tira do pedido inteiro.
AvisoPedidoVivo? avisoDoPedido(OrderModel o,
    {required DateTime agora, DateTime? horaPrevista}) {
  // O pedido "começa a andar" na hora em que foi feito, ou na hora marcada /
  // prometida quando ela é mais tarde.
  var desde = o.createdAt;
  for (final t in [o.scheduledFor, o.readyAtPromised]) {
    if (t != null && t.isAfter(desde)) desde = t;
  }
  return decidirAvisoDoPedido(
    // 24/12/2026 (Danilo): não parceiro antes da compra = "a preparar".
    estado: o.clientVisibleStatus,
    agora: agora,
    horaPrevista: horaPrevista,
    compras: o.serviceType == OrderServiceType.storeShopping,
    levantar: o.serviceType == OrderServiceType.takeaway,
    aEsperaDaHora: aEsperaDaHoraMarcada(o, agora) ||
        OrderEtaService.textoProntoLonge(o, now: agora) != null,
    desde: desde,
  );
}

/// [t] arredondado para cima ao múltiplo de 5 minutos (12:21 → 12:25).
DateTime arredondarAos5(DateTime t) {
  const cinco = 5 * 60 * 1000;
  final ms = t.millisecondsSinceEpoch;
  final resto = ms % cinco;
  if (resto == 0) return t;
  return DateTime.fromMillisecondsSinceEpoch(ms + cinco - resto,
      isUtc: t.isUtc);
}

/// Hora prevista de chegada (ou de "fica pronto", no ir buscar), pela conta de
/// sempre do [OrderEtaService]. `null` quando não há como estimar.
///
/// * Ir buscar: a hora que a loja disse, enquanto ainda prepara.
/// * Compras numa loja ainda por fazer: o fim do intervalo honesto.
/// * Agendado: nunca antes da hora que o cliente marcou.
DateTime? horaPrevistaDoPedido(OrderModel o,
    {required DateTime agora,
    Duration naFase = Duration.zero,
    DateTime? etaViagem}) {
  if (o.serviceType == OrderServiceType.takeaway) {
    return o.status == OrderStatus.created || o.status == OrderStatus.preparing
        ? o.takeawayReadyAt
        : null;
  }
  DateTime? hora;
  if (o.serviceType == OrderServiceType.storeShopping &&
      o.clientVisibleStatus.index <= OrderStatus.driverAccepted.index) {
    final janela = OrderEtaService.shoppingWindowMinutes(o);
    if (janela != null) hora = agora.add(Duration(minutes: janela.$2));
  }
  hora ??= OrderEtaService.horaChegada(o,
      now: agora, naFase: naFase, etaViagem: etaViagem);
  if (hora == null) return null;
  final marcado = o.scheduledFor;
  if (marcado != null && hora.isBefore(marcado)) hora = marcado;
  return arredondarAos5(hora);
}

/// A hora a mostrar, sem andar aos saltos: fica a [anterior] enquanto for
/// futura e a conta [nova] não se afastar dela [folga] ou mais.
DateTime? horaEstavel({
  required DateTime? anterior,
  required DateTime? nova,
  required DateTime agora,
  Duration folga = const Duration(minutes: 10),
}) {
  final anteriorVale = anterior != null && anterior.isAfter(agora);
  if (nova == null) return anteriorVale ? anterior : null;
  if (!anteriorVale) return nova;
  return nova.difference(anterior).abs() >= folga ? nova : anterior;
}

/// Ao fim de quanto tempo o Android tira o aviso sozinho, se ninguém o
/// atualizar (a app morreu com o pedido a meio): uma hora depois da hora
/// prevista, ou 2 horas sem hora; nunca menos de 30 minutos nem mais de 6 horas.
/// Cada atualização recomeça a conta.
int prazoDoAvisoMs({required DateTime agora, DateTime? horaPrevista}) {
  final prazo = horaPrevista == null
      ? const Duration(hours: 2)
      : horaPrevista.difference(agora) + const Duration(hours: 1);
  const minimo = Duration(minutes: 30);
  const maximo = Duration(hours: 6);
  if (prazo < minimo) return minimo.inMilliseconds;
  if (prazo > maximo) return maximo.inMilliseconds;
  return prazo.inMilliseconds;
}

/// A carga do aviso (o toque lê-a em `notification_service.dart`). Leva também
/// o tipo do pedido ([levantar], [compras]): com a app fechada é daqui que o
/// push em segundo plano sabe quantos passos tem a barra e que títulos usar.
String cargaDoAvisoVivo(String orderId,
        {bool levantar = false, bool compras = false}) =>
    jsonEncode({
      'type': kTipoPedidoEcraBloqueado,
      'orderId': orderId,
      'levantar': levantar,
      'compras': compras,
    });

/// O tipo do pedido guardado na carga de um aviso já mostrado; `null` em cada
/// campo que não vier (carga antiga ou ilegível). Nunca lança.
({bool? levantar, bool? compras}) tipoDaCargaDoAviso(String? carga) {
  if (carga == null || carga.isEmpty) return (levantar: null, compras: null);
  try {
    final m = jsonDecode(carga);
    if (m is! Map) return (levantar: null, compras: null);
    final l = m['levantar'];
    final c = m['compras'];
    return (levantar: l is bool ? l : null, compras: c is bool ? c : null);
  } catch (_) {
    return (levantar: null, compras: null);
  }
}

/// Onde a app aberta deixa o último valor que leu do interruptor
/// `feature_pedido_ecra_bloqueado`, para o isolate de fundo do push (que não
/// tem ligação ao servidor) o saber sem ir à rede.
const String kChaveInterruptorGuardado = 'pedido_ecra_bloqueado_ligado';

/// Guarda o valor do interruptor para o isolate de fundo. Nunca lança.
Future<void> guardarInterruptorParaFundo(bool ligado) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(kChaveInterruptorGuardado) == ligado) return;
    await prefs.setBool(kChaveInterruptorGuardado, ligado);
  } catch (e) {
    debugPrint('[PedidoEcraBloqueado] guardar interruptor: $e');
  }
}

/// O interruptor visto do isolate de fundo: o último valor que a app aberta
/// leu, ou `null` se nunca leu ou não deu para ler. Nunca lança.
Future<bool?> lerInterruptorGuardado() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return prefs.getBool(kChaveInterruptorGuardado);
  } catch (e) {
    debugPrint('[PedidoEcraBloqueado] ler interruptor: $e');
    return null;
  }
}

/// Como o aviso se apresenta no Android.
NotificationDetails detalhesDoAvisoVivo(AvisoPedidoVivo aviso,
    {required int prazoMs}) {
  return NotificationDetails(
    android: AndroidNotificationDetails(
      kCanalPedidoEcraBloqueado,
      'Pedido em curso'.tr,
      channelDescription:
          'O estado do teu pedido no ecrã bloqueado, sem som.'.tr,
      icon: '@mipmap/ic_launcher',
      importance: Importance.low,
      priority: Priority.low,
      playSound: false,
      enableVibration: false,
      channelShowBadge: false,
      // Fixo enquanto o pedido anda; tocar não o tira.
      ongoing: true,
      autoCancel: false,
      // Cada passo atualiza o mesmo aviso sem voltar a chamar a atenção.
      onlyAlertOnce: true,
      showProgress: true,
      maxProgress: aviso.passos,
      progress: aviso.passo,
      category: AndroidNotificationCategory.progress,
      // Vê-se por inteiro com o ecrã bloqueado (não leva o nome da loja).
      visibility: NotificationVisibility.public,
      showWhen: false,
      color: AppColors.primary,
      timeoutAfter: prazoMs,
    ),
  );
}

/// O estado que vem no aviso do servidor (`status` do push `order_status`).
OrderStatus? estadoDoPush(String? status) {
  if (status == null || status.isEmpty) return null;
  final nome = status.replaceAll('_', '').toLowerCase();
  for (final e in OrderStatus.values) {
    if (e.name.toLowerCase() == nome) return e;
  }
  return null;
}

/// Com a app fechada ou parada em segundo plano, quem sabe do pedido é o aviso
/// de estado do servidor (`notify-client`, `type: order_status`). Chamado no
/// isolate de fundo do FCM:
///
/// * pedido entregue, cancelado ou recusado → tira o aviso (o cancelamento por
///   falta de estafeta vem sem `status`, com `kind: cancellation`);
/// * estado novo → atualiza o aviso QUE JÁ LÁ ESTÁ (título e barra; a linha da
///   hora fica a que estava). Se não houver aviso no telemóvel não cria nenhum:
///   quem decide se ele existe é a app aberta, com o interruptor do painel.
///   O tipo do pedido (ir buscar, compras) vem da carga do aviso que lá está.
/// * interruptor desligado → tira o aviso em vez de o atualizar; sem saber o
///   valor do interruptor ([ligado] devolve `null`) não mostra nada novo.
///
/// Nunca lança: um aviso de fundo não pode rebentar o isolate.
Future<void> atualizarAvisoVivoPeloPush(Map<String, dynamic> data,
    {FlutterLocalNotificationsPlugin? plugin,
    Future<bool?> Function()? ligado}) async {
  try {
    if (data['type']?.toString() != 'order_status') return;
    final orderId = data['orderId']?.toString() ?? '';
    final estado = data['kind']?.toString() == 'cancellation'
        ? OrderStatus.cancelled
        : estadoDoPush(data['status']?.toString());
    if (orderId.isEmpty || estado == null) return;
    final p = plugin ?? FlutterLocalNotificationsPlugin();
    final id = idDoAvisoDoPedido(orderId);
    final agora = DateTime.now();
    if (decidirAvisoDoPedido(estado: estado, agora: agora) == null) {
      await p.cancel(id);
      return;
    }
    ActiveNotification? meu;
    for (final a in await p.getActiveNotifications()) {
      if (a.id == id && a.channelId == kCanalPedidoEcraBloqueado) meu = a;
    }
    if (meu == null) return;
    // O interruptor do painel manda também com a app fechada: desligado, o
    // aviso sai; sem o saber, fica como estava (não se mostra nada novo).
    final estaLigado = await (ligado ?? lerInterruptorGuardado)();
    if (estaLigado == false) {
      await p.cancel(id);
      return;
    }
    if (estaLigado != true) return;
    // O tipo do pedido vem da carga do aviso; numa carga antiga sem ele, o
    // "pronto para levantar" só existe no ir buscar.
    final tipo = tipoDaCargaDoAviso(meu.payload);
    final levantar = tipo.levantar ?? estado == OrderStatus.readyForPickup;
    final compras = tipo.compras ?? false;
    // O isolate de fundo arranca em português: lê a escolha PT|EN do cliente.
    if (plugin == null) await BoraLang.load();
    final novo = decidirAvisoDoPedido(
        estado: estado, agora: agora, levantar: levantar, compras: compras)!;
    final corpo = meu.body;
    // No ir buscar, "pronto" troca a hora pelo convite a ver o código.
    final textoNovo = levantar && estado == OrderStatus.readyForPickup;
    await p.show(
      id,
      novo.titulo,
      !textoNovo && corpo != null && corpo.isNotEmpty ? corpo : novo.texto,
      detalhesDoAvisoVivo(novo, prazoMs: prazoDoAvisoMs(agora: agora)),
      payload: cargaDoAvisoVivo(orderId, levantar: levantar, compras: compras),
    );
  } catch (e) {
    debugPrint('[PedidoEcraBloqueado] aviso de fundo: $e');
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Serviço
// ─────────────────────────────────────────────────────────────────────────────

/// Mantém os avisos do ecrã bloqueado iguais aos pedidos em curso do cliente.
///
/// Criado no `main.dart` (um por app) e ligado com [attach] ao armazém de
/// pedidos. Cada mudança no armazém pede uma [sincronizar]; as voltas correm
/// uma de cada vez e os pedidos que chegam a meio juntam-se numa só.
class PedidoEcraBloqueadoService {
  PedidoEcraBloqueadoService({
    FlutterLocalNotificationsPlugin? plugin,
    DateTime Function()? agora,
    Future<bool> Function()? ligado,
    bool Function()? consentimento,
    bool Function()? plataformaServe,
    bool Function()? navegadorPronto,
    void Function(OrderModel pedido)? abrirSeguimento,
    Future<void> Function(String orderId)? abrirDeRecurso,
    bool ouvirCicloDeVida = true,
  })  : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
        _agora = agora ?? DateTime.now,
        _ligado = ligado ?? _ligadoNoPainel,
        _consentimento = consentimento ??
            (() => NotificationService.instance.consentimentoDado),
        _plataformaServe = plataformaServe ??
            (() =>
                !kIsWeb && defaultTargetPlatform == TargetPlatform.android),
        _navegadorPronto = navegadorPronto ??
            (() => NotificationService.navigatorKey.currentState != null),
        _abrirSeguimento = abrirSeguimento ?? _abrirSeguimentoNaApp,
        _abrirDeRecurso = abrirDeRecurso ??
            NotificationService.instance.openClientOrderFromNotification,
        _ouvirCicloDeVida = ouvirCicloDeVida;

  final FlutterLocalNotificationsPlugin _plugin;
  final DateTime Function() _agora;
  final Future<bool> Function() _ligado;
  final bool Function() _consentimento;
  final bool Function() _plataformaServe;
  final bool Function() _navegadorPronto;
  final void Function(OrderModel pedido) _abrirSeguimento;
  final Future<void> Function(String orderId) _abrirDeRecurso;
  final bool _ouvirCicloDeVida;

  /// O serviço ligado nesta app (para o toque no aviso o encontrar).
  static PedidoEcraBloqueadoService? _ativo;

  Listenable? _escutar;
  List<OrderModel> Function()? _pedidos;
  bool Function()? _aCarregar;
  AppLifecycleListener? _ciclo;
  bool _fechado = false;

  /// O que este serviço pôs no telemóvel (número do aviso → o que diz).
  final Map<int, AvisoPedidoVivo> _mostrados = <int, AvisoPedidoVivo>{};

  /// Por pedido: em que estado o vimos, desde quando, e a hora que se mostra.
  final Map<String, ({OrderStatus estado, DateTime desde, DateTime? hora})>
      _fase = {};

  bool _pedida = false;
  Future<void>? _aCorrer;
  bool _varrerPendente = false;
  bool _viuCarga = false;
  bool _varridaInicialFeita = false;

  /// O interruptor do painel. A leitura vai ao servidor (com cache de 2 min):
  /// se não responder em 12 s vale o último valor conhecido, para uma rede
  /// presa não deixar os avisos parados.
  /// O valor lido fica guardado para o push em segundo plano o respeitar.
  static Future<bool> _ligadoNoPainel() async {
    final v = await InterruptoresApp.instance
        .ligado(InterruptoresApp.pedidoEcraBloqueado)
        .timeout(const Duration(seconds: 12),
            onTimeout: () => InterruptoresApp.instance
                .ligadoAgora(InterruptoresApp.pedidoEcraBloqueado));
    unawaited(guardarInterruptorParaFundo(v));
    return v;
  }

  static void _abrirSeguimentoNaApp(OrderModel pedido) {
    NotificationService.navigatorKey.currentState?.push(
      MaterialPageRoute<void>(
          builder: (_) => OrderTrackingScreen(order: pedido)),
    );
  }

  /// Liga o serviço ao armazém de pedidos. Pode chamar-se as vezes que for
  /// preciso (o `main.dart` chama a cada mudança de sessão ou de pedidos): só
  /// escuta uma vez e pede sempre uma volta.
  ///
  /// * [escutar]: quem avisa que os pedidos mudaram (o `OrderStore`).
  /// * [pedidos]: os pedidos DESTE cliente (`ordersForCurrentClient`); lista
  ///   vazia sem sessão.
  /// * [aCarregar]: os pedidos ainda estão a ser lidos do servidor.
  void attach({
    required Listenable escutar,
    required List<OrderModel> Function() pedidos,
    bool Function()? aCarregar,
  }) {
    if (_fechado || !_plataformaServe()) return;
    _pedidos = pedidos;
    _aCarregar = aCarregar;
    if (!identical(_escutar, escutar)) {
      _escutar?.removeListener(_mudou);
      _escutar = escutar..addListener(_mudou);
    }
    if (_ouvirCicloDeVida) {
      // Ao voltar à app: confere o que está no telemóvel com os pedidos.
      _ciclo ??= AppLifecycleListener(
          onResume: () => unawaited(sincronizar(varrer: true)));
    }
    _ativo = this;
    unawaited(sincronizar());
  }

  void _mudou() => unawaited(sincronizar());

  /// Termina quando não há nenhuma volta a correr nem pedida.
  Future<void> get assente => _aCorrer ?? Future<void>.value();

  /// Põe os avisos iguais aos pedidos em curso. Nunca lança.
  ///
  /// [varrer]: confere também o que está no telemóvel e tira os avisos deste
  /// canal que já não têm pedido em curso (ficaram de uma vida anterior da
  /// app). Só corre com os pedidos já lidos.
  Future<void> sincronizar({bool varrer = false}) {
    if (_fechado || !_plataformaServe()) return Future<void>.value();
    if (varrer) _varrerPendente = true;
    _pedida = true;
    return _aCorrer ??= _correr();
  }

  Future<void> _correr() async {
    // Garante que [_aCorrer] já está guardado antes de a volta acabar.
    await null;
    try {
      while (_pedida && !_fechado) {
        _pedida = false;
        try {
          await _umaVolta();
        } catch (e) {
          debugPrint('[PedidoEcraBloqueado] sincronizar: $e');
        }
      }
    } finally {
      // No mesmo instante em que o ciclo acaba: um pedido que chegue a seguir
      // começa uma volta nova em vez de se perder.
      _aCorrer = null;
    }
  }

  Future<void> _umaVolta() async {
    // Lido ANTES de esperar pelo interruptor: no arranque a frio a carga dos
    // pedidos pode começar e acabar durante essa espera, e então a primeira
    // carga passava despercebida e a varredura inicial nunca corria.
    final carregavaAntes = _aCarregar?.call() ?? false;
    final mostrar = await _ligado() && _consentimento();
    if (_fechado) return;
    final agora = _agora();
    final aCarregar = _aCarregar?.call() ?? false;
    if (carregavaAntes) _viuCarga = true;

    final desejados =
        <int, ({OrderModel pedido, AvisoPedidoVivo aviso, DateTime? hora})>{};
    if (mostrar) {
      for (final o in _pedidos?.call() ?? const <OrderModel>[]) {
        // Haver ou não aviso não depende da hora: os pedidos já fechados (a
        // maior parte da lista) saem aqui, sem contas.
        if (avisoDoPedido(o, agora: agora) == null) continue;
        final hora = _horaDe(o, agora);
        final aviso = avisoDoPedido(o, agora: agora, horaPrevista: hora);
        if (aviso == null) continue;
        desejados[idDoAvisoDoPedido(o.id)] =
            (pedido: o, aviso: aviso, hora: hora);
      }
    }
    final emCurso = {for (final d in desejados.values) d.pedido.id};
    _fase.removeWhere((id, _) => !emCurso.contains(id));

    // 1) Tira o que este serviço mostrou e já não tem pedido em curso.
    for (final id in _mostrados.keys.toList()) {
      if (desejados.containsKey(id)) continue;
      try {
        await _plugin.cancel(id);
        _mostrados.remove(id);
      } catch (e) {
        debugPrint('[PedidoEcraBloqueado] retirar $id: $e');
      }
    }

    // 2) Varre o que ficou no telemóvel de uma vida anterior da app. Espera
    //    pelos pedidos: lista vazia a meio da carga não é "sem pedidos". A
    //    primeira carga que termina pede a varredura sozinha, uma vez.
    if (aCarregar) {
      _viuCarga = true;
    } else if (_viuCarga && !_varridaInicialFeita) {
      _varridaInicialFeita = true;
      _varrerPendente = true;
    }
    if (_varrerPendente && !aCarregar) {
      _varrerPendente = false;
      try {
        for (final a in await _plugin.getActiveNotifications()) {
          final id = a.id;
          if (id == null || a.channelId != kCanalPedidoEcraBloqueado) continue;
          if (desejados.containsKey(id)) continue;
          await _plugin.cancel(id);
          _mostrados.remove(id);
        }
      } catch (e) {
        debugPrint('[PedidoEcraBloqueado] varrer: $e');
      }
    }

    // 3) Mostra ou atualiza: só quando o que o aviso diz mudou.
    for (final e in desejados.entries) {
      if (_mostrados[e.key] == e.value.aviso) continue;
      try {
        await _plugin.show(
          e.key,
          e.value.aviso.titulo,
          e.value.aviso.texto,
          detalhesDoAvisoVivo(e.value.aviso,
              prazoMs: prazoDoAvisoMs(agora: agora, horaPrevista: e.value.hora)),
          payload: cargaDoAvisoVivo(e.value.pedido.id,
              levantar:
                  e.value.pedido.serviceType == OrderServiceType.takeaway,
              compras: e.value.pedido.serviceType ==
                  OrderServiceType.storeShopping),
        );
        _mostrados[e.key] = e.value.aviso;
      } catch (e2) {
        debugPrint('[PedidoEcraBloqueado] mostrar ${e.key}: $e2');
      }
    }
  }

  /// A hora a mostrar para [o]: recalcula-se quando o estado muda e, no mesmo
  /// estado, só mexe quando a conta se afasta a sério ([horaEstavel]).
  DateTime? _horaDe(OrderModel o, DateTime agora) {
    final visto = _fase[o.id];
    final mesma = visto != null && visto.estado == o.status;
    final desde = mesma ? visto.desde : agora;
    final nova = horaPrevistaDoPedido(o,
        agora: agora,
        naFase: agora.difference(desde),
        etaViagem: ClienteViagemEta.de(o.id)?.etaComParagensAntes);
    final hora = horaEstavel(
        anterior: mesma ? visto.hora : null, nova: nova, agora: agora);
    _fase[o.id] = (estado: o.status, desde: desde, hora: hora);
    return hora;
  }

  /// Toque no aviso do pedido [orderId]: abre o seguimento. No arranque a frio
  /// os pedidos ainda estão a chegar: espera por eles; se não vierem, abre o
  /// pedido pelo servidor (o caminho dos outros avisos de pedido).
  Future<void> abrirDoAviso(String orderId,
      {int tentativas = 20,
      Duration espera = const Duration(milliseconds: 400)}) async {
    if (orderId.isEmpty) return;
    // Já está no seguimento deste pedido: não se abre outro por cima.
    if (BarraPedidoAtivoEstado.pedidoAVer.value == orderId) return;
    for (var i = 0; i < tentativas && !_fechado; i++) {
      OrderModel? pedido;
      try {
        for (final o in _pedidos?.call() ?? const <OrderModel>[]) {
          if (o.id == orderId) pedido = o;
        }
      } catch (e) {
        debugPrint('[PedidoEcraBloqueado] procurar $orderId: $e');
      }
      if (pedido != null && _navegadorPronto()) {
        _abrirSeguimento(pedido);
        return;
      }
      await Future<void>.delayed(espera);
    }
    await _abrirDeRecurso(orderId);
  }

  /// O toque visto pelo `notification_service.dart`. No arranque a frio o
  /// serviço pode ainda não existir: espera por ele uns segundos.
  static Future<void> abrirPeloToque(String orderId) async {
    if (orderId.isEmpty) return;
    for (var i = 0; i < 20; i++) {
      final servico = _ativo;
      if (servico != null) return servico.abrirDoAviso(orderId);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    await NotificationService.instance.openClientOrderFromNotification(orderId);
  }

  void dispose() {
    if (_fechado) return;
    _fechado = true;
    _escutar?.removeListener(_mudou);
    _escutar = null;
    _ciclo?.dispose();
    _ciclo = null;
    if (identical(_ativo, this)) _ativo = null;
  }
}
