// nota-90-2026-12-05 · B12 — Notificações à escolha.
//
// O que estes testes guardam:
//   - pedidos estão SEMPRE ligados (modelo, estado e ecrã não os deixam desligar);
//   - cada mudança grava na hora; se o servidor falhar, o interruptor volta atrás
//     e o aviso aparece dentro do próprio ecrã;
//   - uma categoria que o servidor não confirme conta como desligada;
//   - o painel admin mostra os números por categoria e a escolha de um cliente;
//   - as categorias são as mesmas na app, no SQL proposto e na Edge;
//   - a proposta SQL cumpre as regras da casa (RLS, fechada a anónimos, sem
//     current_user) e muda só a linha combinada de cada robô.
import 'dart:async';
import 'dart:io';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/preferencias_notificacoes.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/admin/admin_notificacoes_preferencias_screen.dart';
import 'package:bora_app/screens/client/notificacoes_preferencias_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/preferencias_notificacoes_service.dart';
import 'package:bora_app/stores/preferencias_notificacoes_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _proposta =
    'supabase/migrations/PROPOSTA_20261205_nota90_b12_notificacoes_preferencias.sql';

PreferenciasNotificacoes _prefs({
  bool promocoes = true,
  bool lojasFavoritas = true,
  bool checkin = true,
  bool restauranteDoDia = true,
}) =>
    PreferenciasNotificacoes.doServidor({
      'ok': true,
      'pedidos': true,
      'promocoes': promocoes,
      'lojas_favoritas': lojasFavoritas,
      'checkin': checkin,
      'restaurante_do_dia': restauranteDoDia,
    });

Switch _interruptor(WidgetTester t, String categoria) => t.widget<Switch>(
    find.descendant(
        of: find.byKey(Key('notif_pref_$categoria')),
        matching: find.byType(Switch)));

