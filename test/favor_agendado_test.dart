// Missão favor-agendado-2026-12-31, etapa 2 (ordem do Danilo): o Favor pode ser
// agendado e só chama o estafeta perto da hora marcada.
//
// Do lado da app prova-se: a hora do Favor é marcada no servidor ANTES de o
// pedido nascer (com `__favor__` no lugar da loja), a frase segue na nota, um
// Favor "agora" apaga a marcação velha, e nada passa para a compra seguinte.
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/services/agendar_pedido.dart';
import 'package:bora_app/services/agendar_pedido_service.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:bora_app/widgets/agendar_pedido_seletor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'agendar_mercados_test.dart'
    show
        MarcacaoFalsa,
        OrderStoreFalso,
        ServidorFalso,
        carrinhoDoContinente,
        estado,
        janela,
        leite,
        servidor;
import 'hora_agendada_nao_passa_test.dart' show fazFavor;

const _marca = 'preparar:$kLojaFavor:2026-11-03T10:00:00.000Z';
const _agora = 'preparar:$kLojaFavor:null';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));
  tearDown(() => estado.reporParaTeste(ServidorFalso(ligado: false)));

  test('Favor agendado no cartão: marca a hora antes, leva a frase e limpa',
      () async {
    final log = <String>[];
    await servidor(
        ServidorFalso(), MarcacaoFalsa(log, horaGravada: janela.instante));
    final c = CartStore();
    estado.escolher(kLojaFavor, janela);
    fazFavor(c);

    expect(c.notaDaHoraMarcada, 'Pedido AGENDADO para ter 03/11, 10:00–10:30');
    expect(await c.startCardPaymentDraft(OrderStoreFalso(log)), isNotNull);
    expect(log, [_marca, 'startCardPaymentDraft']);

    await c.fecharPedidoDoCartao(orderId: 'pedido-1');
    expect(estado.escolha, isNull);
  });

  test('Favor agendado em dinheiro: marca, cria e confirma a hora', () async {
    final log = <String>[];
    final api = ServidorFalso();
    await servidor(api, MarcacaoFalsa(log, horaGravada: janela.instante));
    final c = CartStore();
    estado.escolher(kLojaFavor, janela);
    fazFavor(c);

    expect(
        await c.finishOrder(OrderStoreFalso(log),
            paymentMethod: PaymentMethod.cash,
            paymentStatus: PaymentStatus.paid),
        isTrue);
    expect(log, [_marca, 'createOrder', 'hora:pedido-1']);
    expect(api.gravados, isEmpty);
    expect(estado.escolha, isNull);
  });

  test('Favor "agora": sem frase e sem hora, e apaga marcação velha', () async {
    final log = <String>[];
    await servidor(ServidorFalso(), MarcacaoFalsa(log));
    final c = CartStore();
    fazFavor(c);

    expect(c.notaDaHoraMarcada, isNull);
    expect(await c.startCardPaymentDraft(OrderStoreFalso(log)), isNotNull);
    expect(log, [_agora, 'startCardPaymentDraft']);
  });

  test('hora recusada pelo servidor: o Favor não é criado', () async {
    final log = <String>[];
    await servidor(
        ServidorFalso(), MarcacaoFalsa(log, erro: 'schedule_window_invalid'));
    final c = CartStore();
    estado.escolher(kLojaFavor, janela);
    fazFavor(c);

    expect(await c.startCardPaymentDraft(OrderStoreFalso(log)), isNull);
    expect(c.erroAgendamento, 'schedule_window_invalid');
    expect(log, [_marca]);
  });

  test('a hora de um Favor nunca serve a uma loja', () async {
    await servidor(ServidorFalso(), MarcacaoFalsa(<String>[]));
    estado.escolher(kLojaFavor, janela);
    final c = await carrinhoDoContinente();
    c.addItem(leite());
    expect(c.notaDaHoraMarcada, isNull);
  });

  testWidgets('seletor do Favor: começa em "agora", avisa e marca', (t) async {
    t.view.physicalSize = const Size(1200, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final e = AgendarPedidoEstado.paraTeste(ServidorFalso());
    await e.carregarConfig(forcar: true);
    final modos = <bool>[];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AgendarPedidoSeletor(
          restaurantId: kLojaFavor,
          horas: kHorarioFavor,
          lojaFechadaAgora: false,
          aoMudarModo: modos.add,
          estado: e,
          relogio: () => DateTime.utc(2026, 11, 2, 10),
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('agendar-dias')), findsNothing);

    await t.tap(find.text('Agendar'));
    await t.pumpAndSettle();
    expect(modos, [true]);
    expect(find.byKey(const Key('agendar-falta')), findsOneWidget);

    await t.tap(find.text('10:30–11:00'));
    await t.pumpAndSettle();
    expect(e.escolhaPara(kLojaFavor), isTrue);

    await t.tap(find.text('Entregar agora'));
    await t.pumpAndSettle();
    expect(modos, [true, false]);
    expect(e.escolha, isNull);
  });
}
