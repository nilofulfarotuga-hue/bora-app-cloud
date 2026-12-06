// nota-90-2026-12-05 · B10 — PÁGINA INICIAL VIVA E PESSOAL.
//
// O que se prova aqui:
//   · a função pura (hora, tempo, evento, tem pedidos?) → lista ordenada de secções,
//     com um teste por faixa horária e por combinação de tempo;
//   · a saudação pela hora e pelo nome (sem nome para o visitante);
//   · o store: interruptor desligado = página de sempre; cada leitura falha sozinha;
//     o "Para ti" de uma conta nunca fica à vista de outra;
//   · os widgets: tudo o que aparece é clicável e leva ao destino certo; o que não
//     tem para onde ir não se desenha;
//   · as regras da casa na proposta SQL, na Edge Function e na ligação à página.
//
// As 4 fotos com o relógio injetado estão em test/golden/nota90_b10_inicio_vivo_fotos_test.dart
// e o painel admin em test/nota90_b10_admin_inicio_vivo_test.dart.
import 'dart:async';
import 'dart:io';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/inicio_vivo.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/stores/inicio_vivo_store.dart';
import 'package:bora_app/utils/cozinhas.dart';
import 'package:bora_app/utils/home_destino.dart';
import 'package:bora_app/utils/inicio_vivo.dart';
import 'package:bora_app/widgets/home/inicio_vivo_seccoes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _proposta = 'supabase/migrations/PROPOSTA_20261205_nota90_b10_inicio_vivo.sql';

DateTime _as(int hora, [int minuto = 0]) => DateTime(2026, 12, 5, hora, minuto);

TempoGuarda _tempo(double graus, {bool chuva = false}) =>
    TempoGuarda(temperatura: graus, chuva: chuva);

RestaurantModel _loja(
  String id, {
  String cozinha = '',
  bool online = true,
  bool emBreve = false,
  BusinessCategory categoria = BusinessCategory.restaurant,
}) =>
    RestaurantModel(
      id: id,
      name: 'Loja $id',
      phone: '',
      address: '',
      email: '',
      photoUrl: '',
      cuisineType: cozinha,
      isPartner: true,
      category: categoria,
      isOnline: online,
      comingSoon: emBreve,
    );

/// Todas as cozinhas dos atalhos com pelo menos uma loja a vender.
final _todasAsLojas = [
  _loja('piz', cozinha: 'Pizzas · Massas'),
  _loja('sus', cozinha: 'Sushi · Japonesa'),
  _loja('bur', cozinha: 'Hambúrgueres'),
  _loja('keb', cozinha: 'Kebab'),
  _loja('aca', cozinha: 'Açaí'),
];

const _evento = EventoInicio(
  id: 'e1',
  tipo: 'feriado_municipal',
  titulo: 'Dia da Cidade da Guarda',
  subtitulo: 'Hoje é feriado na Guarda: pede sem saíres de casa.',
  tituloEn: 'Guarda City Day',
  subtituloEn: 'A holiday in Guarda: order without leaving home.',
  tipoDestino: 'cozinha',
  destino: 'pizza',
);

InicioVivoStore _store({
  required DateTime relogio,
  Map<String, bool> interruptores = const {},
  EstadoInicioVivo estado = EstadoInicioVivo.vazio,
  ParaTi paraTi = ParaTi.vazio,
  LerEstadoInicioVivo? lerEstado,
  LerParaTi? lerParaTi,
}) {
  bool valor(String chave) => interruptores[chave] ?? true;
  return InicioVivoStore(
    relogio: () => relogio,
    interruptor: (c) async => valor(c),
    interruptorAgora: valor,
    lerEstado: lerEstado ?? () async => estado,
    lerParaTi: lerParaTi ?? () async => paraTi,
  );
}

Widget _app(Widget filho) => MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: filho)),
    );

