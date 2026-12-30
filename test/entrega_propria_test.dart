// ovos-entrega-propria (16/12/2026): a loja Ovos Fulfaro entrega ela própria,
// dentro de horários (10h–12h, 14h–16h, 18h–20h), nunca se chama estafeta.
//
// Sem rede: o horário de um pedido e os textos do cliente ("Entrega entre as
// 14h e as 16h", "O teu pedido saiu para entrega"), a faixa da loja, o modelo
// da loja com `entrega_propria`, e o ecrã "Entregas próprias" do painel
// (hoje/amanhã por horário, telefone, morada, rota, "A caminho", "Entregue").
// A regra de servidor (nenhum caminho chama estafeta) prova-se em Postgres de
// memória: docs/missoes/ovos-entrega-propria-2026-12-16/prova_pglite.mjs.
import 'dart:io';

import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/screens/admin/admin_entregas_proprias_screen.dart';
import 'package:bora_app/services/entrega_propria.dart';
import 'package:bora_app/services/entrega_propria_localizacao.dart';
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:bora_app/widgets/entrega_propria_aviso.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

OrderModel _pedido({OrderStatus status = OrderStatus.preparing, DateTime? quando}) => OrderModel(
      id: 'ovo-1',
      total: 15.89,
      serviceType: OrderServiceType.restaurant,
      status: status,
      isPartnerStore: true,
      vendorName: 'Ovos Fulfaro',
      restaurantId: 'ovos-frescos-guarda',
      scheduledFor: quando ?? DateTime.utc(2026, 12, 16, 14, 0),
    );

Map<String, dynamic> _pedidoJson(String id, String status, String hora, {String? nome, String? morada, String pagamento = 'cash'}) => {
      'id': id,
      'restaurant_id': 'ovos-frescos-guarda',
      'loja': 'Ovos Fulfaro',
      'status': status,
      'scheduled_for': '2026-12-16T$hora:00+00:00',
      'created_at': '2026-12-14T11:42:34+00:00',
      'janela': {'nome': hora.startsWith('1') && hora.compareTo('13') < 0 ? 'Manhã' : (hora.compareTo('17') < 0 ? 'Tarde' : 'Noite'),
                 'inicio': hora.compareTo('13') < 0 ? '10:00' : (hora.compareTo('17') < 0 ? '14:00' : '18:00'),
                 'fim': hora.compareTo('13') < 0 ? '12:00' : (hora.compareTo('17') < 0 ? '16:00' : '20:00')},
      'customer_name': nome ?? 'Ines Monteiro',
      'client_phone': '+351926187750',
      'dropoff_address': morada ?? 'Rua dos Amores B1, Guarda, Portugal, b1 reschao esq',
      'dropoff_lat': 40.53,
      'dropoff_lng': -7.26,
      'items': [
        {'name': 'Ovos grandes (classe L) — 60 ovos', 'quantity': 1, 'price': 14.9},
      ],
      'total': 15.89,
      'cash_total_due': 15.89,
      'payment_method': pagamento,
      'payment_status': pagamento == 'cash' ? 'pending' : 'paid',
      'delivered_at': null,
      'is_test': false,
    };

class _Api implements EntregasPropriasApi {
  _Api(this.resposta);
  Map<String, dynamic> resposta;
  final marcados = <(String, String)>[];
  Map<String, dynamic> respostaMarcar = const {'ok': true, 'status': 'onTheWay'};

  @override
  Future<Map<String, dynamic>> carregar({int dias = 2}) async => resposta;

  @override
  Future<Map<String, dynamic>> marcar(String orderId, String acao) async {
    marcados.add((orderId, acao));
    return respostaMarcar;
  }
}

