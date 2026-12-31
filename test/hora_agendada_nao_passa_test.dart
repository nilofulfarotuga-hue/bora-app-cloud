// Missão favor-agendado-2026-12-31, etapa 1.
//
// Um pedido no Pingo Doce agendado para as 15:30 (cartão) demorou quase 5
// minutos a nascer. A app limpou os itens mas não a hora marcada, e o Favor
// feito a seguir saiu com "Pedido AGENDADO para…" na nota (7b0be608). Um
// segundo pedido na mesma loja sairia mesmo agendado sem o cliente escolher.
//
// Prova-se, com o servidor trocado pelas portas de mentira do teste do agendar:
//  * cartão com o pedido a demorar (`orderId == null`): a hora vai-se embora,
//    e nem um Favor nem outro pedido na mesma loja a apanham;
//  * o Favor não herda loja nem hora, mesmo de um carrinho que não foi pago;
//  * MB WAY à espera mantém a hora; agendado normal continua igual;
//  * quem saiu do ecrã durante a espera e já tem outro carrinho não o perde.
import 'dart:io';

import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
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

const _marcaHora = 'preparar:continente:2026-11-03T10:00:00.000Z';
const _semHora = 'preparar:continente:null';

void fazFavor(CartStore c) => c.configureErrandSession(
      description: 'Ir aos correios',
      location: 'CTT Guarda',
      locationCoords: const LatLng(40.5373, -7.2680),
      dropoff: const LatLng(40.5400, -7.2700),
      speed: 'normal',
      hasPurchase: false,
      estimatedCents: 0,
      quote: const {},
      distanceKm: 2.0,
    );

/// O cliente volta a entrar na mesma loja, no mesmo carrinho da app.
void voltaAoContinente(CartStore c) => c.configureSession(
      serviceType: OrderServiceType.storeShopping,
      isPartnerStore: false,
      vendorName: 'Continente',
      vendorRestaurantId: 'continente',
      pickupLocation: const LatLng(40.5373, -7.2676),
      deliveryLocation: const LatLng(40.5420, -7.2700),
      dropoffStreet: 'Rua do Comércio 1',
      dropoffCity: 'Guarda',
    );

