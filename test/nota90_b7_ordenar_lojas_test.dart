// nota-90-2026-12-05 · B7 — ordenar e filtrar as listas de lojas do cliente
// (restaurantes, mercados, lojas e farmácias).
//
//   5 ordens: mais perto, mais rápido, mais barato, melhor nota, mais pedidos.
//   Regras que valem para todas:
//     1.º lojas abertas antes das fechadas;
//     2.º quem não tem o dado (sem distância, sem nota…) vai para o fim;
//     3.º empate desfaz-se pela distância, depois pelo nome.
//
// Nada aqui calcula preço: a taxa que entra na ordem "mais barato" é a mesma
// que a lista já mostra (PricingService.estimatedDeliveryFee).
import 'dart:io';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/ordem_lojas.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/screens/admin/admin_discovery_filters_screen.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/lojas_mais_pedidas.dart';
import 'package:bora_app/services/ordem_lojas_guardada.dart';
import 'package:bora_app/services/order_eta_service.dart';
import 'package:bora_app/services/pricing_service.dart';
import 'package:bora_app/utils/ordenar_lojas.dart';
import 'package:bora_app/widgets/filtros_rapidos_lojas.dart';
import 'package:bora_app/widgets/folha_ordenar_lojas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

DadosOrdenacao _d(
  String nome, {
  bool aberta = true,
  double? km,
  int? min,
  double? taxa,
  double? nota,
  int? posicao,
}) =>
    DadosOrdenacao(
      id: nome,
      nome: nome,
      aberta: aberta,
      distanciaKm: km,
      minutos: min,
      taxaEntrega: taxa,
      nota: nota,
      posicaoPedidos: posicao,
    );

List<String> _ordem(List<DadosOrdenacao> lojas, OrdemLojas ordem) =>
    ordenarLojas<DadosOrdenacao>(lojas, ordem, (l) => l)
        .map((l) => l.nome)
        .toList();

const _dia = DayHours(open: '00:00', close: '23:59');
const _sempreAberta =
    BusinessHours(mon: _dia, tue: _dia, wed: _dia, thu: _dia, fri: _dia, sat: _dia, sun: _dia);

RestaurantModel _loja(
  String id, {
  double? lat,
  double? lng,
  bool online = true,
  double? nota,
  int ocupadoMin = 0,
  DateTime? ocupadoAte,
}) =>
    RestaurantModel(
      id: id,
      name: 'Loja $id',
      phone: '',
      address: '',
      email: '',
      photoUrl: '',
      cuisineType: '',
      isPartner: true,
      category: BusinessCategory.restaurant,
      businessHours: _sempreAberta,
      isOnline: online,
      lat: lat,
      lng: lng,
      avgRating: nota,
      busyExtraMinutes: ocupadoMin,
      busyUntil: ocupadoAte,
    );

Widget _app(Widget filho) => MaterialApp(home: Scaffold(body: filho));

