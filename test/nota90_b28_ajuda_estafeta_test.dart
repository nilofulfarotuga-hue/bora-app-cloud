// nota-90 B28 (06/12/2026) — Ajuda por IA para estafetas.
//
// O que se prova aqui (sem servidor):
//  - a resposta da Edge Function lê-se certo (ok, motivo, passar a pessoa);
//  - o serviço nunca lança (sem rede = motivo 'sem_rede'; pergunta vazia não sai);
//  - o ecrã: sugestão → pergunta → resposta; "Ajudou?"; "Falar com uma pessoa"
//    abre a reclamação e oferece o chat; motivos de erro em PT-PT;
//  - o atalho só aparece com o interruptor ligado;
//  - o painel admin (PT-BR): totais, ligar, limite 1–200, editar regra, CSV;
//  - a PROPOSTA (sem DROP/REVOKE/ALTER FUNCTION, nasce desligada) e a Edge
//    Function (só Claude Haiku pelo porteiro, sem motores grátis);
//  - as perguntas reais da prova em Postgres caíram todas na regra certa.
import 'dart:io';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/l10n/tr.dart';
import 'package:bora_app/screens/admin/admin_ajuda_estafeta_screen.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/driver/ajuda_estafeta_screen.dart';
import 'package:bora_app/services/ajuda_estafeta_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;

const _proposta = 'supabase/migrations/PROPOSTA_20261206_nota90_b28_ajuda_ia_estafeta.sql';
const _edge = 'supabase/functions/ajuda-estafeta/index.ts';
const _logica = 'supabase/functions/ajuda-estafeta/logica.ts';
const _saida = 'docs/propostas/nota-90-2026-12-05/b28/saida_prova.txt';

class _Fake {
  final perguntas = <(String, String?)>[];
  final passados = <(String, String?)>[];
  final avaliados = <(String, bool)>[];
  Object? resposta = {
    'ok': true,
    'conversa_id': 'c-1',
    'resposta': 'Liga-lhe com o botão «Ligar» e escreve-lhe no chat do pedido.',
    'tema': 'cliente_nao_atende',
    'passar_humano': true,
    'motor': 'claude',
  };
  bool rebentar = false;
  Object? lancar;

  AjudaEstafetaService get service => AjudaEstafetaService(
        perguntar: (p, o) async {
          perguntas.add((p, o));
          if (lancar != null) throw lancar!;
          if (rebentar) throw Exception('sem rede');
          return resposta;
        },
        passarHumano: (c, d) async {
          passados.add((c, d));
          return {'ok': true, 'complaint_id': 'q-9'};
        },
        avaliar: (c, u) async {
          avaliados.add((c, u));
          return {'ok': true};
        },
      );
}

Widget _app(Widget w) => MaterialApp(home: w);

