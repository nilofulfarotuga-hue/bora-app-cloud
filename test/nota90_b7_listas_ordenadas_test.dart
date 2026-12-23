// nota-90-2026-12-05 · B7 — os ECRÃS de lista (restaurantes, mercados) com o
// botão "Ordenar", a folha das 5 opções e os filtros rápidos fixos no topo.
//
// O servidor é de brincar (MockClient): devolve cinco restaurantes e dois
// mercados inventados, as definições do painel e o lugar de cada loja em
// pedidos. A regra de cada ordem está provada, sem ecrã, em
// nota90_b7_ordenar_lojas_test.dart; aqui prova-se que o ecrã a usa, que a
// escolha fica guardada no aparelho e que o interruptor do painel a desliga.
import 'dart:convert';

import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/screens/restaurants_screen.dart';
import 'package:bora_app/screens/stores_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/lojas_mais_pedidas.dart';
import 'package:bora_app/services/ordem_lojas_guardada.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:bora_app/stores/favorite_store.dart';
import 'package:bora_app/stores/restaurant_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Centro da Guarda: a morada do cliente de brincar.
const _cliente = LatLng(40.5373, -7.2676);

// Aberta 24 h (abrir = fechar conta como dia inteiro): o teste não depende da
// hora a que corre.
const _dia = {'open': '00:00', 'close': '00:00', 'closed': false};
const _sempre = {
  'mon': _dia,
  'tue': _dia,
  'wed': _dia,
  'thu': _dia,
  'fri': _dia,
  'sat': _dia,
  'sun': _dia,
};

Map<String, dynamic> _linha(
  String id,
  String nome, {
  String categoria = 'restaurant',
  double? lat,
  double? lng,
  bool online = true,
}) =>
    {
      'id': id,
      'name': nome,
      'address': 'Rua Inventada 1, Guarda',
      'phone': '',
      'email': '',
      'photo_url': '',
      'cuisine_type': '',
      'is_partner': true,
      'category': categoria,
      'is_online': online,
      'lat': lat,
      'lng': lng,
      'business_hours': _sempre,
      'is_active_admin': true,
      'approval_status': 'approved',
    };

// Nomes escolhidos para a ordem alfabética (a de antes) ser diferente de
// todas as ordens novas.
final _lojas = [
  _linha('r-longe', 'Adega Longe', lat: 40.5650, lng: -7.2300),
  _linha('r-sem', 'Bica Sem Morada'),
  _linha('r-meio', 'Cantinho do Meio', lat: 40.5480, lng: -7.2600),
  _linha('r-perto', 'Tasca Perto', lat: 40.5380, lng: -7.2670),
  _linha('r-fechado', 'Bar Fechado', lat: 40.5374, lng: -7.2676, online: false),
  _linha('s-longe', 'Mercado Longe',
      categoria: 'supermarket', lat: 40.5650, lng: -7.2300),
  _linha('s-perto', 'Mercado Perto',
      categoria: 'supermarket', lat: 40.5380, lng: -7.2670),
];

const _restaurantes = [
  'Adega Longe',
  'Bica Sem Morada',
  'Cantinho do Meio',
  'Tasca Perto',
  'Bar Fechado',
];

// Avaliações: Adega Longe 5,0 · Tasca Perto 3,0 · Bar Fechado 5,0.
const _avaliacoes = [
  {'subject_id': 'r-longe', 'rating': 5},
  {'subject_id': 'r-perto', 'rating': 3},
  {'subject_id': 'r-fechado', 'rating': 5},
];

// Lugar em pedidos (o que `lojas_mais_pedidas` devolve).
const _maisPedidas = [
  {'restaurant_id': 'r-meio', 'posicao': 1},
  {'restaurant_id': 'r-longe', 'posicao': 2},
  {'restaurant_id': 'r-perto', 'posicao': 3},
  {'restaurant_id': 's-longe', 'posicao': 1},
  {'restaurant_id': 's-perto', 'posicao': 4},
];

/// `platform_settings` do servidor de brincar; cada teste põe o que precisa.
final Map<String, Object?> _definicoes = {};

/// false = a função `lojas_mais_pedidas` ainda não existe no servidor.
bool _servidorTemMaisPedidas = true;