/// Pedido agendado no Continente, com o rascunho do cartão já criado.
Future<CartStore> cartaoAgendado(List<String> log, {ServidorFalso? api}) async {
  await servidor(api ?? ServidorFalso(),
      MarcacaoFalsa(log, horaGravada: janela.instante));
  final c = await carrinhoDoContinente();
  c.addItem(leite());
  estado.escolher('continente', janela);
  expect(c.notaDaHoraMarcada, isNotNull);
  expect(await c.startCardPaymentDraft(OrderStoreFalso(log)), isNotNull);
  expect(log, [_marcaHora, 'startCardPaymentDraft']);
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));
  tearDown(() => estado.reporParaTeste(ServidorFalso(ligado: false)));

  group('cartão pago e o pedido a demorar a nascer', () {
    test('a hora e os itens vão-se embora', () async {
      final c = await cartaoAgendado(<String>[]);

      await c.fecharPedidoDoCartao();

      expect(c.items, isEmpty);
      expect(estado.escolha, isNull);
      expect(c.notaDaHoraMarcada, isNull);
    });

    test('seguido de um Favor: sem loja, sem hora e sem a frase na nota',
        () async {
      final c = await cartaoAgendado(<String>[]);
      await c.fecharPedidoDoCartao();

      fazFavor(c);

      expect(c.serviceType, OrderServiceType.errand);
      expect(c.vendorRestaurantId, isNull);
      expect(c.notaDaHoraMarcada, isNull);
      expect(estado.escolha, isNull);
    });

    test('seguido de outro pedido na MESMA loja: sai "para agora"', () async {
      final log = <String>[];
      final c = await cartaoAgendado(log);
      await c.fecharPedidoDoCartao();
      log.clear();

      voltaAoContinente(c);
      c.addItem(leite());
      expect(c.notaDaHoraMarcada, isNull);
      expect(await c.startCardPaymentDraft(OrderStoreFalso(log)), isNotNull);

      expect(log, [_semHora, 'startCardPaymentDraft']);
    });
  });

  group('o Favor não herda nada do carrinho anterior', () {
    test('carrinho agendado que não chegou a ser pago', () async {
      await servidor(ServidorFalso(), MarcacaoFalsa(<String>[]));
      final c = await carrinhoDoContinente(fechada: true);
      c.addItem(leite());
      estado.escolher('continente', janela);
      expect(c.notaDaHoraMarcada, isNotNull);

      fazFavor(c);

      expect(c.vendorRestaurantId, isNull);
      expect(estado.escolha, isNull);
      expect(c.notaDaHoraMarcada, isNull);
    });
  });

  group('o que não pode mudar', () {
    test('cartão agendado que nasce logo: fica com a hora e limpa no fim',
        () async {
      final log = <String>[];
      final api = ServidorFalso();
      final c = await cartaoAgendado(log, api: api);

      await c.fecharPedidoDoCartao(orderId: 'pedido-1');

      expect(log.last, 'hora:pedido-1');
      expect(api.gravados, isEmpty, reason: 'o servidor já tinha a hora');
      expect(c.items, isEmpty);
      expect(estado.escolha, isNull);
    });

    test('pagamento cancelado ou recusado: o carrinho e a hora ficam',
        () async {
      final log = <String>[];
      final c = await cartaoAgendado(log);
      log.clear();

      expect(c.items, hasLength(1));
      expect(estado.escolhaPara('continente'), isTrue);
      expect(await c.startCardPaymentDraft(OrderStoreFalso(log)), isNotNull);
      expect(log, [_marcaHora, 'startCardPaymentDraft']);
    });

    test('MB WAY à espera: a hora e a frase ficam para a 2.ª tentativa',
        () async {
      final log = <String>[];
      await servidor(
          ServidorFalso(), MarcacaoFalsa(log, horaGravada: janela.instante));
      final c = await carrinhoDoContinente();
      c.addItem(leite());
      estado.escolher('continente', janela);

      expect(
          await c.finishOrder(OrderStoreFalso(log),
              paymentMethod: PaymentMethod.mbway,
              paymentStatus: PaymentStatus.pending,
              manterCarrinho: true),
          isTrue);

      expect(c.items, hasLength(1));
      expect(estado.escolha, janela);
      expect(c.notaDaHoraMarcada, isNotNull);
    });
  });

  group('saiu do ecrã durante a espera do cartão', () {
    test('mesmo carrinho: limpa-se', () async {
      final c = await cartaoAgendado(<String>[]);
      final marca = c.marcaDoCarrinho;

      await c.fecharPedidoDoCartao(orderId: 'pedido-1', marca: marca);

      expect(c.items, isEmpty);
      expect(estado.escolha, isNull);
    });

    test('já tem outro carrinho: não se mexe nele', () async {
      final log = <String>[];
      final c = await cartaoAgendado(log);
      final marca = c.marcaDoCarrinho;
      c.addItem(leite());
      final antes = c.marcaDoCarrinho;
      log.clear();

      await c.fecharPedidoDoCartao(orderId: 'pedido-1', marca: marca);

      expect(c.marcaDoCarrinho, antes);
      expect(c.items, isNotEmpty);
      expect(estado.escolha, janela);
      expect(log, isEmpty, reason: 'a hora nova não é do pedido antigo');
    });
  });

  // O ecrã do pagamento fala com o Stripe e não se monta num teste: guarda-se
  // aqui que ele fecha o cartão pela porta certa.
  test('o ecrã de pagamento nunca limpa só o carrinho', () {
    final ecra =
        File('lib/screens/payment_method_screen.dart').readAsStringSync();
    expect(ecra, isNot(contains('.clearCart();')));
    expect(ecra, isNot(contains('notaParaLoja(')));
    expect('fecharPedidoDoCartao('.allMatches(ecra), hasLength(3));
  });
}
