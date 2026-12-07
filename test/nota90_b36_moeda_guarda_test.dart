// nota-90 · B36 · Moeda da Guarda (06/12/2026). DINHEIRO.
//
// Guarda:
//  (A) as 2 PROPOSTA não têm a palavra "drop" (nem em comentários: o Supabase pede confirmação
//      humana) e cada REVOKE é de um objeto *moeda* criado nelas; o interruptor nasce false;
//  (B) tokens só pelas funções oficiais (add_tokens, consume_tokens, admin_revoke_token_grant):
//      nenhum UPDATE/INSERT/DELETE em bora_tokens, orders, ledger, carteiras; zonas protegidas
//      de fora (despacho, preços, finalizePurchase, Stripe);
//  (C) a parte 2 tem a GUARDA do corpo de produção (md5 de 06/12) e o PARTES.md as impressões
//      digitais certas;
//  (D) a app: interruptor desligado por defeito, contas puras do serviço, o ecrã do cliente,
//      o balcão da loja e o painel admin (PT-BR) com o servidor a fingir.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:bora_app/screens/admin/admin_moeda_guarda_screen.dart';
import 'package:bora_app/screens/client/moeda_guarda_screen.dart';
import 'package:bora_app/screens/partner/moeda_guarda_balcao_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/moeda_guarda_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _p1 = 'supabase/migrations/PROPOSTA_20261206_nota90_b36_parte1_moeda_guarda.sql';
const _p2 = 'supabase/migrations/PROPOSTA_20261206_nota90_b36_parte2_acerto.sql';
const _pasta = 'docs/propostas/nota-90-2026-12-05/b36';

