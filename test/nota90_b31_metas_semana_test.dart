// nota-90 B31 (06/12/2026) — Metas da semana do estafeta (DINHEIRO).
// 15 entregas = 5 €; 30 = mais 7 €; teto de 50 € por semana para todos. As contas
// são do servidor (PROPOSTA parte 1 e 2; prova em rollback em
// docs/propostas/nota-90-2026-12-05/b31/). Aqui confere-se a app, o painel e o
// texto das PROPOSTAs (valores, interruptor desligado, sem DROP).
import 'dart:io';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/metas_semana_model.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/admin/admin_metas_semana_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/metas_semana_service.dart';
import 'package:bora_app/widgets/driver/metas_semana_barra.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Resposta real de metas_semana_meu_progresso na simulação (estafeta C, 14 entregas).
const _respostaC = {
  'ok': true,
  'ligado': true,
  'degraus': [
    {'degrau': 1, 'cortado': false, 'atingido': false, 'entregas': 15, 'pago_cents': 0, 'bonus_cents': 500},
    {'degrau': 2, 'cortado': false, 'atingido': false, 'entregas': 30, 'pago_cents': 0, 'bonus_cents': 700},
  ],
  'proximo': {'faltam': 1, 'entregas': 15, 'bonus_cents': 500},
  'entregas': 14,
  'teto_esgotado': false,
  'bonus_ganho_cents': 0,
};

/// Estafeta A na simulação: 32 entregas, os dois degraus, 12,00 €.
const _respostaA = {
  'ok': true,
  'ligado': true,
  'degraus': [
    {'degrau': 1, 'cortado': false, 'atingido': true, 'entregas': 15, 'pago_cents': 500, 'bonus_cents': 500},
    {'degrau': 2, 'cortado': false, 'atingido': true, 'entregas': 30, 'pago_cents': 700, 'bonus_cents': 700},
  ],
  'proximo': null,
  'entregas': 32,
  'teto_esgotado': true,
  'bonus_ganho_cents': 1200,
};

MetasSemanaService _servico(Object? resposta, {List<String>? chamadas}) =>
    MetasSemanaService(chamar: (f, p) async {
      chamadas?.add(f);
      return resposta;
    });

Future<void> _montar(WidgetTester t, Widget w) async {
  await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));
  await t.pumpAndSettle();
}