void main() {
  group('modelo', () {
    test('as cinco categorias do bloco, com a chave do servidor', () {
      expect(CategoriaNotificacao.values.map((c) => c.chave).toList(), [
        'pedidos',
        'promocoes',
        'lojas_favoritas',
        'checkin',
        'restaurante_do_dia',
      ]);
      expect(CategoriaNotificacao.daChave('checkin'), CategoriaNotificacao.checkin);
      expect(CategoriaNotificacao.daChave('xpto'), isNull);
      expect(CategoriaNotificacao.daChave(null), isNull);
    });

    test('só os pedidos são "sempre ligados"', () {
      expect(
          CategoriaNotificacao.values.where((c) => c.sempreLigada).toList(),
          [CategoriaNotificacao.pedidos]);
    });

    test('pedidos ficam ligados mesmo que o servidor diga o contrário', () {
      final p = PreferenciasNotificacoes.doServidor(
          {'ok': true, 'pedidos': false, 'promocoes': false});
      expect(p.ligada(CategoriaNotificacao.pedidos), isTrue);
      expect(p.com(CategoriaNotificacao.pedidos, false)
          .ligada(CategoriaNotificacao.pedidos), isTrue);
    });

    test('categoria que não venha na resposta conta como desligada', () {
      final p = PreferenciasNotificacoes.doServidor(
          {'ok': true, 'promocoes': true, 'checkin': 'true'});
      expect(p.ligada(CategoriaNotificacao.promocoes), isTrue);
      expect(p.ligada(CategoriaNotificacao.lojasFavoritas), isFalse);
      expect(p.ligada(CategoriaNotificacao.restauranteDoDia), isFalse);
      // só o booleano true liga: um texto "true" não é consentimento
      expect(p.ligada(CategoriaNotificacao.checkin), isFalse);
    });

    test('mudar uma categoria não mexe nas outras', () {
      final p = _prefs().com(CategoriaNotificacao.promocoes, false);
      expect(p.ligada(CategoriaNotificacao.promocoes), isFalse);
      expect(p.ligada(CategoriaNotificacao.restauranteDoDia), isTrue);
      expect(p.ligada(CategoriaNotificacao.checkin), isTrue);
    });
  });

  group('resposta do servidor', () {
    test('ok=true lê as preferências', () {
      final p = PreferenciasNotificacoesService.interpretar(
          {'ok': true, 'promocoes': false, 'restaurante_do_dia': true});
      expect(p.ligada(CategoriaNotificacao.promocoes), isFalse);
      expect(p.ligada(CategoriaNotificacao.restauranteDoDia), isTrue);
    });

    test('ok=false, sem sessão, função desligada ou lixo: é falha, com o motivo', () {
      for (final (resposta, motivo) in <(Object?, String)>[
        ({'ok': false, 'reason': 'sem_sessao'}, 'sem_sessao'),
        ({'ok': false, 'reason': 'desligado'}, 'desligado'),
        ({'ok': false, 'reason': 'sempre_ligado'}, 'sempre_ligado'),
        ({'promocoes': true}, 'resposta_inesperada'),
        (null, 'resposta_inesperada'),
        ('ok', 'resposta_inesperada'),
      ]) {
        expect(
          () => PreferenciasNotificacoesService.interpretar(resposta),
          throwsA(isA<FalhaPreferenciasNotificacoes>()
              .having((f) => f.motivo, 'motivo', motivo)),
          reason: '$resposta',
        );
      }
    });
  });

  group('estado do ecrã (store)', () {
    test('carregar: pronto com o que o servidor disse', () async {
      final s = PreferenciasNotificacoesStore(
          ler: () async => _prefs(promocoes: false), definir: (_, __) async => _prefs());
      expect(s.estado, EstadoPreferenciasNotificacoes.aCarregar);
      await s.carregar();
      expect(s.estado, EstadoPreferenciasNotificacoes.pronto);
      expect(s.ligada(CategoriaNotificacao.promocoes), isFalse);
      expect(s.ligada(CategoriaNotificacao.pedidos), isTrue);
    });

    test('carregar falha: estado de erro, e volta a tentar', () async {
      var tentativas = 0;
      final s = PreferenciasNotificacoesStore(
        ler: () async {
          tentativas++;
          if (tentativas == 1) throw const FalhaPreferenciasNotificacoes('tempo_esgotado');
          return _prefs();
        },
        definir: (_, __) async => _prefs(),
      );
      await s.carregar();
      expect(s.estado, EstadoPreferenciasNotificacoes.erro);
      await s.carregar();
      expect(s.estado, EstadoPreferenciasNotificacoes.pronto);
    });

    test('mudar grava na hora e fica com o que o servidor devolveu', () async {
      final pedidos = <(CategoriaNotificacao, bool)>[];
      final s = PreferenciasNotificacoesStore(
        ler: () async => _prefs(),
        definir: (c, v) async {
          pedidos.add((c, v));
          return _prefs(promocoes: false);
        },
      );
      await s.carregar();
      final aCaminho = s.mudar(CategoriaNotificacao.promocoes, false);
      // otimista: o interruptor muda logo, antes de o servidor responder
      expect(s.ligada(CategoriaNotificacao.promocoes), isFalse);
      expect(s.aGravar, isTrue);
      await aCaminho;
      expect(pedidos, [(CategoriaNotificacao.promocoes, false)]);
      expect(s.aGravar, isFalse);
      expect(s.aviso, AvisoPreferenciasNotificacoes.nenhum);
      expect(s.ligada(CategoriaNotificacao.promocoes), isFalse);
    });

    test('servidor falha: volta ao que estava e fica o aviso', () async {
      final s = PreferenciasNotificacoesStore(
        ler: () async => _prefs(),
        definir: (_, __) async => throw const FalhaPreferenciasNotificacoes('tempo_esgotado'),
      );
      await s.carregar();
      await s.mudar(CategoriaNotificacao.restauranteDoDia, false);
      expect(s.ligada(CategoriaNotificacao.restauranteDoDia), isTrue);
      expect(s.aviso, AvisoPreferenciasNotificacoes.naoGuardou);
      expect(s.aGravar, isFalse);
    });

    test('pedidos nunca chegam ao servidor', () async {
      var chamadas = 0;
      final s = PreferenciasNotificacoesStore(
        ler: () async => _prefs(),
        definir: (_, __) async {
          chamadas++;
          return _prefs();
        },
      );
      await s.carregar();
      await s.mudar(CategoriaNotificacao.pedidos, false);
      expect(chamadas, 0);
      expect(s.ligada(CategoriaNotificacao.pedidos), isTrue);
    });

    test('ligou mas o servidor manteve desligado: avisa que depende das Promoções', () async {
      final s = PreferenciasNotificacoesStore(
        ler: () async => _prefs(promocoes: false, checkin: false),
        definir: (_, __) async => _prefs(promocoes: false, checkin: false),
      );
      await s.carregar();
      await s.mudar(CategoriaNotificacao.checkin, true);
      expect(s.ligada(CategoriaNotificacao.checkin), isFalse);
      expect(s.aviso, AvisoPreferenciasNotificacoes.precisaDePromocoes);
    });

    test('enquanto uma gravação está a caminho, a seguinte espera (não se atropelam)', () async {
      final resposta = Completer<PreferenciasNotificacoes>();
      var chamadas = 0;
      final s = PreferenciasNotificacoesStore(
        ler: () async => _prefs(),
        definir: (_, __) {
          chamadas++;
          return resposta.future;
        },
      );
      await s.carregar();
      final primeira = s.mudar(CategoriaNotificacao.promocoes, false);
      await s.mudar(CategoriaNotificacao.checkin, false);
      expect(chamadas, 1);
      expect(s.ligada(CategoriaNotificacao.checkin), isTrue);
      resposta.complete(_prefs(promocoes: false));
      await primeira;
      expect(s.aGravar, isFalse);
    });

    test('escolher o que já está escolhido não chama o servidor', () async {
      var chamadas = 0;
      final s = PreferenciasNotificacoesStore(
        ler: () async => _prefs(),
        definir: (_, __) async {
          chamadas++;
          return _prefs();
        },
      );
      await s.carregar();
      await s.mudar(CategoriaNotificacao.promocoes, true);
      expect(chamadas, 0);
    });
  });

  group('ecrã do cliente', () {
    tearDown(() => BoraLang.notifier.value = AppLang.pt);

    Future<void> abrir(WidgetTester t, PreferenciasNotificacoesStore store) async {
      await t.pumpWidget(
          MaterialApp(home: NotificacoesPreferenciasScreen(store: store)));
      await t.pumpAndSettle();
    }

    testWidgets('mostra as cinco escolhas; pedidos ligado e sem poder desligar', (t) async {
      await abrir(
          t,
          PreferenciasNotificacoesStore(
              ler: () async => _prefs(restauranteDoDia: false),
              definir: (_, __) async => _prefs()));
      for (final titulo in [
        'Pedidos',
        'Promoções',
        'Novidades das lojas favoritas',
        'Lembretes do check-in',
        'Restaurante do dia',
      ]) {
        expect(find.text(titulo), findsOneWidget, reason: titulo);
      }
      expect(_interruptor(t, 'pedidos').value, isTrue);
      expect(_interruptor(t, 'pedidos').onChanged, isNull,
          reason: 'os avisos dos pedidos não se desligam');
      expect(find.textContaining('Ficam sempre ligados'), findsOneWidget);
      expect(_interruptor(t, 'promocoes').onChanged, isNotNull);
      expect(_interruptor(t, 'restaurante_do_dia').value, isFalse);
      expect(find.byKey(const Key('notif_prefs_aviso')), findsNothing);
    });

    testWidgets('desligar as promoções grava na hora', (t) async {
      final pedidos = <(String, bool)>[];
      await abrir(
          t,
          PreferenciasNotificacoesStore(
            ler: () async => _prefs(),
            definir: (c, v) async {
              pedidos.add((c.chave, v));
              return _prefs(promocoes: false);
            },
          ));
      await t.tap(find.byKey(const Key('notif_pref_promocoes')));
      await t.pumpAndSettle();
      expect(pedidos, [('promocoes', false)]);
      expect(_interruptor(t, 'promocoes').value, isFalse);
      expect(find.byKey(const Key('notif_prefs_aviso')), findsNothing);
    });

    testWidgets('servidor falha ao gravar: o erro vê-se no ecrã e o interruptor volta atrás', (t) async {
      await abrir(
          t,
          PreferenciasNotificacoesStore(
            ler: () async => _prefs(),
            definir: (_, __) async =>
                throw const FalhaPreferenciasNotificacoes('tempo_esgotado'),
          ));
      await t.tap(find.byKey(const Key('notif_pref_checkin')));
      await t.pumpAndSettle();
      expect(_interruptor(t, 'checkin').value, isTrue);
      expect(find.byKey(const Key('notif_prefs_aviso')), findsOneWidget);
      expect(
          find.text(
              'Não foi possível guardar. A tua escolha ficou como estava. Tenta outra vez.'),
          findsOneWidget);
      expect(find.byType(SnackBar), findsNothing,
          reason: 'o erro fica dentro do ecrã, não numa barra que desaparece');
    });

    testWidgets('não carrega: diz porquê e "Tentar outra vez" volta a pedir', (t) async {
      var tentativas = 0;
      await abrir(
          t,
          PreferenciasNotificacoesStore(
            ler: () async {
              tentativas++;
              if (tentativas == 1) throw const FalhaPreferenciasNotificacoes('sem_rede');
              return _prefs();
            },
            definir: (_, __) async => _prefs(),
          ));
      expect(
          find.text(
              'Não foi possível carregar as tuas notificações. Verifica a ligação e tenta outra vez.'),
          findsOneWidget);
      expect(find.byType(Switch), findsNothing);
      await t.tap(find.text('Tentar outra vez'));
      await t.pumpAndSettle();
      expect(tentativas, 2);
      expect(find.byType(Switch), findsNWidgets(5));
    });

    testWidgets('em inglês aparece em inglês', (t) async {
      BoraLang.notifier.value = AppLang.en;
      await abrir(
          t,
          PreferenciasNotificacoesStore(
              ler: () async => _prefs(), definir: (_, __) async => _prefs()));
      expect(find.text('Promotions'), findsOneWidget);
      expect(find.text('Restaurant of the day'), findsOneWidget);
      expect(find.text('Check-in reminders'), findsOneWidget);
      expect(find.text('Promoções'), findsNothing);
    });
  });

  group('interruptor', () {
    tearDown(InterruptoresApp.instance.esquecer);

    test('chave do painel e valor de recurso desligado', () async {
      expect(InterruptoresApp.preferenciasNotificacoes,
          'feature_preferencias_notificacoes');
      // sem servidor (nos testes não há): vale o recurso, que é desligado
      InterruptoresApp.instance.esquecer();
      expect(
          await InterruptoresApp.instance
              .ligado(InterruptoresApp.preferenciasNotificacoes),
          isFalse);
      InterruptoresApp.instance.definirParaTeste(
          {InterruptoresApp.preferenciasNotificacoes: true});
      expect(
          await InterruptoresApp.instance
              .ligado(InterruptoresApp.preferenciasNotificacoes),
          isTrue);
    });

    test('Perfil: com o interruptor ligado entra "Notificações"; desligado fica o botão de sempre', () {
      final perfil = File('lib/screens/profile_screen.dart').readAsStringSync();
      expect(perfil, contains('InterruptoresApp.preferenciasNotificacoes'));
      final entrada = perfil.indexOf("key: const Key('perfil_notificacoes')");
      final botaoAntigo = perfil.indexOf("title: const Text('Novidades e promoções')");
      final condicao = perfil.indexOf('if (_notificacoesAEscolha)');
      expect(condicao, greaterThan(0));
      expect(entrada, greaterThan(condicao));
      expect(botaoAntigo, greaterThan(entrada),
          reason: 'o botão único continua lá, no ramo "else"');
      expect(perfil, contains('const NotificacoesPreferenciasScreen()'));
    });
  });

  group('painel admin (PT-BR)', () {
    Map<String, dynamic> resumo({bool ligado = true}) => {
          'ligado': ligado,
          'clientes': 296,
          'com_aparelho': 210,
          'categorias': [
            {'categoria': 'promocoes', 'desligadas': 227, 'por_escolha': 78},
            {'categoria': 'lojas_favoritas', 'desligadas': 229, 'por_escolha': 2},
            {'categoria': 'checkin', 'desligadas': 4, 'por_escolha': 4},
            {'categoria': 'restaurante_do_dia', 'desligadas': 231, 'por_escolha': 5},
          ],
        };

    Future<void> abrir(
      WidgetTester t, {
      Future<Map<String, dynamic>> Function(bool)? configurar,
      Future<List<Map<String, dynamic>>> Function(String)? procurar,
    }) async {
      t.view.physicalSize = const Size(1200, 2600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: AdminNotificacoesPreferenciasScreen(
          carregar: () async => resumo(),
          configurar: configurar ?? (v) async => resumo(ligado: v),
          procurar: procurar ?? (_) async => const [],
        ),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('quantos clientes têm cada categoria desligada', (t) async {
      await abrir(t);
      expect(find.text('296'), findsOneWidget);
      expect(find.text('210'), findsOneWidget);
      expect(find.text('Promoções'), findsOneWidget);
      expect(find.text('227'), findsOneWidget);
      expect(
          find.text('78 por escolha do próprio cliente · 149 nunca responderam se querem promoções'),
          findsOneWidget);
      expect(find.text('Lembretes do check-in (presença diária)'), findsOneWidget);
      expect(find.text('4 por escolha do próprio cliente'), findsOneWidget);
      expect(find.text('Restaurante do dia'), findsOneWidget);
      expect(
          find.text('5 por escolha do próprio cliente · 226 porque não aceitaram promoções'),
          findsOneWidget);
      expect(find.text('Sempre ligado: o cliente não consegue desligar.'), findsOneWidget);
    });

    testWidgets('liga e desliga a função; se falhar, o erro fica visível', (t) async {
      final pedidos = <bool>[];
      var falhar = false;
      await abrir(t, configurar: (v) async {
        pedidos.add(v);
        if (falhar) throw Exception('sem permissão');
        return resumo(ligado: v);
      });
      Switch botao() => t.widget<Switch>(find.descendant(
          of: find.byKey(const Key('notif_prefs_interruptor')),
          matching: find.byType(Switch)));
      expect(botao().value, isTrue);
      await t.tap(find.byKey(const Key('notif_prefs_interruptor')));
      await t.pumpAndSettle();
      expect(pedidos, [false]);
      expect(botao().value, isFalse);

      falhar = true;
      await t.tap(find.byKey(const Key('notif_prefs_interruptor')));
      await t.pumpAndSettle();
      expect(botao().value, isFalse);
      expect(find.byKey(const Key('notif_prefs_erro_interruptor')), findsOneWidget);
      expect(find.textContaining('Não deu para ligar'), findsOneWidget);
    });

    testWidgets('ficha de um cliente: mostra a escolha de cada categoria', (t) async {
      final buscas = <String>[];
      await abrir(t, procurar: (q) async {
        buscas.add(q);
        return [
          {
            'user_id': 'u-1',
            'nome': 'Carla Teste',
            'email': 'carla@exemplo.pt',
            'telefone': '910000003',
            'tem_aparelho': true,
            'pedidos': true,
            'promocoes': true,
            'lojas_favoritas': true,
            'checkin': true,
            'restaurante_do_dia': false,
            'promocoes_respondeu_em': '2026-11-03T12:00:00Z',
            'escolheu_em': '2026-12-05T12:00:00Z',
          },
        ];
      });
      // menos de 2 letras: não vai ao servidor
      await t.enterText(find.byKey(const Key('notif_prefs_busca')), 'c');
      await t.tap(find.byKey(const Key('notif_prefs_buscar')));
      await t.pumpAndSettle();
      expect(buscas, isEmpty);
      expect(find.text('Escreva pelo menos 2 letras ou números.'), findsOneWidget);

      await t.enterText(find.byKey(const Key('notif_prefs_busca')), ' carla ');
      await t.tap(find.byKey(const Key('notif_prefs_buscar')));
      await t.pumpAndSettle();
      expect(buscas, ['carla']);
      final ficha = find.byKey(const Key('notif_prefs_ficha_u-1'));
      expect(ficha, findsOneWidget);
      expect(find.descendant(of: ficha, matching: find.text('Carla Teste')), findsOneWidget);
      expect(find.descendant(of: ficha, matching: find.text('carla@exemplo.pt · 910000003')), findsOneWidget);
      expect(find.descendant(of: ficha, matching: find.text('Sempre ligado')), findsOneWidget);
      expect(find.descendant(of: ficha, matching: find.text('Ligado')), findsNWidgets(3));
      expect(find.descendant(of: ficha, matching: find.text('Desligado')), findsOneWidget);
      expect(find.descendant(of: ficha, matching: find.textContaining('Tem celular registrado')), findsOneWidget);
    });

    testWidgets('busca falha: o erro fica na tela', (t) async {
      await abrir(t, procurar: (_) async => throw TimeoutException('lento'));
      await t.enterText(find.byKey(const Key('notif_prefs_busca')), 'ana');
      await t.tap(find.byKey(const Key('notif_prefs_buscar')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('notif_prefs_erro_busca')), findsOneWidget);
      expect(find.textContaining('o servidor demorou demais'), findsOneWidget);
    });

    test('está no menu do painel, na secção Clientes', () {
      final clientes = adminMenuSections().firstWhere((s) => s.id == 'clientes');
      final item = clientes.items
          .firstWhere((i) => i.id == 'clientes_notificacoes_preferencias');
      expect(item.title, 'Preferências de notificações');
      expect(item.builder(), isA<AdminNotificacoesPreferenciasScreen>());
      expect(item.matches('notificacoes'), isTrue);
      expect(item.matches('push'), isTrue);
    });
  });

  group('uma só lista de categorias na app, no SQL e na Edge', () {
    final marketing = CategoriaNotificacao.values
        .where((c) => !c.sempreLigada)
        .map((c) => c.chave)
        .toSet();

    test('SQL: pode_receber_push conhece exatamente as categorias de marketing da app', () {
      final sql = File(_proposta).readAsStringSync();
      final m = RegExp(r"if v_cat not in \(([^)]*)\) then\s+return true;").firstMatch(sql);
      expect(m, isNotNull, reason: 'a guarda "o que não é marketing passa sempre" tem de existir');
      final noSql = RegExp(r"'([a-z_]+)'").allMatches(m!.group(1)!).map((x) => x.group(1)!).toSet();
      expect(noSql, marketing);
      expect(noSql.contains('pedidos'), isFalse,
          reason: 'pedidos nunca entram na lista do que se filtra');
    });

    test('Edge: as mesmas categorias, e a decisão passa pela função da base', () {
      final ts = File('supabase/functions/push-clientes-alvo/categoria.ts').readAsStringSync();
      final m = RegExp(r'CATEGORIAS_MARKETING[^=]*=\s*\[([^\]]*)\]').firstMatch(ts);
      expect(m, isNotNull);
      final naEdge = RegExp(r"'([a-z_]+)'").allMatches(m!.group(1)!).map((x) => x.group(1)!).toSet();
      expect(naEdge, marketing);

      final index = File('supabase/functions/push-clientes-alvo/index.ts').readAsStringSync();
      expect(index, contains("sb.rpc('filtrar_quem_pode_receber_push'"));
      expect(index, contains('decidirEnvio('));
      // os aparelhos só se leem DEPOIS de filtrar
      expect(index.indexOf('decidirEnvio('),
          lessThan(index.indexOf("sb.from('client_push_tokens')")));
    });
  });

  group('proposta SQL cumpre as regras da casa', () {
    late String sql;
    late String codigo; // sem as linhas de comentário
    setUpAll(() {
      sql = File(_proposta).readAsStringSync();
      codigo = sql.split('\n').where((l) => !l.trimLeft().startsWith('--')).join('\n');
    });

    test('tabela nova nasce com RLS e políticas: cada um as suas, admin lê todas', () {
      expect(codigo, contains('alter table public.notificacoes_preferencias enable row level security;'));
      expect(codigo, contains('revoke all on table public.notificacoes_preferencias from public, anon;'));
      expect(codigo, contains('using (user_id = (select auth.uid()) or (select public.is_admin()))'));
      for (final acao in ['for insert', 'for update', 'for delete']) {
        expect(codigo, contains(acao), reason: acao);
      }
      expect(RegExp(r'create policy').allMatches(codigo).length, 4);
    });

    test('todas as funções novas nascem fechadas a anónimos e com search_path fixo', () {
      final funcoes = RegExp(r'create or replace function (public\.[a-z_]+)\(')
          .allMatches(codigo)
          .map((m) => m.group(1)!)
          .toList();
      expect(funcoes, hasLength(7));
      for (final f in funcoes) {
        expect(RegExp('revoke all on function ${RegExp.escape(f)}\\([^;]*\\) from public, anon')
            .hasMatch(codigo), isTrue, reason: '$f sem revoke');
        expect(RegExp('grant execute on function ${RegExp.escape(f)}\\(').hasMatch(codigo), isTrue,
            reason: '$f sem grant explícito');
      }
      expect(RegExp(r"set search_path to 'public'").allMatches(codigo).length, 7);
      expect(RegExp(r'to anon').hasMatch(codigo), isFalse);
    });

    test('a resposta sobre OUTRA pessoa só o servidor a pode pedir', () {
      expect(codigo, contains(
          'revoke all on function public.pode_receber_push(uuid, text) from public, anon, authenticated;'));
      expect(codigo, contains(
          'grant execute on function public.pode_receber_push(uuid, text) to service_role;'));
      expect(codigo, contains(
          'revoke all on function public.filtrar_quem_pode_receber_push(uuid[], text) from public, anon, authenticated;'));
    });

    test('guardas com auth.uid() / is_admin(), nunca current_user; erros nunca engolidos', () {
      expect(codigo.toLowerCase().contains('current_user'), isFalse);
      expect(RegExp(r'when others then\s+null', caseSensitive: false).hasMatch(codigo), isFalse);
      expect(RegExp(r'if not public\.is_admin\(\) then').allMatches(codigo).length, 2);
      expect(codigo, contains('public._admin_op_guard()'));
      expect(RegExp(r'v_uid uuid := auth\.uid\(\);').allMatches(codigo).length, 2);
    });

    test('não toca em dinheiro nem escreve direto em pedidos, estafetas ou carteiras', () {
      final escritas = RegExp(r'\b(?:update|insert into|delete from)\s+(public\.[a-z_]+)',
              caseSensitive: false)
          .allMatches(codigo)
          .map((m) => m.group(1)!)
          .toSet();
      expect(escritas, {
        'public.platform_settings',
        'public.notificacoes_preferencias',
        'public.admin_audit_log',
      });
    });

    test('interruptor em platform_settings, sem pisar um valor que já exista', () {
      expect(codigo, contains("values ('feature_preferencias_notificacoes', 'true'::jsonb,"));
      expect(codigo, contains('on conflict (key) do nothing;'));
      expect(codigo, contains("'cliente')"));
    });

    test('promoções e check-in continuam com uma só casa (a que já existia)', () {
      expect(codigo, contains('perform public.set_marketing_opt_in(p_ligado);'));
      expect(codigo, contains('perform public.client_checkin_lembrete_definir(p_ligado);'));
      expect(codigo, contains("check (categoria in ('lojas_favoritas', 'restaurante_do_dia'))"));
    });

    test('cada robô muda só a linha combinada, e pára se a função tiver mudado', () {
      for (final (funcao, depois, vezes) in [
        ('public.restaurante_do_dia_processar(boolean)', r"and public.pode_receber_push(u.id, 'restaurante_do_dia')", 1),
        ('public.loja_da_manha_processar(boolean)', r"and public.pode_receber_push(u.id, 'restaurante_do_dia')", 1),
        ('public.checkin_lembretes_processar()', r"AND public.pode_receber_push(u.id, 'checkin')", 2),
        ('public._reativacao_candidatos()', r"AND (NOT v_opt_in OR public.pode_receber_push(us.id, 'promocoes'))", 1),
        ('public._admin_broadcast_alvos(text,text)', r"WHERE public.pode_receber_push(x, 'promocoes');", 1),
      ]) {
        final bloco = RegExp(
                "\\('${RegExp.escape(funcao)}',\\s+\\\$a\\\$(.*?)\\\$a\\\$,\\s+\\\$b\\\$(.*?)\\\$b\\\$, (\\d)\\)",
                dotAll: true)
            .firstMatch(codigo);
        expect(bloco, isNotNull, reason: funcao);
        expect(bloco!.group(2), depois, reason: funcao);
        expect(int.parse(bloco.group(3)!), vezes, reason: funcao);
        expect(bloco.group(1), contains('marketing_opt_in'), reason: 'a linha antiga de $funcao');
      }
      expect(codigo, contains('Nada foi alterado: rever a proposta.'));
      expect(codigo, contains('já usa pode_receber_push, nada a fazer'));
      // funções de pedidos e avisos operacionais não entram na lista
      for (final fora in ['notify', 'fn_push_cliente_fase_pedido', '_pedido_avisar_cliente', 'carrinhos_abandonados']) {
        expect(codigo.contains(fora), isFalse, reason: fora);
      }
    });

    test('o cabeçalho diz o que faz, o antes/depois, como se reverte e traz a prova em rollback', () {
      for (final parte in [
        'O QUE FAZ',
        'PORQUÊ',
        'ANTES / DEPOIS',
        'COMO SE REVERTE',
        'PROVA A CORRER DEPOIS DE APLICAR',
        r'do $prova$',
        "raise exception 'RESULT %'",
        r'end $prova$;',
      ]) {
        expect(sql, contains(parte), reason: parte);
      }
    });
  });
}
