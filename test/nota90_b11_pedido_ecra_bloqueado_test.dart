// nota-90 · B11 (05/12/2026) — Pedido no ecrã bloqueado (Android).
//
// O cliente com um pedido em curso vê-o no ecrã bloqueado: um aviso VIVO, fixo,
// com barra de progresso pelos passos do pedido, a hora prevista de chegada e
// um toque que abre o seguimento. Atualiza-se em silêncio, some na entrega ou
// no cancelamento e nunca fica órfão.
//
// Aqui não há aparelho: a decisão "que aviso mostrar" é uma função pura
// (testada estado a estado) e o serviço é testado com um plugin falso (mostra,
// atualiza sem duplicar, retira, varre os órfãos).
import 'dart:convert';
import 'dart:io';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart'
    show kInterruptoresApp;
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/pedido_ecra_bloqueado.dart';
import 'package:bora_app/widgets/barra_pedido_ativo.dart'
    show BarraPedidoAtivoEstado;
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Guarda: recolha e entrega a cerca de 2,7 km uma da outra.
const _loja = LatLng(40.5373, -7.2680);
const _casa = LatLng(40.5560, -7.2500);

// 5 de dezembro, 12:00 em Lisboa (inverno: Lisboa = UTC).
final _agora = DateTime.utc(2026, 12, 5, 12);

OrderModel _pedido({
  String id = 'p1',
  OrderStatus estado = OrderStatus.preparing,
  OrderServiceType tipo = OrderServiceType.restaurant,
  DateTime? criado,
  LatLng? recolha = _loja,
  LatLng? entrega = _casa,
  DateTime? prontoAs,
  DateTime? marcado,
  DateTime? prometido,
}) =>
    OrderModel(
      id: id,
      total: 12.5,
      serviceType: tipo,
      status: estado,
      createdAt: criado ?? _agora.subtract(const Duration(minutes: 2)),
      vendorName: 'Boom! Burger',
      pickupLocation: recolha,
      destination: entrega,
      takeawayReadyAt: prontoAs,
      scheduledFor: marcado,
      readyAtPromised: prometido,
    );

typedef _Mostrada = ({
  int id,
  String? titulo,
  String? corpo,
  AndroidNotificationDetails? android,
  String? payload,
});

/// O plugin a fingir: guarda o que lhe pedem e o que "está no telemóvel".
class _PluginFalso extends Fake implements FlutterLocalNotificationsPlugin {
  final List<_Mostrada> mostradas = <_Mostrada>[];
  final List<int> retiradas = <int>[];
  final Map<int, ActiveNotification> noTelemovel = <int, ActiveNotification>{};
  bool falhaAoMostrar = false;

  @override
  Future<void> show(int id, String? title, String? body,
      NotificationDetails? notificationDetails,
      {String? payload}) async {
    if (falhaAoMostrar) throw StateError('sem sistema de avisos');
    mostradas.add((
      id: id,
      titulo: title,
      corpo: body,
      android: notificationDetails?.android,
      payload: payload,
    ));
    noTelemovel[id] = ActiveNotification(
      id: id,
      channelId: notificationDetails?.android?.channelId,
      title: title,
      body: body,
      payload: payload,
    );
  }

  @override
  Future<void> cancel(int id, {String? tag}) async {
    retiradas.add(id);
    noTelemovel.remove(id);
  }

  @override
  Future<List<ActiveNotification>> getActiveNotifications() async =>
      noTelemovel.values.toList();
}

/// O armazém de pedidos a fingir: uma lista e um aviso de mudança.
class _Pedidos extends ChangeNotifier {
  List<OrderModel> lista = <OrderModel>[];
  bool aCarregar = false;

  void por(List<OrderModel> nova) {
    lista = nova;
    notifyListeners();
  }

