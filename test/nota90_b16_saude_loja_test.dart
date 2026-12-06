// nota-90-2026-12-05 · B16 — SAÚDE DA LOJA E RELATÓRIOS.
//
// Modelo (leitura da RPC loja_saude), os 3 conselhos por regras, o CSV, o ecrã
// do parceiro, o cartão de entrada (interruptor feature_saude_loja, nasce
// DESLIGADO) e o painel admin (lojas pior primeiro). Nenhum teste vai ao
// servidor: as leituras são trocadas por funções de brincar.
//
// Os números de brincar abaixo são os da loja real Jyosmi Sushi (30 dias até
// 2026-12-06 18:00 UTC), iguais ao SELECT direto em produção gravado em
// docs/propostas/nota-90-2026-12-05/b16/producao_resultados.txt.
import 'dart:async';

import 'package:bora_app/models/saude_loja.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/admin/admin_saude_lojas_screen.dart';
import 'package:bora_app/screens/partner/partner_saude_loja_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _resposta({
  Map<String, dynamic>? atual,
  Map<String, dynamic>? anterior,
  List<int>? porHora,
  List<Map<String, dynamic>> cancelamentos = const [],
  List<Map<String, dynamic>> pratos = const [],
}) {
  final h = porHora ?? List<int>.filled(24, 0);
  return {
    'ok': true,
    'loja': {'id': 'jyosmi-sushi-guarda', 'nome': 'Jyosmi Sushi'},
    'periodo': {'dias': 30, 'de': '2026-11-06T18:00:00+00:00', 'ate': '2026-12-06T18:00:00+00:00'},
    'atual': atual ??
        {
          // Revisão: os 4 checkouts nunca pagos nem aceites já não contam
          // (antes 15 pedidos e 4 cancelados) e a preparação acaba quando a
          // loja chama o estafeta (antes 47,3 min, com a espera dele).
          'pedidos': 11, 'entregues': 11, 'cancelados': 0, 'faturacao': 336.55,
          'ticket_medio': 30.60, 'clientes_novos': 5, 'clientes_repetidos': 2,
          'aceitacao_min': 1.8, 'aceitacao_n': 9, 'preparacao_min': 24.2,
          'preparacao_n': 9, 'avaliacao_media': null, 'avaliacoes_n': 0,
        },
    'anterior': anterior ??
        {
          'pedidos': 3, 'entregues': 3, 'cancelados': 0, 'faturacao': 51.07,
          'ticket_medio': 17.02, 'clientes_novos': 3, 'clientes_repetidos': 0,
          'aceitacao_min': 1.3, 'preparacao_min': 8.9, 'avaliacao_media': null,
          'avaliacoes_n': 0,
        },
    'por_hora': [for (var i = 0; i < 24; i++) {'hora': i, 'pedidos': h[i], 'faturacao': 0}],
    'por_dia': [for (var d = 1; d <= 7; d++) {'dia': d, 'pedidos': d == 6 ? 4 : 1, 'faturacao': 0}],
    'cancelamentos': cancelamentos,
    'pratos_pouco_pedidos': pratos,
    'estrelas': [for (var s = 5; s >= 1; s--) {'estrelas': s, 'n': 0}],
  };
}

List<int> _horasJyosmi() {
  final h = List<int>.filled(24, 0);
  h[19] = 3;
  h[20] = 6;
  h[13] = 1;
  h[17] = 1;
  return h;
}