Future<http.Response> _servidor(http.Request req) async {
  final caminho = req.url.path;
  final consulta = Uri.decodeFull(req.url.query);
  Object? corpo = <Object?>[];
  var estado = 200;
  if (caminho.endsWith('/restaurants')) {
    corpo = consulta.contains('free_delivery_min_cents') ? <Object?>[] : _lojas;
  } else if (caminho.endsWith('/ratings')) {
    corpo = _avaliacoes;
  } else if (caminho.endsWith('/platform_settings')) {
    corpo = [
      for (final e in _definicoes.entries)
        if (RegExp('[(,]"?${RegExp.escape(e.key)}"?[,)]').hasMatch(consulta))
          {'key': e.key, 'value': e.value},
    ];
  } else if (caminho.endsWith('/rpc/lojas_mais_pedidas')) {
    if (_servidorTemMaisPedidas) {
      corpo = _maisPedidas;
    } else {
      estado = 404;
      corpo = {'code': 'PGRST202', 'message': 'function not found'};
    }
  } else if (caminho.contains('/rpc/')) {
    corpo = null;
  }
  return http.Response(jsonEncode(corpo), estado,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'});
}

Future<void> _esperar(WidgetTester t, bool Function() pronto) async {
  for (var i = 0; i < 80 && !pronto(); i++) {
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump();
  }
}

Future<void> _montar(WidgetTester t, Widget ecra) async {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.6;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final carrinho = CartStore()
    ..updateDeliveryAddress(
      street: 'Praça Inventada 1',
      city: 'Guarda',
      postalCode: '6300-000',
      location: _cliente,
    );
  await t.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<RestaurantStore>(create: (_) => RestaurantStore()),
      ChangeNotifierProvider<CartStore>.value(value: carrinho),
      ChangeNotifierProvider<FavoriteStore>(create: (_) => FavoriteStore()),
    ],
    child: MaterialApp(home: ecra),
  ));
}

/// Os nomes que estão no ecrã, de cima para baixo.
List<String> _deCimaParaBaixo(WidgetTester t, List<String> nomes) {
  final vistos = [
    for (final n in nomes)
      if (find.text(n).evaluate().isNotEmpty) n,
  ];
  vistos.sort((a, b) => t
      .getTopLeft(find.text(a))
      .dy
      .compareTo(t.getTopLeft(find.text(b)).dy));
  return vistos;
}

Future<void> _escolher(WidgetTester t, String chaveDaOrdem) async {
  await t.tap(find.byKey(const Key('chip_ordenar')));
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
  expect(find.text('Ordenar por'), findsOneWidget);
  await t.tap(find.byKey(Key('ordem_$chaveDaOrdem')));
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
  await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)));
  await t.pump();
}

/// Espera que o ecrã já tenha lido o interruptor `feature_ordenar_lojas` (a
/// leitura fica 2 minutos em memória): só depois disto é que "não há botão"
/// quer dizer alguma coisa.
Future<bool> _interruptorLido(WidgetTester t) async {
  final ligado = await t.runAsync(() =>
      InterruptoresApp.instance.ligado(InterruptoresApp.ordenarLojas));
  await t.pump();
  return ligado!;
}