void main() {
  setUp(() => BoraLang.notifier.value = AppLang.pt);
  tearDown(() => BoraLang.notifier.value = AppLang.pt);

  group('modelo', () {
    test('lê a resposta do servidor', () {
      final m = MetasSemana.fromMap(_respostaC);
      expect(m.mostrar, isTrue);
      expect(m.entregas, 14);
      expect(m.degraus.map((d) => d.entregas), [15, 30]);
      expect(m.proximo!.bonusCents, 500);
      expect(m.faltam, 1);
      expect(m.alvoFinal, 30);
      expect(m.progresso, closeTo(14 / 30, 1e-9));
      expect(m.bonusMaximoCents, 1200);
    });

    test('todos os degraus atingidos: sem próximo e barra cheia', () {
      final m = MetasSemana.fromMap(_respostaA);
      expect(m.proximo, isNull);
      expect(m.faltam, 0);
      expect(m.progresso, 1.0);
      expect(m.bonusGanhoCents, 1200);
    });

    test('desligado, erro ou lixo não mostram nada', () {
      expect(MetasSemana.fromMap({'ok': true, 'ligado': false}).mostrar, isFalse);
      expect(MetasSemana.fromMap({'ok': false, 'error': 'auth_required'}).mostrar, isFalse);
      expect(MetasSemana.fromMap('x').mostrar, isFalse);
      expect(MetasSemana.fromMap(null).mostrar, isFalse);
    });

    test('euros em PT-PT', () {
      expect(eurosMeta(500), '5,00 €');
      expect(eurosMeta(1200), '12,00 €');
      expect(eurosMeta(5), '0,05 €');
    });

    test('serviço: erro de rede vira "não mostra"', () async {
      final s = MetasSemanaService(chamar: (f, p) async => throw Exception('sem rede'));
      final m = await s.meuProgresso();
      expect(m.mostrar, isFalse);
      expect(m.erro, 'rede');
    });
  });

  group('barra do estafeta', () {
    testWidgets('interruptor desligado: não aparece e nem pergunta ao servidor', (t) async {
      final chamadas = <String>[];
      await _montar(t, MetasSemanaBarra(ligadoParaTeste: false, servico: _servico(_respostaC, chamadas: chamadas)));
      expect(find.byKey(const Key('metas_semana_barra')), findsNothing);
      expect(chamadas, isEmpty);
    });

    testWidgets('o interruptor nasce desligado no recurso da app', (t) async {
      InterruptoresApp.instance.definirParaTeste({});
      expect(await InterruptoresApp.instance.ligado(InterruptoresApp.metasSemana), isFalse);
    });

    testWidgets('servidor diz que não há metas: não aparece', (t) async {
      await _montar(t, MetasSemanaBarra(ligadoParaTeste: true, servico: _servico({'ok': true, 'ligado': false})));
      expect(find.byKey(const Key('metas_semana_barra')), findsNothing);
    });

    testWidgets('14 entregas: falta 1 para mais 5,00 €', (t) async {
      await _montar(t, MetasSemanaBarra(ligadoParaTeste: true, servico: _servico(_respostaC)));
      expect(find.byKey(const Key('metas_semana_barra')), findsOneWidget);
      expect(find.text('Metas da semana'), findsOneWidget);
      expect(find.text('14 de 30 entregas'), findsOneWidget);
      expect(find.text('Faltam 1 entregas para mais 5,00 €'), findsOneWidget);
      expect(find.text('15 · +5,00 €'), findsOneWidget);
      expect(find.text('30 · +7,00 €'), findsOneWidget);
      expect(find.text('O bónus entra no acerto de segunda-feira.'), findsOneWidget);
      final barra = t.widget<LinearProgressIndicator>(find.byKey(const Key('metas_semana_progresso')));
      expect(barra.value, closeTo(14 / 30, 1e-9));
    });

    testWidgets('32 entregas: 12,00 € em número grande e "todas as metas"', (t) async {
      await _montar(t, MetasSemanaBarra(ligadoParaTeste: true, servico: _servico(_respostaA)));
      final bonus = t.widget<Text>(find.byKey(const Key('metas_semana_bonus')));
      expect(bonus.data, '12,00 €');
      expect(bonus.style!.fontSize, greaterThanOrEqualTo(24));
      expect(find.text('Chegaste a todas as metas desta semana. Muito bem!'), findsOneWidget);
    });

    testWidgets('teto esgotado antes do degrau: avisa que acabou para todos', (t) async {
      final r = Map<String, dynamic>.from(_respostaC)..['teto_esgotado'] = true;
      await _montar(t, MetasSemanaBarra(ligadoParaTeste: true, servico: _servico(r)));
      expect(find.text('O bónus desta semana já acabou para todos. Há metas novas na segunda-feira.'),
          findsOneWidget);
    });

    testWidgets('em inglês', (t) async {
      BoraLang.notifier.value = AppLang.en;
      await _montar(t, MetasSemanaBarra(ligadoParaTeste: true, servico: _servico(_respostaC)));
      expect(find.text('Weekly goals'), findsOneWidget);
      expect(find.text('1 more deliveries for another 5,00 €'), findsOneWidget);
      expect(find.text('14 of 30 deliveries'), findsOneWidget);
    });

    testWidgets('relê quando o store notifica (no máximo de 15 em 15 s)', (t) async {
      final chamadas = <String>[];
      final store = ValueNotifier<int>(0);
      await _montar(t, MetasSemanaBarra(
          ligadoParaTeste: true, recarregarQuando: store, servico: _servico(_respostaC, chamadas: chamadas)));
      expect(chamadas.length, 1);
      store.value = 1;
      store.value = 2;
      await t.pump(const Duration(seconds: 16));
      expect(chamadas.length, 2);
    });
  });

  group('painel admin (PT-BR)', () {
    setUp(() {
      final v = TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
      v.physicalSize = const Size(1200, 2400);
      v.devicePixelRatio = 1.0;
    });
    tearDown(() {
      final v = TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
      v.resetPhysicalSize();
      v.resetDevicePixelRatio();
    });
    final painel = {
      'ok': true,
      'ligado': false,
      'config_atual': {
        'degraus': [
          {'entregas': 15, 'bonus_eur': 5},
          {'entregas': 30, 'bonus_eur': 7},
        ],
        'teto_semana_eur': 50,
      },
      'config_da_semana': {
        'degraus': [
          {'entregas': 15, 'bonus_eur': 5},
          {'entregas': 30, 'bonus_eur': 7},
        ],
        'teto_semana_eur': 50,
      },
      'semana_congelada': true,
      'semana_txt': '30/11–06/12',
      'teto_cents': 5000,
      'usado_cents': 5000,
      'estafetas': [
        {'user_id': 'a', 'nome': 'Estafeta A', 'entregas': 32, 'degraus_atingidos': 2, 'bonus_cents': 1200, 'cortado': false, 'atingiu_em': '03/12 12:00'},
        {'user_id': 'g', 'nome': 'Estafeta G', 'entregas': 30, 'degraus_atingidos': 2, 'bonus_cents': 900, 'cortado': true, 'atingiu_em': '06/12 20:00'},
      ],
    };

    testWidgets('mostra a semana, o teto e cada entregador; liga pelo interruptor', (t) async {
      final gravados = <Map<String, Object?>>[];
      await t.pumpWidget(MaterialApp(
        home: AdminMetasSemanaScreen(
          ler: (_) async => painel,
          configurar: ({ligado, config, motivo}) async {
            gravados.add({'ligado': ligado, 'config': config});
            return {'ok': true};
          },
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('Teto usado: 50,00 € de 50,00 €'), findsOneWidget);
      expect(find.text('Estafeta A · 32 entregas'), findsOneWidget);
      expect(find.text('12,00 €'), findsOneWidget);
      expect(find.textContaining('cortado pelo teto'), findsOneWidget);
      expect(find.textContaining('(congelados)'), findsOneWidget);
      await t.tap(find.byKey(const Key('admin_metas_interruptor')));
      await t.pumpAndSettle();
      expect(gravados.single['ligado'], isTrue);
    });

    testWidgets('editar valores manda os degraus certos', (t) async {
      final gravados = <Map<String, dynamic>?>[];
      final motivos = <String?>[];
      await t.pumpWidget(MaterialApp(
        home: AdminMetasSemanaScreen(
          ler: (_) async => painel,
          configurar: ({ligado, config, motivo}) async {
            gravados.add(config);
            motivos.add(motivo);
            return {'ok': true};
          },
        ),
      ));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('admin_metas_valores')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('admin_metas_degraus_campo')), '20=6; 40=8,5');
      await t.enterText(find.byKey(const Key('admin_metas_teto_campo')), '60');
      await t.enterText(find.byKey(const Key('admin_metas_motivo_campo')), '  campanha de dezembro ');
      await t.tap(find.text('Salvar'));
      await t.pumpAndSettle();
      expect(motivos.single, 'campanha de dezembro');
      expect(gravados.single, {
        'degraus': [
          {'entregas': 20, 'bonus_eur': 6},
          {'entregas': 40, 'bonus_eur': 8.5},
        ],
        'teto_semana_eur': 60,
      });
    });

    testWidgets('mudar valores sem motivo não grava nada e avisa', (t) async {
      final gravados = <Map<String, dynamic>?>[];
      await t.pumpWidget(MaterialApp(
        home: AdminMetasSemanaScreen(
          ler: (_) async => painel,
          configurar: ({ligado, config, motivo}) async {
            gravados.add(config);
            return {'ok': true};
          },
        ),
      ));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('admin_metas_valores')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('admin_metas_degraus_campo')), '20=6; 40=8,5');
      await t.enterText(find.byKey(const Key('admin_metas_motivo_campo')), 'abc');
      await t.tap(find.text('Salvar'));
      await t.pumpAndSettle();
      expect(gravados, isEmpty);
      expect(find.textContaining('motivo da mudança'), findsOneWidget);
    });

    testWidgets('servidor recusa por falta de motivo: aviso claro', (t) async {
      await t.pumpWidget(MaterialApp(
        home: AdminMetasSemanaScreen(
          ler: (_) async => painel,
          configurar: ({ligado, config, motivo}) async => {'ok': false, 'error': 'motivo_obrigatorio'},
        ),
      ));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('admin_metas_valores')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('admin_metas_motivo_campo')), 'motivo qualquer');
      await t.tap(find.text('Salvar'));
      await t.pumpAndSettle();
      expect(find.text('Não foi salvo: escreva o motivo da mudança (mínimo 5 letras).'), findsOneWidget);
    });

    testWidgets('exportar copia o CSV', (t) async {
      String? copiado;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
        if (c.method == 'Clipboard.setData') copiado = (c.arguments as Map)['text'] as String;
        return null;
      });
      await t.pumpWidget(MaterialApp(home: AdminMetasSemanaScreen(ler: (_) async => painel)));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('admin_metas_exportar')));
      await t.pumpAndSettle();
      expect(copiado, startsWith('semana;entregador;user_id;entregas;degraus_atingidos;bonus_eur'));
      expect(copiado, contains('"Estafeta G";"g";"30";"2";"9,00";"sim"'));
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    test('ler degraus: válidos e inválidos', () {
      expect(lerDegrausMetas('15=5; 30=7'), [
        {'entregas': 15, 'bonus_eur': 5},
        {'entregas': 30, 'bonus_eur': 7},
      ]);
      expect(lerDegrausMetas('30=7; 15=5'), isNull); // a descer
      expect(lerDegrausMetas('15=-5'), isNull);
      expect(lerDegrausMetas('15=500'), isNull);
      expect(lerDegrausMetas(''), isNull);
      expect(textoDegrausMetas(painel['config_atual']), '15=5; 30=7');
    });

    test('entrada no menu do painel, pesquisável', () {
      final itens = <AdminMenuItem>[];
      void juntar(Iterable<AdminMenuItem> l) {
        for (final i in l) {
          itens.add(i);
          juntar(i.filhos);
        }
      }
      for (final s in adminMenuSections()) {
        juntar(s.items);
      }
      final meta = itens.where((i) => i.id == 'dinheiro_metas_semana').toList();
      expect(meta, hasLength(1));
      expect(meta.single.keywords, contains('metas'));
      expect(meta.single.builder(), isA<AdminMetasSemanaScreen>());
    });
  });

  group('PROPOSTAs (texto)', () {
    final p1 = File('supabase/migrations/PROPOSTA_20261206_nota90_b31_parte1_metas_semana.sql').readAsStringSync();
    final p2 = File('supabase/migrations/PROPOSTA_20261206_nota90_b31_parte2_acerto_bonus_meta.sql').readAsStringSync();

    test('interruptor nasce desligado e os valores são os do Danilo', () {
      expect(p1, contains("VALUES ('feature_metas_semana', 'false'::jsonb"));
      expect(p1, contains('{"degraus":[{"entregas":15,"bonus_eur":5},{"entregas":30,"bonus_eur":7}],"teto_semana_eur":50}'));
      expect(p1, contains('ON CONFLICT (key) DO NOTHING'));
    });

    test('parte 2 não muda assinaturas: só sobrecarga nova e trocas com guarda', () {
      final codigo = p2.split('\n').where((l) => !l.trim().startsWith('--')).join('\n').toLowerCase();
      expect(codigo, isNot(contains('drop ')));
      expect(codigo, isNot(contains('alter function')));
      expect(codigo, contains('add column if not exists bonus_meta'));
      expect(codigo, contains("raise exception 'b31: em % o texto"));
      expect(codigo, contains('bkp_b31_funcoes_20261206'));
      expect(codigo, isNot(contains('ledger_entries')));
    });

    test('sem bónus retroativo: config atual só na semana em curso; ligar congela a semana em curso', () {
      final codigo = p1.split('\n').where((l) => !l.trim().startsWith('--')).join('\n');
      final cfg = RegExp(r'FUNCTION public\._metas_semana_config_da_semana[\s\S]*?\$fn\$;').firstMatch(codigo)!.group(0)!;
      expect(cfg, contains('b.week_start = public._metas_semana_semana_em_curso()'));
      final congelar = RegExp(r'FUNCTION public\._metas_semana_congelar[\s\S]*?\$fn\$;').firstMatch(codigo)!.group(0)!;
      expect(congelar, contains('v_b.week_start = public._metas_semana_semana_em_curso()'));
      final configurar = RegExp(r'FUNCTION public\.admin_metas_semana_configurar[\s\S]*?\$fn\$;').firstMatch(codigo)!.group(0)!;
      expect(configurar, contains("IF p_ligado IS TRUE THEN"));
      expect(configurar, contains("public._metas_semana_congelar(public._metas_semana_semana_em_curso(), 'painel')"));
      final saida = File('docs/propostas/nota-90-2026-12-05/b31/saida_prova.txt').readAsStringSync();
      expect(saida, contains('ok  revisor: A no painel continua 88,00 (não 100,00): 88.00'));
      expect(saida, contains('ok  revisor: estafetas conferidos (demo fora): 7'));
    });

    test('valores a meio da semana: configurar congela ANTES de gravar e pede motivo', () {
      final codigo = p1.split('\n').where((l) => !l.trim().startsWith('--')).join('\n');
      final configurar = RegExp(r'FUNCTION public\.admin_metas_semana_configurar[\s\S]*?\$fn\$;').firstMatch(codigo)!.group(0)!;
      expect(configurar, contains('p_motivo text DEFAULT NULL'));
      expect(configurar, contains("'motivo_obrigatorio'"));
      expect(configurar, contains("'motivo', v_motivo"));
      final congelaAntes = configurar.indexOf('IF p_config IS NOT NULL OR p_ligado IS FALSE THEN');
      final gravaConfig = configurar.indexOf("WHERE key = 'metas_semana_config'");
      final gravaInterruptor = configurar.indexOf("WHERE key = 'feature_metas_semana'");
      expect(congelaAntes, greaterThan(0));
      expect(congelaAntes, lessThan(gravaConfig));
      expect(congelaAntes, lessThan(gravaInterruptor));
      expect(codigo, contains('admin_metas_semana_configurar(boolean, jsonb, text) FROM PUBLIC, anon'));
      final saida = File('docs/propostas/nota-90-2026-12-05/b31/saida_prova.txt').readAsStringSync();
      expect(saida, contains('ok  a semana em curso ficou congelada com os valores de ANTES'));
      expect(saida, contains('ok  desligado a meio: A continua com 12 nesta semana: 12.00'));
      expect(saida, contains('ok  mudar valores sem motivo é recusado: motivo_obrigatorio'));
    });

    test('parcelas de 9 argumentos nascem fechadas a anon', () {
      final codigo = p2.split('\n').where((l) => !l.trim().startsWith('--')).join('\n');
      expect(codigo, contains('REVOKE ALL ON FUNCTION public.driver_settlement_parcelas(integer, numeric, integer, numeric, numeric, numeric, numeric, numeric, numeric) FROM PUBLIC, anon;'));
      expect(codigo, contains('TO authenticated, service_role;'));
      final saida = File('docs/propostas/nota-90-2026-12-05/b31/saida_prova.txt').readAsStringSync();
      expect(saida, contains('ok  anon não chama as parcelas de 9 (nasce fechada): f'));
    });

    test('a prova local existe e acabou sem falhas', () {
      final saida = File('docs/propostas/nota-90-2026-12-05/b31/saida_prova.txt').readAsStringSync();
      expect(saida, contains('PRONTO B31'));
      expect(saida, contains('== resultado: 0 falhas'));
      expect(saida, isNot(contains('FALHOU')));
    });
  });
}