void main() {
  group('modelo', () {
    test('lê a resposta da RPC (loja real Jyosmi, igual ao SELECT de produção)', () {
      final s = SaudeLoja.deJson(_resposta(porHora: _horasJyosmi()))!;
      expect(s.lojaNome, 'Jyosmi Sushi');
      expect(s.dias, 30);
      expect(s.atual.pedidos, 11);
      expect(s.atual.entregues, 11);
      expect(s.atual.cancelados, 0);
      expect(s.atual.faturacao, 336.55);
      expect(s.atual.ticketMedio, 30.60);
      expect(s.atual.clientesNovos, 5);
      expect(s.atual.clientesRepetidos, 2);
      expect(s.atual.aceitacaoMin, 1.8);
      expect(s.atual.preparacaoMin, 24.2);
      expect(s.atual.avaliacaoMedia, isNull);
      expect(s.anterior.pedidos, 3);
      expect(s.porHora, hasLength(24));
      expect(s.porDia, hasLength(7));
      expect(s.horaDePico, 20); // produção: 20h Lisboa
    });

    test('ok:false (interruptor desligado) dá null; números em texto também se leem', () {
      expect(SaudeLoja.deJson({'ok': false, 'error': 'desligado'}), isNull);
      expect(SaudeLoja.deJson(null), isNull);
      final n = NumerosSaude.deJson({'pedidos': '4', 'faturacao': '12.5', 'cancelados': 1});
      expect(n.pedidos, 4);
      expect(n.faturacao, 12.5);
      expect(n.taxaCancelamento, 0.25);
    });

    test('variação face ao período anterior', () {
      expect(variacaoPct(15, 3), 400);
      expect(variacaoPct(8, 10), -20);
      expect(variacaoPct(5, 0), isNull);
    });

    test('motivos de cancelamento em português', () {
      expect(motivoCancelamentoTexto('client_request'), 'Pedido pelo cliente');
      expect(motivoCancelamentoTexto('partner_rejected'), 'Recusado pela loja');
      expect(motivoCancelamentoTexto('sem_motivo'), 'Sem motivo indicado');
    });
  });

  group('3 conselhos por regras', () {
    test('Jyosmi real: não culpa a loja por checkouts nunca pagos nem pela espera do estafeta', () {
      final s = SaudeLoja.deJson(_resposta(porHora: _horasJyosmi()))!;
      final c = conselhosSaudeLoja(s);
      expect(c, hasLength(3));
      expect(c.join(' '), isNot(contains('cancelados')));
      expect(c.join(' '), isNot(contains('tempo de preparação')));
      expect(c[0], contains('20h'));
      expect(c[1], contains('267%'));
    });

    test('cancelamentos a sério e cozinha lenta: os dois conselhos', () {
      final s = SaudeLoja.deJson(_resposta(
        porHora: _horasJyosmi(),
        atual: {
          'pedidos': 15, 'entregues': 11, 'cancelados': 4, 'aceitacao_min': 1.8,
          'preparacao_min': 47.3, 'clientes_repetidos': 2,
        },
      ))!;
      final c = conselhosSaudeLoja(s);
      expect(c, hasLength(3));
      expect(c[0], contains('4 de 15 pedidos foram cancelados'));
      expect(c[1], contains('47,3 min'));
      expect(c[1], contains('chamares o estafeta'));
      expect(c[2], contains('20h'));
    });

    test('loja sem problemas e com poucos pedidos: conselhos gerais, sempre 3', () {
      final s = SaudeLoja.deJson(_resposta(
        atual: {'pedidos': 2, 'entregues': 2, 'cancelados': 0, 'aceitacao_min': 1.0},
        anterior: {'pedidos': 2},
      ))!;
      final c = conselhosSaudeLoja(s);
      expect(c, hasLength(3));
      expect(c[0], contains('poucos pedidos'));
    });

    test('aceitação lenta, nota baixa, prato pouco pedido e queda de pedidos', () {
      final s = SaudeLoja.deJson(_resposta(
        atual: {
          'pedidos': 8, 'entregues': 8, 'cancelados': 0, 'aceitacao_min': 7.5,
          'avaliacao_media': 3.9, 'avaliacoes_n': 4, 'clientes_repetidos': 1,
        },
        anterior: {'pedidos': 12},
        pratos: [
          {'product_id': 'p1', 'nome': 'Sopa', 'vistas': 20, 'pedidos': 1},
        ],
      ))!;
      final c = conselhosSaudeLoja(s);
      expect(c[0], contains('7,5 min'));
      expect(c[1], contains('3,9'));
      expect(c[2], contains('"Sopa" foi visto 20 vezes e pedido 1'));
    });
  });

  test('CSV: separador ";", vírgula decimal, cancelamentos e pratos', () {
    final s = SaudeLoja.deJson(_resposta(
      porHora: _horasJyosmi(),
      cancelamentos: [
        {'motivo': 'sem_motivo', 'n': 4},
      ],
      pratos: [
        {'product_id': 'jyosmi-ts10', 'nome': 'Temaki; salmão', 'vistas': 11, 'pedidos': 1},
      ],
    ))!;
    final csv = saudeLojaParaCsv(s);
    expect(csv, contains('Pedidos;11;3'));
    expect(csv, contains('Faturação (€);336,55;51,07'));
    expect(csv, contains('Ticket médio (€);30,60;17,02'));
    expect(csv, contains('Preparação (min);24,2;8,9'));
    expect(csv, contains('20h;6'));
    expect(csv, contains('Sem motivo indicado;4'));
    expect(csv, contains('"Temaki; salmão";11;1'));
    expect('\r\n'.allMatches(csv).length, greaterThan(40));
  });

  group('ecrã do parceiro', () {
    testWidgets('mostra os números, a variação, os 3 conselhos e os botões de exportar',
        (t) async {
      await t.pumpWidget(MaterialApp(
        home: PartnerSaudeLojaScreen(
          restaurantId: 'jyosmi-sushi-guarda',
          carregar: (d) async => SaudeLoja.deJson(_resposta(porHora: _horasJyosmi())),
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('Saúde da loja'), findsOneWidget);
      expect(find.text('+267%'), findsWidgets);
      expect(find.text('336,55 €'), findsOneWidget);
      expect(find.byKey(const Key('saude_conselho_0')), findsOneWidget);
      expect(find.byKey(const Key('saude_conselho_2')), findsOneWidget);
      expect(find.byKey(const Key('saude_exportar_csv')), findsOneWidget);
      expect(find.byKey(const Key('saude_exportar_pdf')), findsOneWidget);
      await t.scrollUntilVisible(find.text('Cancelamentos e motivos'), 300,
          scrollable: find.byType(Scrollable).first);
      expect(find.byKey(const Key('saude_por_hora')), findsOneWidget);
    });

    testWidgets('trocar para 30 dias volta a pedir os números', (t) async {
      final pedidos = <int>[];
      await t.pumpWidget(MaterialApp(
        home: PartnerSaudeLojaScreen(
          restaurantId: 'x',
          carregar: (d) async {
            pedidos.add(d);
            return SaudeLoja.deJson(_resposta());
          },
        ),
      ));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('saude_dias_30')));
      await t.pumpAndSettle();
      expect(pedidos, [7, 30]);
    });

    testWidgets('7 → 30 → 7 depressa: a resposta atrasada dos 30 dias não ganha',
        (t) async {
      final espera = <int, List<Completer<SaudeLoja?>>>{};
      await t.pumpWidget(MaterialApp(
        home: PartnerSaudeLojaScreen(
          restaurantId: 'x',
          carregar: (d) {
            final c = Completer<SaudeLoja?>();
            (espera[d] ??= []).add(c);
            return c.future;
          },
        ),
      ));
      espera[7]!.single.complete(SaudeLoja.deJson(_resposta()));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('saude_dias_30')));
      await t.pump();
      await t.tap(find.byKey(const Key('saude_dias_7')));
      await t.pump();
      // O 7 dias responde primeiro; o 30 dias (aqui "indisponível") chega depois.
      espera[7]!.last.complete(SaudeLoja.deJson(_resposta()));
      await t.pumpAndSettle();
      espera[30]!.single.complete(null);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('saude_indisponivel')), findsNothing);
      expect(find.byKey(const Key('saude_conselho_0')), findsOneWidget);
      expect(find.text('3 conselhos para este período'), findsOneWidget);
    });

    testWidgets('servidor diz que não: aviso simples, sem rebentar', (t) async {
      await t.pumpWidget(MaterialApp(
        home: PartnerSaudeLojaScreen(restaurantId: 'x', carregar: (d) async => null),
      ));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('saude_indisponivel')), findsOneWidget);
    });

    testWidgets('erro de rede: aviso para tentar outra vez', (t) async {
      await t.pumpWidget(MaterialApp(
        home: PartnerSaudeLojaScreen(
            restaurantId: 'x', carregar: (d) async => throw Exception('sem rede')),
      ));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('saude_erro')), findsOneWidget);
    });
  });

  group('interruptor feature_saude_loja', () {
    tearDown(() => InterruptoresApp.instance.esquecer());

    test('nasce DESLIGADO na app (sem resposta do servidor)', () {
      InterruptoresApp.instance.esquecer();
      expect(InterruptoresApp.saudeLoja, 'feature_saude_loja');
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.saudeLoja), isFalse);
    });

    testWidgets('desligado: o cartão de entrada não aparece; ligado: aparece', (t) async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.saudeLoja: false});
      await t.pumpWidget(const MaterialApp(
          home: Scaffold(body: SaudeLojaEntradaCard(restaurantId: 'x'))));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('saude_loja_entrada')), findsNothing);

      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.saudeLoja: true});
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(const MaterialApp(
          home: Scaffold(body: SaudeLojaEntradaCard(restaurantId: 'y'))));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('saude_loja_entrada')), findsOneWidget);
    });
  });

  group('admin (PT-BR)', () {
    final lojas = [
      const LojaSaudeAdmin(id: 'a', nome: 'Loja A', nota: 70, pedidos: 5, cancelados: 2, faturacao: 60),
      const LojaSaudeAdmin(id: 'b', nome: 'Loja B', nota: 63, pedidos: 4, cancelados: 3, faturacao: 25),
      const LojaSaudeAdmin(id: 'c', nome: 'Sem nota', pedidos: 1),
    ];

    test('pior primeiro (igual ao servidor); sem nota vai para o fim', () {
      expect(ordenarPiorPrimeiro(lojas).map((l) => l.id), ['b', 'a', 'c']);
      expect(LojaSaudeAdmin.deJson({'restaurant_id': 'z', 'nome': 'Z', 'nota': '42'}).nota, 42);
    });

    test('CSV do admin', () {
      final csv = lojasSaudeParaCsv(ordenarPiorPrimeiro(lojas), 7);
      final linhas = csv.trim().split('\r\n');
      expect(linhas[1], startsWith('Loja;ID;Nota (0-100)'));
      expect(linhas[2], startsWith('Loja B;b;63;4'));
      expect(linhas[3], contains('Loja A;a;70;5'));
    });

    test('cor da nota', () {
      expect(corDaNotaSaude(85), isNot(corDaNotaSaude(50)));
      expect(corDaNotaSaude(null), isNotNull);
    });

    testWidgets('lista pior primeiro, interruptor, período e exportar', (t) async {
      final pedidos = <int>[];
      await t.pumpWidget(MaterialApp(
        home: AdminSaudeLojasScreen(
          lerInterruptor: () async => false,
          carregar: (d) async {
            pedidos.add(d);
            return ordenarPiorPrimeiro(lojas);
          },
        ),
      ));
      await t.pumpAndSettle();
      final sw = t.widget<SwitchListTile>(find.byKey(const Key('admin_saude_interruptor')));
      expect(sw.value, isFalse);
      expect(sw.onChanged, isNotNull);
      expect(find.byKey(const Key('admin_saude_exportar')), findsOneWidget);
      final yB = t.getTopLeft(find.byKey(const Key('admin_saude_loja_b'))).dy;
      final yA = t.getTopLeft(find.byKey(const Key('admin_saude_loja_a'))).dy;
      expect(yB, lessThan(yA));
      await t.tap(find.byKey(const Key('admin_saude_dias_30')));
      await t.pumpAndSettle();
      expect(pedidos, [7, 30]);
      await t.tap(find.byKey(const Key('admin_saude_loja_b')));
      await t.pumpAndSettle();
      expect(find.textContaining('nota 63 de 100'), findsOneWidget);
    });

    testWidgets('chave ainda não existe: interruptor bloqueado e explicado', (t) async {
      await t.pumpWidget(MaterialApp(
        home: AdminSaudeLojasScreen(
          lerInterruptor: () async => null,
          carregar: (d) async => const [],
        ),
      ));
      await t.pumpAndSettle();
      final sw = t.widget<SwitchListTile>(find.byKey(const Key('admin_saude_interruptor')));
      expect(sw.onChanged, isNull);
      expect(find.textContaining('migração por aplicar'), findsOneWidget);
      expect(find.byKey(const Key('admin_saude_vazio')), findsOneWidget);
    });

    test('entrada no menu do admin, secção Parceiros', () {
      final parceiros = adminMenuSections().firstWhere((s) => s.id == 'parceiros');
      final item = parceiros.items.firstWhere((i) => i.id == 'parceiros_saude_lojas');
      expect(item.title, 'Saúde das lojas');
      expect(item.builder(), isA<AdminSaudeLojasScreen>());
    });
  });
}
