import 'dart:io';

import 'package:bora_app/screens/admin/admin_dashboard_content.dart';
import 'package:bora_app/screens/admin/admin_hoje_screen.dart';
import 'package:bora_app/screens/admin/admin_menu_accordion.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/admin/admin_menu_tarefas.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart'
    show kInterruptoresApp;
import 'package:bora_app/services/interruptores_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// nota-90 B41 (06/12/2026) — "Painel admin limpo": menu por tarefas.
///
/// O que se tranca aqui:
///  1. NENHUMA entrada do registo se perde: cada item (com os de dentro dos
///     sub-menus) aparece exatamente uma vez num grupo e é achado pela
///     pesquisa nova pelo título.
///  2. Os 8 grupos de tarefa, pela ordem, e "Hoje" com os 5 números do dia.
///  3. Tudo atrás do interruptor `feature_admin_menu_tarefas`, que nasce
///     desligado: o menu antigo fica igual.
void main() {
  final registo = adminMenuSections();
  final todos = adminMenuAllItems();
  final tarefas = adminMenuPorTarefas(registo);

  List<AdminMenuItem> itensDe(AdminMenuSection s) =>
      s.items.expand((i) => [i, ...i.filhos]).toList();

  group('nenhuma entrada perdida', () {
    test('o registo tem as ~180 entradas', () {
      expect(todos.length, greaterThanOrEqualTo(150));
    });

    test('cada entrada do registo aparece exatamente uma vez num grupo', () {
      final noMenuNovo = tarefas.expand(itensDe).map((i) => i.id).toList();
      for (final i in todos) {
        expect(noMenuNovo.where((id) => id == i.id).length, 1,
            reason: '"${i.title}" (${i.id}) não está num grupo, ou está em dois');
      }
      // Só o item "Hoje" é novo.
      expect(noMenuNovo.length, todos.length + 1);
      expect(noMenuNovo, contains(kItemHojeNumeros));
    });

    test('cada entrada é encontrada pela pesquisa nova pelo título', () {
      for (final i in todos) {
        final achados = adminMenuBuscar(tarefas, i.title);
        expect(achados.map((r) => r.item.id), contains(i.id),
            reason: 'a pesquisa por "${i.title}" não acha ${i.id}');
        // E diz em que grupo mora.
        final r = achados.firstWhere((r) => r.item.id == i.id);
        expect(r.onde.trim(), isNotEmpty);
      }
    });

    test('as trocas escritas à mão só apontam para ids que existem', () {
      final ids = todos.map((i) => i.id).toSet();
      for (final id in kGrupoDoItemTarefas.keys) {
        expect(ids, contains(id), reason: 'troca para id que não existe: $id');
      }
      for (final g in kGrupoDoItemTarefas.values) {
        expect(kGruposTarefas, contains(g));
      }
    });
  });

  group('grupos de tarefa', () {
    test('8 grupos vivos pela ordem pedida, e o arquivado no fim', () {
      final vivos = tarefas.where((s) => !s.archived).map((s) => s.title);
      expect(vivos, [
        'Hoje',
        'Pedidos',
        'Pessoas',
        'Lojas',
        'Dinheiro',
        'Marketing',
        'Robôs',
        'Definições',
      ]);
      final arquivados = tarefas.where((s) => s.archived).map((s) => s.id);
      expect(arquivados, containsAll(['tvde', 'arquivado']));
      expect(tarefas.last.archived, isTrue);
    });

    test('"Hoje" abre com os 5 números do dia', () {
      final hoje = tarefas.first;
      expect(hoje.items.first.id, kItemHojeNumeros);
      expect(hoje.items.first.builder(), isA<AdminHojeScreen>());
    });

    test('o dinheiro fica no grupo Dinheiro', () {
      final dinheiro = tarefas.firstWhere((s) => s.id == 'tarefa_dinheiro');
      expect(dinheiro.items.map((i) => i.id),
          contains('dinheiro_dinheiro_e_acertos'));
    });
  });

  group('ecrã Hoje', () {
    final metrics = <String, dynamic>{
      'hoje': {'label': '06/12'},
      'entregas': {
        'hoje': 12,
        'em_curso': '3',
        'atrasados': 1,
        'entregues_hoje': 8,
      },
      'dinheiro': {
        'receita_hoje': {'total_cents': 4567},
      },
    };

    test('5 números, lidos do JSON do servidor (zero é zero)', () {
      final n = adminHojeNumeros(metrics);
      expect(n.map((x) => x.valor), ['12', '3', '1', '8', '45,67 €']);
      final vazio = adminHojeNumeros(const {});
      expect(vazio.length, 5);
      expect(vazio.map((x) => x.valor), ['0', '0', '0', '0', '0,00 €']);
    });

    testWidgets('desenha os 5 cartões com o dia de Lisboa do servidor',
        (t) async {
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: AdminHojeNumeros(metrics: metrics)))));
      expect(find.text('Hoje · 06/12'), findsOneWidget);
      for (final k in [
        'pedidos_hoje',
        'em_curso',
        'atrasados',
        'entregues',
        'receita_hoje'
      ]) {
        expect(find.byKey(ValueKey('hoje_$k')), findsOneWidget);
      }
      expect(find.text('45,67 €'), findsOneWidget);
      expect(find.textContaining('Lisboa'), findsOneWidget);
    });
  });

  group('interruptor feature_admin_menu_tarefas', () {
    test('nasce desligado e está na lista editável do painel', () {
      InterruptoresApp.instance.esquecer();
      expect(InterruptoresApp.menuTarefasAdmin, 'feature_admin_menu_tarefas');
      expect(
          InterruptoresApp.instance
              .ligadoAgora(InterruptoresApp.menuTarefasAdmin),
          isFalse);
      expect(kInterruptoresApp, contains('feature_admin_menu_tarefas'));
    });

    test('a proposta SQL só insere, desligado, sem DROP', () {
      final sql = File(
              'supabase/migrations/PROPOSTA_20261206_nota90_b41_feature_admin_menu_tarefas.sql')
          .readAsStringSync();
      expect(sql, contains("'feature_admin_menu_tarefas', 'false'::jsonb"));
      expect(sql.toLowerCase(), contains('on conflict (key) do nothing'));
      expect(sql.toLowerCase(), isNot(contains('drop ')));
      expect(sql.toLowerCase(), isNot(contains('update ')));
    });

    Widget painel({required bool menuTarefas}) => MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdminDashboardContent(
                metrics: const {},
                favoritos: const [],
                onToggleFavorito: (_) {},
                onOpen: (_) {},
                onOpenMenuItem: (_, __) {},
                menuTarefas: menuTarefas,
              ),
            ),
          ),
        );

    testWidgets('desligado: o menu de sempre', (t) async {
      await t.pumpWidget(painel(menuTarefas: false));
      expect(find.byKey(const ValueKey('sec_operacao')), findsOneWidget);
      expect(find.byKey(const ValueKey('sec_tarefa_hoje')), findsNothing);
    });

    testWidgets('ligado: grupos por tarefa, pesquisa no topo e favoritos',
        (t) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminMenuAccordion(
              sections: tarefas,
              favoritos: const ['dinheiro_dinheiro_e_acertos'],
              onToggleFavorito: (_) {},
              onOpen: (_, __) {},
            ),
          ),
        ),
      ));
      for (final g in kGruposTarefas) {
        expect(find.byKey(ValueKey('sec_tarefa_$g')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('sec_operacao')), findsNothing);
      expect(find.text('Favoritos'), findsOneWidget);
      // Pesquisa: "acertos" acha o hub e diz que mora em "Dinheiro".
      await t.enterText(find.byType(TextField), 'dinheiro e acertos');
      await t.pump();
      expect(find.byKey(const ValueKey('item_dinheiro_dinheiro_e_acertos')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('onde_dinheiro_dinheiro_e_acertos')),
          findsOneWidget);
      expect(find.text('Dinheiro'), findsWidgets);
    });

    testWidgets('ligado no painel: o grupo Hoje aparece', (t) async {
      await t.pumpWidget(painel(menuTarefas: true));
      expect(find.byKey(const ValueKey('sec_tarefa_hoje')), findsOneWidget);
      expect(find.byKey(const ValueKey('sec_operacao')), findsNothing);
    });
  });
}