Future<void> _arrumar(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump(const Duration(minutes: 5));
  t.takeException();
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:1',
      publishableKey: 'teste',
      debug: false,
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
      httpClient: MockClient(_servidor),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    InterruptoresApp.instance.esquecer();
    LojasMaisPedidas.esquecer();
    _servidorTemMaisPedidas = true;
    for (final l in _lojas) {
      l['is_partner'] = true;
    }
    _definicoes
      ..clear()
      ..addAll({
        'feature_ordenar_lojas': true,
        'discovery_filters': {
          'open_now_enabled': true,
          'takeaway_enabled': false,
          'free_delivery_enabled': false,
          'default_sort': 'mais_perto',
        },
      });
  });

  group('lista de restaurantes', () {
    // parceiros-primeiro 23/12: a lista de Restaurantes passou a abrir em
    // "Recomendadas" (parceiros_primeiro_test.dart); "mais perto" é escolhido.
    testWidgets('"mais perto": abertas primeiro, sem morada no fim',
        (t) async {
      await _montar(t, const RestaurantsScreen());
      await _esperar(
          t, () => find.byKey(const Key('chip_ordenar')).evaluate().isNotEmpty);
      await _esperar(t, () => find.text('Tasca Perto').evaluate().isNotEmpty);

      expect(find.text('Ordenar'), findsOneWidget);
      await _escolher(t, 'mais_perto');
      expect(_deCimaParaBaixo(t, _restaurantes), [
        'Tasca Perto',
        'Cantinho do Meio',
        'Adega Longe',
        'Bica Sem Morada', // aberta, mas sem coordenadas
        'Bar Fechado', // a mais perto de todas, mas fechada
      ]);
      await _arrumar(t);
    });

    testWidgets('um toque em "Melhor nota" reordena e fica guardado',
        (t) async {
      await _montar(t, const RestaurantsScreen());
      await _esperar(
          t, () => find.byKey(const Key('chip_ordenar')).evaluate().isNotEmpty);
      await _esperar(t, () => find.text('Tasca Perto').evaluate().isNotEmpty);

      await _escolher(t, 'melhor_nota');

      expect(find.text('Ordenar por'), findsNothing, reason: 'a folha fechou');
      expect(_deCimaParaBaixo(t, _restaurantes), [
        'Adega Longe', // 5,0
        'Tasca Perto', // 3,0
        'Cantinho do Meio', // sem nota; desempata a distância
        'Bica Sem Morada', // sem nota nem distância
        'Bar Fechado', // 5,0 mas fechada
      ]);
      final guardada = await t.runAsync(OrdemLojasGuardada.ler);
      expect(guardada?.chave, 'melhor_nota');
      await _arrumar(t);
    });

    testWidgets('a escolha guardada vale ao voltar a abrir a lista', (t) async {
      SharedPreferences.setMockInitialValues(
          {OrdemLojasGuardada.chave: 'mais_pedidos'});
      await _montar(t, const RestaurantsScreen());
      await _esperar(
          t, () => find.byKey(const Key('chip_ordenar')).evaluate().isNotEmpty);
      await _esperar(
          t,
          () =>
              _deCimaParaBaixo(t, _restaurantes).firstOrNull ==
              'Cantinho do Meio');

      expect(_deCimaParaBaixo(t, _restaurantes), [
        'Cantinho do Meio', // 1.º em pedidos
        'Adega Longe', // 2.º
        'Tasca Perto', // 3.º
        'Bica Sem Morada', // ainda sem pedidos
        'Bar Fechado',
      ]);
      await _arrumar(t);
    });

    // parceiros-primeiro 23/12: nos Restaurantes, sem escolha do cliente,
    // passou a valer "Recomendadas"; a ordem padrão do painel continua a valer
    // nas outras listas (mercados, lojas, farmácias).
    testWidgets('sem escolha do cliente vale a ordem padrão do painel admin',
        (t) async {
      (_definicoes['discovery_filters']! as Map)['default_sort'] =
          'mais_pedidos';
      const mercados = ['Mercado Longe', 'Mercado Perto'];
      await _montar(
          t, const StoresScreen(initialCategory: BusinessCategory.supermarket));
      await _esperar(
          t, () => find.byKey(const Key('chip_ordenar')).evaluate().isNotEmpty);
      await _esperar(t,
          () => _deCimaParaBaixo(t, mercados).firstOrNull == 'Mercado Longe');

      // Por "mais perto" seria Perto, Longe; por pedidos o Longe é o 1.º.
      expect(_deCimaParaBaixo(t, mercados), ['Mercado Longe', 'Mercado Perto']);
      await _arrumar(t);
    });

    testWidgets('servidor sem a função: a folha não oferece "Mais pedidos"',
        (t) async {
      _servidorTemMaisPedidas = false;
      await _montar(t, const RestaurantsScreen());
      await _esperar(
          t, () => find.byKey(const Key('chip_ordenar')).evaluate().isNotEmpty);
      await _esperar(t, () => find.text('Tasca Perto').evaluate().isNotEmpty);

      await t.tap(find.byKey(const Key('chip_ordenar')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Ordenar por'), findsOneWidget);
      expect(find.text('Mais perto'), findsOneWidget);
      expect(find.text('Mais pedidos'), findsNothing);
      await _arrumar(t);
    });

    testWidgets('filtro "Aberto agora" está à vista ao lado do "Ordenar"',
        (t) async {
      await _montar(t, const RestaurantsScreen());
      await _esperar(
          t,
          () => find
              .byKey(const Key('filtro_aberto_agora'))
              .evaluate()
              .isNotEmpty);
      await _esperar(t, () => find.text('Bar Fechado').evaluate().isNotEmpty);

      expect(find.byKey(const Key('chip_ordenar')), findsOneWidget);
      await t.tap(find.byKey(const Key('filtro_aberto_agora')));
      await t.pump();
      expect(find.text('Bar Fechado'), findsNothing);
      expect(find.text('Tasca Perto'), findsOneWidget);
      await _arrumar(t);
    });

    testWidgets(
        'interruptor desligado no painel: sem botão e com a ordem de antes',
        (t) async {
      _definicoes['feature_ordenar_lojas'] = false;
      await _montar(t, const RestaurantsScreen());
      await _esperar(
          t,
          () => find
              .byKey(const Key('filtro_aberto_agora'))
              .evaluate()
              .isNotEmpty);
      await _esperar(t, () => find.text('Tasca Perto').evaluate().isNotEmpty);
      expect(await _interruptorLido(t), isFalse);

      expect(find.byKey(const Key('chip_ordenar')), findsNothing);
      // A ordem de antes: abertas primeiro, por nome.
      expect(_deCimaParaBaixo(t, _restaurantes), [
        'Adega Longe',
        'Bica Sem Morada',
        'Cantinho do Meio',
        'Tasca Perto',
        'Bar Fechado',
      ]);
      await _arrumar(t);
    });

    testWidgets('"Reservar Mesa" não ordena por entrega: fica sem botão',
        (t) async {
      await _montar(t, const RestaurantsScreen(reservationsOnly: true));
      await _esperar(
          t,
          () => find
              .byKey(const Key('filtro_aberto_agora'))
              .evaluate()
              .isNotEmpty);
      expect(await _interruptorLido(t), isTrue);
      expect(find.byKey(const Key('chip_ordenar')), findsNothing);
      await _arrumar(t);
    });
  });

  group('lista de mercados', () {
    const mercados = ['Mercado Longe', 'Mercado Perto'];

    testWidgets('tem o botão "Ordenar", os filtros e a distância no cartão',
        (t) async {
      await _montar(
          t, const StoresScreen(initialCategory: BusinessCategory.supermarket));
      await _esperar(
          t, () => find.byKey(const Key('chip_ordenar')).evaluate().isNotEmpty);
      await _esperar(t, () => find.text('Mercado Perto').evaluate().isNotEmpty);
      await _esperar(
          t,
          () => find
              .byKey(const Key('filtro_aberto_agora'))
              .evaluate()
              .isNotEmpty);

      expect(find.byKey(const Key('filtro_aberto_agora')), findsOneWidget);
      // A fila antiga "Ordenar: Nome / Avaliação" deu lugar ao botão novo.
      expect(find.text('Ordenar:'), findsNothing);
      expect(find.text('Avaliação'), findsNothing);
      // "Mais perto" por defeito (por nome seria Longe, Perto).
      expect(_deCimaParaBaixo(t, mercados), ['Mercado Perto', 'Mercado Longe']);
      expect(find.byKey(const Key('loja_distancia')), findsNWidgets(2));
      await _arrumar(t);
    });

    // Revisão B7: o botão vinha escondido até o servidor responder, e nesse
    // intervalo a lista dos mercados mostrava a fila antiga "Ordenar: Nome /
    // Avaliação", que depois saltava para o botão novo.
    testWidgets(
        'logo no primeiro desenho já está o botão novo, sem piscar a fila antiga',
        (t) async {
      await _montar(
          t, const StoresScreen(initialCategory: BusinessCategory.supermarket));
      // Sem esperar por nenhuma resposta do servidor.
      expect(find.byKey(const Key('chip_ordenar')), findsOneWidget);
      expect(find.text('Ordenar:'), findsNothing);
      expect(find.text('Avaliação'), findsNothing);
      await _arrumar(t);
    });

    testWidgets(
        'último valor conhecido desligado: o primeiro desenho é o de antes',
        (t) async {
      _definicoes['feature_ordenar_lojas'] = false;
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.ordenarLojas: false});
      await _montar(
          t, const StoresScreen(initialCategory: BusinessCategory.supermarket));
      expect(find.byKey(const Key('chip_ordenar')), findsNothing);
      expect(find.text('Ordenar:'), findsOneWidget);
      await _arrumar(t);
    });

    testWidgets('"Mais pedidos" põe à frente o mercado com mais pedidos',
        (t) async {
      await _montar(
          t, const StoresScreen(initialCategory: BusinessCategory.supermarket));
      await _esperar(
          t, () => find.byKey(const Key('chip_ordenar')).evaluate().isNotEmpty);
      await _esperar(t, () => find.text('Mercado Perto').evaluate().isNotEmpty);

      await _escolher(t, 'mais_pedidos');

      expect(_deCimaParaBaixo(t, mercados), ['Mercado Longe', 'Mercado Perto']);
      final guardada = await t.runAsync(OrdemLojasGuardada.ler);
      expect(guardada?.chave, 'mais_pedidos');
      await _arrumar(t);
    });

    testWidgets('a pesquisa e a fila ficam fixas: não rolam com a lista',
        (t) async {
      await _montar(
          t, const StoresScreen(initialCategory: BusinessCategory.supermarket));
      await _esperar(
          t, () => find.byKey(const Key('chip_ordenar')).evaluate().isNotEmpty);
      await _esperar(t, () => find.text('Mercado Perto').evaluate().isNotEmpty);

      final antes = t.getTopLeft(find.byKey(const Key('chip_ordenar'))).dy;
      await t.drag(find.text('Mercado Perto'), const Offset(0, -300));
      await t.pump();
      expect(find.byKey(const Key('chip_ordenar')), findsOneWidget);
      expect(t.getTopLeft(find.byKey(const Key('chip_ordenar'))).dy, antes);
      expect(find.byType(TextField), findsOneWidget);
      await _arrumar(t);
    });

    testWidgets('interruptor desligado: volta a fila antiga e a ordem por nome',
        (t) async {
      _definicoes['feature_ordenar_lojas'] = false;
      await _montar(
          t, const StoresScreen(initialCategory: BusinessCategory.supermarket));
      await _esperar(t, () => find.text('Mercado Perto').evaluate().isNotEmpty);
      await _esperar(
          t,
          () => find
              .byKey(const Key('filtro_aberto_agora'))
              .evaluate()
              .isNotEmpty);
      expect(await _interruptorLido(t), isFalse);

      expect(find.byKey(const Key('chip_ordenar')), findsNothing);
      expect(find.text('Ordenar:'), findsOneWidget);
      expect(find.text('Avaliação'), findsOneWidget);
      expect(_deCimaParaBaixo(t, mercados), ['Mercado Longe', 'Mercado Perto']);
      expect(find.byKey(const Key('loja_distancia')), findsNothing);
      await _arrumar(t);
    });
  });

  // parceiros-primeiro (23/12/2026): a lista de Restaurantes abre em
  // "Recomendadas". A regra fina (data, rotação por dia de Lisboa) está provada
  // sem ecrã em parceiros_primeiro_test.dart; aqui prova-se que o ecrã a usa.
  group('parceiros primeiro (Restaurantes)', () {
    void tascaNaoParceira() {
      // A Tasca Perto é a aberta mais perto do cliente; deixa de ser parceira.
      _lojas.firstWhere((l) => l['id'] == 'r-perto')['is_partner'] = false;
    }

    testWidgets(
        'abre em "Recomendadas": a loja do painel no topo, parceiros antes do '
        'não-parceiro mais perto, fechada no fim', (t) async {
      tascaNaoParceira();
      _definicoes['restaurante_em_primeiro'] = {
        'loja': 'r-longe',
        'ate': '2099-12-31',
      };
      await _montar(t, const RestaurantsScreen());
      await _esperar(
          t, () => find.byKey(const Key('chip_ordenar')).evaluate().isNotEmpty);
      await _esperar(t,
          () => _deCimaParaBaixo(t, _restaurantes).firstOrNull == 'Adega Longe');

      final ordem = _deCimaParaBaixo(t, _restaurantes);
      expect(ordem.first, 'Adega Longe', reason: 'a loja em primeiro do painel');
      // Os outros dois parceiros abertos rodam por dia: a ordem entre eles muda.
      expect(ordem.sublist(1, 3).toSet(), {'Cantinho do Meio', 'Bica Sem Morada'});
      expect(ordem[3], 'Tasca Perto', reason: 'não-parceiro depois dos parceiros');
      expect(ordem.last, 'Bar Fechado', reason: 'fechada nunca à frente');
      await _arrumar(t);
    });

    testWidgets('data do painel já passou: a loja deixa de estar fixa no topo',
        (t) async {
      tascaNaoParceira();
      _definicoes['restaurante_em_primeiro'] = {
        'loja': 'r-longe',
        'ate': '2020-01-01',
      };
      await _montar(t, const RestaurantsScreen());
      await _esperar(
          t, () => find.byKey(const Key('chip_ordenar')).evaluate().isNotEmpty);
      await _esperar(t, () => find.text('Tasca Perto').evaluate().isNotEmpty);
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump();

      final ordem = _deCimaParaBaixo(t, _restaurantes);
      expect(ordem.take(3).toSet(),
          {'Adega Longe', 'Cantinho do Meio', 'Bica Sem Morada'});
      expect(ordem[3], 'Tasca Perto');
      expect(ordem.last, 'Bar Fechado');
      await _arrumar(t);
    });

    testWidgets('a escolha do cliente manda: "Mais perto" sem parceiros à frente',
        (t) async {
      tascaNaoParceira();
      _definicoes['restaurante_em_primeiro'] = {
        'loja': 'r-longe',
        'ate': '2099-12-31',
      };
      await _montar(t, const RestaurantsScreen());
      await _esperar(
          t, () => find.byKey(const Key('chip_ordenar')).evaluate().isNotEmpty);
      await _esperar(t,
          () => _deCimaParaBaixo(t, _restaurantes).firstOrNull == 'Adega Longe');

      await t.tap(find.byKey(const Key('chip_ordenar')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('ordem_recomendadas')), findsOneWidget);
      expect(find.text('Parceiros do Bora primeiro'), findsOneWidget);
      await t.tap(find.byKey(const Key('ordem_mais_perto')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));

      expect(_deCimaParaBaixo(t, _restaurantes), [
        'Tasca Perto', // não-parceira, mas a mais perto
        'Cantinho do Meio',
        'Adega Longe',
        'Bica Sem Morada',
        'Bar Fechado',
      ]);
      await _arrumar(t);
    });

    testWidgets(
        'mercados ficam iguais: sem "Recomendadas" na folha, e uma escolha '
        '"recomendadas" guardada vale a ordem do painel', (t) async {
      SharedPreferences.setMockInitialValues(
          {OrdemLojasGuardada.chave: 'recomendadas'});
      // Painel com "mais pedidos": por "mais perto" seria Perto, Longe.
      (_definicoes['discovery_filters']! as Map)['default_sort'] =
          'mais_pedidos';
      const mercados = ['Mercado Longe', 'Mercado Perto'];
      await _montar(
          t, const StoresScreen(initialCategory: BusinessCategory.supermarket));
      await _esperar(
          t, () => find.byKey(const Key('chip_ordenar')).evaluate().isNotEmpty);
      await _esperar(t, () => find.text('Mercado Perto').evaluate().isNotEmpty);
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump();

      expect(_deCimaParaBaixo(t, mercados), ['Mercado Longe', 'Mercado Perto'],
          reason: '"recomendadas" guardada = sem escolha: vale o painel');
      await t.tap(find.byKey(const Key('chip_ordenar')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Ordenar por'), findsOneWidget);
      expect(find.byKey(const Key('ordem_recomendadas')), findsNothing);
      expect(find.text('Recomendadas'), findsNothing);
      await _arrumar(t);
    });
  });
}
