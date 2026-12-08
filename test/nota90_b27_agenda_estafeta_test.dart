// nota-90 B27 (06/12/2026) — Agendar e melhores horas (app do estafeta + painel admin).
// _melhores e _cobertura são o que estafeta_melhores_horas() e admin_agenda_cobertura()
// devolveram na prova SQL local (docs/propostas/nota-90-2026-12-05/b27/saida_prova.txt, T8 e
// T10). As regras do servidor (sobreposição, dias, RLS, interruptor, auditoria) estão provadas
// lá; aqui prova-se que a app e o painel mostram certo o que o servidor devolve.
import 'dart:async';
import 'dart:io';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/screens/admin/admin_agenda_estafetas_screen.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/driver/agenda_estafeta_screen.dart';
import 'package:bora_app/services/agenda_estafeta_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _melhores = <String, dynamic>{
  'ok': true,
  'dias': 30,
  'horas': [
    {'hora': 13, 'pedidos': 2, 'dia_semana': 1, 'ganho_medio': 5.00},
    {'hora': 20, 'pedidos': 4, 'dia_semana': 1, 'ganho_medio': 4.30},
  ],
  'zonas': [
    {'lat': 40.53825, 'lng': -7.27175, 'pedidos': 4, 'perto_de': 'Tasca do Teste'},
    {'lat': 40.52925, 'lng': -7.25995, 'pedidos': 2, 'perto_de': 'Pizzaria Teste'},
  ],
};

/// Domingo 06/12/2026; amanhã é segunda (dia_semana 1), como na prova.
Map<String, dynamic> _agenda({bool ligado = true, List<Map<String, dynamic>> marcacoes = const []}) => {
      'ok': true,
      'ligado': ligado,
      'hoje': '2026-12-06',
      'hora_agora': 21,
      'max_dias': 7,
      'marcacoes': marcacoes,
    };

class _FakeAgenda extends AgendaEstafetaService {
  _FakeAgenda({this.agenda = const {}, this.respostaMarcar});

  Map<String, dynamic> agenda;
  final String? respostaMarcar;
  final marcados = <(DateTime, int, int)>[];
  final cancelados = <String>[];

  /// Se não for null, cancelar() só responde quando este Completer acabar.
  Completer<void>? travarCancelar;

  @override
  Future<AgendaEstafeta> minha() async => AgendaEstafeta.fromJson(agenda);

  @override
  Future<MelhoresHoras> melhoresHoras({int dias = 30}) async => MelhoresHoras.fromJson(_melhores);

  @override
  Future<String?> marcar(DateTime dia, int inicio, int fim) async {
    marcados.add((dia, inicio, fim));
    if (respostaMarcar != null) return respostaMarcar;
    agenda = _agenda(marcacoes: [
      {'id': 'm1', 'dia': '2026-12-07', 'hora_inicio': inicio, 'hora_fim': fim},
    ]);
    return null;
  }

  @override
  Future<String?> cancelar(String id) async {
    cancelados.add(id);
    if (travarCancelar != null) await travarCancelar!.future;
    // Como o servidor: a segunda vez sobre a mesma marcação já não a encontra.
    if (cancelados.where((c) => c == id).length > 1) return 'nao_encontrado';
    agenda = _agenda();
    return null;
  }
}

Future<void> _abrir(WidgetTester t, AgendaEstafetaService s, {int separador = 1}) async {
  await t.binding.setSurfaceSize(const Size(420, 1400));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(MaterialApp(home: AgendaEstafetaScreen(service: s, separadorInicial: separador)));
  await t.pumpAndSettle();
}