void main() {
  group('mais perto', () {
    test('a mais próxima primeiro', () {
      final r = _ordem([
        _d('Longe', km: 5.2),
        _d('Perto', km: 0.4),
        _d('Meio', km: 2.1),
      ], OrdemLojas.maisPerto);
      expect(r, ['Perto', 'Meio', 'Longe']);
    });

    test('loja sem distância vai para o fim', () {
      final r = _ordem([
        _d('Sem morada'),
        _d('Longe', km: 9),
        _d('Perto', km: 1),
      ], OrdemLojas.maisPerto);
      expect(r, ['Perto', 'Longe', 'Sem morada']);
    });

    test('loja fechada depois das abertas, mesmo estando mais perto', () {
      final r = _ordem([
        _d('Fechada ao lado', km: 0.1, aberta: false),
        _d('Aberta longe', km: 7),
        _d('Aberta sem distância'),
      ], OrdemLojas.maisPerto);
      expect(r, ['Aberta longe', 'Aberta sem distância', 'Fechada ao lado']);
    });

    test('empate na distância desfaz-se pelo nome (sem olhar a maiúsculas)',
        () {
      final r = _ordem([
        _d('zebra', km: 1),
        _d('Alfa', km: 1),
        _d('beta', km: 1),
      ], OrdemLojas.maisPerto);
      expect(r, ['Alfa', 'beta', 'zebra']);
    });

    test('cliente sem morada: ninguém tem distância, fica por nome', () {
      final r = _ordem([_d('C'), _d('A'), _d('B')], OrdemLojas.maisPerto);
      expect(r, ['A', 'B', 'C']);
    });
  });

  group('mais rápido', () {
    test('menos minutos primeiro', () {
      final r = _ordem([
        _d('35 min', min: 35, km: 1),
        _d('15 min', min: 15, km: 3),
        _d('25 min', min: 25, km: 2),
      ], OrdemLojas.maisRapido);
      expect(r, ['15 min', '25 min', '35 min']);
    });

    test('sem tempo estimado vai para o fim; fechada depois das abertas', () {
      final r = _ordem([
        _d('Fechada rápida', min: 10, aberta: false),
        _d('Sem tempo'),
        _d('Aberta lenta', min: 50),
      ], OrdemLojas.maisRapido);
      expect(r, ['Aberta lenta', 'Sem tempo', 'Fechada rápida']);
    });

    test('empate nos minutos: ganha a mais perto', () {
      final r = _ordem([
        _d('A 3 km', min: 20, km: 3),
        _d('A 1 km', min: 20, km: 1),
      ], OrdemLojas.maisRapido);
      expect(r, ['A 1 km', 'A 3 km']);
    });
  });

  group('mais barato', () {
    test('taxa de entrega mais baixa primeiro', () {
      final r = _ordem([
        _d('3,50', taxa: 3.5),
        _d('2,50', taxa: 2.5),
        _d('3,00', taxa: 3.0),
      ], OrdemLojas.maisBarato);
      expect(r, ['2,50', '3,00', '3,50']);
    });

    test('sem taxa conhecida vai para o fim; fechada depois das abertas', () {
      final r = _ordem([
        _d('Fechada barata', taxa: 1, aberta: false),
        _d('Sem taxa'),
        _d('Aberta cara', taxa: 6),
      ], OrdemLojas.maisBarato);
      expect(r, ['Aberta cara', 'Sem taxa', 'Fechada barata']);
    });

    test('mesma taxa (o normal na Guarda até 4 km): ganha a mais perto', () {
      final r = _ordem([
        _d('B', taxa: 2.5, km: 3.9),
        _d('A', taxa: 2.5, km: 0.8),
        _d('C', taxa: 2.5, km: 2.0),
      ], OrdemLojas.maisBarato);
      expect(r, ['A', 'C', 'B']);
    });
  });

  group('melhor nota', () {
    test('a nota mais alta primeiro', () {
      final r = _ordem([
        _d('4,2', nota: 4.2),
        _d('4,9', nota: 4.9),
        _d('3,0', nota: 3.0),
      ], OrdemLojas.melhorNota);
      expect(r, ['4,9', '4,2', '3,0']);
    });

    test('loja sem nota vai para o fim (não conta como zero nem como cinco)',
        () {
      final r = _ordem([
        _d('Sem nota'),
        _d('Nota baixa', nota: 1.5),
        _d('Nota alta', nota: 4.8),
      ], OrdemLojas.melhorNota);
      expect(r, ['Nota alta', 'Nota baixa', 'Sem nota']);
    });

    test('fechada com 5 estrelas fica depois da aberta sem nota', () {
      final r = _ordem([
        _d('Fechada 5 estrelas', nota: 5, aberta: false),
        _d('Aberta sem nota'),
      ], OrdemLojas.melhorNota);
      expect(r, ['Aberta sem nota', 'Fechada 5 estrelas']);
    });

    test('mesma nota: ganha a mais perto; sem distância, o nome', () {
      final r = _ordem([
        _d('Longe', nota: 4.5, km: 4),
        _d('Perto', nota: 4.5, km: 1),
        _d('Beta', nota: 4.5),
        _d('Alfa', nota: 4.5),
      ], OrdemLojas.melhorNota);
      expect(r, ['Perto', 'Longe', 'Alfa', 'Beta']);
    });
  });

  group('mais pedidos', () {
    test('1.º lugar em pedidos primeiro', () {
      final r = _ordem([
        _d('3.ª', posicao: 3),
        _d('1.ª', posicao: 1),
        _d('2.ª', posicao: 2),
      ], OrdemLojas.maisPedidos);
      expect(r, ['1.ª', '2.ª', '3.ª']);
    });

    test('loja ainda sem pedidos vai para o fim; fechada depois das abertas',
        () {
      final r = _ordem([
        _d('Fechada campeã', posicao: 1, aberta: false),
        _d('Nova, sem pedidos'),
        _d('Aberta com pedidos', posicao: 6),
      ], OrdemLojas.maisPedidos);
      expect(r, ['Aberta com pedidos', 'Nova, sem pedidos', 'Fechada campeã']);
    });

    test('mesmo lugar (empate no servidor): ganha a mais perto', () {
      final r = _ordem([
        _d('Longe', posicao: 2, km: 5),
        _d('Perto', posicao: 2, km: 1),
      ], OrdemLojas.maisPedidos);
      expect(r, ['Perto', 'Longe']);
    });
  });

  group('regras comuns', () {
    test('não mexe na lista que recebe e devolve os mesmos elementos', () {
      final original = [_d('B', km: 2), _d('A', km: 1)];
      final r = ordenarLojas<DadosOrdenacao>(
          original, OrdemLojas.maisPerto, (l) => l);
      expect(original.map((l) => l.nome), ['B', 'A']);
      expect(r.map((l) => l.nome), ['A', 'B']);
      expect(ordenarLojas<DadosOrdenacao>(
          const [], OrdemLojas.melhorNota, (l) => l), isEmpty);
    });

    test('nomes iguais: a ordem é sempre a mesma (desempata pelo id)', () {
      const a = DadosOrdenacao(id: 'loja-2', nome: 'Pizzaria');
      const b = DadosOrdenacao(id: 'loja-1', nome: 'Pizzaria');
      for (final entrada in [
        [a, b],
        [b, a],
      ]) {
        final r = ordenarLojas<DadosOrdenacao>(
            entrada, OrdemLojas.maisPerto, (l) => l);
        expect(r.map((l) => l.id), ['loja-1', 'loja-2']);
      }
    });

    test('valores impossíveis (NaN, infinito) contam como dado em falta', () {
      final r = _ordem([
        _d('NaN', km: double.nan),
        _d('Infinito', km: double.infinity),
        _d('Boa', km: 3),
      ], OrdemLojas.maisPerto);
      expect(r.first, 'Boa');
    });
  });

  group('dados de cada loja vêm do que a lista já mostra', () {
    const cliente = LatLng(40.5373, -7.2676); // centro da Guarda
    final agora = DateTime.utc(2026, 12, 7, 13); // segunda, 13:00 em Lisboa

    test('distância, tempo e taxa são os mesmos números do cartão', () {
      final loja = _loja('a', lat: 40.5450, lng: -7.2500, nota: 4.4);
      final d = dadosDaLoja(loja, cliente: cliente, agora: agora);
      final km = OrderEtaService.distanceKmBetween(cliente, loja.location)!;
      expect(d.distanciaKm, km);
      expect(
          d.minutos,
          OrderEtaService.deliveryWindowMinutes(
                  clientLocation: cliente, restaurantLocation: loja.location)!
              .$1);
      expect(
          d.taxaEntrega,
          PricingService.estimatedDeliveryFee(
              distanceKm: km, isPartner: true));
      expect(d.nota, 4.4);
      expect(d.aberta, isTrue);
      expect(d.nome, 'Loja a');
    });

    test('sem morada do cliente ou sem coordenadas da loja: tudo em falta', () {
      final semCliente =
          dadosDaLoja(_loja('a', lat: 40.5, lng: -7.2), cliente: null, agora: agora);
      expect(semCliente.distanciaKm, isNull);
      expect(semCliente.minutos, isNull);
      expect(semCliente.taxaEntrega, isNull);
      final semLoja = dadosDaLoja(_loja('b'), cliente: cliente, agora: agora);
      expect(semLoja.distanciaKm, isNull);
      expect(semLoja.taxaEntrega, isNull);
    });

    test('loja offline conta como fechada', () {
      final d = dadosDaLoja(_loja('a', online: false), cliente: cliente, agora: agora);
      expect(d.aberta, isFalse);
    });

    test('a nota carregada à parte ganha à da ficha; a posição vem do servidor',
        () {
      final d = dadosDaLoja(_loja('a', nota: 3.0),
          cliente: cliente, nota: 4.7, posicaoPedidos: 2, agora: agora);
      expect(d.nota, 4.7);
      expect(d.posicaoPedidos, 2);
    });

    test('modo ocupado da loja só soma tempo com o interruptor ligado', () {
      final ocupada = _loja('a',
          lat: 40.5450,
          lng: -7.2500,
          ocupadoMin: 20,
          ocupadoAte: agora.add(const Duration(hours: 1)));
      final sem = dadosDaLoja(ocupada, cliente: cliente, agora: agora);
      final com = dadosDaLoja(ocupada,
          cliente: cliente, agora: agora, ocupadoLigado: true);
      expect(com.minutos! - sem.minutos!, 20);
    });

    test('ponta a ponta: três lojas reais ordenadas por "mais perto"', () {
      final lojas = [
        _loja('longe', lat: 40.60, lng: -7.20),
        _loja('sem-morada'),
        _loja('perto', lat: 40.5380, lng: -7.2670),
        _loja('fechada-ao-lado', lat: 40.5374, lng: -7.2676, online: false),
      ];
      final r = ordenarLojas<RestaurantModel>(lojas, OrdemLojas.maisPerto,
          (l) => dadosDaLoja(l, cliente: cliente, agora: agora));
      expect(r.map((l) => l.id),
          ['perto', 'longe', 'sem-morada', 'fechada-ao-lado']);
    });
  });

  group('a ordem que vale', () {
    test('a escolha do cliente ganha à ordem que o admin definiu', () {
      expect(
          ordemEfetiva(
              escolha: OrdemLojas.melhorNota,
              padrao: OrdemLojas.maisRapido,
              temPedidos: true),
          OrdemLojas.melhorNota);
    });

    test('sem escolha vale a do admin; sem nada, "mais perto"', () {
      expect(
          ordemEfetiva(
              escolha: null, padrao: OrdemLojas.maisRapido, temPedidos: true),
          OrdemLojas.maisRapido);
      expect(ordemEfetiva(escolha: null, padrao: null, temPedidos: true),
          OrdemLojas.maisPerto);
    });

    test('"mais pedidos" sem contagem do servidor cai para "mais perto"', () {
      expect(
          ordemEfetiva(
              escolha: OrdemLojas.maisPedidos, padrao: null, temPedidos: false),
          OrdemLojas.maisPerto);
      expect(
          ordemEfetiva(
              escolha: null, padrao: OrdemLojas.maisPedidos, temPedidos: false),
          OrdemLojas.maisPerto);
    });

    // parceiros-primeiro 23/12: o enum ganhou "recomendadas", que só entra na
    // folha da lista de Restaurantes (provado em parceiros_primeiro_test.dart);
    // nas outras listas continuam estas 5.
    test('opções da folha: as 5, ou 4 quando o servidor não deu a contagem',
        () {
      expect(opcoesDeOrdem(temPedidos: true), [
        OrdemLojas.maisPerto,
        OrdemLojas.maisRapido,
        OrdemLojas.maisBarato,
        OrdemLojas.melhorNota,
        OrdemLojas.maisPedidos,
      ]);
      expect(opcoesDeOrdem(temPedidos: true).length, 5);
      expect(opcoesDeOrdem(temPedidos: false),
          isNot(contains(OrdemLojas.maisPedidos)));
      expect(opcoesDeOrdem(temPedidos: false).length, 4);
    });

    test('cada ordem tem uma chave fixa para guardar e para o painel', () {
      expect(OrdemLojas.values.map((o) => o.chave), [
        'mais_perto',
        'mais_rapido',
        'mais_barato',
        'melhor_nota',
        'mais_pedidos',
        'recomendadas',
      ]);
      for (final o in OrdemLojas.values) {
        expect(OrdemLojas.daChave(o.chave), o);
      }
      expect(OrdemLojas.daChave('inventada'), isNull);
      expect(OrdemLojas.daChave(null), isNull);
      expect(OrdemLojas.daChave(42), isNull);
    });
  });

  group('a escolha fica guardada no aparelho', () {
    test('sem nada guardado devolve null', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await OrdemLojasGuardada.ler(), isNull);
    });

    test('guarda e volta a ler a mesma ordem', () async {
      SharedPreferences.setMockInitialValues({});
      await OrdemLojasGuardada.guardar(OrdemLojas.melhorNota);
      expect(await OrdemLojasGuardada.ler(), OrdemLojas.melhorNota);
      await OrdemLojasGuardada.guardar(OrdemLojas.maisBarato);
      expect(await OrdemLojasGuardada.ler(), OrdemLojas.maisBarato);
    });

    test('valor estragado no aparelho não rebenta: devolve null', () async {
      SharedPreferences.setMockInitialValues(
          {OrdemLojasGuardada.chave: 'coisa-antiga'});
      expect(await OrdemLojasGuardada.ler(), isNull);
    });
  });

  group('ordem por defeito do painel admin (discovery_filters.default_sort)',
      () {
    test('lê a ordem escolhida no painel', () {
      final c = ConfigFiltrosLojas.fromJson({
        'open_now_enabled': true,
        'default_sort': 'melhor_nota',
      });
      expect(c.ordemPadrao, OrdemLojas.melhorNota);
      expect(c.abertoAgora, isTrue);
    });

    test('sem a chave, ou com valor desconhecido, não há ordem do painel', () {
      expect(ConfigFiltrosLojas.fromJson({'open_now_enabled': true}).ordemPadrao,
          isNull);
      expect(ConfigFiltrosLojas.fromJson({'default_sort': 'xpto'}).ordemPadrao,
          isNull);
      expect(ConfigFiltrosLojas.fromJson(null).ordemPadrao, isNull);
    });
  });

  group('painel admin: Filtros de Descoberta', () {
    test('o que o painel grava é o que a app do cliente lê', () {
      final gravado = valorFiltrosDeDescoberta(
        abertoAgora: true,
        irBuscar: false,
        entregaGratis: true,
        dieta: false,
        etiquetasDieta: const ['vegan'],
        ordemPadrao: OrdemLojas.maisRapido,
      );
      expect(gravado['default_sort'], 'mais_rapido');
      expect(gravado['dietary_tags'], ['vegan']);
      final lido = ConfigFiltrosLojas.fromJson(gravado);
      expect(lido.ordemPadrao, OrdemLojas.maisRapido);
      expect(lido.abertoAgora, isTrue);
      expect(lido.irBuscar, isFalse);
      expect(lido.entregaGratis, isTrue);
    });

    test('cada ordem tem nome próprio no painel, com explicação', () {
      final nomes = OrdemLojas.values.map(rotuloOrdemAdmin).toList();
      // parceiros-primeiro 23/12: são 6 com "Recomendadas"; todas diferentes.
      expect(nomes.toSet().length, OrdemLojas.values.length);
      for (final n in nomes) {
        expect(n, contains('('), reason: 'termo explicado entre parênteses');
      }
    });
  });

  group('contagem de pedidos do servidor (lojas_mais_pedidas)', () {
    test('lê as linhas {restaurant_id, posicao}', () {
      final m = LojasMaisPedidas.lerLinhas([
        {'restaurant_id': 'continente-guarda', 'posicao': 1},
        {'restaurant_id': 'boom-burger-guarda', 'posicao': 3},
      ]);
      expect(m, {'continente-guarda': 1, 'boom-burger-guarda': 3});
    });

    test('linhas estragadas ficam de fora; resposta estranha dá mapa vazio',
        () {
      final m = LojasMaisPedidas.lerLinhas([
        {'restaurant_id': '', 'posicao': 1},
        {'restaurant_id': 'a', 'posicao': null},
        {'restaurant_id': 'b', 'posicao': 0},
        {'restaurant_id': 'c', 'posicao': '2'},
        'lixo',
      ]);
      expect(m, {'c': 2});
      expect(LojasMaisPedidas.lerLinhas(null), isEmpty);
      expect(LojasMaisPedidas.lerLinhas('erro'), isEmpty);
    });
  });

  group('interruptor feature_ordenar_lojas', () {
    tearDown(() => InterruptoresApp.instance.esquecer());

    test('nasce ligado e desliga pelo painel', () async {
      expect(InterruptoresApp.ordenarLojas, 'feature_ordenar_lojas');
      // Servidor sem a linha (ainda): vale o valor de recurso, ligado.
      InterruptoresApp.instance.definirParaTeste({});
      expect(await InterruptoresApp.instance.ligado(InterruptoresApp.ordenarLojas),
          isTrue);
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.ordenarLojas: false});
      expect(await InterruptoresApp.instance.ligado(InterruptoresApp.ordenarLojas),
          isFalse);
    });

    // Revisão B7: o primeiro desenho da lista usa o último valor conhecido,
    // sem esperar pelo servidor.
    test('sem esperar pelo servidor: último valor conhecido, senão ligado', () {
      InterruptoresApp.instance.esquecer();
      expect(
          InterruptoresApp.instance.ligadoAgora(InterruptoresApp.ordenarLojas),
          isTrue);
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.ordenarLojas: false});
      expect(
          InterruptoresApp.instance.ligadoAgora(InterruptoresApp.ordenarLojas),
          isFalse);
      // Um interruptor que nasce desligado continua desligado sem leitura.
      InterruptoresApp.instance.esquecer();
      expect(
          InterruptoresApp.instance
              .ligadoAgora(InterruptoresApp.modoOcupadoParceiro),
          isFalse);
    });

    test('o painel "Definições da plataforma" deixa ligar e desligar', () {
      expect(kInterruptoresApp, contains('feature_ordenar_lojas'));
    });
  });

  group('botão "Ordenar" e folha das 5 opções', () {
    tearDown(() => BoraLang.notifier.value = AppLang.pt);

    testWidgets('o botão "Ordenar" aparece mesmo sem filtros ligados',
        (t) async {
      var toques = 0;
      await t.pumpWidget(_app(FiltrosRapidosLojas(
        config: ConfigFiltrosLojas.desligada,
        ativos: const FiltrosAtivos(),
        onChanged: (_) {},
        onOrdenar: () => toques++,
      )));
      expect(find.byKey(const Key('filtros_rapidos_lojas')), findsOneWidget);
      expect(find.text('Ordenar'), findsOneWidget);
      await t.tap(find.byKey(const Key('chip_ordenar')));
      expect(toques, 1);
      // Zona do polegar: pelo menos 44 px de altura.
      expect(t.getSize(find.byKey(const Key('chip_ordenar'))).height,
          greaterThanOrEqualTo(44));
    });

    testWidgets('o botão "Ordenar" fica antes dos filtros rápidos', (t) async {
      await t.pumpWidget(_app(FiltrosRapidosLojas(
        config: const ConfigFiltrosLojas(abertoAgora: true),
        ativos: const FiltrosAtivos(),
        onChanged: (_) {},
        onOrdenar: () {},
      )));
      final ordenar = t.getTopLeft(find.byKey(const Key('chip_ordenar'))).dx;
      final aberto = t.getTopLeft(find.byKey(const Key('filtro_aberto_agora'))).dx;
      expect(ordenar, lessThan(aberto));
    });

    testWidgets('a folha mostra as 5 opções e escolhe com um toque', (t) async {
      OrdemLojas? escolhida;
      await t.pumpWidget(_app(Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            escolhida = await mostrarFolhaOrdenarLojas(
              context,
              atual: OrdemLojas.maisPerto,
              opcoes: OrdemLojas.values,
            );
          },
          child: const Text('abrir'),
        ),
      )));
      await t.tap(find.text('abrir'));
      await t.pumpAndSettle();

      expect(find.text('Ordenar por'), findsOneWidget);
      for (final texto in [
        'Mais perto',
        'Mais rápido',
        'Mais barato',
        'Melhor nota',
        'Mais pedidos',
      ]) {
        expect(find.text(texto), findsOneWidget, reason: texto);
      }
      // A ordem em uso vem marcada; as outras não.
      expect(
          find.descendant(
              of: find.byKey(const Key('ordem_mais_perto')),
              matching: find.byIcon(Icons.check_circle)),
          findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      // Cada opção tem pelo menos 48 px de altura.
      expect(t.getSize(find.byKey(const Key('ordem_melhor_nota'))).height,
          greaterThanOrEqualTo(48));

      await t.tap(find.byKey(const Key('ordem_melhor_nota')));
      await t.pumpAndSettle();
      expect(escolhida, OrdemLojas.melhorNota);
      expect(find.text('Ordenar por'), findsNothing, reason: 'a folha fecha');
    });

    testWidgets('sem contagem do servidor a folha não oferece "Mais pedidos"',
        (t) async {
      await t.pumpWidget(_app(Builder(
        builder: (context) => TextButton(
          onPressed: () => mostrarFolhaOrdenarLojas(
            context,
            atual: OrdemLojas.maisPerto,
            opcoes: opcoesDeOrdem(temPedidos: false),
          ),
          child: const Text('abrir'),
        ),
      )));
      await t.tap(find.text('abrir'));
      await t.pumpAndSettle();
      expect(find.text('Mais pedidos'), findsNothing);
      expect(find.text('Melhor nota'), findsOneWidget);
    });

    testWidgets('em inglês a folha sai em inglês', (t) async {
      BoraLang.notifier.value = AppLang.en;
      await t.pumpWidget(_app(Builder(
        builder: (context) => TextButton(
          onPressed: () => mostrarFolhaOrdenarLojas(
            context,
            atual: OrdemLojas.maisPerto,
            opcoes: OrdemLojas.values,
          ),
          child: const Text('abrir'),
        ),
      )));
      await t.tap(find.text('abrir'));
      await t.pumpAndSettle();
      for (final texto in [
        'Sort by',
        'Nearest',
        'Fastest',
        'Cheapest',
        'Top rated',
        'Most ordered',
      ]) {
        expect(find.text(texto), findsOneWidget, reason: texto);
      }
    });
  });

  group('SQL proposto (não aplicado por este bloco)', () {
    final sql = File(
            'supabase/migrations/PROPOSTA_20261205_nota90_b7_ordenar_lojas.sql')
        .readAsStringSync();

    test('a função nasce fechada a anónimos e só devolve a posição', () {
      expect(sql, contains('create or replace function public.lojas_mais_pedidas'));
      expect(
          sql,
          contains(
              'revoke all on function public.lojas_mais_pedidas(integer) from public, anon'));
      expect(
          sql,
          contains(
              'grant execute on function public.lojas_mais_pedidas(integer) to authenticated'));
      expect(sql, contains("set search_path to 'public'"));
      expect(sql.contains('current_user'), isFalse);
      // Só agregados: nada de cliente, morada ou valor sai da função.
      expect(sql, contains('returns table (restaurant_id text, posicao integer)'));
    });

    test('o interruptor nasce ligado e não desfaz a escolha do admin', () {
      expect(sql, contains("'feature_ordenar_lojas'"));
      expect(sql, contains('on conflict (key) do nothing'));
    });
  });
}