void main() {
  group('AjudaResposta.deJson', () {
    test('resposta boa', () {
      final r = AjudaResposta.deJson(const {
        'ok': true, 'conversa_id': 'c', 'resposta': '  Deixa à porta.  ', 'tema': 'entregar_saco',
        'passar_humano': false, 'motor': 'regras',
      });
      expect(r.ok, isTrue);
      expect(r.resposta, 'Deixa à porta.');
      expect(r.motor, 'regras');
      expect(r.passarHumano, isFalse);
    });
    test('desligado, erro e lixo', () {
      expect(AjudaResposta.deJson(const {'ok': false, 'reason': 'desligado'}).motivo, 'desligado');
      expect(AjudaResposta.deJson(const {'ok': false, 'error': 'nao_e_estafeta'}).motivo, 'nao_e_estafeta');
      expect(AjudaResposta.deJson(const {'ok': true, 'resposta': ' '}).ok, isFalse);
      expect(AjudaResposta.deJson('x').ok, isFalse);
    });
  });

  group('AjudaEstafetaService', () {
    test('pergunta vazia não sai; sem rede não lança', () async {
      final f = _Fake();
      expect((await f.service.perguntar(' ')).motivo, 'pergunta_vazia');
      expect(f.perguntas, isEmpty);
      f.rebentar = true;
      final r = await f.service.perguntar('o cliente não atende', orderId: 'p1');
      expect(r.ok, isFalse);
      expect(r.motivo, 'sem_rede');
      expect(f.perguntas.single, ('o cliente não atende', 'p1'));
    });
    test('recusa do servidor (401/403/400) traz o motivo dele, não "sem_rede"', () async {
      final f = _Fake()
        ..lancar = const FunctionException(
            status: 403, details: {'ok': false, 'error': 'nao_e_estafeta'});
      final r = await f.service.perguntar('onde deixo o saco?');
      expect(r.ok, isFalse);
      expect(r.motivo, 'nao_e_estafeta');
      f.lancar = const FunctionException(status: 401, details: {'ok': false, 'error': 'sem_sessao'});
      expect((await f.service.perguntar('onde deixo o saco?')).motivo, 'sem_sessao');
      f.lancar = const FunctionException(status: 500, details: 'Internal Server Error');
      expect((await f.service.perguntar('onde deixo o saco?')).motivo, 'erro');
    });
    test('passar a pessoa devolve a reclamação; avaliar devolve ok', () async {
      final f = _Fake();
      expect(await f.service.passarHumano('c-1', detalhe: 'x'), 'q-9');
      expect(await f.service.avaliar('c-1', true), isTrue);
    });
  });

  group('Ecrã do estafeta', () {
    testWidgets('sugestão → resposta; ajudou; falar com uma pessoa abre a reclamação e o chat', (t) async {
      final f = _Fake();
      String? suporteCom;
      await t.pumpWidget(_app(AjudaEstafetaScreen(
        orderId: 'ped-1',
        service: f.service,
        abrirSuporte: (_, o, p) => suporteCom = '$o|$p',
      )));
      expect(find.text('Ajuda ao estafeta'), findsOneWidget);
      for (final s in AjudaEstafetaScreen.sugestoes) {
        expect(find.text(s), findsOneWidget);
      }
      await t.tap(find.text('O cliente não atende'));
      await t.pumpAndSettle();
      expect(f.perguntas.single, ('O cliente não atende', 'ped-1'));
      expect(find.textContaining('Liga-lhe com o botão'), findsOneWidget);
      // As sugestões somem depois da primeira pergunta.
      expect(find.text('Onde deixo o saco?'), findsNothing);
      // passar_humano=true → botão cheio (FilledButton).
      expect(find.widgetWithText(FilledButton, 'Falar com uma pessoa'), findsOneWidget);

      await t.tap(find.byKey(const Key('ajuda_util_sim_c-1')));
      await t.pumpAndSettle();
      expect(f.avaliados.single, ('c-1', true));
      await t.tap(find.byKey(const Key('ajuda_util_nao_c-1')));
      await t.pumpAndSettle();
      expect(f.avaliados, hasLength(1), reason: 'só se avalia uma vez');

      await t.tap(find.byKey(const Key('ajuda_pessoa_c-1')));
      await t.pumpAndSettle();
      expect(f.passados.single.$1, 'c-1');
      expect(find.byKey(const Key('ajuda_passou_c-1')), findsOneWidget);
      expect(find.text('Enviado à equipa.'), findsOneWidget);
      await t.tap(find.descendant(of: find.byKey(const Key('ajuda_passou_c-1')), matching: find.text('Abrir chat')));
      await t.pumpAndSettle();
      expect(suporteCom, 'ped-1|O cliente não atende');
    });

    testWidgets('estafeta não aprovado vê o aviso certo, não "Sem ligação"', (t) async {
      final f = _Fake()
        ..lancar = const FunctionException(
            status: 403, details: {'ok': false, 'error': 'nao_e_estafeta'});
      await t.pumpWidget(_app(AjudaEstafetaScreen(service: f.service)));
      await t.tap(find.text('Onde deixo o saco?'));
      await t.pumpAndSettle();
      expect(find.text('A ajuda é só para estafetas aprovados.'), findsOneWidget);
      expect(find.textContaining('Sem ligação'), findsNothing);
    });

    testWidgets('app em inglês: a sugestão mostra-se em inglês e vai ao servidor em português', (t) async {
      final antes = BoraLang.notifier.value;
      BoraLang.notifier.value = AppLang.en;
      addTearDown(() => BoraLang.notifier.value = antes);
      final f = _Fake();
      await t.pumpWidget(_app(AjudaEstafetaScreen(orderId: 'ped-1', service: f.service)));
      final emIngles = 'O cliente não atende'.tr;
      expect(emIngles, isNot('O cliente não atende'));
      await t.tap(find.text(emIngles));
      await t.pumpAndSettle();
      expect(f.perguntas.single, ('O cliente não atende', 'ped-1'));
      // O balão do estafeta continua na língua da app.
      expect(find.text(emIngles), findsOneWidget);
    });

    testWidgets('pergunta escrita; sem passar a pessoa o botão é contornado', (t) async {
      final f = _Fake()
        ..resposta = {
          'ok': true, 'conversa_id': 'c-2', 'resposta': 'Se o pedido diz «Deixar à porta», deixa à porta e tira a foto.',
          'tema': 'entregar_saco', 'passar_humano': false, 'motor': 'regras',
        };
      await t.pumpWidget(_app(AjudaEstafetaScreen(service: f.service)));
      await t.enterText(find.byKey(const Key('ajuda_campo')), 'onde deixo o saco?');
      await t.tap(find.byKey(const Key('ajuda_enviar')));
      await t.pumpAndSettle();
      expect(f.perguntas.single, ('onde deixo o saco?', null));
      expect(find.textContaining('Deixar à porta'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Falar com uma pessoa'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Falar com uma pessoa'), findsNothing);
    });

    testWidgets('motivos de erro em PT-PT', (t) async {
      final f = _Fake()..resposta = {'ok': false, 'reason': 'desligado'};
      await t.pumpWidget(_app(AjudaEstafetaScreen(service: f.service)));
      await t.tap(find.text('Não tenho troco'));
      await t.pumpAndSettle();
      expect(find.textContaining('A ajuda está desligada de momento'), findsOneWidget);
      f.rebentar = true;
      await t.enterText(find.byKey(const Key('ajuda_campo')), 'outra');
      await t.tap(find.byKey(const Key('ajuda_enviar')));
      await t.pumpAndSettle();
      expect(find.text('Sem ligação. Verifica a internet e tenta outra vez.'), findsOneWidget);
    });
  });

  group('Atalho (interruptor feature_ajuda_ia_estafeta)', () {
    tearDown(InterruptoresApp.instance.esquecer);

    test('nasce desligado no recurso da app', () {
      InterruptoresApp.instance.esquecer();
      expect(InterruptoresApp.ajudaIaEstafeta, 'feature_ajuda_ia_estafeta');
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.ajudaIaEstafeta), isFalse);
    });

    testWidgets('desligado não aparece; ligado aparece nas duas formas', (t) async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.ajudaIaEstafeta: false});
      await t.pumpWidget(_app(const Scaffold(body: BotaoAjudaEstafeta(orderId: 'p'))));
      await t.pump();
      expect(find.byKey(const Key('btn_ajuda_estafeta')), findsNothing);

      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.ajudaIaEstafeta: true});
      await t.pumpWidget(_app(const Scaffold(body: Column(children: [
        BotaoAjudaEstafeta(orderId: 'p'),
        BotaoAjudaEstafeta(emCartao: true),
      ]))));
      await t.pump();
      expect(find.text('Tenho uma dúvida'), findsOneWidget);
      expect(find.text('Ajuda ao estafeta'), findsOneWidget);
      await t.tap(find.text('Tenho uma dúvida'));
      await t.pumpAndSettle();
      expect(find.byType(AjudaEstafetaScreen), findsOneWidget);
    });
  });

  group('Painel admin (PT-BR)', () {
    Map<String, dynamic> painel({bool ligado = false}) => {
          'ok': true,
          'ligado': ligado,
          'max_dia': 40,
          'totais': {
            'perguntas': 2, 'estafetas': 2, 'claude': 1, 'regras': 1, 'sem_regra': 0, 'limite': 0,
            'passou_humano': 1, 'ajudou': 1, 'nao_ajudou': 0, 'custo_usd': 0.0004,
          },
          'regras': [
            {'tema': 'entregar_saco', 'titulo': 'Onde deixar o saco', 'palavras': ['onde deixo', 'deixo o saco'],
             'resposta': 'Se o pedido diz «Deixar à porta»…', 'passa_humano': false, 'ativa': true, 'ordem': 10},
          ],
          'ultimas': [
            {'quando': '06/12 20:10', 'estafeta': 'Estafeta A', 'pedido': '#PED-A1', 'pergunta': 'o cliente não atende',
             'resposta': 'Liga-lhe…', 'tema': 'cliente_nao_atende', 'motor': 'claude', 'passou_humano': true,
             'util': true, 'custo_usd': 0.0004},
          ],
        };

    testWidgets('vê, liga, muda o limite, edita regra e exporta', (t) async {
      // Ecrã alto: a lista do painel é preguiçosa e as últimas perguntas
      // ficam no fim.
      t.view.physicalSize = const Size(1200, 3000);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      final configs = <(bool?, int?)>[];
      final regras = <Map<String, dynamic>>[];
      String? copiado;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
        if (c.method == 'Clipboard.setData') copiado = (c.arguments as Map)['text'] as String?;
        return null;
      });
      var ligado = false;
      await t.pumpWidget(_app(AdminAjudaEstafetaScreen(
        ler: (_) async => painel(ligado: ligado),
        configurar: ({bool? ligado, int? maxDia}) async {
          configs.add((ligado, maxDia));
          return {'ok': true};
        },
        gravarRegra: (r) async {
          regras.add(r);
          return {'ok': true};
        },
      )));
      await t.pumpAndSettle();
      expect(find.text('Ajuda por IA (entregador)'), findsOneWidget);
      expect(find.textContaining('Perguntas: 2 de 2 entregador(es)'), findsOneWidget);
      expect(find.textContaining('FOI PARA PESSOA'), findsOneWidget);

      ligado = true;
      await t.tap(find.byKey(const Key('admin_ajuda_estafeta_interruptor')));
      await t.pumpAndSettle();
      expect(configs.last, (true, null));

      await t.tap(find.byKey(const Key('admin_ajuda_estafeta_limite')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('admin_ajuda_estafeta_limite_campo')), '500');
      await t.tap(find.text('Salvar'));
      await t.pumpAndSettle();
      expect(configs, hasLength(1), reason: '500 está fora de 1–200');
      await t.tap(find.byKey(const Key('admin_ajuda_estafeta_limite')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('admin_ajuda_estafeta_limite_campo')), '25');
      await t.tap(find.text('Salvar'));
      await t.pumpAndSettle();
      expect(configs.last, (null, 25));

      await t.tap(find.byKey(const Key('admin_ajuda_regra_entregar_saco')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('admin_ajuda_regra_palavras')), 'onde deixo, Mochila ,, saco termico');
      await t.tap(find.byKey(const Key('admin_ajuda_regra_salvar')));
      await t.pumpAndSettle();
      expect(regras.single['tema'], 'entregar_saco');
      expect(regras.single['palavras'], ['onde deixo', 'mochila', 'saco termico']);
      expect(regras.single['ativa'], isTrue);

      await t.tap(find.byKey(const Key('admin_ajuda_estafeta_exportar')));
      await t.pumpAndSettle();
      expect(copiado, startsWith('quando_lisboa;entregador;pedido;pergunta;resposta;tema;origem;foi_para_pessoa;ajudou;custo_usd'));
      expect(copiado, contains('"Claude Haiku"'));
    });

    test('CSV escapa aspas e quebras', () {
      final csv = csvAjudaEstafeta([
        {'pergunta': 'diz "olá"\nlinha', 'motor': 'regras', 'passou_humano': false, 'util': false},
      ]);
      expect(csv, contains('"diz ""olá"" linha"'));
      expect(csv, contains('"regra escrita (sem Claude)"'));
      expect(csv, contains('"não"'));
    });

    test('o painel tem a entrada no menu (Robôs)', () {
      final itens = adminMenuSections().expand((s) => s.items).toList();
      final item = itens.where((i) => i.id == 'robos_ajuda_ia_entregador').toList();
      expect(item, hasLength(1));
      expect(item.single.title, 'Ajuda por IA (entregador)');
      expect(item.single.builder(), isA<AdminAjudaEstafetaScreen>());
    });
  });

  group('Servidor (ficheiros)', () {
    final sql = File(_proposta).readAsStringSync();
    final codigo = sql.split('\n').where((l) => !l.trim().startsWith('--')).join('\n').toLowerCase();

    test('PROPOSTA sem DROP, REVOKE nem ALTER FUNCTION', () {
      for (final l in codigo.split('\n')) {
        final s = l.trim();
        expect(s.startsWith('drop') || s.contains('drop constraint') || s.startsWith('revoke') || s.startsWith('alter function'),
            isFalse, reason: s);
      }
    });

    test('interruptor nasce false e só se insere se não existir', () {
      expect(sql, contains("('feature_ajuda_ia_estafeta', 'false'::jsonb"));
      expect(sql, contains('ON CONFLICT (key) DO NOTHING'));
      expect(sql, contains("NOT (value ? 'edge-ajuda-estafeta')"));
      expect(sql, contains("'modelo', 'claude-haiku-5-5'"));
    });

    test('contexto do pedido sem nome, telefone nem morada do cliente', () {
      final ini = sql.indexOf('CREATE OR REPLACE FUNCTION public.ajuda_estafeta_contexto');
      final fim = sql.indexOf('GRANT EXECUTE ON FUNCTION public.ajuda_estafeta_contexto');
      final corpo = sql.substring(ini, fim);
      for (final campo in ['client_phone', 'customer_name', 'dropoff_address', 'dropoff_street']) {
        expect(corpo.contains('v_o.$campo'), isFalse, reason: campo);
      }
    });

    test('notas do cliente e favor (texto livre) passam por limparDadosPessoais antes do Claude', () {
      final logica = File(_logica).readAsStringSync();
      expect(logica, contains("const CAMPOS_TEXTO_LIVRE = new Set(['notas_do_cliente', 'favor'])"));
      expect(logica, contains('CAMPOS_TEXTO_LIVRE.has(chave) ? limparDadosPessoais(bruto) : bruto'));
      expect(logica, contains("'[telefone]'"));
      expect(logica, contains("'[email]'"));
      expect(logica, contains("'[morada]'"));
    });

    test('Edge Function: só Claude Haiku pelo porteiro, sem motores grátis', () {
      final ts = File(_edge).readAsStringSync();
      final logica = File(_logica).readAsStringSync();
      expect(ts, contains("const ROBO = 'edge-ajuda-estafeta'"));
      expect(ts, contains("const MODELO = 'claude-haiku-5-5'"));
      expect(ts, contains('claudePrimeiro('));
      expect(ts, contains('feature_ajuda_ia_estafeta'));
      for (final gratis in ['gemini', 'groq', 'openrouter', 'deepseek', 'ia_visao']) {
        expect('$ts$logica'.toLowerCase().contains(gratis), isFalse, reason: gratis);
      }
      expect(File('supabase/functions/ajuda-estafeta/config.toml').readAsStringSync(), contains('verify_jwt = true'));
    });

    test('as perguntas reais caíram todas na regra certa (prova em Postgres)', () {
      final saida = File(_saida).readAsStringSync();
      expect(saida, contains('T2 ok: 14 de 14 perguntas reais na regra certa'));
      expect(saida, contains('"onde deixo o saco?" -> entregar_saco'));
      expect(saida, contains('"o cliente não atende" -> cliente_nao_atende'));
      expect(saida, contains('"não consigo contato com o estabelecimento" -> loja_fechada'));
      expect(saida, contains('"quanto ganhei hoje?" -> ganhos'));
      expect(saida, contains('conversas=0 reclamacoes=0 interruptor=false regras=14'));
      // A impressão digital da prova é a do ficheiro que está no repo.
      expect(saida, contains(RegExp(r'[0-9a-f]{64}  supabase/migrations/PROPOSTA_20261206_nota90_b28_ajuda_ia_estafeta\.sql')));
      // E é a mesma que o RESUMO e o COMO-APLICAR mandam conferir antes de aplicar.
      final sha = RegExp(r'([0-9a-f]{64})  supabase/migrations/PROPOSTA_20261206_nota90_b28')
          .firstMatch(saida)!
          .group(1)!;
      final md5 = RegExp(r'\n([0-9a-f]{32})  supabase/migrations/PROPOSTA_20261206_nota90_b28')
          .firstMatch(saida)!
          .group(1)!;
      for (final doc in [
        'docs/propostas/nota-90-2026-12-05/b28/RESUMO.md',
        'docs/propostas/nota-90-2026-12-05/b28/COMO-APLICAR.md',
      ]) {
        final t = File(doc).readAsStringSync();
        expect(t, contains(sha), reason: doc);
        expect(t, contains(md5), reason: doc);
      }
    });
  });
}