void main() {
  setUp(() => BoraLang.notifier.value = AppLang.pt);

  group('contas puras', () {
    final m = MelhoresHoras.fromJson(_melhores);

    test('as 24 horas de segunda, com 0 onde não há pedidos', () {
      final h = horasDoDiaSemana(m.horas, 1);
      expect(h.length, 24);
      expect(h[20].pedidos, 4);
      expect(h[13].ganhoMedio, 5.0);
      expect(h[3].pedidos, 0);
      expect(horasDoDiaSemana(m.horas, 2).every((x) => x.pedidos == 0), isTrue);
    });

    test('melhores horas: mais pedidos primeiro, depois ganho, depois a mais cedo', () {
      expect(melhoresHorasDoDia(m.horas, 1).map((h) => h.hora), [20, 13]);
      final empate = [
        const HoraProcura(diaSemana: 3, hora: 9, pedidos: 5, ganhoMedio: 4),
        const HoraProcura(diaSemana: 3, hora: 8, pedidos: 5, ganhoMedio: 4),
        const HoraProcura(diaSemana: 3, hora: 19, pedidos: 5, ganhoMedio: 6),
        const HoraProcura(diaSemana: 3, hora: 12, pedidos: 9),
        const HoraProcura(diaSemana: 3, hora: 2, pedidos: 0),
      ];
      expect(melhoresHorasDoDia(empate, 3).map((h) => h.hora), [12, 19, 8]);
      expect(melhoresHorasDoDia(empate, 3, n: 10).map((h) => h.hora), isNot(contains(2)));
    });

    test('sobreposição igual à do servidor (encostado vale)', () {
      final dia = [
        MarcacaoAgenda(id: 'a', dia: DateTime(2026, 12, 7), horaInicio: 12, horaFim: 15),
      ];
      expect(sobrepoe(dia, 14, 16), isTrue);
      expect(sobrepoe(dia, 11, 13), isTrue);
      expect(sobrepoe(dia, 15, 17), isFalse);
      expect(sobrepoe(dia, 10, 12), isFalse);
    });

    test('rótulos e zonas', () {
      expect(blocoHoras(12, 15), '12h–15h');
      final hoje = DateTime(2026, 12, 6);
      expect(rotuloDia(hoje, hoje), 'Hoje');
      expect(rotuloDia(DateTime(2026, 12, 7), hoje), 'Amanhã');
      expect(rotuloDia(DateTime(2026, 12, 8), hoje), 'Ter 08/12');
      expect(m.zonas.first.pertoDe, 'Tasca do Teste');
      expect(ZonaProcura.fromJson(const {'pedidos': 1, 'perto_de': ' '}).pertoDe, isNull);
      expect(AgendaEstafeta.fromJson(_agenda()).amanha, DateTime(2026, 12, 7));
    });

    test('cada recusa do servidor tem frase em PT-PT', () {
      expect(mensagemErroAgenda('sobreposto'), 'Já tens uma marcação nessas horas.');
      for (final e in const ['limite_do_dia', 'dia_fora', 'ja_passou', 'horas_invalidas', 'desligado',
          'nao_e_estafeta', 'rede']) {
        expect(mensagemErroAgenda(e), isNotEmpty, reason: e);
      }
    });

    test('em inglês, sem português a sobrar', () {
      BoraLang.notifier.value = AppLang.en;
      addTearDown(() => BoraLang.notifier.value = AppLang.pt);
      expect(mensagemErroAgenda('sobreposto'), 'You already have a slot at those hours.');
      expect(rotuloDia(DateTime(2026, 12, 8), DateTime(2026, 12, 6)), 'Tue 08/12');
    });
  });

  group('app do estafeta', () {
    testWidgets('abre em AMANHÃ, marca 12h–15h e a marcação aparece', (t) async {
      final s = _FakeAgenda(agenda: _agenda());
      await _abrir(t, s);
      expect(find.text('Quando vais estar online?'), findsOneWidget);
      expect(find.text('Ainda não marcaste nada.'), findsOneWidget);
      expect(find.text('Marcar Amanhã, 12h–15h'), findsOneWidget);
      // Amanhã é segunda: a sugestão vem do histórico (20h e 13h).
      expect(find.text('Neste dia da semana, as melhores horas costumam ser: 20h, 13h.'), findsOneWidget);
      await t.tap(find.byKey(const Key('agenda_marcar')));
      await t.pumpAndSettle();
      expect(s.marcados.single, (DateTime(2026, 12, 7), 12, 15));
      expect(find.text('Marcado: Amanhã, 12h–15h. Obrigado!'), findsOneWidget);
      expect(find.text('Amanhã · 12h–15h'), findsOneWidget);
      await t.tap(find.byKey(const Key('agenda_desmarcar_m1')));
      await t.pumpAndSettle();
      expect(s.cancelados, ['m1']);
      expect(find.text('Ainda não marcaste nada.'), findsOneWidget);
    });

    testWidgets('dois toques seguidos em desmarcar: um só pedido, sem aviso de erro', (t) async {
      final s = _FakeAgenda(agenda: _agenda(marcacoes: const [
        {'id': 'm1', 'dia': '2026-12-07', 'hora_inicio': 12, 'hora_fim': 15},
      ]))
        ..travarCancelar = Completer<void>();
      await _abrir(t, s);
      await t.tap(find.byKey(const Key('agenda_desmarcar_m1')));
      await t.pump();
      await t.tap(find.byKey(const Key('agenda_desmarcar_m1')));
      await t.pump();
      s.travarCancelar!.complete();
      await t.pumpAndSettle();
      expect(s.cancelados, ['m1']);
      expect(find.text('Desmarcado.'), findsOneWidget);
      expect(find.text('Não foi possível desmarcar. Tenta outra vez.'), findsNothing);
      expect(find.text('Ainda não marcaste nada.'), findsOneWidget);
    });

    testWidgets('"Ver no mapa de procura" segue o interruptor do mapa', (t) async {
      addTearDown(() => InterruptoresApp.instance.definirParaTeste(const {}));
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.mapaProcuraEstafeta: false});
      await _abrir(t, _FakeAgenda(agenda: _agenda()), separador: 0);
      expect(find.byKey(const Key('melhores_grafico')), findsOneWidget);
      expect(find.byKey(const Key('melhores_ver_mapa')), findsNothing);
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.mapaProcuraEstafeta: true});
      await t.pumpWidget(const SizedBox());
      await _abrir(t, _FakeAgenda(agenda: _agenda()), separador: 0);
      expect(find.byKey(const Key('melhores_ver_mapa')), findsOneWidget);
    });

    testWidgets('bloco sobreposto nem chega ao servidor', (t) async {
      final s = _FakeAgenda(agenda: _agenda(marcacoes: const [
        {'id': 'x', 'dia': '2026-12-07', 'hora_inicio': 13, 'hora_fim': 14},
      ]));
      await _abrir(t, s);
      await t.tap(find.byKey(const Key('agenda_marcar')));
      await t.pumpAndSettle();
      expect(s.marcados, isEmpty);
      expect(find.text('Já tens uma marcação nessas horas.'), findsOneWidget);
    });

    testWidgets('recusa do servidor aparece em PT-PT', (t) async {
      final s = _FakeAgenda(agenda: _agenda(), respostaMarcar: 'limite_do_dia');
      await _abrir(t, s);
      await t.tap(find.byKey(const Key('agenda_marcar')));
      await t.pumpAndSettle();
      expect(s.marcados.length, 1);
      expect(find.text('Já tens 4 marcações nesse dia.'), findsOneWidget);
    });

    testWidgets('outro dia: escolher o chip muda o botão', (t) async {
      final s = _FakeAgenda(agenda: _agenda());
      await _abrir(t, s);
      await t.tap(find.byKey(const Key('agenda_dia_2')));
      await t.pumpAndSettle();
      expect(find.text('Marcar Ter 08/12, 12h–15h'), findsOneWidget);
    });

    testWidgets('melhores horas: gráfico, ganho médio grande e zonas', (t) async {
      final s = _FakeAgenda(agenda: _agenda());
      await _abrir(t, s, separador: 0);
      expect(find.byKey(const Key('melhores_grafico')), findsOneWidget);
      expect(find.text('Segunda: as melhores horas'), findsOneWidget);
      expect(find.byKey(const Key('melhor_hora_20')), findsOneWidget);
      expect(find.text('4,30 €'), findsOneWidget);
      expect(find.text('4 pedidos nos últimos 30 dias'), findsOneWidget);
      expect(find.text('Perto de Tasca do Teste'), findsOneWidget);
      final barra20 = t.getSize(find.byKey(const Key('barra_20'))).height;
      final barra13 = t.getSize(find.byKey(const Key('barra_13'))).height;
      expect(barra20, greaterThan(barra13));
      // Terça não tem histórico.
      await t.tap(find.byKey(const Key('melhores_dow_2')));
      await t.pumpAndSettle();
      expect(find.text('Ainda não há pedidos suficientes neste dia da semana.'), findsOneWidget);
    });

    testWidgets('desligado no servidor: só o aviso', (t) async {
      final s = _FakeAgenda(agenda: _agenda(ligado: false));
      await _abrir(t, s);
      expect(find.text('O agendamento está desligado neste momento.'), findsOneWidget);
      expect(find.byKey(const Key('agenda_marcar')), findsNothing);
    });

    testWidgets('em inglês', (t) async {
      BoraLang.notifier.value = AppLang.en;
      addTearDown(() => BoraLang.notifier.value = AppLang.pt);
      await _abrir(t, _FakeAgenda(agenda: _agenda()));
      expect(find.text('When will you be online?'), findsOneWidget);
      expect(find.text('Schedule Tomorrow, 12h–15h'), findsOneWidget);
    });

    testWidgets('atalho no início do estafeta segue o interruptor', (t) async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.agendaEstafeta: false});
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: BotaoAgendaEstafeta())));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('btn_agenda_estafeta')), findsNothing);
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.agendaEstafeta: true});
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: BotaoAgendaEstafeta(key: Key('outro')))));
      await t.pumpAndSettle();
      expect(find.text('Melhores horas'), findsOneWidget);
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.agendaEstafeta: false});
    });

    // topo-estafeta-uber (08/12/2026): "Agendar e melhores horas" confundia.
    testWidgets('nomes claros: abre em "Melhores horas", marcar é "O meu horário", e diz como funciona',
        (t) async {
      await t.binding.setSurfaceSize(const Size(420, 1400));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(home: AgendaEstafetaScreen(service: _FakeAgenda(agenda: _agenda()))));
      await t.pumpAndSettle();
      expect(find.text('Agendar e melhores horas'), findsNothing);
      expect(find.text('Agendar'), findsNothing);
      expect(find.text('O meu horário'), findsOneWidget);
      expect(find.byKey(const Key('agenda_como_funciona')), findsOneWidget);
      expect(
          find.text(
              'Vê a que horas e em que zonas há mais pedidos em cada dia da semana. Se quiseres, marca quando vais estar online: ajuda a Bora a ter estafetas que cheguem. Não te liga sozinho.'),
          findsOneWidget);
      // Abre no separador das melhores horas (o gráfico à vista).
      expect(find.byKey(const Key('melhores_grafico')), findsOneWidget);
      await t.tap(find.byKey(const Key('agenda_tab_agendar')));
      await t.pumpAndSettle();
      expect(find.text('Quando vais estar online?'), findsOneWidget);
    });
  });

  group('painel admin (PT-BR)', () {
    // Resposta de admin_agenda_cobertura() na prova SQL (T8), com as 24 horas.
    Map<String, dynamic> cobertura() => {
          'ligado': true,
          'max_dias': 3,
          'dia': '2026-12-07',
          'dia_semana': 1,
          'estafetas_distintos': 2,
          'por_hora': [
            for (var h = 0; h < 24; h++)
              {
                'hora': h,
                'estafetas': h == 13 ? 2 : (h == 0 || h == 1 || h == 12 || h == 14 || h == 15 || h == 16) ? 1 : 0,
                'procura_media': h == 20 ? 1.0 : (h == 13 ? 0.5 : 0),
              },
          ],
          'horas_com_procura_sem_estafeta': [20],
          'marcacoes': [
            {'id': 'a1', 'estafeta': 'Ana Teste', 'hora_inicio': 12, 'hora_fim': 15, 'marcado_em': '06/12 21:47'},
            {'id': 'b1', 'estafeta': 'Bruno Teste', 'hora_inicio': 13, 'hora_fim': 14, 'marcado_em': '06/12 21:47'},
          ],
        };

    testWidgets('cobertura de AMANHÃ visível, buraco às 20h, liga/desliga e muda de dia', (t) async {
      await t.binding.setSurfaceSize(const Size(500, 2400));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final pedidos = <DateTime?>[];
      final gravados = <(bool?, int?)>[];
      await t.pumpWidget(MaterialApp(
        home: AdminAgendaEstafetasScreen(
          hoje: DateTime(2026, 12, 6),
          ler: (dia) async {
            pedidos.add(dia);
            return cobertura();
          },
          configurar: ({bool? ligado, int? maxDias}) async {
            gravados.add((ligado, maxDias));
            return {'ok': true};
          },
        ),
      ));
      await t.pumpAndSettle();
      expect(pedidos.first, isNull); // null = amanhã, decidido pelo servidor em hora de Lisboa
      expect(find.text('Amanhã · segunda, 07/12'), findsOneWidget);
      expect(find.text('Entregadores que marcaram este dia: 2'), findsOneWidget);
      expect(find.text('Horas com procura e NINGUÉM marcado: 20h'), findsOneWidget);
      expect(find.text('Ana Teste · 12h–15h'), findsOneWidget);
      expect(find.text('Bruno Teste · 13h–14h'), findsOneWidget);
      expect(find.text('Dias à frente: 3'), findsOneWidget);
      await t.tap(find.byKey(const Key('admin_agenda_interruptor')));
      await t.pumpAndSettle();
      expect(gravados.single, (false, null));
      await t.tap(find.byKey(const Key('admin_agenda_dia_depois')));
      await t.pumpAndSettle();
      expect(pedidos.last, DateTime(2026, 12, 8));
    });

    testWidgets('"Amanhã" vem do dia que o servidor devolve (Lisboa), não do relógio do aparelho', (t) async {
      await t.binding.setSurfaceSize(const Size(500, 2400));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final pedidos = <DateTime?>[];
      // Aparelho fora de Portugal já no dia 07; em Lisboa ainda é 06, amanhã = 07.
      await t.pumpWidget(MaterialApp(
        home: AdminAgendaEstafetasScreen(
          hoje: DateTime(2026, 12, 7),
          ler: (dia) async {
            pedidos.add(dia);
            final c = cobertura();
            if (dia != null) c['dia'] = '${dia.year}-${'${dia.month}'.padLeft(2, '0')}-${'${dia.day}'.padLeft(2, '0')}';
            return c;
          },
          configurar: ({bool? ligado, int? maxDias}) async => {'ok': true},
        ),
      ));
      await t.pumpAndSettle();
      expect(pedidos.single, isNull);
      expect(find.text('Amanhã · segunda, 07/12'), findsOneWidget);
      await t.tap(find.byKey(const Key('admin_agenda_dia_depois')));
      await t.pumpAndSettle();
      expect(pedidos.last, DateTime(2026, 12, 8));
      expect(t.widget<Text>(find.byKey(const Key('admin_agenda_dia'))).data, 'terça, 08/12');
    });

    test('CSV com as horas e as marcações', () {
      final csv = csvAgendaCobertura(cobertura());
      expect(csv, startsWith('dia;hora;entregadores_marcados;procura_media\n'));
      expect(csv, contains('"2026-12-07";"13h";"2";"0.5"'));
      expect(csv, contains('"2026-12-07";"Ana Teste";"12h";"15h";"06/12 21:47"'));
    });

    test('entrada no menu do painel, encontrada por "cobertura"', () {
      final itens = [for (final s in adminMenuSections()) ...s.items];
      final item = itens.firstWhere((i) => i.id == 'entregas_agenda_estafetas');
      expect(item.title, contains('Agenda dos estafetas'));
      expect(item.keywords, contains('cobertura'));
    });

    test('interruptor no painel e na app (nasce desligado)', () {
      expect(InterruptoresApp.agendaEstafeta, 'feature_agenda_estafeta');
    });
  });

  group('PROPOSTA', () {
    final sql = File('supabase/migrations/PROPOSTA_20261206_nota90_b27_agenda_estafeta.sql')
        .readAsLinesSync()
        .where((l) => !l.trim().startsWith('--'))
        .join('\n')
        .toLowerCase();

    test('sem DROP nem REVOKE, idempotente, interruptor nasce false', () {
      expect(RegExp(r'^\s*(drop|revoke)\b', multiLine: true).hasMatch(sql), isFalse);
      expect(sql, contains("('feature_agenda_estafeta', 'false'::jsonb"));
      expect(sql, contains('on conflict (key) do nothing'));
      expect(sql, contains('create table if not exists public.estafeta_agenda'));
      expect(sql, contains('alter table public.estafeta_agenda enable row level security'));
      expect(sql, isNot(contains('create policy')));
    });

    test('não toca em despacho, preços, carteiras nem ledger', () {
      for (final proibido in const ['update public.orders', 'insert into public.orders', 'dispatch_',
          'wallet', 'ledger', 'bora_tokens', 'driver_accept_offer']) {
        expect(sql, isNot(contains(proibido)), reason: proibido);
      }
    });
  });
}