  int get ouvintes => hasListeners ? 1 : 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => BoraLang.notifier.value = AppLang.pt);

  group('decisão pura: que aviso mostrar para este pedido', () {
    test('entrega: cada estado tem o seu título em PT-PT e avança a barra', () {
      const esperado = <OrderStatus, (String, int)>{
        OrderStatus.created: ('Pedido enviado à loja', 1),
        OrderStatus.preparing: ('A loja está a preparar', 2),
        OrderStatus.callingDriver: ('À procura de estafeta', 3),
        OrderStatus.driverAccepted: ('Estafeta a caminho da loja', 4),
        OrderStatus.pickedUp: ('O estafeta já tem o teu pedido', 5),
        OrderStatus.onTheWay: ('O estafeta vai a caminho', 6),
      };
      var anterior = 0;
      for (final e in esperado.entries) {
        final a = decidirAvisoDoPedido(estado: e.key, agora: _agora);
        expect(a, isNotNull, reason: '${e.key} tem de mostrar aviso');
        expect(a!.titulo, e.value.$1, reason: '${e.key}');
        expect(a.passo, e.value.$2, reason: '${e.key}');
        expect(a.passos, 7, reason: 'entrega: 7 passos, o último é "entregue"');
        expect(a.passo, greaterThan(anterior),
            reason: 'a barra nunca anda para trás');
        expect(a.passo, lessThan(a.passos),
            reason: 'só fica cheia na entrega, e aí o aviso sai');
        anterior = a.passo;
      }
    });

    test('compras numa loja: títulos próprios', () {
      expect(
          decidirAvisoDoPedido(
                  estado: OrderStatus.created, agora: _agora, compras: true)!
              .titulo,
          'Pedido recebido');
      expect(
          decidirAvisoDoPedido(
                  estado: OrderStatus.driverAccepted,
                  agora: _agora,
                  compras: true)!
              .titulo,
          'O estafeta vai às compras');
    });

    test('entregue, cancelado ou recusado: retira o aviso', () {
      for (final s in [
        OrderStatus.delivered,
        OrderStatus.cancelled,
        OrderStatus.rejected,
      ]) {
        expect(
            decidirAvisoDoPedido(
                estado: s,
                agora: _agora,
                horaPrevista: _agora.add(const Duration(minutes: 20))),
            isNull,
            reason: '$s não pode deixar aviso no ecrã bloqueado');
      }
    });

    test('com hora prevista: diz a hora de Lisboa; sem hora: não inventa', () {
      final com = decidirAvisoDoPedido(
          estado: OrderStatus.onTheWay,
          agora: _agora,
          horaPrevista: DateTime.utc(2026, 12, 5, 12, 25));
      expect(com!.texto, 'Chegada prevista: 12:25');

      final sem =
          decidirAvisoDoPedido(estado: OrderStatus.onTheWay, agora: _agora);
      expect(sem!.texto, 'Toca para acompanhares o teu pedido');
      expect(sem.texto.contains(RegExp(r'\d')), isFalse,
          reason: 'sem hora prevista não aparece número nenhum');
    });

    test('no verão a hora é a de Lisboa (UTC+1), não a do telemóvel', () {
      final a = decidirAvisoDoPedido(
          estado: OrderStatus.onTheWay,
          agora: DateTime.utc(2026, 7, 10, 18),
          horaPrevista: DateTime.utc(2026, 7, 10, 18, 30));
      expect(a!.texto, 'Chegada prevista: 19:30');
    });

    test('hora prevista que já passou não se promete outra vez', () {
      final a = decidirAvisoDoPedido(
          estado: OrderStatus.onTheWay,
          agora: _agora,
          horaPrevista: _agora.subtract(const Duration(minutes: 3)));
      expect(a!.texto, 'Toca para acompanhares o teu pedido');
    });

    test('ir buscar à loja: 4 passos, "pronto às", e o código quando está pronto',
        () {
      final aPreparar = decidirAvisoDoPedido(
          estado: OrderStatus.preparing,
          agora: _agora,
          levantar: true,
          horaPrevista: DateTime.utc(2026, 12, 5, 12, 30));
      expect(aPreparar!.passos, 4);
      expect(aPreparar.passo, 2);
      expect(aPreparar.texto, 'Pronto às 12:30');

      final pronto = decidirAvisoDoPedido(
          estado: OrderStatus.readyForPickup, agora: _agora, levantar: true);
      expect(pronto!.titulo, 'Pronto para levantares');
      expect(pronto.passo, 3);
      expect(pronto.passos, 4);
      expect(pronto.texto, 'Toca para veres o código de levantamento');
    });

    test('à espera da hora marcada (agendado): sem aviso fixo durante horas',
        () {
      expect(
          decidirAvisoDoPedido(
              estado: OrderStatus.preparing,
              agora: _agora,
              aEsperaDaHora: true),
          isNull);
    });

    test('pedido parado há mais de 12 horas: o aviso não fica preso', () {
      expect(
          decidirAvisoDoPedido(
              estado: OrderStatus.created,
              agora: _agora,
              desde: _agora.subtract(const Duration(hours: 13))),
          isNull);
      expect(
          decidirAvisoDoPedido(
              estado: OrderStatus.created,
              agora: _agora,
              desde: _agora.subtract(const Duration(hours: 11))),
          isNotNull);
    });

    test('em inglês o aviso sai em inglês', () {
      BoraLang.notifier.value = AppLang.en;
      final a = decidirAvisoDoPedido(
          estado: OrderStatus.onTheWay,
          agora: _agora,
          horaPrevista: DateTime.utc(2026, 12, 5, 12, 25));
      expect(a!.titulo, isNot('O estafeta vai a caminho'));
      expect(a.texto, 'Expected arrival: 12:25');
    });

    test('dois avisos iguais são iguais (é assim que não se duplica)', () {
      final a = decidirAvisoDoPedido(estado: OrderStatus.preparing, agora: _agora);
      final b = decidirAvisoDoPedido(estado: OrderStatus.preparing, agora: _agora);
      final c =
          decidirAvisoDoPedido(estado: OrderStatus.callingDriver, agora: _agora);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == c, isFalse);
    });
  });

  group('do pedido para o aviso', () {
    test('pedido normal: título do estado e hora dada', () {
      final a = avisoDoPedido(_pedido(estado: OrderStatus.callingDriver),
          agora: _agora, horaPrevista: DateTime.utc(2026, 12, 5, 12, 40));
      expect(a!.titulo, 'À procura de estafeta');
      expect(a.texto, 'Chegada prevista: 12:40');
    });

    test('agendado para logo à tarde: sem aviso até a hora chegar', () {
      final marcado = _agora.add(const Duration(hours: 5));
      expect(
          avisoDoPedido(
              _pedido(estado: OrderStatus.preparing, marcado: marcado),
              agora: _agora),
          isNull);
      // Já com estafeta a caminho, o agendado mostra-se como os outros.
      expect(
          avisoDoPedido(
              _pedido(estado: OrderStatus.onTheWay, marcado: marcado),
              agora: marcado),
          isNotNull);
    });

    test('loja prometeu para daqui a 3 horas: sem aviso fixo até lá', () {
      expect(
          avisoDoPedido(
              _pedido(
                  estado: OrderStatus.preparing,
                  prometido: _agora.add(const Duration(hours: 3))),
              agora: _agora),
          isNull);
    });

    test('pedido de ontem que ficou por fechar: sem aviso', () {
      expect(
          avisoDoPedido(
              _pedido(
                  estado: OrderStatus.created,
                  criado: _agora.subtract(const Duration(days: 1))),
              agora: _agora),
          isNull);
    });

    test('ir buscar e compras passam para a decisão', () {
      final levantar = avisoDoPedido(
          _pedido(
              estado: OrderStatus.readyForPickup,
              tipo: OrderServiceType.takeaway),
          agora: _agora);
      expect(levantar!.passos, 4);
      final compras = avisoDoPedido(
          _pedido(
              estado: OrderStatus.created,
              tipo: OrderServiceType.storeShopping),
          agora: _agora);
      expect(compras!.titulo, 'Pedido recebido');
    });
  });

  group('hora prevista de chegada', () {
    test('entrega: agora + a conta de sempre, arredondada aos 5 minutos', () {
      final h = horaPrevistaDoPedido(_pedido(estado: OrderStatus.preparing),
          agora: _agora.add(const Duration(minutes: 2)));
      expect(h, isNotNull);
      expect(h!.isAfter(_agora), isTrue);
      expect(h.minute % 5, 0);
      expect(h.second, 0);
      expect(h.difference(_agora).inMinutes, lessThanOrEqualTo(60));
    });

    test('sem coordenadas não há hora (não se inventa)', () {
      expect(
          horaPrevistaDoPedido(
              _pedido(
                  estado: OrderStatus.preparing, recolha: null, entrega: null),
              agora: _agora),
          isNull);
    });

    test('ir buscar: a hora a que a loja disse que fica pronto', () {
      final pronto = DateTime.utc(2026, 12, 5, 12, 20);
      expect(
          horaPrevistaDoPedido(
              _pedido(
                  estado: OrderStatus.preparing,
                  tipo: OrderServiceType.takeaway,
                  prontoAs: pronto),
              agora: _agora),
          pronto);
      // Já pronto: não há hora a prometer.
      expect(
          horaPrevistaDoPedido(
              _pedido(
                  estado: OrderStatus.readyForPickup,
                  tipo: OrderServiceType.takeaway,
                  prontoAs: pronto),
              agora: _agora),
          isNull);
    });

    test('agendado: nunca antes da hora que o cliente marcou', () {
      final marcado = _agora.add(const Duration(hours: 2));
      final h = horaPrevistaDoPedido(
          _pedido(estado: OrderStatus.onTheWay, marcado: marcado),
          agora: _agora);
      if (h != null) expect(h.isBefore(marcado), isFalse);
    });

    test('arredonda para cima ao múltiplo de 5 minutos', () {
      expect(arredondarAos5(DateTime.utc(2026, 12, 5, 12, 21, 30)),
          DateTime.utc(2026, 12, 5, 12, 25));
      expect(arredondarAos5(DateTime.utc(2026, 12, 5, 12, 25)),
          DateTime.utc(2026, 12, 5, 12, 25));
      expect(arredondarAos5(DateTime.utc(2026, 12, 5, 12, 58)),
          DateTime.utc(2026, 12, 5, 13));
    });

    test('a hora mostrada não anda aos saltos de 5 em 5 minutos', () {
      final velha = DateTime.utc(2026, 12, 5, 12, 30);
      // Conta nova a 5 minutos da anterior: fica a anterior.
      expect(
          horaEstavel(
              anterior: velha,
              nova: DateTime.utc(2026, 12, 5, 12, 35),
              agora: _agora),
          velha);
      // A 10 minutos ou mais: passa a valer a nova.
      expect(
          horaEstavel(
              anterior: velha,
              nova: DateTime.utc(2026, 12, 5, 12, 40),
              agora: _agora),
          DateTime.utc(2026, 12, 5, 12, 40));
      // A anterior já passou: vale a nova (nunca fica uma hora no passado).
      expect(
          horaEstavel(
              anterior: velha,
              nova: DateTime.utc(2026, 12, 5, 12, 40),
              agora: DateTime.utc(2026, 12, 5, 12, 31)),
          DateTime.utc(2026, 12, 5, 12, 40));
      // Sem anterior: a nova. Sem nova: a anterior, enquanto for futura.
      expect(horaEstavel(anterior: null, nova: velha, agora: _agora), velha);
      expect(horaEstavel(anterior: velha, nova: null, agora: _agora), velha);
      expect(
          horaEstavel(
              anterior: velha,
              nova: null,
              agora: DateTime.utc(2026, 12, 5, 12, 45)),
          isNull);
    });
  });

  group('número do aviso (um por pedido, sempre o mesmo)', () {
    test('é estável entre arranques da app (valores fixos)', () {
      expect(idDoAvisoDoPedido('p1'), 938940797);
      expect(idDoAvisoDoPedido('p2'), 888607940);
      expect(idDoAvisoDoPedido('a1b2c3d4-0000-4000-8000-000000000001'),
          1179550389);
    });

    test('cabe num inteiro de 32 bits positivo e muda de pedido para pedido',
        () {
      final ids = <int>{};
      for (var i = 0; i < 500; i++) {
        final id = idDoAvisoDoPedido('pedido-$i');
        expect(id, greaterThanOrEqualTo(0));
        expect(id, lessThanOrEqualTo(0x7fffffff));
        ids.add(id);
      }
      expect(ids.length, 500);
    });

    test('some sozinho se a app morrer: prazo entre 30 minutos e 6 horas', () {
      const min30 = 30 * 60 * 1000;
      const h6 = 6 * 60 * 60 * 1000;
      // Sem hora prevista: 2 horas.
      expect(prazoDoAvisoMs(agora: _agora), 2 * 60 * 60 * 1000);
      // Com hora: até uma hora depois dela.
      expect(
          prazoDoAvisoMs(
              agora: _agora,
              horaPrevista: _agora.add(const Duration(minutes: 20))),
          80 * 60 * 1000);
      expect(
          prazoDoAvisoMs(
              agora: _agora,
              horaPrevista: _agora.subtract(const Duration(hours: 3))),
          min30);
      expect(
          prazoDoAvisoMs(
              agora: _agora, horaPrevista: _agora.add(const Duration(days: 2))),
          h6);
    });
  });

  group('serviço com o plugin a fingir', () {
    late _PluginFalso plugin;
    late _Pedidos pedidos;
    late bool ligado;
    late bool consentimento;
    late bool android;
    late DateTime relogio;
    late List<OrderModel> abertos;
    late List<String> recursos;
    late PedidoEcraBloqueadoService servico;

    PedidoEcraBloqueadoService criar() => PedidoEcraBloqueadoService(
          plugin: plugin,
          agora: () => relogio,
          ligado: () async => ligado,
          consentimento: () => consentimento,
          plataformaServe: () => android,
          ouvirCicloDeVida: false,
          navegadorPronto: () => true,
          abrirSeguimento: abertos.add,
          abrirDeRecurso: (id) async => recursos.add(id),
        );

    void ligar() => servico.attach(
        escutar: pedidos,
        pedidos: () => pedidos.lista,
        aCarregar: () => pedidos.aCarregar);

    setUp(() {
      plugin = _PluginFalso();
      pedidos = _Pedidos();
      ligado = true;
      consentimento = true;
      android = true;
      relogio = _agora;
      abertos = <OrderModel>[];
      recursos = <String>[];
      servico = criar();
    });

    tearDown(() => servico.dispose());

    test('mostra: fixo, silencioso, com barra, no canal próprio de baixa importância',
        () async {
      pedidos.lista = [_pedido(estado: OrderStatus.preparing)];
      ligar();
      await servico.assente;

      expect(plugin.mostradas, hasLength(1));
      final m = plugin.mostradas.single;
      expect(m.id, idDoAvisoDoPedido('p1'));
      expect(m.titulo, 'A loja está a preparar');
      expect(m.corpo, startsWith('Chegada prevista: '));
      final d = m.android!;
      expect(d.channelId, kCanalPedidoEcraBloqueado);
      expect(d.importance, Importance.low);
      expect(d.ongoing, isTrue, reason: 'fixo enquanto o pedido está em curso');
      expect(d.autoCancel, isFalse, reason: 'tocar não o tira');
      expect(d.onlyAlertOnce, isTrue, reason: 'atualiza sem som nem vibração');
      expect(d.playSound, isFalse);
      expect(d.enableVibration, isFalse);
      expect(d.showProgress, isTrue);
      expect(d.maxProgress, 7);
      expect(d.progress, 2);
      expect(d.indeterminate, isFalse);
      expect(d.category, AndroidNotificationCategory.progress);
      expect(d.visibility, NotificationVisibility.public,
          reason: 'é para se ver com o ecrã bloqueado');
      expect(d.timeoutAfter, isNotNull,
          reason: 'se a app morrer, o Android tira-o sozinho');
      expect(d.fullScreenIntent, isFalse);
      // Nada que diga a loja no ecrã bloqueado (pode ser uma farmácia).
      expect('${m.titulo} ${m.corpo}'.contains('Boom'), isFalse);
      // O toque abre o seguimento deste pedido.
      final carga = jsonDecode(m.payload!) as Map<String, dynamic>;
      expect(carga['type'], kTipoPedidoEcraBloqueado);
      expect(carga['orderId'], 'p1');
    });

    test('o mesmo estado outra vez não volta a mostrar (não duplica)',
        () async {
      pedidos.lista = [_pedido(estado: OrderStatus.preparing)];
      ligar();
      await servico.assente;
      pedidos.por([_pedido(estado: OrderStatus.preparing)]);
      await servico.assente;
      pedidos.por([_pedido(estado: OrderStatus.preparing)]);
      await servico.assente;
      expect(plugin.mostradas, hasLength(1));
      expect(plugin.retiradas, isEmpty);
    });

    test('estado novo: atualiza O MESMO aviso (um só no telemóvel)', () async {
      pedidos.lista = [_pedido(estado: OrderStatus.preparing)];
      ligar();
      await servico.assente;
      pedidos.por([_pedido(estado: OrderStatus.onTheWay)]);
      await servico.assente;

      expect(plugin.mostradas, hasLength(2));
      expect(plugin.mostradas.map((m) => m.id).toSet(),
          {idDoAvisoDoPedido('p1')});
      expect(plugin.mostradas.last.titulo, 'O estafeta vai a caminho');
      expect(plugin.mostradas.last.android!.progress, 6);
      expect(plugin.mostradas.last.android!.onlyAlertOnce, isTrue);
      expect(plugin.noTelemovel, hasLength(1));
      expect(plugin.retiradas, isEmpty,
          reason: 'atualizar não é tirar e voltar a pôr');
    });

    test('entregue: o aviso sai', () async {
      pedidos.lista = [_pedido(estado: OrderStatus.onTheWay)];
      ligar();
      await servico.assente;
      pedidos.por([_pedido(estado: OrderStatus.delivered)]);
      await servico.assente;
      expect(plugin.retiradas, [idDoAvisoDoPedido('p1')]);
      expect(plugin.noTelemovel, isEmpty);
    });

    test('cancelado a meio: o aviso sai', () async {
      pedidos.lista = [_pedido(estado: OrderStatus.callingDriver)];
      ligar();
      await servico.assente;
      pedidos.por([_pedido(estado: OrderStatus.cancelled)]);
      await servico.assente;
      expect(plugin.retiradas, [idDoAvisoDoPedido('p1')]);
      expect(plugin.noTelemovel, isEmpty);
    });

    test('dois pedidos ao mesmo tempo: um aviso por pedido', () async {
      pedidos.lista = [
        _pedido(id: 'p1', estado: OrderStatus.preparing),
        _pedido(id: 'p2', estado: OrderStatus.onTheWay),
      ];
      ligar();
      await servico.assente;
      expect(plugin.noTelemovel.keys.toSet(),
          {idDoAvisoDoPedido('p1'), idDoAvisoDoPedido('p2')});

      // O segundo é entregue: só esse sai, o outro fica como estava.
      pedidos.por([
        _pedido(id: 'p1', estado: OrderStatus.preparing),
        _pedido(id: 'p2', estado: OrderStatus.delivered),
      ]);
      await servico.assente;
      expect(plugin.retiradas, [idDoAvisoDoPedido('p2')]);
      expect(plugin.noTelemovel.keys.toSet(), {idDoAvisoDoPedido('p1')});
      expect(plugin.mostradas, hasLength(2),
          reason: 'o aviso do p1 não foi mexido');
    });

    test('sessão terminada: os pedidos desaparecem e os avisos também',
        () async {
      pedidos.lista = [
        _pedido(id: 'p1', estado: OrderStatus.preparing),
        _pedido(id: 'p2', estado: OrderStatus.onTheWay),
      ];
      ligar();
      await servico.assente;
      pedidos.por(const <OrderModel>[]);
      await servico.assente;
      expect(plugin.noTelemovel, isEmpty);
      expect(plugin.retiradas.toSet(),
          {idDoAvisoDoPedido('p1'), idDoAvisoDoPedido('p2')});
    });

    test('interruptor desligado: não mostra; desligado a meio: retira',
        () async {
      ligado = false;
      pedidos.lista = [_pedido(estado: OrderStatus.preparing)];
      ligar();
      await servico.assente;
      expect(plugin.mostradas, isEmpty);

      ligado = true;
      await servico.sincronizar();
      expect(plugin.mostradas, hasLength(1));

      ligado = false;
      await servico.sincronizar();
      expect(plugin.noTelemovel, isEmpty);
    });

    test('sem consentimento de notificações: não mostra nada', () async {
      consentimento = false;
      pedidos.lista = [_pedido(estado: OrderStatus.preparing)];
      ligar();
      await servico.assente;
      expect(plugin.mostradas, isEmpty);
    });

    test('fora do Android (iPhone, web): não escuta nem mostra', () async {
      android = false;
      pedidos.lista = [_pedido(estado: OrderStatus.preparing)];
      ligar();
      await servico.assente;
      await servico.sincronizar(varrer: true);
      expect(pedidos.ouvintes, 0);
      expect(plugin.mostradas, isEmpty);
      expect(plugin.retiradas, isEmpty);
    });

    test('app morta e reaberta: o aviso de um pedido já entregue é varrido',
        () async {
      // O que ficou no telemóvel da vida anterior da app: o aviso do p9 (já
      // entregue) e um aviso de OUTRO canal, que não é nosso.
      final orfao = idDoAvisoDoPedido('p9');
      plugin.noTelemovel[orfao] = ActiveNotification(
          id: orfao, channelId: kCanalPedidoEcraBloqueado, title: 'velho');
      plugin.noTelemovel[777] =
          const ActiveNotification(id: 777, channelId: 'bora_orders');

      pedidos.lista = [
        _pedido(id: 'p1', estado: OrderStatus.preparing),
        _pedido(id: 'p9', estado: OrderStatus.delivered),
      ];
      ligar();
      await servico.sincronizar(varrer: true);

      expect(plugin.retiradas, [orfao]);
      expect(plugin.noTelemovel.keys.toSet(), {777, idDoAvisoDoPedido('p1')},
          reason: 'só sai o que é nosso e já não tem pedido em curso');
    });

    test('app reaberta com o pedido ainda em curso: o aviso fica (não pisca)',
        () async {
      final meu = idDoAvisoDoPedido('p1');
      plugin.noTelemovel[meu] =
          ActiveNotification(id: meu, channelId: kCanalPedidoEcraBloqueado);
      pedidos.lista = [_pedido(id: 'p1', estado: OrderStatus.onTheWay)];
      ligar();
      await servico.sincronizar(varrer: true);
      expect(plugin.retiradas, isEmpty);
      expect(plugin.mostradas.single.id, meu);
    });

    test('a varredura espera que os pedidos acabem de carregar', () async {
      final meu = idDoAvisoDoPedido('p1');
      plugin.noTelemovel[meu] =
          ActiveNotification(id: meu, channelId: kCanalPedidoEcraBloqueado);
      pedidos.aCarregar = true; // arranque: a lista ainda vem vazia
      ligar();
      await servico.sincronizar(varrer: true);
      expect(plugin.retiradas, isEmpty,
          reason: 'lista vazia a meio da carga não quer dizer "sem pedidos"');

      // Carregou: o pedido já foi entregue entretanto → agora sim, sai.
      pedidos.aCarregar = false;
      pedidos.por([_pedido(id: 'p1', estado: OrderStatus.delivered)]);
      await servico.assente;
      expect(plugin.retiradas, [meu]);
    });

    test('a primeira carga dos pedidos, ao acabar, varre sozinha', () async {
      final orfao = idDoAvisoDoPedido('p9');
      plugin.noTelemovel[orfao] =
          ActiveNotification(id: orfao, channelId: kCanalPedidoEcraBloqueado);
      pedidos.aCarregar = true;
      ligar();
      await servico.assente;
      expect(plugin.retiradas, isEmpty);
      // A carga acabou sem o p9 em curso: ninguém pediu varredura, ela corre.
      pedidos.aCarregar = false;
      pedidos.por([_pedido(id: 'p1', estado: OrderStatus.preparing)]);
      await servico.assente;
      expect(plugin.retiradas, [orfao]);
      expect(plugin.noTelemovel.keys.toSet(), {idDoAvisoDoPedido('p1')});
    });

    test('arranque a frio: a carga que acaba enquanto se lê o interruptor também varre',
        () async {
      final orfao = idDoAvisoDoPedido('p9');
      plugin.noTelemovel[orfao] =
          ActiveNotification(id: orfao, channelId: kCanalPedidoEcraBloqueado);
      pedidos.aCarregar = true; // os pedidos começam a chegar
      // A leitura do interruptor demora; durante ela a carga acaba.
      servico = PedidoEcraBloqueadoService(
        plugin: plugin,
        agora: () => relogio,
        ligado: () async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          pedidos.aCarregar = false;
          pedidos.lista = [_pedido(id: 'p1', estado: OrderStatus.preparing)];
          return true;
        },
        consentimento: () => true,
        plataformaServe: () => true,
        ouvirCicloDeVida: false,
        navegadorPronto: () => true,
        abrirSeguimento: abertos.add,
        abrirDeRecurso: (id) async => recursos.add(id),
      );
      ligar();
      await servico.assente;
      expect(plugin.retiradas, [orfao],
          reason: 'a primeira carga não pode passar despercebida');
      expect(plugin.noTelemovel.keys.toSet(), {idDoAvisoDoPedido('p1')});
    });

    test('a carga do aviso leva o tipo do pedido (ir buscar, compras)',
        () async {
      pedidos.lista = [
        _pedido(id: 'p1', estado: OrderStatus.preparing),
        _pedido(
            id: 'p2',
            estado: OrderStatus.preparing,
            tipo: OrderServiceType.takeaway),
        _pedido(
            id: 'p3',
            estado: OrderStatus.created,
            tipo: OrderServiceType.storeShopping),
      ];
      ligar();
      await servico.assente;
      final porId = {
        for (final m in plugin.mostradas) m.id: tipoDaCargaDoAviso(m.payload)
      };
      expect(porId[idDoAvisoDoPedido('p1')], (levantar: false, compras: false));
      expect(porId[idDoAvisoDoPedido('p2')], (levantar: true, compras: false));
      expect(porId[idDoAvisoDoPedido('p3')], (levantar: false, compras: true));
    });

    test('o valor do interruptor lido pela app fica guardado para o fundo',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      InterruptoresApp.instance.definirParaTeste(
          {InterruptoresApp.pedidoEcraBloqueado: false});
      addTearDown(InterruptoresApp.instance.esquecer);
      servico = PedidoEcraBloqueadoService(
        plugin: plugin,
        agora: () => relogio,
        consentimento: () => true,
        plataformaServe: () => true,
        ouvirCicloDeVida: false,
        navegadorPronto: () => true,
        abrirSeguimento: abertos.add,
        abrirDeRecurso: (id) async => recursos.add(id),
      );
      pedidos.lista = [_pedido(estado: OrderStatus.preparing)];
      ligar();
      await servico.assente;
      await pumpEventQueue();
      expect(plugin.mostradas, isEmpty);
      expect(await lerInterruptorGuardado(), isFalse);

      InterruptoresApp.instance.definirParaTeste(
          {InterruptoresApp.pedidoEcraBloqueado: true});
      await servico.sincronizar();
      await pumpEventQueue();
      expect(await lerInterruptorGuardado(), isTrue);
      expect(plugin.mostradas, hasLength(1));
    });

    test('ligar duas vezes ao mesmo armazém não duplica nada', () async {
      pedidos.lista = [_pedido(estado: OrderStatus.preparing)];
      ligar();
      ligar();
      ligar();
      await servico.assente;
      pedidos.por([_pedido(estado: OrderStatus.callingDriver)]);
      await servico.assente;
      expect(plugin.mostradas, hasLength(2));
      expect(plugin.noTelemovel, hasLength(1));
    });

    test('depois de fechado não escuta nem mostra mais', () async {
      pedidos.lista = [_pedido(estado: OrderStatus.preparing)];
      ligar();
      await servico.assente;
      servico.dispose();
      expect(pedidos.ouvintes, 0);
      pedidos.por([_pedido(estado: OrderStatus.onTheWay)]);
      await servico.assente;
      expect(plugin.mostradas, hasLength(1));
    });

    test('o sistema de avisos falha: a app não rebenta e tenta na próxima',
        () async {
      plugin.falhaAoMostrar = true;
      pedidos.lista = [_pedido(estado: OrderStatus.preparing)];
      ligar();
      await servico.assente;
      expect(plugin.mostradas, isEmpty);

      plugin.falhaAoMostrar = false;
      await servico.sincronizar();
      expect(plugin.mostradas, hasLength(1));
    });

    test('a hora mostrada mantém-se enquanto o estado não muda', () async {
      pedidos.lista = [_pedido(estado: OrderStatus.preparing)];
      ligar();
      await servico.assente;
      final primeira = plugin.mostradas.single.corpo;
      // 3 minutos depois, mesmo estado: a conta mexe, o aviso não.
      relogio = _agora.add(const Duration(minutes: 3));
      pedidos.por([_pedido(estado: OrderStatus.preparing)]);
      await servico.assente;
      expect(plugin.mostradas, hasLength(1));
      expect(plugin.mostradas.single.corpo, primeira);
    });

    test('toque no aviso: abre o seguimento do pedido certo', () async {
      pedidos.lista = [
        _pedido(id: 'p1', estado: OrderStatus.preparing),
        _pedido(id: 'p2', estado: OrderStatus.onTheWay),
      ];
      ligar();
      await servico.assente;
      await servico.abrirDoAviso('p2',
          tentativas: 2, espera: const Duration(milliseconds: 1));
      expect(abertos.map((o) => o.id), ['p2']);
      expect(recursos, isEmpty);
    });

    test('toque no aviso com o seguimento desse pedido já aberto: não abre outro',
        () async {
      pedidos.lista = [_pedido(id: 'p2', estado: OrderStatus.onTheWay)];
      ligar();
      await servico.assente;
      BarraPedidoAtivoEstado.pedidoAVer.value = 'p2';
      addTearDown(() => BarraPedidoAtivoEstado.pedidoAVer.value = null);
      await servico.abrirDoAviso('p2',
          tentativas: 2, espera: const Duration(milliseconds: 1));
      expect(abertos, isEmpty);
      expect(recursos, isEmpty);
    });

    test('toque no aviso de um pedido que a app ainda não tem: abre pelo servidor',
        () async {
      ligar();
      await servico.assente;
      await servico.abrirDoAviso('p5',
          tentativas: 2, espera: const Duration(milliseconds: 1));
      expect(abertos, isEmpty);
      expect(recursos, ['p5']);
    });
  });

  group('aviso de estado com a app fechada (push em segundo plano)', () {
    late _PluginFalso plugin;
    final meu = idDoAvisoDoPedido('p1');

    setUp(() {
      // A app aberta leu o interruptor ligado e guardou-o para o fundo.
      SharedPreferences.setMockInitialValues(
          <String, Object>{kChaveInterruptorGuardado: true});
      plugin = _PluginFalso();
      plugin.noTelemovel[meu] = ActiveNotification(
          id: meu,
          channelId: kCanalPedidoEcraBloqueado,
          title: 'A loja está a preparar',
          body: 'Chegada prevista: 12:40');
    });

    test('pedido entregue: tira o aviso mesmo com a app morta', () async {
      await atualizarAvisoVivoPeloPush(
          {'type': 'order_status', 'orderId': 'p1', 'status': 'delivered'},
          plugin: plugin);
      expect(plugin.retiradas, [meu]);
      expect(plugin.mostradas, isEmpty);
    });

    test('pedido cancelado: tira o aviso', () async {
      await atualizarAvisoVivoPeloPush(
          {'type': 'order_status', 'orderId': 'p1', 'status': 'cancelled'},
          plugin: plugin);
      expect(plugin.retiradas, [meu]);
    });

    test('cancelado por falta de estafeta (vem sem estado, com kind): tira',
        () async {
      // É assim que o servidor avisa (dispatch_cancel_expired_order, lido em
      // produção a 05/12/2026): type order_status + kind cancellation.
      await atualizarAvisoVivoPeloPush(
          {'type': 'order_status', 'orderId': 'p1', 'kind': 'cancellation'},
          plugin: plugin);
      expect(plugin.retiradas, [meu]);
      expect(plugin.mostradas, isEmpty);
    });

    test('os estados que o servidor avisa atualizam todos a barra', () async {
      // Lista do gatilho trg_push_cliente_fase_pedido (produção, 05/12/2026).
      const fases = {
        'preparing': 2,
        'readyForPickup': 3,
        'driverAccepted': 4,
        'pickedUp': 5,
        'onTheWay': 6,
      };
      for (final f in fases.entries) {
        plugin.mostradas.clear();
        await atualizarAvisoVivoPeloPush(
            {'type': 'order_status', 'orderId': 'p1', 'status': f.key},
            plugin: plugin);
        expect(plugin.mostradas.single.android!.progress, f.value,
            reason: f.key);
      }
    });

    test('estado novo: atualiza o aviso que lá está, em silêncio, e mantém a hora',
        () async {
      await atualizarAvisoVivoPeloPush(
          {'type': 'order_status', 'orderId': 'p1', 'status': 'onTheWay'},
          plugin: plugin);
      final m = plugin.mostradas.single;
      expect(m.id, meu);
      expect(m.titulo, 'O estafeta vai a caminho');
      expect(m.corpo, 'Chegada prevista: 12:40');
      expect(m.android!.progress, 6);
      expect(m.android!.onlyAlertOnce, isTrue);
      expect(m.android!.ongoing, isTrue);
      expect(plugin.retiradas, isEmpty);
    });

    test('sem aviso no telemóvel não cria um (o interruptor pode estar desligado)',
        () async {
      plugin.noTelemovel.clear();
      // Há outros avisos no telemóvel (outro canal, e o aviso de OUTRO pedido):
      // nenhum deles conta como "o aviso deste pedido".
      plugin.noTelemovel[777] =
          const ActiveNotification(id: 777, channelId: 'bora_orders');
      plugin.noTelemovel[meu] =
          ActiveNotification(id: meu, channelId: 'bora_orders');
      final outro = idDoAvisoDoPedido('p2');
      plugin.noTelemovel[outro] =
          ActiveNotification(id: outro, channelId: kCanalPedidoEcraBloqueado);
      await atualizarAvisoVivoPeloPush(
          {'type': 'order_status', 'orderId': 'p1', 'status': 'onTheWay'},
          plugin: plugin);
      expect(plugin.mostradas, isEmpty);
    });

    test('ir buscar com a app fechada: a barra continua com 4 passos',
        () async {
      plugin.noTelemovel[meu] = ActiveNotification(
          id: meu,
          channelId: kCanalPedidoEcraBloqueado,
          title: 'A loja está a preparar',
          body: 'Pronto às 12:40',
          payload: cargaDoAvisoVivo('p1', levantar: true));
      await atualizarAvisoVivoPeloPush(
          {'type': 'order_status', 'orderId': 'p1', 'status': 'preparing'},
          plugin: plugin);
      var m = plugin.mostradas.single;
      expect(m.android!.maxProgress, 4, reason: 'ir buscar tem 4 passos');
      expect(m.corpo, 'Pronto às 12:40', reason: 'a hora fica a que estava');
      expect(tipoDaCargaDoAviso(m.payload).levantar, isTrue,
          reason: 'o tipo passa para a carga seguinte');

      plugin.mostradas.clear();
      await atualizarAvisoVivoPeloPush(
          {'type': 'order_status', 'orderId': 'p1', 'status': 'readyForPickup'},
          plugin: plugin);
      m = plugin.mostradas.single;
      expect(m.android!.maxProgress, 4);
      expect(m.android!.progress, 3);
      expect(m.corpo, 'Toca para veres o código de levantamento');
    });

    test('compras com a app fechada: títulos de compras e 7 passos', () async {
      plugin.noTelemovel[meu] = ActiveNotification(
          id: meu,
          channelId: kCanalPedidoEcraBloqueado,
          title: 'Pedido recebido',
          body: 'Chegada prevista: 12:40',
          payload: cargaDoAvisoVivo('p1', compras: true));
      await atualizarAvisoVivoPeloPush(
          {'type': 'order_status', 'orderId': 'p1', 'status': 'driverAccepted'},
          plugin: plugin);
      final m = plugin.mostradas.single;
      expect(m.titulo, 'O estafeta vai às compras');
      expect(m.android!.maxProgress, 7);
      expect(m.corpo, 'Chegada prevista: 12:40');
      expect(tipoDaCargaDoAviso(m.payload).compras, isTrue);
    });

    test('entrega normal: a carga diz que não é ir buscar nem compras',
        () async {
      plugin.noTelemovel[meu] = ActiveNotification(
          id: meu,
          channelId: kCanalPedidoEcraBloqueado,
          title: 'A loja está a preparar',
          body: 'Chegada prevista: 12:40',
          payload: cargaDoAvisoVivo('p1'));
      await atualizarAvisoVivoPeloPush(
          {'type': 'order_status', 'orderId': 'p1', 'status': 'driverAccepted'},
          plugin: plugin);
      final m = plugin.mostradas.single;
      expect(m.titulo, 'Estafeta a caminho da loja');
      expect(m.android!.maxProgress, 7);
    });

    test('interruptor desligado no painel: o push tira o aviso em vez de o mostrar',
        () async {
      SharedPreferences.setMockInitialValues(
          <String, Object>{kChaveInterruptorGuardado: false});
      await atualizarAvisoVivoPeloPush(
          {'type': 'order_status', 'orderId': 'p1', 'status': 'onTheWay'},
          plugin: plugin);
      expect(plugin.mostradas, isEmpty);
      expect(plugin.retiradas, [meu]);

      // O mesmo com o valor dado diretamente.
      plugin.retiradas.clear();
      plugin.noTelemovel[meu] =
          ActiveNotification(id: meu, channelId: kCanalPedidoEcraBloqueado);
      await atualizarAvisoVivoPeloPush(
          {'type': 'order_status', 'orderId': 'p1', 'status': 'pickedUp'},
          plugin: plugin,
          ligado: () async => false);
      expect(plugin.mostradas, isEmpty);
      expect(plugin.retiradas, [meu]);
    });

    test('sem saber o interruptor: não mostra nada novo', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await atualizarAvisoVivoPeloPush(
          {'type': 'order_status', 'orderId': 'p1', 'status': 'onTheWay'},
          plugin: plugin);
      expect(plugin.mostradas, isEmpty);
      await atualizarAvisoVivoPeloPush(
          {'type': 'order_status', 'orderId': 'p1', 'status': 'onTheWay'},
          plugin: plugin,
          ligado: () async => throw StateError('sem leitura'));
      expect(plugin.mostradas, isEmpty);
      // Entregue tira sempre, saiba-se ou não o interruptor.
      await atualizarAvisoVivoPeloPush(
          {'type': 'order_status', 'orderId': 'p1', 'status': 'delivered'},
          plugin: plugin);
      expect(plugin.retiradas, [meu]);
    });

    test('a carga do aviso ilegível ou antiga não rebenta', () {
      expect(tipoDaCargaDoAviso(null), (levantar: null, compras: null));
      expect(tipoDaCargaDoAviso('{lixo'), (levantar: null, compras: null));
      expect(
          tipoDaCargaDoAviso(jsonEncode(
              {'type': kTipoPedidoEcraBloqueado, 'orderId': 'p1'})),
          (levantar: null, compras: null));
    });

    test('outros avisos (conversa, promoções) não mexem em nada', () async {
      await atualizarAvisoVivoPeloPush(
          {'type': 'chat', 'orderId': 'p1', 'status': 'delivered'},
          plugin: plugin);
      await atualizarAvisoVivoPeloPush({'type': 'order_status', 'orderId': 'p1'},
          plugin: plugin);
      await atualizarAvisoVivoPeloPush(
          {'type': 'order_status', 'orderId': 'p1', 'status': 'inventado'},
          plugin: plugin);
      expect(plugin.retiradas, isEmpty);
      expect(plugin.mostradas, isEmpty);
    });
  });

  group('interruptor, painel, SQL e ligações', () {
    tearDown(() => InterruptoresApp.instance.esquecer());

    test('nasce DESLIGADO na app e liga pelo painel', () async {
      expect(InterruptoresApp.pedidoEcraBloqueado,
          'feature_pedido_ecra_bloqueado');
      InterruptoresApp.instance.definirParaTeste({});
      expect(
          await InterruptoresApp.instance
              .ligado(InterruptoresApp.pedidoEcraBloqueado),
          isFalse);
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.pedidoEcraBloqueado: true});
      expect(
          await InterruptoresApp.instance
              .ligado(InterruptoresApp.pedidoEcraBloqueado),
          isTrue);
    });

    test('o painel "Definições da plataforma" deixa ligar e desligar', () {
      expect(kInterruptoresApp, contains('feature_pedido_ecra_bloqueado'));
    });

    test('o SQL proposto cria o interruptor DESLIGADO, sem pisar o que lá estiver',
        () {
      final sql = File(
              'supabase/migrations/PROPOSTA_20261205_nota90_b11_pedido_ecra_bloqueado.sql')
          .readAsStringSync();
      expect(sql, contains("('feature_pedido_ecra_bloqueado', 'false'::jsonb,"));
      expect(sql, contains("'cliente')"));
      expect(sql, contains('on conflict (key) do nothing'));
      // Só o interruptor: nada de dinheiro nem de tabelas protegidas.
      final corpo = sql
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('--'))
          .join('\n')
          .toLowerCase();
      for (final proibido in [
        'update ',
        'delete ',
        'orders',
        'wallets',
        'ledger_entries',
        'bora_tokens',
        'drivers',
      ]) {
        expect(corpo.contains(proibido), isFalse, reason: proibido);
      }
    });

    test('o serviço é criado no main.dart depois do armazém de pedidos', () {
      final main = File('lib/main.dart').readAsStringSync();
      final armazem = main.indexOf('ChangeNotifierProxyProvider3<AuthStore, '
          'DriverStore, RestaurantStore,');
      final servico = main.indexOf(
          'ProxyProvider2<AuthStore, OrderStore, PedidoEcraBloqueadoService>');
      expect(armazem, greaterThan(0));
      expect(servico, greaterThan(armazem),
          reason: 'os providers vão por ordem de dependência');
    });

    test('o toque no aviso está ligado, com a app aberta e a frio', () {
      final ns =
          File('lib/services/notification_service.dart').readAsStringSync();
      expect(
          RegExp(r"data\['type'\] == kTipoPedidoEcraBloqueado\b")
              .allMatches(ns)
              .length,
          greaterThanOrEqualTo(2),
          reason: 'um no toque com a app viva, outro no arranque a frio');
      expect(ns, contains('atualizarAvisoVivoPeloPush('));
    });

    test('o armazém de pedidos (zona protegida) não foi tocado por este bloco',
        () {
      final store = File('lib/stores/order_store.dart').readAsStringSync();
      expect(store.contains('PedidoEcraBloqueado'), isFalse);
      expect(store.contains('pedido_ecra_bloqueado'), isFalse);
    });
  });
}