String _ler(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

/// O que a base executa (sem comentários de linha).
String _codigo(String sql) => sql
    .split('\n')
    .map((l) {
      final i = l.indexOf('--');
      return i < 0 ? l : l.substring(0, i);
    })
    .join('\n')
    .toLowerCase();

// Cópia do test/nota90_b14_b15_sem_drop_test.dart (sem pacotes de fora).
// ── MD5 (RFC 1321), para conferir as impressões digitais sem pacotes de fora ──
String _md5(List<int> dados) {
  const s = <int>[
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, //
    5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
    4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
    6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
  ];
  final k = List<int>.generate(
      64, (i) => (math.sin(i + 1).abs() * 4294967296).floor() & 0xFFFFFFFF);
  final msg = <int>[...dados, 0x80];
  while (msg.length % 64 != 56) {
    msg.add(0);
  }
  final bits = dados.length * 8;
  for (var i = 0; i < 8; i++) {
    msg.add((bits >> (8 * i)) & 0xFF);
  }
  var a0 = 0x67452301, b0 = 0xefcdab89, c0 = 0x98badcfe, d0 = 0x10325476;
  int rot(int x, int c) => ((x << c) | (x >> (32 - c))) & 0xFFFFFFFF;
  for (var bloco = 0; bloco < msg.length; bloco += 64) {
    final m = List<int>.generate(
        16,
        (i) =>
            msg[bloco + 4 * i] |
            (msg[bloco + 4 * i + 1] << 8) |
            (msg[bloco + 4 * i + 2] << 16) |
            (msg[bloco + 4 * i + 3] << 24));
    var a = a0, b = b0, c = c0, d = d0;
    for (var i = 0; i < 64; i++) {
      int f, g;
      if (i < 16) {
        f = (b & c) | ((~b) & d);
        g = i;
      } else if (i < 32) {
        f = (d & b) | ((~d) & c);
        g = (5 * i + 1) % 16;
      } else if (i < 48) {
        f = b ^ c ^ d;
        g = (3 * i + 5) % 16;
      } else {
        f = c ^ (b | (~d & 0xFFFFFFFF));
        g = (7 * i) % 16;
      }
      f = (f + a + k[i] + m[g]) & 0xFFFFFFFF;
      a = d;
      d = c;
      c = b;
      b = (b + rot(f, s[i])) & 0xFFFFFFFF;
    }
    a0 = (a0 + a) & 0xFFFFFFFF;
    b0 = (b0 + b) & 0xFFFFFFFF;
    c0 = (c0 + c) & 0xFFFFFFFF;
    d0 = (d0 + d) & 0xFFFFFFFF;
  }
  final sb = StringBuffer();
  for (final v in <int>[a0, b0, c0, d0]) {
    for (var i = 0; i < 4; i++) {
      sb.write(((v >> (8 * i)) & 0xFF).toRadixString(16).padLeft(2, '0'));
    }
  }
  return sb.toString();
}

typedef _Chamada = ({String funcao, Map<String, dynamic> params});

void main() {
  group('(A) PROPOSTA sem apagar nada', () {
    for (final p in [_p1, _p2]) {
      test('$p: 0 vezes "drop", nem em comentários', () {
        expect(_ler(p).toLowerCase().contains('drop'), isFalse);
      });
      test('$p: cada REVOKE é de um objeto *moeda* novo', () {
        final revokes = _codigo(_ler(p))
            .split(';')
            .map((s) => s.trim())
            .where((s) => s.startsWith('revoke'))
            .toList();
        for (final r in revokes) {
          expect(r.contains('moeda'), isTrue, reason: r);
        }
      });
      test('$p: sem DELETE nem TRUNCATE', () {
        final c = _codigo(_ler(p));
        expect(RegExp(r'\bdelete\s+from\b').hasMatch(c), isFalse);
        expect(c.contains('truncate'), isFalse);
      });
    }

    test('o interruptor nasce false e as tabelas novas com RLS', () {
      final c = _codigo(_ler(_p1));
      expect(c, contains("('feature_moeda_guarda', 'false'::jsonb"));
      expect(c, contains('on conflict (key) do nothing'));
      for (final t in ['moeda_lojas', 'moeda_codigos', 'moeda_movimentos', 'moeda_eventos']) {
        expect(c, contains('create table if not exists public.$t'));
        expect(c, contains('alter table public.$t'));
      }
      expect(RegExp(r'enable row level security').allMatches(c).length, 4);
    });
  });

  group('(B) tokens e zonas protegidas', () {
    final tudo = _codigo(_ler(_p1)) + _codigo(_ler(_p2));
    test('nunca escreve direto em tabelas de dinheiro', () {
      for (final t in ['bora_tokens', 'orders', 'ledger_entries', 'wallets', 'client_wallets',
          'driver_balances', 'payouts', 'wallet_transactions']) {
        expect(RegExp('(update|insert\\s+into|delete\\s+from)\\s+public\\.$t\\b').hasMatch(tudo), isFalse,
            reason: t);
      }
    });
    test('usa só as funções oficiais dos tokens', () {
      expect(tudo, contains('public.add_tokens('));
      expect(tudo, contains('public.consume_tokens('));
      expect(tudo, contains('public.admin_revoke_token_grant('));
      expect(tudo, contains("set_config('bora.internal_token_consume', 'on', true)"));
      expect(tudo, contains("set_config('bora.internal_token_consume', '', true)"));
    });
    test('não toca despacho, preços, finalizePurchase nem Stripe', () {
      for (final z in ['dispatch', 'pricing', 'finalize_purchase', 'finalizepurchase', 'stripe',
          'quote_order_pricing', '_create_order_core']) {
        expect(tudo.contains(z), isFalse, reason: z);
      }
    });
    test('o parceiro não regista na própria conta e nunca vê o saldo do cliente', () {
      final c = _codigo(_ler(_p1));
      expect(c, contains("'conta_da_propria_loja'"));
      expect(c, contains('public._moeda_e_da_loja(p_restaurant_id, v_c.user_id)'));
      final estado = c.substring(c.indexOf('function public.moeda_parceiro_estado'));
      expect(estado.substring(0, estado.indexOf(r'end $$')).contains('get_user_tokens'), isFalse);
    });
  });

  group('(B2) correções do revisor (07/12)', () {
    final c = _codigo(_ler(_p1));
    String corpo(String nome) {
      final i = c.indexOf('function public.$nome(');
      return c.substring(i, c.indexOf(r'end $$', i));
    }

    test('anular refaz na hora o acerto pendente já guardado', () {
      final anular = corpo('_moeda_anular');
      expect(anular, contains('if v_m.settlement_id is not null then'));
      expect(anular, contains('perform public.compute_partner_weekly_settlement('));
      // refaz DEPOIS de marcar a compra como anulada (senão a conta ainda a contava)
      expect(anular.indexOf("set estado = 'anulado'"),
          lessThan(anular.indexOf('compute_partner_weekly_settlement')));
    });
    test('o admin não liga uma loja que não aderiu', () {
      final loja = corpo('admin_moeda_loja');
      expect(loja, contains('termos_versao is not null'));
      expect(loja, contains("'loja_nao_aderiu'"));
      expect(loja.contains('aderiu_por'), isFalse);
    });
    test('o cliente não vê quem da loja registou ou anulou', () {
      expect(c.contains('grant select on table public.moeda_movimentos'), isFalse);
      final g = c.substring(c.indexOf('grant select ('), c.indexOf('on public.moeda_movimentos to authenticated'));
      expect(g.contains('registado_por'), isFalse);
      expect(g.contains('anulado_por'), isFalse);
      expect(g, contains('user_id'));
    });
  });

  group('(C) acerto: guarda e impressões digitais', () {
    test('a parte 2 só troca o acerto se o corpo for o de 06/12', () {
      final c = _ler(_p2);
      expect(c.indexOf(r'do $guarda$'), lessThan(c.indexOf('alter table')));
      expect(c, contains("'c75aae3e25447d8577574cc9a964745f'"));
      expect(c, contains("'b026ae6f65b24c2f6077df1032c97a58'"));
      expect(c, contains('CREATE OR REPLACE FUNCTION public.compute_partner_weekly_settlement(p_partner_id text, '
          'p_week_start timestamp with time zone DEFAULT NULL::timestamp with time zone, p_persist boolean DEFAULT false)'));
    });
    test('o corpo novo é o de produção com só os acrescentos B36', () {
      final orig = _ler('$_pasta/01_compute_producao.sql').split('\n');
      final novo = _ler(_p2);
      final corpo = novo.substring(novo.indexOf('CREATE OR REPLACE FUNCTION public.compute_partner_weekly_settlement'));
      final linhasNovas = corpo.split('\n');
      // Todas as linhas de produção continuam lá, pela mesma ordem. Só se aceita uma
      // vírgula a mais no fim (a lista de colunas e a de VALUES do insert continuam na linha
      // seguinte com as 2 colunas novas da Moeda da Guarda).
      var j = 0;
      for (final l in orig) {
        while (j < linhasNovas.length && linhasNovas[j] != l && linhasNovas[j] != '$l,') {
          j++;
        }
        expect(j < linhasNovas.length, isTrue, reason: 'faltou a linha de produção: $l');
        j++;
      }
      expect(RegExp('moeda').allMatches(corpo).length, greaterThanOrEqualTo(10));
    });
    test('o md5 daqui bate com valores conhecidos', () {
      expect(_md5(<int>[]), 'd41d8cd98f00b204e9800998ecf8427e');
      expect(_md5('abc'.codeUnits), '900150983cd24fb0d6963f7d28e17f72');
    });
    test('PARTES.md tem o md5 certo de cada ficheiro', () {
      final partes = _ler('$_pasta/PARTES.md');
      for (final f in [_p1, _p2, '$_pasta/REVERTER_b36.sql', '$_pasta/PROVA_EM_ROLLBACK_b36.sql']) {
        final md5Ficheiro = _md5(utf8.encode(_ler(f)));
        expect(partes, contains(md5Ficheiro), reason: f);
      }
    });
  });

  group('(D) app', () {
    test('o interruptor nasce desligado na app', () async {
      InterruptoresApp.instance.definirParaTeste({});
      expect(InterruptoresApp.moedaGuarda, 'feature_moeda_guarda');
      expect(await InterruptoresApp.instance.ligado(InterruptoresApp.moedaGuarda), isFalse);
      InterruptoresApp.instance.esquecer();
    });

    test('contas puras do serviço', () {
      expect(MoedaGuardaService.centsDoTexto('12,50'), 1250);
      expect(MoedaGuardaService.centsDoTexto('12.5'), 1250);
      expect(MoedaGuardaService.centsDoTexto(' 7,99 € '), 799);
      expect(MoedaGuardaService.centsDoTexto('0'), isNull);
      expect(MoedaGuardaService.centsDoTexto('abc'), isNull);
      expect(MoedaGuardaService.centsDoTexto('1,234'), isNull);
      expect(MoedaGuardaService.limparCodigo('abcd efgh'), 'ABCDEFGH');
      expect(MoedaGuardaService.codigoParaMostrar('ABCDEFGH'), 'ABCD EFGH');
      expect(MoedaGuardaService.mensagem('conta_da_propria_loja'),
          'Não dá para registar compras na conta de quem trabalha nesta loja.');
      expect(MoedaGuardaService.mensagem('qualquer'), 'Não foi possível. Tenta de novo.');
    });

    testWidgets('cliente: desligado mostra a frase e não pede código', (t) async {
      final chamadas = <_Chamada>[];
      final s = MoedaGuardaService(
          ligado: () async => false,
          rpc: (f, p) async {
            chamadas.add((funcao: f, params: p));
            return {};
          });
      await t.pumpWidget(MaterialApp(home: MoedaGuardaScreen(servico: s)));
      await t.pumpAndSettle();
      expect(find.text('A Moeda da Guarda ainda não está disponível.'), findsOneWidget);
      expect(chamadas, isEmpty);
    });

    testWidgets('cliente: código, escolher desconto e ver a compra registada', (t) async {
      final chamadas = <_Chamada>[];
      var usado = false;
      final s = MoedaGuardaService(
          ligado: () async => true,
          rpc: (f, p) async {
            chamadas.add((funcao: f, params: p));
            if (f == 'moeda_meu_codigo') {
              return {
                'ok': true, 'codigo_id': 'c-1', 'codigo': 'ABCDEFGH', 'validade_seg': 90,
                'saldo_tokens': 1000, 'desconto_max_cents': 250,
                'desconto_autorizado_cents': p['p_desconto_cents'], 'desconto_restante_hoje_cents': 1000,
              };
            }
            if (f == 'moeda_codigo_estado') {
              return usado
                  ? {'ok': true, 'usado': true, 'loja': 'Pastelaria da Sé', 'valor_compra_cents': 1250,
                     'desconto_cents': 200, 'valor_pago_cents': 1050, 'tokens_usados': 400, 'tokens_ganhos': 32}
                  : {'ok': true, 'usado': false};
            }
            return {};
          });
      t.view.physicalSize = const Size(800, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: MoedaGuardaScreen(servico: s)));
      await t.pump();
      await t.pump();
      expect(find.text('ABCD EFGH'), findsOneWidget);
      expect(find.text('Tens 1000 tokens'), findsOneWidget);
      // opções: só ganhar, 1 €, 2 € e o máximo 2,50 € (metade de 1000 tokens)
      expect(find.byKey(const Key('moeda_desconto_0')), findsOneWidget);
      expect(find.byKey(const Key('moeda_desconto_250')), findsOneWidget);
      expect(find.byKey(const Key('moeda_desconto_500')), findsNothing);
      await t.tap(find.byKey(const Key('moeda_desconto_200')));
      await t.pump();
      await t.pump();
      expect(chamadas.where((c) => c.funcao == 'moeda_meu_codigo').last.params['p_desconto_cents'], 200);
      usado = true;
      await t.pump(const Duration(seconds: 3));
      await t.pump();
      expect(find.byKey(const Key('moeda_feito')), findsOneWidget);
      expect(find.text('Ganhaste 32 tokens'), findsOneWidget);
      expect(find.text('Pagaste ao balcão: 10,50 €'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('loja: cartão escondido com a função desligada', (t) async {
      final s = MoedaGuardaService(ligado: () async => false, rpc: (f, p) async => {});
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: ParceiroMoedaGuardaCard(restaurantId: 'loja-1', servico: s))));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('parceiro_moeda_guarda')), findsNothing);
    });

    testWidgets('loja: aderir e registar uma compra de 12,50 €', (t) async {
      final chamadas = <_Chamada>[];
      var aderiu = false;
      final s = MoedaGuardaService(
          ligado: () async => true,
          rpc: (f, p) async {
            chamadas.add((funcao: f, params: p));
            switch (f) {
              case 'moeda_parceiro_estado':
                return {'ok': true, 'aderiu': aderiu, 'pode_dinheiro': true, 'tokens_por_euro': 3,
                        'token_valor_x100': 50, 'hoje': {'compras': 0, 'desconto_cents': 0},
                        'semana': {'custo_tokens_ganhos_eur': 0, 'desconto_a_receber_eur': 0, 'saldo_eur': 0},
                        'ultimas': []};
              case 'moeda_parceiro_aderir':
                aderiu = true;
                return {'ok': true, 'ativo': true};
              case 'moeda_parceiro_registar':
                return {'ok': true, 'movimento_id': 'm-1', 'valor_compra_cents': 1250, 'desconto_cents': 200,
                        'a_pagar_cents': 1050, 'tokens_usados': 400, 'tokens_ganhos': 32};
            }
            return {};
          });
      await t.pumpWidget(MaterialApp(home: MoedaGuardaBalcaoScreen(restaurantId: 'loja-1', servico: s)));
      await t.pumpAndSettle();
      expect(find.textContaining('(0,005 € cada)'), findsOneWidget);
      await t.tap(find.byKey(const Key('moeda_aderir')));
      await t.pumpAndSettle();
      expect(chamadas.any((c) => c.funcao == 'moeda_parceiro_aderir' && c.params['p_aderir'] == true), isTrue);
      await t.enterText(find.byKey(const Key('moeda_campo_codigo')), 'abcd efgh');
      await t.enterText(find.byKey(const Key('moeda_campo_valor')), '12,50');
      await t.tap(find.byKey(const Key('moeda_registar')));
      await t.pumpAndSettle();
      final reg = chamadas.firstWhere((c) => c.funcao == 'moeda_parceiro_registar');
      expect(reg.params['p_codigo'], 'ABCDEFGH');
      expect(reg.params['p_valor_compra_cents'], 1250);
      expect(find.byKey(const Key('moeda_resultado')), findsOneWidget);
      expect(find.text('10,50 €'), findsOneWidget);
      expect(find.text('O cliente ganhou 32 tokens'), findsOneWidget);
    });

    testWidgets('painel admin (PT-BR): totais, lojas e ligar com confirmação', (t) async {
      final chamadas = <_Chamada>[];
      await t.pumpWidget(MaterialApp(
          home: AdminMoedaGuardaScreen(rpc: (f, p) async {
        chamadas.add((funcao: f, params: p));
        if (f == 'admin_moeda_painel') {
          return {
            'ok': true, 'ligado': false, 'desde': '2026-11-30', 'ate': '2026-12-06',
            'definicoes': {'moeda_max_compra_cents': 20000},
            'totais': {'compras': 6, 'vendas_cents': 23549, 'bora_paga_lojas_eur': 3.00,
                       'lojas_pagam_bora_eur': 3.49, 'tokens_ganhos': 698, 'tokens_usados': 600},
            'lojas': [{'restaurant_id': 'loja-1', 'nome': 'Pastelaria da Sé', 'ativo': true,
                       'bloqueada_admin': false, 'compras': 5}],
            'movimentos': [{'id': 'm-1', 'criado_em': '2026-12-06T10:00:00Z', 'loja': 'Pastelaria da Sé',
                            'valor_compra_cents': 1250, 'desconto_cents': 200, 'tokens_usados': 400,
                            'tokens_ganhos': 32, 'estado': 'registado'}],
            'recusas': {'conta_da_propria_loja': 2},
          };
        }
        return {'ok': true};
      })));
      await t.pumpAndSettle();
      expect(find.text('3,49 €'), findsOneWidget);
      expect(find.text('3,00 €'), findsOneWidget);
      expect(find.text('Pastelaria da Sé'), findsOneWidget);
      expect(find.textContaining('Loja tentou registrar na conta de alguém da própria loja'), findsOneWidget);
      await t.tap(find.byKey(const Key('admin_moeda_interruptor')));
      await t.pumpAndSettle();
      expect(find.textContaining('ISTO MEXE EM DINHEIRO'), findsOneWidget);
      await t.tap(find.text('Ligar'));
      await t.pumpAndSettle();
      final grava = chamadas.firstWhere((c) => c.funcao == 'admin_update_setting');
      expect(grava.params, {'p_key': 'feature_moeda_guarda', 'p_value': true});
    });

    testWidgets('painel admin: ligar uma loja que não aderiu mostra o motivo em PT-BR', (t) async {
      await t.pumpWidget(MaterialApp(
          home: AdminMoedaGuardaScreen(rpc: (f, p) async {
        if (f == 'admin_moeda_painel') {
          return {
            'ok': true, 'ligado': true, 'desde': '2026-11-30', 'ate': '2026-12-06',
            'definicoes': <String, dynamic>{}, 'totais': <String, dynamic>{},
            'lojas': [{'restaurant_id': 'loja-x', 'nome': 'Loja X', 'ativo': false,
                       'bloqueada_admin': false, 'compras': 0}],
            'movimentos': <dynamic>[], 'recusas': <String, dynamic>{},
          };
        }
        if (f == 'admin_moeda_loja') return {'ok': false, 'motivo': 'loja_nao_aderiu'};
        return {'ok': true};
      })));
      await t.pumpAndSettle();
      await t.tap(find.byType(PopupMenuButton<String>));
      await t.pumpAndSettle();
      await t.tap(find.text('Ligar (e desbloquear)'));
      await t.pumpAndSettle();
      expect(find.textContaining('Loja não aderiu (ela precisa aceitar os termos'), findsOneWidget);
      expect(find.textContaining('loja_nao_aderiu'), findsNothing);
    });
  });
}
