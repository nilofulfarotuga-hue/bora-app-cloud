// topo-estafeta-uber (08/12/2026) — o topo do mapa do estafeta ao jeito da
// Uber Driver: pastilha "€9,32 ▾" + tira fina das metas; tocando, abre o
// cartão com Hoje / Metas / Última entrega e os 4 atalhos.
//
// Pedido do Danilo (08/12 17:16): "esse cartão está a tapar a tela do
// estafeta todinha… não pode tapar o mapa… tudo tem de ser clicável".
import 'dart:io';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/resumo_ganhos_estafeta.dart';
import 'package:bora_app/screens/driver/agenda_estafeta_screen.dart';
import 'package:bora_app/screens/driver/caminho_casa_screen.dart';
import 'package:bora_app/screens/driver/pedidos_a_espera_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/metas_semana_service.dart';
import 'package:bora_app/widgets/driver/topo_estafeta.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Resposta de `meus_ganhos_semana` (forma real da função, valores de teste).
Map<String, dynamic> ganhos({bool comEntregas = true}) => {
      'ok': true,
      'hoje': '2026-12-08',
      'hoje_cents': comEntregas ? 932 : 0,
      'lista': comEntregas
          ? [
              {
                'papel': 'entregas',
                'quando_txt': '08/12 14:22',
                'dia': '2026-12-08',
                'descricao': 'Entrega · Tasca do Teste',
                'ganhou_cents': 512,
                'tokens': 40,
              },
              {
                'papel': 'gorjetas',
                'quando_txt': '08/12 13:00',
                'dia': '2026-12-08',
                'descricao': 'Gorjeta',
                'ganhou_cents': 100,
                'tokens': 0,
              },
              {
                'papel': 'entregas',
                'quando_txt': '08/12 12:10',
                'dia': '2026-12-08',
                'descricao': 'Entrega · Pizzaria Teste',
                'ganhou_cents': 320,
                'tokens': 50,
              },
              {
                'papel': 'entregas',
                'quando_txt': '07/12 08:45',
                'dia': '2026-12-07',
                'descricao': 'Entrega · Café Teste',
                'ganhou_cents': 400,
                'tokens': 40,
              },
            ]
          : <Map<String, dynamic>>[],
    };

/// Resposta de `metas_semana_meu_progresso` (2 de 30, próximo degrau aos 15).
const metas = {
  'ok': true,
  'ligado': true,
  'degraus': [
    {'degrau': 1, 'cortado': false, 'atingido': false, 'entregas': 15, 'pago_cents': 0, 'bonus_cents': 500},
    {'degrau': 2, 'cortado': false, 'atingido': false, 'entregas': 30, 'pago_cents': 0, 'bonus_cents': 700},
  ],
  'entregas': 2,
  'teto_esgotado': false,
  'bonus_ganho_cents': 0,
};

class _Destinos {
  int ganhos = 0;
  int pedidos = 0;
}

Future<_Destinos> montar(
  WidgetTester t, {
  Map<String, dynamic>? resposta,
  bool metasLigado = true,
  Size tamanho = const Size(360, 780),
}) async {
  await t.binding.setSurfaceSize(tamanho);
  addTearDown(() => t.binding.setSurfaceSize(null));
  final d = _Destinos();
  final r = resposta ?? ganhos();
  await t.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Stack(children: [
        const Positioned.fill(child: ColoredBox(color: Color(0xFFE5E7EB))),
        Positioned.fill(
          child: TopoEstafeta(
            lerGanhos: () async => r,
            metasServico: MetasSemanaService(chamar: (f, p) async => metas),
            metasLigadoParaTeste: metasLigado,
            faltaConta: const SizedBox.shrink(),
            aoAbrirGanhos: () => d.ganhos++,
            aoAbrirPedidos: () => d.pedidos++,
          ),
        ),
      ]),
    ),
  ));
  await t.pumpAndSettle();
  return d;
}

Future<void> abrir(WidgetTester t) async {
  await t.tap(find.byKey(const Key('topo_pastilha')));
  await t.pumpAndSettle();
}

Finder get cartao => find.byKey(const Key('topo_cartao_aberto'));

