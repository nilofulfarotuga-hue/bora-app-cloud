// Missão seguir-so-apos-compra (24/12/2026, regra do Danilo).
//
// Em loja NÃO parceira em que o estafeta faz a compra (restaurante ou
// mercado/loja), o cliente só acompanha o estafeta depois de a compra estar
// finalizada (is_purchase_finalized). Até lá, mesmo com o estafeta aceite,
// vê sempre "Em preparação": sem posição, sem hora de chegada pelo estafeta,
// sem "estafeta a caminho" na barra, no ecrã bloqueado nem na partilha.
// Parceiros e Favores ficam como estavam. Os três cenários pedidos:
//   1. não parceiro ANTES da compra  → escondido;
//   2. não parceiro DEPOIS da compra → seguimento normal;
//   3. parceiro                      → sem mudança.
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/services/cliente_viagem_eta.dart';
import 'package:bora_app/services/order_eta_service.dart';
import 'package:bora_app/services/pedido_ecra_bloqueado.dart';
import 'package:bora_app/widgets/barra_pedido_ativo.dart';
import 'package:bora_app/widgets/partilhar_seguimento.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const loja = LatLng(40.5000, -7.2600);
  const cliente = LatLng(40.5200, -7.2600); // ~2,2 km da loja
  const estafetaNaLoja = LatLng(40.5003, -7.2600); // ~30 m da loja
  const estafetaLonge = LatLng(40.4500, -7.2600); // ~5,5 km da loja
  final agora = DateTime(2026, 12, 24, 12, 0);

  setUp(() {
    OrderEtaService.avgSpeedKmh = 30;
    ClienteViagemEta.limparParaTeste();
  });

  OrderModel pedido({
    required bool parceiro,
    required bool compraFechada,
    OrderStatus status = OrderStatus.driverAccepted,
    OrderServiceType tipo = OrderServiceType.restaurant,
    bool comPosicaoGravada = false,
  }) =>
      OrderModel(
        id: 'p-seguir',
        total: 20,
        serviceType: tipo,
        status: status,
        isPartnerStore: parceiro,
        isPurchaseFinalized: compraFechada,
        assignedDriverId: 'estafeta-1',
        pickupLocation: loja,
        destination: cliente,
        vendorName: 'Mercado X',
        driverLat: comPosicaoGravada ? estafetaNaLoja.latitude : null,
        driverLng: comPosicaoGravada ? estafetaNaLoja.longitude : null,
      );

  group('regra única no modelo (clientCanSeeDriver / clientVisibleStatus)', () {
    test('não parceiro, compra por fazer: escondido e estado "preparing"', () {
      for (final tipo in [
        OrderServiceType.restaurant,
        OrderServiceType.storeShopping,
      ]) {
        final o = pedido(parceiro: false, compraFechada: false, tipo: tipo);
        expect(o.driverBuysForClient, isTrue, reason: '$tipo');
        expect(o.clientCanSeeDriver, isFalse, reason: '$tipo');
        expect(o.clientVisibleStatus, OrderStatus.preparing, reason: '$tipo');
      }
    });

    test('não parceiro, compra finalizada: seguimento normal', () {
      final o = pedido(parceiro: false, compraFechada: true);
      expect(o.clientCanSeeDriver, isTrue);
      expect(o.clientVisibleStatus, OrderStatus.driverAccepted);
      final aCaminho = pedido(
          parceiro: false, compraFechada: true, status: OrderStatus.onTheWay);
      expect(aCaminho.clientVisibleStatus, OrderStatus.onTheWay);
    });

    test('parceiro: nunca muda, mesmo sem compra finalizada', () {
      final o = pedido(parceiro: true, compraFechada: false);
      expect(o.driverBuysForClient, isFalse);
      expect(o.clientCanSeeDriver, isTrue);
      expect(o.clientVisibleStatus, OrderStatus.driverAccepted);
    });

    test('Favores (errand, carryGroceries, sendPackage) e takeaway ficam como estão', () {
      for (final tipo in [
        OrderServiceType.errand,
        OrderServiceType.carryGroceries,
        OrderServiceType.sendPackage,
        OrderServiceType.takeaway,
      ]) {
        final o = pedido(parceiro: false, compraFechada: false, tipo: tipo);
        expect(o.driverBuysForClient, isFalse, reason: '$tipo');
        expect(o.clientCanSeeDriver, isTrue, reason: '$tipo');
        expect(o.clientVisibleStatus, OrderStatus.driverAccepted, reason: '$tipo');
      }
    });

    test('já recolhido ou a caminho: o estafeta vê-se mesmo sem a bandeira da compra (pedido antigo)', () {
      for (final s in [OrderStatus.pickedUp, OrderStatus.onTheWay]) {
        final o = pedido(parceiro: false, compraFechada: false, status: s);
        expect(o.clientCanSeeDriver, isTrue, reason: '$s');
        expect(o.clientVisibleStatus, s, reason: '$s');
      }
    });

    test('a regra só troca o driverAccepted; os outros estados passam iguais', () {
      for (final s in [
        OrderStatus.created,
        OrderStatus.preparing,
        OrderStatus.callingDriver,
        OrderStatus.delivered,
        OrderStatus.cancelled,
      ]) {
        final o = pedido(parceiro: false, compraFechada: false, status: s);
        expect(o.clientVisibleStatus, s, reason: '$s');
      }
    });

    test('fromSupabase lê is_partner_store e is_purchase_finalized para a regra', () {
      final o = OrderModel.fromSupabase({
        'id': 'p-db',
        'total': 12.5,
        'service_type': 'storeShopping',
        'status': 'driverAccepted',
        'is_partner_store': false,
        'is_purchase_finalized': false,
        'payment_method': 'cash',
        'created_at': '2026-12-24T11:00:00Z',
        'items': <dynamic>[],
      });
      expect(o.clientCanSeeDriver, isFalse);
      final depois = OrderModel.fromSupabase({
        'id': 'p-db',
        'total': 12.5,
        'service_type': 'storeShopping',
        'status': 'driverAccepted',
        'is_partner_store': false,
        'is_purchase_finalized': true,
        'payment_method': 'cash',
        'created_at': '2026-12-24T11:00:00Z',
        'items': <dynamic>[],
      });
      expect(depois.clientCanSeeDriver, isTrue);
    });
  });

  group('hora de chegada (OrderEtaService) não usa o estafeta escondido', () {
    test('antes da compra: a conta é a de "sem estafeta", ignora a posição viva', () {
      final escondido = pedido(parceiro: false, compraFechada: false);
      final semEstafeta = pedido(
          parceiro: false, compraFechada: false, status: OrderStatus.preparing);
      // Posição viva do estafeta longe da loja: se contasse, o tempo subia.
      final comPos = OrderEtaService.minutesRemaining(escondido,
          driverPos: estafetaLonge, now: agora);
      final semPos = OrderEtaService.minutesRemaining(semEstafeta, now: agora);
      expect(comPos, semPos);
      // Nem a posição gravada na linha do pedido conta.
      final gravada = pedido(
          parceiro: false, compraFechada: false, comPosicaoGravada: true);
      expect(OrderEtaService.minutesRemaining(gravada, now: agora), semPos);
      // "Estafeta já chegou" nunca aparece antes da compra.
      expect(
          OrderEtaService.estafetaNaRecolha(escondido,
              driverPos: estafetaNaLoja),
          isFalse);
    });

    test('depois da compra: a posição viva volta a contar', () {
      final visivel = pedido(parceiro: false, compraFechada: true);
      final perto = OrderEtaService.minutesRemaining(visivel,
          driverPos: estafetaNaLoja, now: agora)!;
      final longe = OrderEtaService.minutesRemaining(visivel,
          driverPos: estafetaLonge, now: agora)!;
      expect(longe, greaterThan(perto));
      expect(
          OrderEtaService.estafetaNaRecolha(visivel, driverPos: estafetaNaLoja),
          isTrue);
    });

    test('parceiro: igual ao que era (posição conta logo ao aceitar)', () {
      final parceiro = pedido(parceiro: true, compraFechada: false);
      final perto = OrderEtaService.minutesRemaining(parceiro,
          driverPos: estafetaNaLoja, now: agora)!;
      final longe = OrderEtaService.minutesRemaining(parceiro,
          driverPos: estafetaLonge, now: agora)!;
      expect(longe, greaterThan(perto));
      expect(
          OrderEtaService.estafetaNaRecolha(parceiro, driverPos: estafetaNaLoja),
          isTrue);
    });

    test('mercado (storeShopping): o intervalo de compra não soma a viagem do estafeta escondido', () {
      final escondido = pedido(
          parceiro: false,
          compraFechada: false,
          tipo: OrderServiceType.storeShopping);
      final janelaEscondido =
          OrderEtaService.shoppingWindowMinutes(escondido, driverPos: estafetaLonge)!;
      final semEstafeta = pedido(
          parceiro: false,
          compraFechada: false,
          tipo: OrderServiceType.storeShopping,
          status: OrderStatus.preparing);
      final janelaSem = OrderEtaService.shoppingWindowMinutes(semEstafeta)!;
      expect(janelaEscondido, janelaSem);
      // Depois da compra fechada o pedido já vai em pickedUp/onTheWay: a janela
      // de compra deixa de ser a conta (já não é "compra em curso").
      final depois = pedido(
          parceiro: false,
          compraFechada: true,
          tipo: OrderServiceType.storeShopping,
          status: OrderStatus.pickedUp);
      expect(OrderEtaService.label(depois, driverPos: estafetaNaLoja),
          startsWith('Chega em'));
    });
  });

  group('viagem do estafeta (RPC cliente_viagem_do_pedido) só depois da compra', () {
    test('antes da compra não se pede a viagem; depois e no parceiro pede-se', () {
      expect(viagemContaParaOPedido(pedido(parceiro: false, compraFechada: false)),
          isFalse);
      expect(viagemContaParaOPedido(pedido(parceiro: false, compraFechada: true)),
          isTrue);
      expect(viagemContaParaOPedido(pedido(parceiro: true, compraFechada: false)),
          isTrue);
    });
  });

  group('barra do pedido ativo', () {
    test('antes da compra diz "a preparar", nunca "estafeta"', () {
      final mercado = tituloDoEstado(
          pedido(
              parceiro: false,
              compraFechada: false,
              tipo: OrderServiceType.storeShopping),
          agora: agora);
      expect(mercado, 'A preparar o teu pedido');
      final restaurante = tituloDoEstado(
          pedido(parceiro: false, compraFechada: false),
          agora: agora);
      expect(restaurante, 'A loja está a preparar');
      expect(mercado.toLowerCase(), isNot(contains('estafeta')));
      expect(restaurante.toLowerCase(), isNot(contains('estafeta')));
    });

    test('depois da compra e no parceiro: as palavras de sempre', () {
      expect(
          tituloDoEstado(
              pedido(
                  parceiro: false,
                  compraFechada: true,
                  tipo: OrderServiceType.storeShopping),
              agora: agora),
          'O estafeta vai às compras');
      expect(
          tituloDoEstado(pedido(parceiro: true, compraFechada: false),
              agora: agora),
          'Estafeta a caminho da loja');
    });
  });

  group('aviso no ecrã bloqueado', () {
    test('antes da compra fica no passo "a preparar" (2 de 7)', () {
      final aviso = avisoDoPedido(
          pedido(parceiro: false, compraFechada: false),
          agora: agora)!;
      expect(aviso.passo, 2);
      expect(aviso.titulo.toLowerCase(), isNot(contains('estafeta')));
    });

    test('depois da compra e no parceiro: passo do estafeta (4 de 7)', () {
      expect(
          avisoDoPedido(pedido(parceiro: false, compraFechada: true),
                  agora: agora)!
              .passo,
          4);
      expect(
          avisoDoPedido(pedido(parceiro: true, compraFechada: false),
                  agora: agora)!
              .passo,
          4);
    });
  });

  group('partilhar o seguimento (texto)', () {
    test('antes da compra o estado partilhado é "a preparar"', () {
      final texto = textoPartilhaSeguimento(
          pedido(parceiro: false, compraFechada: false),
          minutos: null,
          agora: agora);
      expect(texto, contains(OrderStatus.preparing.label));
      expect(texto.toLowerCase(), isNot(contains('estafeta')));
    });

    test('depois da compra e no parceiro: o estado real', () {
      expect(
          textoPartilhaSeguimento(pedido(parceiro: false, compraFechada: true),
              minutos: null, agora: agora),
          contains(OrderStatus.driverAccepted.label));
      expect(
          textoPartilhaSeguimento(pedido(parceiro: true, compraFechada: false),
              minutos: null, agora: agora),
          contains(OrderStatus.driverAccepted.label));
    });
  });
}