void _ecraLargo(WidgetTester t) {
  t.view.physicalSize = const Size(1400, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

void main() {
  group('a hora (relógio de Lisboa) → faixa horária', () {
    const esperado = <(int, int, FaixaHoraria)>[
      (0, 0, FaixaHoraria.noite),
      (5, 59, FaixaHoraria.noite),
      (6, 0, FaixaHoraria.pequenoAlmoco),
      (8, 0, FaixaHoraria.pequenoAlmoco),
      (10, 59, FaixaHoraria.pequenoAlmoco),
      (11, 0, FaixaHoraria.almoco),
      (13, 0, FaixaHoraria.almoco),
      (14, 59, FaixaHoraria.almoco),
      (15, 0, FaixaHoraria.lanche),
      (17, 0, FaixaHoraria.lanche),
      (18, 59, FaixaHoraria.lanche),
      (19, 0, FaixaHoraria.jantar),
      (21, 0, FaixaHoraria.jantar),
      (22, 59, FaixaHoraria.jantar),
      (23, 0, FaixaHoraria.noite),
    ];
    for (final (h, m, faixa) in esperado) {
      test('${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')} → ${faixa.name}', () {
        expect(faixaDaHora(_as(h, m)), faixa);
      });
    }

    test('as 24 horas do dia caem todas numa faixa e as 5 faixas existem', () {
      final vistas = {for (var h = 0; h < 24; h++) faixaDaHora(_as(h))};
      expect(vistas, FaixaHoraria.values.toSet());
    });
  });

  group('saudação pelo nome e pela hora', () {
    test('manhã, tarde e noite com o primeiro nome', () {
      expect(saudacaoDaHora(_as(8), nome: 'Ana Silva'), 'Bom dia, Ana');
      expect(saudacaoDaHora(_as(11, 59), nome: 'Ana Silva'), 'Bom dia, Ana');
      expect(saudacaoDaHora(_as(12), nome: 'Ana Silva'), 'Boa tarde, Ana');
      expect(saudacaoDaHora(_as(17), nome: 'Ana'), 'Boa tarde, Ana');
      expect(saudacaoDaHora(_as(19, 59), nome: 'Ana'), 'Boa tarde, Ana');
      expect(saudacaoDaHora(_as(20), nome: 'Ana'), 'Boa noite, Ana');
      expect(saudacaoDaHora(_as(21), nome: '  Ana   Maria '), 'Boa noite, Ana');
      expect(saudacaoDaHora(_as(3), nome: 'Ana'), 'Boa noite, Ana');
      expect(saudacaoDaHora(_as(6), nome: 'Ana'), 'Bom dia, Ana');
    });

    test('visitante: sem nome', () {
      expect(saudacaoDaHora(_as(8)), 'Bom dia!');
      expect(saudacaoDaHora(_as(13), nome: ''), 'Boa tarde!');
      expect(saudacaoDaHora(_as(21), nome: '   '), 'Boa noite!');
    });

    test('em inglês também', () {
      BoraLang.notifier.value = AppLang.en;
      addTearDown(() => BoraLang.notifier.value = AppLang.pt);
      expect(saudacaoDaHora(_as(8), nome: 'Ana'), 'Good morning, Ana');
      expect(saudacaoDaHora(_as(13)), 'Good afternoon!');
      expect(saudacaoDaHora(_as(21), nome: 'Ana'), 'Good evening, Ana');
    });
  });

  group('o tempo na Guarda → o que puxa', () {
    // (graus, chove?, estado esperado, puxão esperado)
    const combinacoes = <(double, bool, EstadoDoTempo, PuxaoDoTempo)>[
      (4, true, EstadoDoTempo.chuvaEFrio, PuxaoDoTempo.quentes),
      (10, true, EstadoDoTempo.chuvaEFrio, PuxaoDoTempo.quentes),
      (15, true, EstadoDoTempo.chuva, PuxaoDoTempo.quentes),
      (24.9, true, EstadoDoTempo.chuva, PuxaoDoTempo.quentes),
      (-2, false, EstadoDoTempo.frio, PuxaoDoTempo.quentes),
      (10, false, EstadoDoTempo.frio, PuxaoDoTempo.quentes),
      (10.1, false, EstadoDoTempo.ameno, PuxaoDoTempo.nenhum),
      (18, false, EstadoDoTempo.ameno, PuxaoDoTempo.nenhum),
      (24.9, false, EstadoDoTempo.ameno, PuxaoDoTempo.nenhum),
      (25, false, EstadoDoTempo.calor, PuxaoDoTempo.frescos),
      (33, false, EstadoDoTempo.calor, PuxaoDoTempo.frescos),
      // trovoada de verão: nem sopas nem gelados
      (30, true, EstadoDoTempo.ameno, PuxaoDoTempo.nenhum),
    ];
    for (final (graus, chuva, estado, puxao) in combinacoes) {
      test('$graus °C ${chuva ? 'com chuva' : 'sem chuva'} → ${estado.name} → ${puxao.name}', () {
        final e = estadoDoTempo(_tempo(graus, chuva: chuva));
        expect(e, estado);
        expect(puxaoDoTempo(e), puxao);
      });
    }

    test('sem valor do servidor: não puxa nada', () {
      expect(estadoDoTempo(null), isNull);
      expect(puxaoDoTempo(null), PuxaoDoTempo.nenhum);
      expect(sugestaoDoTempo(null), isNull);
    });

    test('os limites do painel mudam o que conta como frio e calor', () {
      const limites = LimitesDoTempo(frioAte: 5, calorDesde: 30);
      expect(estadoDoTempo(_tempo(8), limites: limites), EstadoDoTempo.ameno);
      expect(estadoDoTempo(_tempo(27), limites: limites), EstadoDoTempo.ameno);
      expect(estadoDoTempo(_tempo(5), limites: limites), EstadoDoTempo.frio);
      expect(estadoDoTempo(_tempo(30), limites: limites), EstadoDoTempo.calor);
    });

    test('chuva e frio: sopas e pratos quentes, com os graus no título', () {
      final c = sugestaoDoTempo(_tempo(3.6, chuva: true))!;
      expect(c.titulo, 'Chuva e frio na Guarda: 4 °C');
      expect(c.subtitulo, 'Sopas e pratos quentes, sem saíres de casa.');
      expect([for (final a in c.atalhos) '${a.tipo}:${a.destino}'],
          ['pesquisa:sopa', 'pesquisa:chá', 'categoria:restaurantes']);
    });

    test('só chuva e só frio têm título próprio e puxam o mesmo', () {
      expect(sugestaoDoTempo(_tempo(15, chuva: true))!.titulo, 'Está a chover na Guarda: 15 °C');
      expect(sugestaoDoTempo(_tempo(-1.6))!.titulo, 'Está frio na Guarda: -2 °C');
      expect(sugestaoDoTempo(_tempo(-1.6))!.atalhos.first.destino, 'sopa');
    });

    test('calor: gelados e bebidas', () {
      final c = sugestaoDoTempo(_tempo(29.4))!;
      expect(c.titulo, 'Está calor na Guarda: 29 °C');
      expect(c.subtitulo, 'Gelados e bebidas frescas a caminho.');
      expect([for (final a in c.atalhos) '${a.tipo}:${a.destino}'],
          ['pesquisa:gelado', 'pesquisa:sumo', 'cozinha:acai']);
    });

    test('ameno: a página fica sem a sugestão do tempo', () {
      expect(sugestaoDoTempo(_tempo(18)), isNull);
      expect(sugestaoDoTempo(_tempo(30, chuva: true)), isNull);
    });
  });

  group('o que mostrar agora: (hora, tempo, evento, tem pedidos?) → secções', () {
    const s = SeccaoInicio.values;
    final porFaixa = <FaixaHoraria, List<SeccaoInicio>>{
      FaixaHoraria.pequenoAlmoco: [
        SeccaoInicio.habituais, SeccaoInicio.destaqueDaHora, SeccaoInicio.checkin,
        SeccaoInicio.categorias, SeccaoInicio.receita, SeccaoInicio.paraTi,
        SeccaoInicio.faixas, SeccaoInicio.lojas,
      ],
      FaixaHoraria.almoco: [
        SeccaoInicio.habituais, SeccaoInicio.destaqueDaHora, SeccaoInicio.categorias,
        SeccaoInicio.paraTi, SeccaoInicio.checkin, SeccaoInicio.faixas,
        SeccaoInicio.receita, SeccaoInicio.lojas,
      ],
      FaixaHoraria.lanche: [
        SeccaoInicio.habituais, SeccaoInicio.destaqueDaHora, SeccaoInicio.categorias,
        SeccaoInicio.receita, SeccaoInicio.paraTi, SeccaoInicio.checkin,
        SeccaoInicio.faixas, SeccaoInicio.lojas,
      ],
      FaixaHoraria.jantar: [
        SeccaoInicio.habituais, SeccaoInicio.destaqueDaHora, SeccaoInicio.categorias,
        SeccaoInicio.paraTi, SeccaoInicio.faixas, SeccaoInicio.checkin,
        SeccaoInicio.receita, SeccaoInicio.lojas,
      ],
      FaixaHoraria.noite: [
        SeccaoInicio.habituais, SeccaoInicio.destaqueDaHora, SeccaoInicio.categorias,
        SeccaoInicio.checkin, SeccaoInicio.paraTi, SeccaoInicio.faixas,
        SeccaoInicio.receita, SeccaoInicio.lojas,
      ],
    };

    for (final faixa in FaixaHoraria.values) {
      test('${faixa.name}: cliente que já pediu, tempo ameno, sem evento', () {
        expect(oQueMostrarAgora(faixa: faixa, temPedidos: true), porFaixa[faixa]);
      });
    }

    test('as cinco faixas dão cinco ordens diferentes', () {
      final ordens = {
        for (final f in FaixaHoraria.values)
          oQueMostrarAgora(faixa: f, temPedidos: true).map((x) => x.name).join('>'),
      };
      expect(ordens, hasLength(5));
    });

    for (final faixa in FaixaHoraria.values) {
      for (final puxao in PuxaoDoTempo.values) {
        test('${faixa.name} + tempo que puxa ${puxao.name}', () {
          final r = oQueMostrarAgora(faixa: faixa, temPedidos: true, tempo: puxao);
          if (puxao == PuxaoDoTempo.nenhum) {
            expect(r, isNot(contains(SeccaoInicio.tempo)));
            expect(r, porFaixa[faixa]);
          } else {
            // a sugestão do tempo entra logo depois dos habituais, antes do destaque da hora
            expect(r.indexOf(SeccaoInicio.tempo), 1);
            expect(r.indexOf(SeccaoInicio.destaqueDaHora), 2);
            expect(r.where((x) => x != SeccaoInicio.tempo).toList(), porFaixa[faixa]);
          }
        });
      }
    }

    test('com evento, a faixa do evento é a primeira coisa', () {
      for (final f in FaixaHoraria.values) {
        final r = oQueMostrarAgora(
            faixa: f, temPedidos: true, tempo: PuxaoDoTempo.quentes, temEvento: true);
        expect(r.take(4).toList(), [
          SeccaoInicio.evento, SeccaoInicio.habituais, SeccaoInicio.tempo,
          SeccaoInicio.destaqueDaHora,
        ]);
      }
    });

    test('visitante ou cliente novo: sem habituais e sem "Para ti"', () {
      for (final f in FaixaHoraria.values) {
        final r = oQueMostrarAgora(faixa: f, temPedidos: false);
        expect(r, isNot(contains(SeccaoInicio.habituais)));
        expect(r, isNot(contains(SeccaoInicio.paraTi)));
        expect(r.first, SeccaoInicio.destaqueDaHora);
      }
    });

    test('"Para ti" desligado no painel sai, o resto fica igual', () {
      for (final f in FaixaHoraria.values) {
        expect(
          oQueMostrarAgora(faixa: f, temPedidos: true, paraTiLigado: false),
          porFaixa[f]!.where((x) => x != SeccaoInicio.paraTi).toList(),
        );
      }
    });

    test('em qualquer combinação: sem repetidos, destaque sempre, lojas sempre no fim, nada do de sempre se perde', () {
      for (final f in FaixaHoraria.values) {
        for (final p in PuxaoDoTempo.values) {
          for (final evento in [true, false]) {
            for (final pedidos in [true, false]) {
              final r = oQueMostrarAgora(
                  faixa: f, temPedidos: pedidos, tempo: p, temEvento: evento);
              expect(r.toSet(), hasLength(r.length));
              expect(r, contains(SeccaoInicio.destaqueDaHora));
              expect(r.last, SeccaoInicio.lojas);
              for (final antiga in ordemDeSempre) {
                if (antiga == SeccaoInicio.habituais && !pedidos) continue;
                expect(r, contains(antiga), reason: '$f $p $evento $pedidos');
              }
            }
          }
        }
      }
      expect(s, hasLength(10));
    });

    test('a ordem de sempre (interruptor desligado) é a da página antes deste bloco', () {
      expect(ordemDeSempre, [
        SeccaoInicio.habituais, SeccaoInicio.checkin, SeccaoInicio.categorias,
        SeccaoInicio.receita, SeccaoInicio.faixas, SeccaoInicio.lojas,
      ]);
    });
  });

  group('destaque da hora e atalhos: nada morto', () {
    test('cada faixa tem o seu título e pelo menos dois atalhos', () {
      final titulos = {for (final f in FaixaHoraria.values) destaqueDaHora(f).titulo};
      expect(titulos, {
        'Pequeno-almoço na Guarda', 'Hora do almoço', 'Hora do lanche',
        'Jantar em casa', 'Ainda acordado?',
      });
      for (final f in FaixaHoraria.values) {
        expect(destaqueDaHora(f).atalhos.length, greaterThanOrEqualTo(2));
      }
    });

    test('todos os atalhos levam a uma página de venda que existe', () {
      final cartoes = [
        for (final f in FaixaHoraria.values) destaqueDaHora(f),
        sugestaoDoTempo(_tempo(3, chuva: true))!,
        sugestaoDoTempo(_tempo(30))!,
      ];
      for (final c in cartoes) {
        for (final a in c.atalhos) {
          expect(a.rotulo.trim(), isNotEmpty);
          switch (a.tipo) {
            case 'categoria':
              expect(ecraDaCategoriaParaTeste(a.destino), isNotNull,
                  reason: 'categoria ${a.destino} não abre nada');
            case 'cozinha':
              expect(const {'pizza', 'sushi', 'hamburguer', 'kebab', 'acai'},
                  contains(a.destino));
              expect(chaveCozinha(a.rotulo), a.destino);
            case 'pesquisa':
              expect(a.destino.length, greaterThanOrEqualTo(3));
            default:
              fail('tipo de atalho desconhecido: ${a.tipo}');
          }
        }
      }
    });

    test('atalho de cozinha sem nenhuma loja a vender não se mostra', () {
      final atalhos = destaqueDaHora(FaixaHoraria.almoco).atalhos;
      final r = atalhosComSaida(atalhos, {'pizza'});
      expect([for (final a in r) '${a.tipo}:${a.destino}'],
          ['categoria:restaurantes', 'cozinha:pizza']);
      // categorias e pesquisas ficam sempre
      expect(atalhosComSaida(destaqueDaHora(FaixaHoraria.pequenoAlmoco).atalhos, {}),
          hasLength(4));
    });

    test('as cozinhas com saída vêm só de restaurantes online e sem "Em breve"', () {
      expect(
        cozinhasComLojas([
          _loja('a', cozinha: 'Pizzas · Massas'),
          _loja('b', cozinha: 'Sushi', online: false),
          _loja('c', cozinha: 'Kebab', emBreve: true),
          _loja('d', cozinha: 'Açaí', categoria: BusinessCategory.supermarket),
          _loja('e', cozinha: 'Fast Food'),
        ]),
        {'pizza', 'massas', 'hamburguer'},
      );
    });
  });

  group('o que vem do servidor', () {
    test('estado completo: tempo, limites e eventos', () {
      final e = EstadoInicioVivo.doServidor({
        'ok': true,
        'ligado': true,
        'hoje': '2026-12-05',
        'tempo': {'temperatura': 4.3, 'chuva': true, 'lido_em': '2026-12-05T13:07:00+00:00'},
        'frio_ate': 8,
        'calor_desde': '27',
        'eventos': [
          {
            'id': 'e1', 'tipo': 'feriado_municipal', 'titulo': 'Dia da Cidade da Guarda',
            'subtitulo': null, 'titulo_en': 'Guarda City Day',
            'tipo_destino': 'cozinha', 'destino': 'pizza',
          },
          // sem destino: uma faixa que não leva a lado nenhum não se mostra
          {'id': 'e2', 'tipo': 'outro', 'titulo': 'Sem saída', 'tipo_destino': 'categoria', 'destino': ' '},
          {'id': 'e3', 'tipo': 'outro', 'titulo': '', 'tipo_destino': 'categoria', 'destino': 'lojas'},
          'lixo',
        ],
      });
      expect(e.tempo!.temperatura, 4.3);
      expect(e.tempo!.chuva, isTrue);
      expect(e.tempo!.lidoEm, DateTime.utc(2026, 12, 5, 13, 7));
      expect(e.limites.frioAte, 8);
      expect(e.limites.calorDesde, 27);
      expect(e.eventos, hasLength(1));
      expect(e.eventos.single.tituloNoIdioma(ingles: true), 'Guarda City Day');
      expect(e.eventos.single.subtituloNoIdioma(ingles: true), isNull);
      expect(e.eventos.single.tituloNoIdioma(ingles: false), 'Dia da Cidade da Guarda');
    });

    test('sem tempo, com resposta estranha ou ok=false: a página segue sem essas partes', () {
      expect(EstadoInicioVivo.doServidor({'ok': true, 'tempo': null, 'eventos': []}).tempo, isNull);
      expect(EstadoInicioVivo.doServidor({'ok': false, 'tempo': {'temperatura': 3, 'chuva': true}}).tempo, isNull);
      expect(EstadoInicioVivo.doServidor(null).eventos, isEmpty);
      expect(EstadoInicioVivo.doServidor('erro').tempo, isNull);
      expect(TempoGuarda.doServidor({'temperatura': 'frio', 'chuva': true}), isNull);
      expect(TempoGuarda.doServidor({'temperatura': 3}), isNull);
      expect(TempoGuarda.doServidor({'temperatura': '4,5', 'chuva': false})!.temperatura, 4.5);
    });

    test('limites sem sentido voltam aos de origem (10 e 25)', () {
      expect(LimitesDoTempo.doServidor(30, 20).frioAte, 10);
      expect(LimitesDoTempo.doServidor(30, 20).calorDesde, 25);
      expect(LimitesDoTempo.doServidor(null, 25).frioAte, 10);
      expect(LimitesDoTempo.doServidor('x', 'y').calorDesde, 25);
    });

    test('"Para ti": pratos, lojas habituais e parecidas', () {
      final p = ParaTi.doServidor({
        'ok': true,
        'pratos': [
          {'product_id': 'p-marg', 'restaurant_id': 'piz', 'nome': 'Pizza Margherita', 'vezes': 3},
          {'product_id': '', 'restaurant_id': 'piz', 'nome': 'Sem código', 'vezes': 1},
          {'product_id': 'p-x', 'restaurant_id': 'piz', 'nome': ' ', 'vezes': 1},
        ],
        'lojas': [
          {'id': 'piz', 'vezes': 4, 'motivo': 'habitual'},
          {'id': 'piz-2', 'vezes': 0, 'motivo': 'parecida'},
          {'vezes': 2},
        ],
      });
      expect(p.pratos.single.productId, 'p-marg');
      expect(p.pratos.single.vezes, 3);
      expect([for (final l in p.lojas) '${l.id}:${l.habitual}'], ['piz:true', 'piz-2:false']);
      expect(p.semNada, isFalse);
      expect(ParaTi.doServidor({'ok': false, 'reason': 'sem_sessao'}).semNada, isTrue);
      expect(ParaTi.doServidor({'ok': true, 'pratos': [], 'lojas': []}).semNada, isTrue);
    });
  });

  group('InicioVivoStore', () {
    const estadoCheio = EstadoInicioVivo(
      tempo: TempoGuarda(temperatura: 3, chuva: true),
      eventos: [_evento],
    );
    const paraTiCheio = ParaTi(
      pratos: [PratoParaTi(productId: 'p1', restaurantId: 'piz', nome: 'Pizza', vezes: 2)],
      lojas: [LojaParaTi(id: 'piz', vezes: 2, habitual: true)],
    );

    test('interruptor desligado: a ordem de sempre e nada se pede ao servidor', () async {
      var pedidos = 0;
      final store = _store(
        relogio: _as(8),
        interruptores: {InterruptoresApp.inicioVivo: false},
        lerEstado: () async {
          pedidos++;
          return estadoCheio;
        },
        lerParaTi: () async {
          pedidos++;
          return paraTiCheio;
        },
      );
      await store.carregar(sessao: 'ana');
      expect(store.ligado, isFalse);
      expect(store.seccoes(temHabituais: true), ordemDeSempre);
      expect(store.seccoes(temHabituais: false), ordemDeSempre);
      expect(pedidos, 0);
    });

    test('a app nasce com a página viva DESLIGADA e as três partes ligadas', () {
      InterruptoresApp.instance.definirParaTeste({});
      addTearDown(InterruptoresApp.instance.esquecer);
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.inicioVivo), isFalse);
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.inicioVivoTempo), isTrue);
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.inicioVivoEventos), isTrue);
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.inicioVivoParaTi), isTrue);
      expect(InterruptoresApp.inicioVivo, 'feature_inicio_vivo');
    });

    test('ligado, 08:00, chuva e frio, evento e pedidos', () async {
      final store = _store(relogio: _as(8), estado: estadoCheio, paraTi: paraTiCheio);
      await store.carregar(sessao: 'ana');
      expect(store.ligado, isTrue);
      expect(store.faixa, FaixaHoraria.pequenoAlmoco);
      expect(store.saudacao(nome: 'Ana Silva'), 'Bom dia, Ana');
      expect(store.evento, _evento);
      expect(store.cartaoDoTempo!.titulo, 'Chuva e frio na Guarda: 3 °C');
      expect(store.seccoes(temHabituais: true), [
        SeccaoInicio.evento, SeccaoInicio.habituais, SeccaoInicio.tempo,
        SeccaoInicio.destaqueDaHora, SeccaoInicio.checkin, SeccaoInicio.categorias,
        SeccaoInicio.receita, SeccaoInicio.paraTi, SeccaoInicio.faixas, SeccaoInicio.lojas,
      ]);
    });

    test('a mesma pessoa às 08:00, 13:00, 17:00 e 21:00 vê quatro páginas diferentes', () async {
      final ordens = <String>{};
      final saudacoes = <String>[];
      for (final h in [8, 13, 17, 21]) {
        final store = _store(relogio: _as(h), paraTi: paraTiCheio);
        await store.carregar(sessao: 'ana');
        ordens.add(store.seccoes(temHabituais: true).map((s) => s.name).join('>'));
        saudacoes.add(store.saudacao(nome: 'Ana'));
      }
      expect(ordens, hasLength(4));
      expect(saudacoes, ['Bom dia, Ana', 'Boa tarde, Ana', 'Boa tarde, Ana', 'Boa noite, Ana']);
    });

    test('tempo desligado no painel: sem sugestão do tempo, o resto fica', () async {
      final store = _store(
        relogio: _as(13),
        interruptores: {InterruptoresApp.inicioVivoTempo: false},
        estado: estadoCheio,
        paraTi: paraTiCheio,
      );
      await store.carregar(sessao: 'ana');
      expect(store.tempo, isNull);
      expect(store.cartaoDoTempo, isNull);
      expect(store.evento, isNotNull);
      expect(store.seccoes(temHabituais: true), isNot(contains(SeccaoInicio.tempo)));
      expect(store.seccoes(temHabituais: true), contains(SeccaoInicio.evento));
    });

    test('eventos desligados no painel: sem faixa de evento, o tempo fica', () async {
      final store = _store(
        relogio: _as(13),
        interruptores: {InterruptoresApp.inicioVivoEventos: false},
        estado: estadoCheio,
      );
      await store.carregar();
      expect(store.evento, isNull);
      expect(store.seccoes(temHabituais: false).first, SeccaoInicio.tempo);
    });

    test('"Para ti" desligado no painel: não se pede e não se mostra', () async {
      var pedidos = 0;
      final store = _store(
        relogio: _as(13),
        interruptores: {InterruptoresApp.inicioVivoParaTi: false},
        lerParaTi: () async {
          pedidos++;
          return paraTiCheio;
        },
      );
      await store.carregar(sessao: 'ana');
      expect(pedidos, 0);
      expect(store.paraTi.semNada, isTrue);
      expect(store.seccoes(temHabituais: true), isNot(contains(SeccaoInicio.paraTi)));
    });

    test('visitante: o "Para ti" nem se pede', () async {
      var pedidos = 0;
      final store = _store(
        relogio: _as(21),
        estado: estadoCheio,
        lerParaTi: () async {
          pedidos++;
          return paraTiCheio;
        },
      );
      await store.carregar();
      expect(pedidos, 0);
      expect(store.saudacao(), 'Boa noite!');
      expect(store.seccoes(temHabituais: false), [
        SeccaoInicio.evento, SeccaoInicio.tempo, SeccaoInicio.destaqueDaHora,
        SeccaoInicio.categorias, SeccaoInicio.faixas, SeccaoInicio.checkin,
        SeccaoInicio.receita, SeccaoInicio.lojas,
      ]);
    });

    test('o servidor do tempo falha: a página funciona, só sem tempo nem eventos', () async {
      final store = _store(
        relogio: _as(13),
        lerEstado: () async => throw TimeoutException('lento'),
        paraTi: paraTiCheio,
      );
      await store.carregar(sessao: 'ana');
      expect(store.ligado, isTrue);
      expect(store.tempo, isNull);
      expect(store.evento, isNull);
      expect(store.paraTi.pratos, hasLength(1));
      expect(store.seccoes(temHabituais: true), [
        SeccaoInicio.habituais, SeccaoInicio.destaqueDaHora, SeccaoInicio.categorias,
        SeccaoInicio.paraTi, SeccaoInicio.checkin, SeccaoInicio.faixas,
        SeccaoInicio.receita, SeccaoInicio.lojas,
      ]);
    });

    test('o "Para ti" falha: a página funciona, com o tempo e os eventos', () async {
      final store = _store(
        relogio: _as(13),
        estado: estadoCheio,
        lerParaTi: () async => throw Exception('rede'),
      );
      await store.carregar(sessao: 'ana');
      expect(store.paraTi.semNada, isTrue);
      expect(store.tempo, isNotNull);
      expect(store.seccoes(temHabituais: false), isNot(contains(SeccaoInicio.paraTi)));
    });

    test('entra outra conta: o "Para ti" da anterior sai logo, antes de chegar o novo', () async {
      final doBruno = Completer<ParaTi>();
      var chamadas = 0;
      final store = _store(
        relogio: _as(13),
        lerParaTi: () {
          chamadas++;
          return chamadas == 1 ? Future.value(paraTiCheio) : doBruno.future;
        },
      );
      await store.carregar(sessao: 'ana');
      expect(store.paraTi.pratos.single.productId, 'p1');

      final aCarregar = store.carregar(sessao: 'bruno');
      await Future<void>.delayed(Duration.zero);
      expect(store.paraTi.semNada, isTrue, reason: 'o Bruno não pode ver os pratos da Ana');
      doBruno.complete(const ParaTi(
          lojas: [LojaParaTi(id: 'sus', vezes: 1, habitual: true)]));
      await aCarregar;
      expect(store.paraTi.lojas.single.id, 'sus');
      expect(store.paraTi.pratos, isEmpty);
    });

    test('sai da conta: o "Para ti" desaparece', () async {
      final store = _store(relogio: _as(13), paraTi: paraTiCheio);
      await store.carregar(sessao: 'ana');
      expect(store.paraTi.semNada, isFalse);
      await store.carregar();
      expect(store.paraTi.semNada, isTrue);
    });

    test('avisa quem ouve e não rebenta se a página fechar a meio', () async {
      final devagar = Completer<EstadoInicioVivo>();
      final store = _store(relogio: _as(13), lerEstado: () => devagar.future);
      var avisos = 0;
      store.addListener(() => avisos++);
      final aCarregar = store.carregar(sessao: 'ana');
      await Future<void>.delayed(Duration.zero);
      expect(avisos, greaterThan(0));
      store.dispose();
      devagar.complete(estadoCheio);
      await aCarregar;
    });
  });

  group('widgets: tudo o que aparece é clicável e leva ao destino certo', () {
    for (final faixa in FaixaHoraria.values) {
      testWidgets('destaque de ${faixa.name}: cada atalho abre o seu destino', (t) async {
        _ecraLargo(t);
        final abertos = <String>[];
        final hora = switch (faixa) {
          FaixaHoraria.pequenoAlmoco => 8,
          FaixaHoraria.almoco => 13,
          FaixaHoraria.lanche => 17,
          FaixaHoraria.jantar => 21,
          FaixaHoraria.noite => 1,
        };
        final store = _store(relogio: _as(hora));
        await store.carregar();
        await t.pumpWidget(_app(SeccaoVivaInicio(
          seccao: SeccaoInicio.destaqueDaHora,
          store: store,
          lojas: _todasAsLojas,
          aoAbrir: (tipo, destino) => abertos.add('$tipo:$destino'),
        )));
        final cartao = destaqueDaHora(faixa);
        expect(find.text(cartao.titulo), findsOneWidget);
        expect(find.text(cartao.subtitulo), findsOneWidget);
        for (final a in cartao.atalhos) {
          await t.tap(find.byKey(Key('atalho_${a.tipo}_${a.destino}')));
        }
        expect(abertos, [for (final a in cartao.atalhos) '${a.tipo}:${a.destino}']);
      });
    }

    testWidgets('sem loja de sushi nem de kebab, esses atalhos não aparecem', (t) async {
      _ecraLargo(t);
      final store = _store(relogio: _as(13));
      await store.carregar();
      await t.pumpWidget(_app(SeccaoVivaInicio(
        seccao: SeccaoInicio.destaqueDaHora,
        store: store,
        lojas: [_loja('piz', cozinha: 'Pizzas'), _loja('sus', cozinha: 'Sushi', online: false)],
        aoAbrir: (_, __) {},
      )));
      expect(find.byKey(const Key('atalho_cozinha_pizza')), findsOneWidget);
      expect(find.byKey(const Key('atalho_categoria_restaurantes')), findsOneWidget);
      expect(find.byKey(const Key('atalho_cozinha_sushi')), findsNothing);
      expect(find.byKey(const Key('atalho_cozinha_kebab')), findsNothing);
      expect(find.byKey(const Key('atalho_cozinha_hamburguer')), findsNothing);
    });

    testWidgets('sugestão do tempo (chuva e frio): Sopas abre a pesquisa por sopa', (t) async {
      _ecraLargo(t);
      final abertos = <String>[];
      final store = _store(
          relogio: _as(13),
          estado: const EstadoInicioVivo(tempo: TempoGuarda(temperatura: 3, chuva: true)));
      await store.carregar();
      await t.pumpWidget(_app(SeccaoVivaInicio(
        seccao: SeccaoInicio.tempo,
        store: store,
        lojas: _todasAsLojas,
        aoAbrir: (tipo, destino) => abertos.add('$tipo:$destino'),
      )));
      expect(find.byKey(const Key('inicio_vivo_tempo')), findsOneWidget);
      expect(find.text('Chuva e frio na Guarda: 3 °C'), findsOneWidget);
      await t.tap(find.text('Sopas'));
      await t.tap(find.text('Chás'));
      await t.tap(find.text('Pratos quentes'));
      expect(abertos, ['pesquisa:sopa', 'pesquisa:chá', 'categoria:restaurantes']);
    });

    testWidgets('sugestão do tempo (calor): gelados, sumos e açaí', (t) async {
      _ecraLargo(t);
      final abertos = <String>[];
      final store = _store(
          relogio: _as(17),
          estado: const EstadoInicioVivo(tempo: TempoGuarda(temperatura: 31, chuva: false)));
      await store.carregar();
      await t.pumpWidget(_app(SeccaoVivaInicio(
        seccao: SeccaoInicio.tempo,
        store: store,
        lojas: _todasAsLojas,
        aoAbrir: (tipo, destino) => abertos.add('$tipo:$destino'),
      )));
      expect(find.text('Está calor na Guarda: 31 °C'), findsOneWidget);
      await t.tap(find.text('Gelados'));
      await t.tap(find.text('Sumos'));
      await t.tap(find.text('Açaí'));
      expect(abertos, ['pesquisa:gelado', 'pesquisa:sumo', 'cozinha:acai']);
    });

    testWidgets('tempo ameno ou sem valor: a secção do tempo não desenha nada', (t) async {
      for (final estado in const [
        EstadoInicioVivo.vazio,
        EstadoInicioVivo(tempo: TempoGuarda(temperatura: 18, chuva: false)),
      ]) {
        final store = _store(relogio: _as(13), estado: estado);
        await store.carregar();
        await t.pumpWidget(_app(SeccaoVivaInicio(
            seccao: SeccaoInicio.tempo, store: store, lojas: _todasAsLojas)));
        expect(find.byKey(const Key('inicio_vivo_tempo')), findsNothing);
        expect(find.byType(InkWell), findsNothing);
      }
    });

    testWidgets('faixa do evento: um toque leva ao destino escolhido no painel', (t) async {
      final abertos = <String>[];
      final store = _store(relogio: _as(13), estado: const EstadoInicioVivo(eventos: [_evento]));
      await store.carregar();
      await t.pumpWidget(_app(SeccaoVivaInicio(
        seccao: SeccaoInicio.evento,
        store: store,
        lojas: _todasAsLojas,
        aoAbrir: (tipo, destino) => abertos.add('$tipo:$destino'),
      )));
      expect(find.text('Dia da Cidade da Guarda'), findsOneWidget);
      expect(find.text('Hoje é feriado na Guarda: pede sem saíres de casa.'), findsOneWidget);
      await t.tap(find.byKey(const Key('inicio_vivo_evento')));
      expect(abertos, ['cozinha:pizza']);
    });

    testWidgets('faixa do evento em inglês usa o texto em inglês do painel', (t) async {
      BoraLang.notifier.value = AppLang.en;
      addTearDown(() => BoraLang.notifier.value = AppLang.pt);
      await t.pumpWidget(_app(const FaixaEventoInicio(evento: _evento)));
      expect(find.text('Guarda City Day'), findsOneWidget);
      expect(find.text('A holiday in Guarda: order without leaving home.'), findsOneWidget);
    });

    testWidgets('sem evento hoje: a faixa não se desenha', (t) async {
      final store = _store(relogio: _as(13));
      await store.carregar();
      await t.pumpWidget(_app(SeccaoVivaInicio(
          seccao: SeccaoInicio.evento, store: store, lojas: _todasAsLojas)));
      expect(find.byKey(const Key('inicio_vivo_evento')), findsNothing);
    });

    testWidgets('"Para ti": o prato abre o prato, a loja abre a loja', (t) async {
      _ecraLargo(t);
      final pratos = <String>[];
      final lojas = <String>[];
      const dados = ParaTi(
        pratos: [
          PratoParaTi(productId: 'p-marg', restaurantId: 'piz', nome: 'Pizza Margherita', vezes: 3),
          PratoParaTi(productId: 'p-uma', restaurantId: 'piz', nome: 'Pizza Diavola', vezes: 1),
        ],
        lojas: [
          LojaParaTi(id: 'piz', vezes: 4, habitual: true),
          LojaParaTi(id: 'aca', vezes: 1, habitual: true),
          LojaParaTi(id: 'sus', vezes: 0, habitual: false),
        ],
      );
      await t.pumpWidget(_app(ParaTiInicio(
        dados: dados,
        lojasPorId: {for (final r in _todasAsLojas) r.id: r},
        aoAbrirPrato: (p) => pratos.add(p.productId),
        aoAbrirLoja: (l) => lojas.add(l.id),
      )));
      expect(find.text('Para ti'), findsOneWidget);
      expect(find.text('Loja piz · pediste 3 vezes'), findsOneWidget);
      expect(find.text('Pediste 4 vezes'), findsOneWidget);
      expect(find.text('Já pediste aqui'), findsOneWidget);
      expect(find.text('Parecida com as que pedes'), findsOneWidget);
      await t.tap(find.byKey(const Key('para_ti_prato_p-marg')));
      await t.tap(find.byKey(const Key('para_ti_prato_p-uma')));
      await t.tap(find.byKey(const Key('para_ti_loja_piz')));
      await t.tap(find.byKey(const Key('para_ti_loja_aca')));
      await t.tap(find.byKey(const Key('para_ti_loja_sus')));
      expect(pratos, ['p-marg', 'p-uma']);
      expect(lojas, ['piz', 'aca', 'sus']);
    });

    testWidgets('"Para ti": loja desligada, "Em breve" ou desconhecida não aparece', (t) async {
      _ecraLargo(t);
      const dados = ParaTi(
        pratos: [
          PratoParaTi(productId: 'p-off', restaurantId: 'off', nome: 'Prato da desligada', vezes: 2),
          PratoParaTi(productId: 'p-ok', restaurantId: 'piz', nome: 'Pizza Margherita', vezes: 2),
        ],
        lojas: [
          LojaParaTi(id: 'off', vezes: 3, habitual: true),
          LojaParaTi(id: 'breve', vezes: 0, habitual: false),
          LojaParaTi(id: 'nao-existe', vezes: 1, habitual: true),
        ],
      );
      await t.pumpWidget(_app(ParaTiInicio(
        dados: dados,
        lojasPorId: {
          'piz': _loja('piz'),
          'off': _loja('off', online: false),
          'breve': _loja('breve', emBreve: true),
        },
      )));
      expect(find.byKey(const Key('para_ti_prato_p-ok')), findsOneWidget);
      expect(find.byKey(const Key('para_ti_prato_p-off')), findsNothing);
      expect(find.byKey(const Key('para_ti_loja_off')), findsNothing);
      expect(find.byKey(const Key('para_ti_loja_breve')), findsNothing);
      expect(find.byKey(const Key('para_ti_loja_nao-existe')), findsNothing);
    });

    testWidgets('"Para ti" sem nada para mostrar não desenha nem o título', (t) async {
      await t.pumpWidget(_app(ParaTiInicio(
        dados: const ParaTi(lojas: [LojaParaTi(id: 'off', vezes: 3, habitual: true)]),
        lojasPorId: {'off': _loja('off', online: false)},
      )));
      expect(find.byKey(const Key('inicio_vivo_para_ti')), findsNothing);
      expect(find.text('Para ti'), findsNothing);
    });

    testWidgets('letra grande do telemóvel (x2): os cartões não estouram', (t) async {
      t.view.physicalSize = const Size(320, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final store = _store(
        relogio: _as(8),
        estado: const EstadoInicioVivo(
            tempo: TempoGuarda(temperatura: 3, chuva: true), eventos: [_evento]),
        paraTi: const ParaTi(
          pratos: [PratoParaTi(productId: 'p', restaurantId: 'piz', nome: 'Pizza Margherita com nome comprido', vezes: 3)],
          lojas: [LojaParaTi(id: 'piz', vezes: 4, habitual: true)],
        ),
      );
      await store.carregar(sessao: 'ana');
      await t.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(320, 900), textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                for (final s in [
                  SeccaoInicio.evento, SeccaoInicio.tempo,
                  SeccaoInicio.destaqueDaHora, SeccaoInicio.paraTi,
                ])
                  SeccaoVivaInicio(
                      seccao: s, store: store, lojas: _todasAsLojas, aoAbrir: (_, __) {}),
              ]),
            ),
          ),
        ),
      ));
      expect(t.takeException(), isNull);
    });
  });

  group('ligação à página e ao resto da app', () {
    late String home;
    setUpAll(() => home = File('lib/screens/client_home_screen.dart').readAsStringSync());

    test('a página desenha as secções pela ordem que o store dá', () {
      expect(home, contains('in _inicioVivo.seccoes(temHabituais: temHabituais))'));
      expect(home, contains('..._seccao(context, s, authStore)'));
      expect(home, contains('SeccaoVivaInicio(seccao: seccao, store: _inicioVivo)'));
    });

    test('cada secção de sempre continua a ser o mesmo widget de antes', () {
      final i = home.indexOf('List<Widget> _seccao(');
      expect(i, greaterThan(0));
      final metodo = home.substring(i, home.indexOf('Widget _buildCategoryGrid(BuildContext context)'));
      for (final (seccao, widget) in const [
        ('habituais', 'MeusHabituais()'),
        ('checkin', 'CheckinDiarioCard('),
        ('categorias', '_buildCategoryGrid(context)'),
        ('receita', 'ReceitaDoDiaCard('),
        ('faixas', 'HomeBannerCarousel('),
        ('lojas', 'HomeFeedSections(sessaoId: authStore.userId)'),
      ]) {
        final ini = metodo.indexOf('case SeccaoInicio.$seccao:');
        expect(ini, greaterThanOrEqualTo(0), reason: seccao);
        final fim = metodo.indexOf('case SeccaoInicio.', ini + 10);
        final corpo = metodo.substring(ini, fim < 0 ? metodo.length : fim);
        expect(corpo, contains(widget), reason: seccao);
      }
      // cada um destes widgets aparece UMA vez na página: nada ficou em duplicado
      for (final w in ['MeusHabituais()', 'CheckinDiarioCard(', 'ReceitaDoDiaCard(', 'HomeBannerCarousel(', 'HomeFeedSections(']) {
        expect(w.allMatches(home).length, 1, reason: w);
      }
    });

    test('desligado, a saudação é a de sempre ("Olá, Ana!")', () {
      expect(home, contains('titleMaxLines: _inicioVivo.ligado ? 2 : null'));
      expect(home, contains('if (_inicioVivo.ligado) return _inicioVivo.saudacao(nome: name);'));
      expect(home, contains(r"return name.isEmpty ? 'Olá!' : 'Olá, ${name.split(' ').first}!';"));
    });

    test('os atalhos de pesquisa abrem a lupa já com o termo', () {
      final destino = File('lib/utils/home_destino.dart').readAsStringSync();
      expect(destino, contains("case 'pesquisa':"));
      expect(destino, contains('GlobalSearchScreen(consultaInicial: d)'));
      final lupa = File('lib/screens/global_search_screen.dart').readAsStringSync();
      expect(lupa, contains("final inicial = (widget.consultaInicial ?? '').trim();"));
      expect(lupa, contains('if (inicial.isNotEmpty) _usarTermo(inicial);'));
    });

    test('a app nunca fala com um serviço de meteorologia', () {
      final suspeitos = RegExp(r'open-?meteo|openweather|weatherapi|ipma\.pt|wttr\.in', caseSensitive: false);
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        expect(suspeitos.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
      }
      final servico = File('lib/services/inicio_vivo_service.dart').readAsStringSync();
      expect(servico, contains("'inicio_vivo_estado'"));
      expect(servico, contains("'inicio_vivo_para_ti'"));
      expect(servico, contains('.timeout('));
    });
  });

  group('Edge Function tempo-guarda', () {
    late String index;
    setUpAll(() => index = File('supabase/functions/tempo-guarda/index.ts').readAsStringSync());

    test('só o servidor entra, e a porta fecha antes de qualquer pedido à fonte', () {
      expect(index, contains('const recusa = await exigirServidor(req, cors);'));
      expect(index.indexOf('exigirServidor(req, cors)'), lessThan(index.indexOf('fetch(urlDoTempo()')));
      expect(index.indexOf('exigirServidor(req, cors)'), lessThan(index.indexOf('respostaAoPing(req, cors)')));
    });

    test('grava uma linha só, com a chave do servidor, e tem limite de tempo', () {
      expect(index, contains(".from('inicio_vivo_tempo')"));
      expect(index, contains("{ onConflict: 'id' }"));
      expect(index, contains('createClient(SUPABASE_URL, secretKey())'));
      expect(index, contains('AbortSignal.timeout('));
      expect(index, isNot(contains('SUPABASE_SERVICE_ROLE_KEY')));
    });

    test('resposta inválida da fonte não grava nada', () {
      expect(index.indexOf('if (!tempo) {'), lessThan(index.indexOf('.upsert(')));
      expect(index.indexOf('if (!r.ok) {'), lessThan(index.indexOf('.upsert(')));
    });

    test('está registada sem verify_jwt (a porta é o exigirServidor)', () {
      final toml = File('supabase/config.toml').readAsStringSync();
      expect(toml, contains('[functions.tempo-guarda]\nverify_jwt = false'));
    });
  });

  group('proposta SQL cumpre as regras da casa', () {
    late String sql;
    late String codigo; // sem as linhas de comentário
    setUpAll(() {
      sql = File(_proposta).readAsStringSync();
      codigo = sql.split('\n').where((l) => !l.trimLeft().startsWith('--')).join('\n');
    });

    test('tem cabeçalho com o quê, o porquê e como se reverte', () {
      expect(sql, contains('O QUE FAZ'));
      expect(sql, contains('PORQUÊ'));
      expect(sql, contains('COMO SE REVERTE'));
      expect(sql, contains('NÃO MEXE EM DINHEIRO'));
    });

    test('todas as funções são SECURITY DEFINER com search_path fixo e fechadas a anon', () {
      final funcoes = RegExp(r'create or replace function public\.(\w+)\(').allMatches(codigo).map((m) => m[1]!).toList();
      expect(funcoes, [
        '_inicio_vivo_ligado', '_inicio_vivo_numero', 'inicio_vivo_estado',
        'inicio_vivo_para_ti', 'inicio_vivo_tempo_pedir', 'admin_inicio_vivo_resumo',
        'admin_inicio_vivo_configurar', 'admin_inicio_vivo_evento_guardar',
      ]);
      expect('security definer'.allMatches(codigo).length, funcoes.length);
      expect("set search_path to 'public'".allMatches(codigo).length, funcoes.length);
      for (final f in funcoes) {
        expect(RegExp('revoke all on function public\\.$f\\([^)]*\\) from public, anon').hasMatch(codigo), isTrue,
            reason: '$f tem de nascer fechada');
      }
    });

    test('só inicio_vivo_estado abre a anon, e com o motivo escrito', () {
      final abertas = RegExp(r'grant execute on function public\.(\w+)\([^)]*\) to ([^;]+);')
          .allMatches(codigo)
          .where((m) => RegExp(r'\banon\b').hasMatch(m[2]!))
          .map((m) => m[1])
          .toList();
      expect(abertas, ['inicio_vivo_estado']);
      expect(sql, contains('PORQUE inicio_vivo_estado FICA ABERTA A anon'));
    });

    test('guardas com auth.uid(), is_admin() ou session_user; nunca current_user', () {
      expect(codigo, isNot(contains('current_user')));
      expect(codigo, contains("session_user = 'postgres' or public.is_admin()"));
      expect('public._admin_op_guard()'.allMatches(codigo).length, 3);
      expect(codigo, contains('v_uid    uuid := auth.uid();'));
      expect(codigo, contains('where o.user_id = v_uid'));
    });

    test('nunca engole erros e nunca escreve em pedidos, estafetas ou dinheiro', () {
      expect(RegExp(r'when others then\s+null', caseSensitive: false).hasMatch(codigo), isFalse);
      for (final tabela in ['orders', 'drivers', 'wallets', 'client_wallets', 'ledger_entries', 'bora_tokens', 'driver_balances', 'payouts']) {
        expect(RegExp('(update|insert into|delete from)\\s+public\\.$tabela\\b', caseSensitive: false).hasMatch(codigo), isFalse,
            reason: tabela);
      }
      // em platform_settings só mexe nas 6 chaves do bloco
      expect(codigo, contains("raise exception 'chave_desconhecida: %'"));
    });

    test('tabelas novas com RLS; interruptores com on conflict do nothing', () {
      expect('enable row level security'.allMatches(codigo).length, 2);
      expect('create policy'.allMatches(codigo).length, 2);
      expect(codigo, contains('on conflict (key) do nothing'));
      expect(codigo, contains('on conflict (dia, titulo) do nothing'));
      for (final chave in [
        'feature_inicio_vivo', 'inicio_vivo_tempo', 'inicio_vivo_eventos', 'inicio_vivo_para_ti',
        'inicio_vivo_frio_ate_graus', 'inicio_vivo_calor_desde_graus',
      ]) {
        expect(codigo, contains("('$chave', "));
      }
    });

    test('o dia é o de Lisboa e as sementes trazem 2026, 2027 e o 27 de novembro', () {
      expect(codigo, contains("(now() at time zone 'Europe/Lisbon')::date"));
      expect(RegExp(r"\('2026-\d\d-\d\d', 'feriado_nacional'").allMatches(codigo).length, 13);
      expect(RegExp(r"\('2027-\d\d-\d\d', 'feriado_nacional'").allMatches(codigo).length, 13);
      expect(codigo, contains("('2026-11-27', 'feriado_municipal', 'Feriado municipal da Guarda'"));
      expect(codigo, contains("('2027-11-27', 'feriado_municipal', 'Feriado municipal da Guarda'"));
    });

    test('a prova local foi corrida e está guardada', () {
      final saida = File('docs/propostas/nota-90-2026-12-05/b10/saida_prova.txt').readAsStringSync();
      expect(saida, contains('== FIM: todas as verificações passaram =='));
      expect(saida, isNot(contains('FALHA')));
      expect(saida, isNot(contains('ERROR')));
    });
  });
}