void main() {
  setUp(() {
    BoraLang.notifier.value = AppLang.pt;
    SharedPreferences.setMockInitialValues({});
    InterruptoresApp.instance.definirParaTeste({
      InterruptoresApp.mapaProcuraEstafeta: true,
      InterruptoresApp.caminhoCasa: true,
      InterruptoresApp.pedidosAEspera: true,
      InterruptoresApp.agendaEstafeta: true,
    });
  });
  tearDown(() => InterruptoresApp.instance.definirParaTeste(const {}));

  group('leitura de meus_ganhos_semana', () {
    test('hoje, entregas e tokens de hoje, e a última entrega', () {
      final r = ResumoGanhosEstafeta.daRpc(ganhos())!;
      expect(r.hojeCents, 932);
      expect(r.entregasHoje, 2); // a gorjeta não é uma entrega
      expect(r.tokensHoje, 90);
      expect(r.ultima!.ganhouCents, 512);
      expect(r.ultima!.dia, '08/12');
      expect(r.ultima!.hora, '14:22');
      expect(r.ultima!.descricao, 'Entrega · Tasca do Teste');
    });

    test('sem resposta boa não apaga o que havia (null), sem entregas = sem última', () {
      expect(ResumoGanhosEstafeta.daRpc({'ok': false}), isNull);
      expect(ResumoGanhosEstafeta.daRpc('lixo'), isNull);
      final r = ResumoGanhosEstafeta.daRpc(ganhos(comEntregas: false))!;
      expect(r.hojeCents, 0);
      expect(r.ultima, isNull);
      expect(eurosTopo(null), '—');
      expect(eurosTopo(932), '€9,32');
    });
  });

  group('fechado', () {
    testWidgets('pastilha + tira fina: ocupa no máximo 120 px num ecrã 360x780', (t) async {
      await montar(t);
      expect(find.text('€9,32'), findsOneWidget);
      expect(find.byKey(const Key('topo_seta_baixo')), findsOneWidget);
      expect(find.byKey(const Key('topo_tira_metas')), findsOneWidget);
      expect(find.text('2/30 entregas'), findsOneWidget);
      expect(find.text('+5,00 € aos 15'), findsOneWidget);
      // Nada do cartão grande nem dos atalhos: o mapa fica livre.
      expect(cartao, findsNothing);
      expect(find.byKey(const Key('btn_pedidos_a_espera')), findsNothing);
      final topo = t.getRect(find.byKey(const Key('topo_estafeta')));
      expect(topo.bottom, lessThanOrEqualTo(120), reason: 'topo fechado: ${topo.bottom} px');
      // A tira é mesmo fina (uma linha).
      expect(t.getSize(find.byKey(const Key('topo_tira_metas'))).height, lessThanOrEqualTo(36));
    });

    testWidgets('a pastilha fica ao centro mas nunca por cima do chip dos tokens', (t) async {
      for (final largura in [360.0, 480.0]) {
        await t.binding.setSurfaceSize(Size(largura, 780));
        await t.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Stack(children: [
              Positioned.fill(
                child: TopoEstafeta(
                  lerGanhos: () async => ganhos(),
                  metasLigadoParaTeste: false,
                  faltaConta: const SizedBox.shrink(),
                  reservaDireita: 132,
                ),
              ),
            ]),
          ),
        ));
        await t.pumpAndSettle();
        final p = t.getRect(find.byKey(const Key('topo_pastilha')));
        // O chip dos tokens começa em (largura - 16 - ~120).
        expect(p.right, lessThanOrEqualTo(largura - 12 - 132 + 0.5), reason: 'ecrã $largura');
        if (largura >= 480) expect(p.center.dx, closeTo(largura / 2, 1), reason: 'ao centro');
      }
      await t.binding.setSurfaceSize(null);
    });

    testWidgets('metas desligadas: a tira some e o cartão não tem a página das metas', (t) async {
      await montar(t, metasLigado: false);
      expect(find.byKey(const Key('topo_tira_metas')), findsNothing);
      await abrir(t);
      expect(find.byKey(const Key('topo_pontinhos')), findsOneWidget);
      // Só Hoje e Última entrega.
      await t.drag(find.byKey(const Key('topo_paginas')), const Offset(-400, 0));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('topo_pagina_metas')), findsNothing);
      expect(find.byKey(const Key('topo_pagina_ultima')), findsOneWidget);
    });

    testWidgets('servidor sem metas esta semana: a tira some', (t) async {
      await t.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Stack(children: [
            Positioned.fill(
              child: TopoEstafeta(
                lerGanhos: () async => ganhos(),
                metasServico: MetasSemanaService(chamar: (f, p) async => {'ok': true, 'ligado': false}),
                metasLigadoParaTeste: true,
                faltaConta: const SizedBox.shrink(),
              ),
            ),
          ]),
        ),
      ));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('topo_tira_metas')), findsNothing);
      expect(find.text('€9,32'), findsOneWidget);
    });
  });

  group('aberto', () {
    testWidgets('abre na pastilha e fecha na setinha, tocando fora e arrastando para cima', (t) async {
      await montar(t);
      await abrir(t);
      expect(cartao, findsOneWidget);
      expect(find.byKey(const Key('topo_pagina_hoje')), findsOneWidget);
      expect(find.byKey(const Key('topo_hoje_grande')), findsOneWidget);
      expect(find.text('2 entregas concluídas · 90 tokens'), findsOneWidget);
      expect(find.text('VER GANHOS DA SEMANA'), findsOneWidget);
      // Aberto, a tira fina sai (as metas estão numa página).
      expect(find.byKey(const Key('topo_tira_metas')), findsNothing);

      await t.tap(find.byKey(const Key('topo_fechar')));
      await t.pumpAndSettle();
      expect(cartao, findsNothing);

      await abrir(t);
      await t.tapAt(const Offset(180, 760)); // no mapa, fora do cartão
      await t.pumpAndSettle();
      expect(cartao, findsNothing);

      await abrir(t);
      await t.fling(find.text('Os teus ganhos'), const Offset(0, -300), 1200);
      await t.pumpAndSettle();
      expect(cartao, findsNothing);

      // A setinha da pastilha também fecha.
      await abrir(t);
      expect(find.byKey(const Key('topo_seta_cima')), findsOneWidget);
      await t.tap(find.byKey(const Key('topo_pastilha')));
      await t.pumpAndSettle();
      expect(cartao, findsNothing);
    });

    testWidgets('passa de página: Hoje → Metas → Última entrega', (t) async {
      await montar(t);
      await abrir(t);
      await t.drag(find.byKey(const Key('topo_paginas')), const Offset(-300, 0));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('topo_pagina_metas')), findsOneWidget);
      expect(find.text('Faltam 13 entregas para mais 5,00 €'), findsOneWidget);
      expect(find.text('O bónus entra no acerto de segunda-feira.'), findsOneWidget);
      await t.drag(find.byKey(const Key('topo_paginas')), const Offset(-300, 0));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('topo_pagina_ultima')), findsOneWidget);
      expect(find.text('€5,12'), findsOneWidget);
      expect(find.text('08/12 às 14:22'), findsOneWidget);
      expect(find.text('Entrega · Tasca do Teste'), findsOneWidget);
      expect(find.text('VER ATIVIDADE'), findsOneWidget);
    });

    testWidgets('cada página leva ao sítio certo e fecha o cartão', (t) async {
      final d = await montar(t);
      await abrir(t);
      await t.tap(find.byKey(const Key('topo_pagina_hoje')));
      await t.pumpAndSettle();
      expect(d.ganhos, 1);
      expect(cartao, findsNothing);

      // A tira das metas abre o cartão já na página das Metas.
      await t.tap(find.byKey(const Key('topo_tira_metas')));
      await t.pumpAndSettle();
      expect(cartao, findsOneWidget);
      final metasRect = t.getRect(find.byKey(const Key('topo_pagina_metas')));
      expect(metasRect.left, lessThan(60), reason: 'a página das metas é a que está à vista');
      await t.tap(find.byKey(const Key('topo_pagina_metas')));
      await t.pumpAndSettle();
      expect(d.ganhos, 2);

      await abrir(t);
      await t.drag(find.byKey(const Key('topo_paginas')), const Offset(-300, 0));
      await t.pumpAndSettle();
      await t.drag(find.byKey(const Key('topo_paginas')), const Offset(-300, 0));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('topo_pagina_ultima')));
      await t.pumpAndSettle();
      expect(d.pedidos, 1);
      expect(cartao, findsNothing);
    });

    testWidgets('sem entregas na semana: "Ainda sem entregas esta semana"', (t) async {
      await montar(t, resposta: ganhos(comEntregas: false), metasLigado: false);
      expect(find.text('€0,00'), findsOneWidget);
      await abrir(t);
      expect(find.text('0 entregas concluídas · 0 tokens'), findsOneWidget);
      await t.drag(find.byKey(const Key('topo_paginas')), const Offset(-300, 0));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('topo_ultima_vazia')), findsOneWidget);
    });

    testWidgets('o olho esconde os valores e fica guardado no aparelho', (t) async {
      await montar(t);
      await abrir(t);
      await t.tap(find.byKey(const Key('topo_olho')));
      await t.pumpAndSettle();
      expect(find.text('€9,32'), findsNothing);
      expect(find.text('€••,••'), findsNWidgets(2)); // pastilha + página Hoje
      final p = await SharedPreferences.getInstance();
      expect(p.getBool(TopoEstafeta.chaveEsconder), isTrue);

      // Ao voltar ao ecrã continua escondido (e fechado).
      await t.pumpWidget(const SizedBox());
      await montar(t);
      expect(find.text('€9,32'), findsNothing);
      expect(find.text('€••,••'), findsOneWidget);
      expect(find.text('+•,•• € aos 15'), findsOneWidget);
      expect(cartao, findsNothing);
    });

    testWidgets('os 4 atalhos em grelha 2x2, com nome claro e para que serve', (t) async {
      await montar(t);
      await abrir(t);
      for (final k in ['btn_mapa_procura', 'btn_caminho_casa', 'btn_pedidos_a_espera', 'btn_agenda_estafeta']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      expect(find.text('Pedidos livres perto'), findsOneWidget);
      expect(find.text('Pedidos sem estafeta: escolhe um e fica com ele'), findsOneWidget);
      expect(find.text('Melhores horas'), findsOneWidget);
      expect(find.text('Pedidos à espera'), findsNothing);
      expect(find.text('Agendar e melhores horas'), findsNothing);
      // 2x2: dois por linha.
      final a = t.getRect(find.byKey(const Key('btn_mapa_procura')));
      final b = t.getRect(find.byKey(const Key('btn_caminho_casa')));
      final c = t.getRect(find.byKey(const Key('btn_pedidos_a_espera')));
      expect(a.top, b.top);
      expect(c.top, greaterThan(a.top));
      expect(c.left, a.left);
    });

    testWidgets('atalho some com o interruptor desligado e os outros sobem', (t) async {
      InterruptoresApp.instance.definirParaTeste({
        InterruptoresApp.mapaProcuraEstafeta: true,
        InterruptoresApp.caminhoCasa: false,
        InterruptoresApp.pedidosAEspera: true,
        InterruptoresApp.agendaEstafeta: true,
      });
      await montar(t);
      await abrir(t);
      expect(find.byKey(const Key('btn_caminho_casa')), findsNothing);
      final a = t.getRect(find.byKey(const Key('btn_mapa_procura')));
      final c = t.getRect(find.byKey(const Key('btn_pedidos_a_espera')));
      expect(c.top, a.top, reason: 'Pedidos livres perto sobe para o lugar do que saiu');
    });

    testWidgets('cada atalho abre o seu ecrã', (t) async {
      final casos = <String, Type>{
        'btn_caminho_casa': CaminhoCasaScreen,
        'btn_pedidos_a_espera': PedidosAEsperaScreen,
        'btn_agenda_estafeta': AgendaEstafetaScreen,
      };
      for (final e in casos.entries) {
        await t.pumpWidget(const SizedBox());
        await montar(t);
        await abrir(t);
        await t.tap(find.byKey(Key(e.key)));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        expect(find.byType(e.value), findsOneWidget, reason: e.key);
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  });

  group('no ecrã do estafeta', () {
    String ler(String p) => File(p).readAsStringSync();

    test('o topo novo substitui o cartão grande (não ficam dois vivos)', () {
      final s = ler('lib/screens/driver_home_screen.dart');
      expect(s, contains('TopoEstafeta('));
      expect(s, contains('aoAbrirPedidos: widget.aoAbrirPedidos'));
      expect(s, isNot(contains('GanhoDeHojeCard(')));
      expect(s, isNot(contains('MetasSemanaBarra(')));
      expect(s, isNot(contains('const BotaoMapaProcuraEstafeta()')));
    });

    test('só vive no mapa sem ofertas nem pedidos: uma oferta fecha-o', () {
      final s = ler('lib/screens/driver_home_screen.dart');
      final idle = s.indexOf('Widget _buildIdleMapScaffold(');
      final fimIdle = s.indexOf('Widget _botaoCentrarMapa(');
      final topo = s.indexOf('TopoEstafeta(');
      expect(topo, greaterThan(idle));
      expect(topo, lessThan(fimIdle));
      expect(s, contains('if (myOrders.isEmpty && availableOrders.isEmpty) {'));
    });

    test('a barra de baixo liga "VER ATIVIDADE" ao separador Pedidos', () {
      expect(ler('lib/screens/driver_main_screen.dart'),
          contains('aoAbrirPedidos: () => _mudar(DriverMainScreen.pedidos)'));
    });

    test('a mesma fonte de verdade do cartão "Ganhos de hoje"', () {
      expect(ler('lib/widgets/driver/topo_estafeta.dart'), contains("rpc('meus_ganhos_semana')"));
      // Os ecrãs de limpeza, lavagem e Casa ficam com o cartão de sempre.
      expect(ler('lib/screens/cleaner/cleaner_home_screen.dart'), contains('GanhoDeHojeCard('));
      expect(ler('lib/screens/washer/washer_home_screen.dart'), contains('GanhoDeHojeCard('));
    });
  });

  testWidgets('em inglês, sem português a sobrar', (t) async {
    BoraLang.notifier.value = AppLang.en;
    addTearDown(() => BoraLang.notifier.value = AppLang.pt);
    await montar(t);
    expect(find.text('2/30 deliveries'), findsOneWidget);
    await abrir(t);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('2 deliveries completed · 90 tokens'), findsOneWidget);
    expect(find.text("SEE THIS WEEK'S EARNINGS"), findsOneWidget);
    expect(find.text('Free orders nearby'), findsOneWidget);
    expect(find.text('Pedidos livres perto'), findsNothing);
  });
}