void main() {
  group('horários e textos do cliente', () {
    test('a hora marcada cai no horário certo; fora deles, hora cheia + 2h', () {
      // 16/12/2026 14:00 Lisboa (inverno = UTC)
      expect(janelaEntregaPropriaDe(DateTime.utc(2026, 12, 16, 14, 0)), const JanelaEntregaPropria('Tarde', 14, 16));
      expect(janelaEntregaPropriaDe(DateTime.utc(2026, 12, 16, 15, 59)).horas, '14h–16h');
      expect(janelaEntregaPropriaDe(DateTime.utc(2026, 12, 16, 10, 30)).nome, 'Manhã');
      expect(janelaEntregaPropriaDe(DateTime.utc(2026, 12, 16, 19, 0)).nome, 'Noite');
      // 13:00 não é horário: fica 13h–15h, nunca uma hora exata
      final fora = janelaEntregaPropriaDe(DateTime.utc(2026, 12, 16, 13, 0));
      expect(fora.horas, '13h–15h');
      expect(fora.nome, '');
      // verão: 14:00 UTC é 15:00 em Lisboa — ainda na tarde
      expect(janelaEntregaPropriaDe(DateTime.utc(2026, 7, 16, 14, 0)).nome, 'Tarde');
    });

    test('frases PT-PT: "Entrega entre as 14h e as 16h", nunca "estafeta"', () {
      expect(textoEntregaEntre(const JanelaEntregaPropria('Tarde', 14, 16)), 'Entrega entre as 14h e as 16h');
      expect(textoHorariosEntregaPropria(), '10h–12h · 14h–16h · 18h–20h');
      expect(tituloEntregaPropria(_pedido(status: OrderStatus.onTheWay)), 'O teu pedido saiu para entrega');
      expect(tituloEntregaPropria(_pedido(status: OrderStatus.preparing)), 'A loja vai entregar');
      expect(tituloEntregaPropria(_pedido(status: OrderStatus.delivered)), 'Entregue');
      for (final s in OrderStatus.values) {
        expect(tituloEntregaPropria(_pedido(status: s)).toLowerCase(), isNot(contains('estafeta')), reason: s.name);
      }
    });

    test('a loja lê entrega_propria do servidor (e os pedidos antigos ficam a false)', () {
      const r = RestaurantModel(
        id: 'ovos-frescos-guarda', name: 'Ovos Fulfaro', phone: '', address: 'Rua do Torreão 14', email: '',
        photoUrl: '', cuisineType: '', isPartner: true, category: BusinessCategory.store, entregaPropria: true,
      );
      expect(r.entregaPropria, isTrue);
      expect(r.copyWith(name: 'x').entregaPropria, isTrue, reason: 'o copyWith não pode perder o campo');
      expect(r.copyWith(entregaPropria: false).entregaPropria, isFalse);
    });

    testWidgets('seguimento: o cartão diz o horário e, a caminho, que a loja já saiu', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: AvisoEntregaPropria(order: _pedido(), agora: DateTime.utc(2026, 12, 16, 9, 0))),
      ));
      expect(find.text('Entrega entre as 14h e as 16h'), findsOneWidget);
      expect(find.text('A própria loja faz a entrega dentro deste horário.'), findsOneWidget);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: AvisoEntregaPropria(order: _pedido(status: OrderStatus.onTheWay), agora: DateTime.utc(2026, 12, 16, 14, 5))),
      ));
      expect(find.text('A loja já saiu com o teu pedido.'), findsOneWidget);
      // noutro dia, diz o dia
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: AvisoEntregaPropria(order: _pedido(), agora: DateTime.utc(2026, 12, 15, 9, 0))),
      ));
      expect(find.text('16/12, entrega entre as 14h e as 16h'), findsOneWidget);
    });

    testWidgets('a faixa da loja lista os horários', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: FaixaEntregaPropriaLoja())));
      expect(find.text('Entregas pela própria loja: 10h–12h · 14h–16h · 18h–20h. Escolhe a hora no carrinho.'), findsOneWidget);
    });
  });

  group('painel: regras puras', () {
    test('agrupa por horário e só os do dia', () {
      final ps = [
        EntregaPropriaPedido.fromJson(_pedidoJson('b', 'preparing', '14:30')),
        EntregaPropriaPedido.fromJson(_pedidoJson('a', 'preparing', '10:15')),
        EntregaPropriaPedido.fromJson(_pedidoJson('c', 'onTheWay', '14:00')),
        EntregaPropriaPedido.fromJson({..._pedidoJson('d', 'preparing', '18:00'), 'scheduled_for': '2026-12-17T18:00:00+00:00'}),
      ];
      final hoje = pedidosDoDia(ps, '2026-12-16');
      expect(hoje.map((p) => p.id), ['a', 'c', 'b']);
      final g = agruparPorJanela(hoje);
      expect(g.keys.toList(), ['10:00–12:00', '14:00–16:00']);
      expect(g['14:00–16:00']!.map((p) => p.id), ['c', 'b']);
      expect(pedidosDoDia(ps, '2026-12-17').map((p) => p.id), ['d']);
    });

    test('rota no Google Maps a partir da loja; dinheiro diz quanto cobrar', () {
      final ps = [
        EntregaPropriaPedido.fromJson(_pedidoJson('a', 'preparing', '14:00', morada: 'Rua A 1, Guarda')),
        EntregaPropriaPedido.fromJson(_pedidoJson('b', 'preparing', '14:30', morada: 'Rua B 2, Guarda')),
        EntregaPropriaPedido.fromJson(_pedidoJson('c', 'delivered', '14:45', morada: 'Rua C 3, Guarda')),
      ];
      final u = urlRota('Rua do Torreão 14, Guarda', ps)!;
      expect(u.host, 'www.google.com');
      expect(u.queryParameters['origin'], 'Rua do Torreão 14, Guarda');
      expect(u.queryParameters['destination'], 'Rua B 2, Guarda');
      expect(u.queryParameters['waypoints'], 'Rua A 1, Guarda');
      expect(urlRota('x', [ps[2]]), isNull, reason: 'entregue não entra na rota');
      expect(urlMapa('Rua dos Amores B1').queryParameters['query'], 'Rua dos Amores B1');
      expect(textoPagamento(ps[0]), 'Cobrar 15,89 € em dinheiro');
      expect(textoPagamento(EntregaPropriaPedido.fromJson(_pedidoJson('m', 'preparing', '14:00', pagamento: 'mbway'))), 'Pago na app (MB Way)');
      expect(itensTexto(ps[0].items), '1× Ovos grandes (classe L) — 60 ovos');
      expect(statusPtBr('onTheWay'), 'A caminho');
    });
  });

  group('posição ao vivo de quem entrega (adendo 16/12)', () {
    test('30/12: o pedido lê a posição só a caminho e sem estafeta', () {
      Map<String, dynamic> linha(String status, {String? estafeta}) => {
            'id': 'ovo-1',
            'total': 15.89,
            'price': 15.89,
            'status': status,
            'service_type': 'restaurant',
            'restaurant_id': 'ovos-frescos-guarda',
            'vendor_name': 'Ovos Fulfaro',
            'is_partner_store': true,
            'items': const [],
            'driver_lat': 40.54,
            'driver_lng': -7.25,
            'assigned_driver_id': estafeta,
          };
      // ignore: deprecated_member_use_from_same_package
      double? lat(Map<String, dynamic> l) => OrderModel.fromSupabase(l).driverLat;
      // ignore: deprecated_member_use_from_same_package
      expect(OrderModel.fromSupabase(linha('onTheWay')).driverLng, -7.25);
      expect(lat(linha('onTheWay')), 40.54);
      expect(lat(linha('preparing')), isNull);
      expect(lat(linha('onTheWay', estafeta: 'e1')), isNull);
    });

    final enviados = <(String, double, double)>[];
    ({double lat, double lng})? pos = (lat: 40.54, lng: -7.27);
    Map<String, dynamic> resposta = {'ok': true};
    setUp(() {
      enviados.clear();
      resposta = {'ok': true};
      pos = (lat: 40.54, lng: -7.27);
      EntregaPropriaLocalizacao.posicaoParaTestes = () async => pos;
      EntregaPropriaLocalizacao.enviarParaTestes = (id, lat, lng) async {
        enviados.add((id, lat, lng));
        return resposta;
      };
    });
    tearDown(() {
      EntregaPropriaLocalizacao.instance.pararTodas();
      EntregaPropriaLocalizacao.posicaoParaTestes = null;
      EntregaPropriaLocalizacao.enviarParaTestes = null;
    });

    test('só o pedido carregado partilha; envia logo e de 10 em 10 s; pára no "Entregue"', () {
      fakeAsync((f) {
        final s = EntregaPropriaLocalizacao.instance;
        bool? ok;
        s.iniciar('ovo-14').then((v) => ok = v);
        f.flushMicrotasks();
        expect(ok, isTrue);
        expect(s.partilha('ovo-14'), isTrue);
        expect(s.partilha('ovo-15'), isFalse, reason: 'o outro cliente não recebe posição');
        expect(enviados, [('ovo-14', 40.54, -7.27)]);
        f.elapse(const Duration(seconds: 30));
        expect(enviados.length, 4);
        expect(enviados.every((e) => e.$1 == 'ovo-14'), isTrue);
        s.parar('ovo-14');
        f.elapse(const Duration(seconds: 30));
        expect(enviados.length, 4, reason: 'depois de Entregue não envia mais');
        expect(s.aPartilhar, isEmpty);
      });
    });

    test('sem localização (permissão recusada) não partilha e a entrega segue', () async {
      pos = null;
      final ok = await EntregaPropriaLocalizacao.instance.iniciar('ovo-14');
      expect(ok, isFalse);
      expect(EntregaPropriaLocalizacao.instance.partilha('ovo-14'), isFalse);
      expect(enviados, isEmpty);
    });

    test('o servidor diz "estado_invalido" (entregue noutro aparelho) → pára sozinho', () {
      fakeAsync((f) {
        final s = EntregaPropriaLocalizacao.instance;
        s.iniciar('ovo-14');
        f.flushMicrotasks();
        resposta = {'ok': false, 'error': 'estado_invalido'};
        f.elapse(const Duration(seconds: 10));
        expect(s.partilha('ovo-14'), isFalse);
      });
    });

    test('tecto de segurança: 90 minutos', () {
      fakeAsync((f) {
        final s = EntregaPropriaLocalizacao.instance;
        s.iniciar('ovo-14');
        f.flushMicrotasks();
        f.elapse(const Duration(minutes: 89));
        expect(s.partilha('ovo-14'), isTrue);
        f.elapse(const Duration(minutes: 2));
        expect(s.partilha('ovo-14'), isFalse);
      });
    });
  });

  group('painel: ecrã Entregas próprias', () {
    setUp(() {
      // No teste de widget não há GPS: a partilha não começa, a entrega segue.
      EntregaPropriaLocalizacao.posicaoParaTestes = () async => null;
    });
    tearDown(() => EntregaPropriaLocalizacao.posicaoParaTestes = null);
    Future<_Api> montar(WidgetTester tester, {List<Map<String, dynamic>>? pedidos}) async {
      tester.view.physicalSize = const Size(1000, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final api = _Api({
        'hoje': '2026-12-16',
        'lojas': [
          {
            'id': 'ovos-frescos-guarda', 'nome': 'Ovos Fulfaro', 'morada': 'Rua do Torreão 14, 6300-610 Guarda',
            'janelas': [
              {'nome': 'Manhã', 'inicio': '10:00', 'fim': '12:00'},
              {'nome': 'Tarde', 'inicio': '14:00', 'fim': '16:00'},
              {'nome': 'Noite', 'inicio': '18:00', 'fim': '20:00'},
            ],
          }
        ],
        'pedidos': pedidos ?? [_pedidoJson('9feddd0d', 'preparing', '14:00')],
        'avisos': [
          {'titulo': 'Ovos Fulfaro — Tarde 14h–16h', 'texto': '1 entrega: Rua dos Amores B1', 'enviado_em': '2026-12-16T13:30:00Z', 'telegram': true},
        ],
      });
      await tester.pumpWidget(MaterialApp(
        home: AdminEntregasPropriasScreen(api: api, relogio: () => DateTime.utc(2026, 12, 16, 9, 0)),
      ));
      await tester.pumpAndSettle();
      return api;
    }

    testWidgets('hoje: o pedido das 14h no horário Tarde, com telefone, morada, valor a cobrar e rota', (tester) async {
      await montar(tester);
      expect(find.byKey(const Key('ep-janela-14:00')), findsOneWidget);
      expect(find.textContaining('Tarde 14h–16h · 1 entrega'), findsOneWidget);
      expect(find.text('Ines Monteiro'), findsOneWidget);
      expect(find.text('+351926187750'), findsOneWidget);
      expect(find.textContaining('Rua dos Amores B1'), findsWidgets);
      expect(find.text('15,89 € · Cobrar 15,89 € em dinheiro'), findsOneWidget);
      expect(find.byKey(const Key('ep-rota-14:00')), findsOneWidget);
      expect(find.byKey(const Key('ep-a-caminho-9feddd0d')), findsOneWidget);
      expect(find.byKey(const Key('ep-entregue-9feddd0d')), findsOneWidget);
      expect(find.text('Ovos Fulfaro · horários: 10h–12h · 14h–16h · 18h–20h'), findsOneWidget);
      expect(find.byKey(const Key('ep-avisos')), findsOneWidget);
    });

    testWidgets('"A caminho" pede confirmação e chama o servidor; depois só resta "Entregue"', (tester) async {
      final api = await montar(tester);
      await tester.tap(find.byKey(const Key('ep-a-caminho-9feddd0d')));
      await tester.pumpAndSettle();
      expect(find.text('Marcar como a caminho?'), findsOneWidget);
      expect(api.marcados, isEmpty);
      // depois de marcar, o servidor devolve o pedido já a caminho
      api.resposta = {...api.resposta, 'pedidos': [_pedidoJson('9feddd0d', 'onTheWay', '14:00')]};
      await tester.tap(find.byKey(const ValueKey('ep-confirmar')));
      await tester.pumpAndSettle();
      expect(api.marcados, [('9feddd0d', 'a_caminho')]);
      expect(find.byKey(const Key('ep-a-caminho-9feddd0d')), findsNothing);
      expect(find.byKey(const Key('ep-entregue-9feddd0d')), findsOneWidget);
      expect(find.text('A caminho'), findsWidgets); // etiqueta do estado
    });

    testWidgets('amanhã vazio diz que não há entregas', (tester) async {
      await montar(tester);
      await tester.tap(find.text('Amanhã'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ep-vazio-amanha')), findsOneWidget);
    });

    testWidgets('erro do servidor em PT-BR com botão para tentar de novo', (tester) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final api = _ApiQueFalha();
      await tester.pumpWidget(MaterialApp(home: AdminEntregasPropriasScreen(api: api)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ep-erro')), findsOneWidget);
      expect(find.text('Tentar de novo'), findsOneWidget);
    });
  });

  test('a migração: gatilho que desfaz callingDriver, RPC do dono, avisos por horário e painel', () {
    final sql = File('supabase/migrations/20261216130000_entrega_propria_fluxo_avisos_2026_12_16.sql').readAsStringSync();
    expect(sql, contains('CREATE OR REPLACE TRIGGER a00_entrega_propria_guarda'));
    expect(sql, contains("IF NEW.status = 'callingDriver' THEN"));
    expect(sql, contains('FUNCTION public.entrega_propria_marcar(p_order_id text, p_acao text)'));
    expect(sql, contains('FUNCTION public.entrega_propria_avisos_cron('));
    expect(sql, contains("'entrega-propria-avisos', '*/5 * * * *'"));
    expect(sql, contains('FUNCTION public.admin_entregas_proprias('));
    expect(sql, contains("('ovos-frescos-guarda', 'Tarde', '14:00', '16:00', 2)"));
    // nada de preços nem comissões
    expect(sql.toLowerCase(), isNot(contains('partner_store_share')));
    expect(sql.toLowerCase(), isNot(contains('driver_earnings')));
    final saida = File('docs/missoes/ovos-entrega-propria-2026-12-16/prova_pglite_saida.txt').readAsStringSync();
    expect(saida.contains('FAIL'), isFalse);
    expect(saida, contains('verificações passaram'));
  });
}

class _ApiQueFalha implements EntregasPropriasApi {
  @override
  Future<Map<String, dynamic>> carregar({int dias = 2}) async => throw Exception('rede em baixo');
  @override
  Future<Map<String, dynamic>> marcar(String orderId, String acao) async => throw Exception('rede');
}
