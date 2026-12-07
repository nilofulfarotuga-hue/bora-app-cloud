// nota-90 B30 (06/12/2026) — "Levantar já" do estafeta (DINHEIRO).
//
// Prova a parte da app e do painel, e lê as PROPOSTAS SQL para garantir as
// regras que a Claude.ai pediu (21:15 de 06/12): nada de DROP, REVOKE só sobre
// objetos novos, tudo a nascer desligado. A prova do dinheiro (contas feitas à
// mão, ledger, payouts e acerto) corre no Postgres local:
//   bash docs/propostas/nota-90-2026-12-05/b30/correr_prova.sh
// e a saída fica em docs/propostas/nota-90-2026-12-05/b30/saida_prova.txt.
import 'dart:io';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/screens/admin/admin_levantar_ja_screen.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/levantar_ja_service.dart';
import 'package:bora_app/widgets/levantar_ja_cartao.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _pasta = 'docs/propostas/nota-90-2026-12-05/b30';
const _partes = [
  'supabase/migrations/PROPOSTA_20261206_nota90_b30_parte1_tabela_definicoes.sql',
  'supabase/migrations/PROPOSTA_20261206_nota90_b30_parte2_acerto_desconta.sql',
  'supabase/migrations/PROPOSTA_20261206_nota90_b30_parte3_funcoes.sql',
];

Map<String, dynamic> _saldoJson({String? bloqueio, int disponivel = 2625, List<Map<String, dynamic>> ultimos = const []}) => {
      'ok': true,
      'ligado': true,
      'minimo_cents': 1000,
      'prazo_horas': 24,
      'via': 'fila',
      'bloqueio': bloqueio,
      'contas': {
        'entregas': 6,
        'ganho_cents': 4940,
        'dinheiro_em_mao_cents': 2800,
        'reembolsos_cents': 600,
        'tokens_convertidos_cents': 200,
        'levantado_semana_cents': 0,
        'liquido_semana_cents': 2940,
        'dividas_antigas_cents': 315,
        'disponivel_cents': disponivel,
      },
      'ultimos': ultimos,
    };

class _Falso extends LevantarJaService {
  _Falso(this.respostaSaldo, {this.respostaPedir});

  Map<String, dynamic> respostaSaldo;
  final Map<String, dynamic>? respostaPedir;
  final pedidos = <int>[];

  @override
  Future<LevantarJaSaldo> saldo() async => LevantarJaSaldo.fromJson(respostaSaldo);

  @override
  Future<LevantarJaResultado> pedir(int valorCents) async {
    pedidos.add(valorCents);
    return LevantarJaResultado.fromJson(respostaPedir ?? {'ok': false, 'erro': 'x'});
  }
}

class _FonteFalsa extends AdminLevantarJaFonte {
  _FonteFalsa({this.stripeErro});

  final String? stripeErro;

  final pagos = <List<String>>[];
  final recusados = <List<String>>[];

  @override
  Future<Map<String, dynamic>> resumo() async => {
        'ligado': true,
        'stripe_ligado': false,
        'minimo_cents': 1000,
        'prazo_horas': 24,
        'na_fila': 1,
        'na_fila_cents': 2000,
        'atrasados': 1,
        'a_transferir': 0,
        'pagos_hoje_cents': 0,
        'pagos_7d_cents': 1100,
      };

  @override
  Future<List<Map<String, dynamic>>> listar(String? estado, int dias) async => [
        {
          'id': 'l1',
          'valor_cents': 2000,
          'estado': 'na_fila',
          'via': 'fila',
          'nome': 'Rui Estafeta',
          'telefone': '912000001',
          'mbway': '912000001',
          'iban': '',
          'criado_em': '2026-12-06T10:00:00Z',
          'prazo_ate': '2026-12-07T10:00:00Z',
          'atrasado': true,
          'stripe_erro': stripeErro,
        }
      ];

  @override
  Future<Map<String, dynamic>> marcarPago(String id, String metodo, String comprovativo) async {
    pagos.add([id, metodo, comprovativo]);
    return {'ok': true};
  }

  @override
  Future<Map<String, dynamic>> recusar(String id, String motivo) async {
    recusados.add([id, motivo]);
    return {'ok': false, 'erro': 'acerto_da_semana_ja_pago'};
  }
}

List<String> _codigo(String caminho) => File(caminho)
    .readAsLinesSync()
    .map((l) => l.trim().toLowerCase())
    .where((l) => l.isNotEmpty && !l.startsWith('--'))
    .toList();

void main() {
  setUp(() => BoraLang.notifier.value = AppLang.pt);

  group('interruptor', () {
    test('feature_levantar_ja nasce desligado na app e no servidor', () {
      expect(InterruptoresApp.levantarJa, 'feature_levantar_ja');
      InterruptoresApp.instance.esquecer();
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.levantarJa), isFalse);
      final p1 = File(_partes[0]).readAsStringSync();
      expect(p1, contains("('feature_levantar_ja', 'false'::jsonb"));
      expect(p1, contains("('levantar_ja_minimo_cents', '1000'::jsonb"));
      expect(p1, contains("('levantar_ja_prazo_horas', '24'::jsonb"));
      expect(p1, contains("('levantar_ja_stripe_ligado', 'false'::jsonb"));
      expect(p1, contains('on conflict (key) do nothing'));
    });
  });

  group('modelo', () {
    test('desligado ou sem resposta = cartão escondido', () {
      expect(LevantarJaSaldo.fromJson({'ok': true, 'ligado': false}).ligado, isFalse);
      expect(LevantarJaSaldo.fromJson({'ok': false, 'erro': 'sem_sessao'}).ligado, isFalse);
    });

    test('lê as contas do servidor (centimos) e diz se pode', () {
      final s = LevantarJaSaldo.fromJson(_saldoJson());
      expect(s.pode, isTrue);
      expect(s.contas!.disponivelCents, 2625);
      expect(s.contas!.dividasAntigasCents, 315);
      final b = LevantarJaSaldo.fromJson(_saldoJson(bloqueio: 'ja_levantou_hoje'));
      expect(b.pode, isFalse);
    });

    test('cada motivo do servidor tem frase em PT-PT (nunca o código)', () {
      for (final c in [
        'abaixo_do_minimo',
        'ja_levantou_hoje',
        'acima_do_disponivel',
        'semana_fechada',
        'bloqueado_por_divida',
        'conta_nao_aprovada',
        'conta_bloqueada',
        'desligado',
        'outra_coisa',
      ]) {
        final f = levantarJaMotivo(c);
        expect(f, isNotEmpty);
        expect(f, isNot(contains('_')), reason: c);
      }
      expect(levantarJaMotivo('abaixo_do_minimo'), 'Só podes levantar a partir de 10,00 €.');
    });
  });

  group('cartão no ecrã Ganhos', () {
    Future<void> montar(WidgetTester t, LevantarJaService s) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: LevantarJaCartao(servico: s, verInterruptor: false))),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('desligado: não ocupa lugar', (t) async {
      await montar(t, _Falso({'ok': true, 'ligado': false}));
      expect(find.byKey(const ValueKey('levantar_ja_cartao')), findsNothing);
    });

    testWidgets('valor disponível GRANDE e levantar pede o valor todo', (t) async {
      final s = _Falso(_saldoJson(), respostaPedir: {
        'ok': true,
        'levantamento': {
          'id': 'x',
          'valor_cents': 2625,
          'estado': 'na_fila',
          'via': 'fila',
          'prazo_ate': '2026-12-07T13:30:00Z',
        },
      });
      await montar(t, s);
      final grande = t.widget<Text>(find.byKey(const ValueKey('levantar_ja_disponivel')));
      expect(grande.data, '26,25 €');
      expect(grande.style!.fontSize, greaterThanOrEqualTo(30));
      expect(find.text('Levantar 26,25 €'), findsOneWidget);
      expect(find.text('Sem taxa · mínimo 10,00 € · uma vez por dia'), findsOneWidget);
      expect(find.textContaining('Descontado o que deves'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('levantar_ja_botao')));
      await t.pumpAndSettle();
      expect(find.text('Levantar 26,25 €?'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('levantar_ja_confirmar')));
      await t.pumpAndSettle();
      expect(s.pedidos, [2625]);
      expect(find.text('Pedido feito: recebes 26,25 € até 07/12 às 13:30.'), findsOneWidget);
    });

    testWidgets('bloqueado: botão desligado e o motivo em português', (t) async {
      final s = _Falso(_saldoJson(bloqueio: 'ja_levantou_hoje', disponivel: 625, ultimos: [
        {'id': 'y', 'valor_cents': 2000, 'estado': 'pago', 'via': 'fila'},
      ]));
      await montar(t, s);
      final b = t.widget<ButtonStyleButton>(find.byKey(const ValueKey('levantar_ja_botao')));
      expect(b.onPressed, isNull);
      expect(find.text('Já levantaste hoje. Podes voltar a levantar amanhã.'), findsOneWidget);
      expect(find.text('Último: 20,00 € · Pago'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('levantar_ja_botao')));
      await t.pumpAndSettle();
      expect(s.pedidos, isEmpty);
    });

    testWidgets('em inglês não sobra português', (t) async {
      BoraLang.notifier.value = AppLang.en;
      await montar(t, _Falso(_saldoJson()));
      expect(find.text('Cash out now'), findsOneWidget);
      expect(find.text('Cash out 26,25 €'), findsOneWidget);
      expect(find.text('No fee · minimum 10,00 € · once a day'), findsOneWidget);
      BoraLang.notifier.value = AppLang.pt;
    });

    test('o ecrã Ganhos mostra o cartão só a estafetas', () {
      final src = File('lib/screens/ganhos_screen.dart').readAsStringSync();
      expect(src, contains('if (_souEstafeta)\n              LevantarJaCartao('));
    });
  });

  group('painel (PT-BR)', () {
    testWidgets('fila com atrasado, marcar pago com comprovante', (t) async {
      final f = _FonteFalsa();
      await t.pumpWidget(MaterialApp(home: AdminLevantarJaScreen(fonte: f)));
      await t.pumpAndSettle();
      expect(find.text('Função LIGADA'), findsOneWidget);
      expect(find.textContaining('Atrasados (passaram de 24 h): 1'), findsOneWidget);
      expect(find.textContaining('ATRASADO'), findsOneWidget);
      await t.tap(find.byKey(const Key('levantar_ja_pagar_l1')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('levantar_ja_comprovativo')), 'MBW-123');
      await t.tap(find.byKey(const Key('levantar_ja_confirmar_pago')));
      await t.pumpAndSettle();
      expect(f.pagos, [
        ['l1', 'mbway', 'MBW-123']
      ]);
    });

    testWidgets('recusar com o acerto já pago mostra a explicação', (t) async {
      final f = _FonteFalsa();
      await t.pumpWidget(MaterialApp(home: AdminLevantarJaScreen(fonte: f)));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('levantar_ja_recusar_l1')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('levantar_ja_motivo_admin')), 'IBAN errado');
      await t.tap(find.text('Confirmar'));
      await t.pumpAndSettle();
      expect(f.recusados.single, ['l1', 'IBAN errado']);
      expect(find.textContaining('não dá para recusar, pague o levantamento'), findsOneWidget);
    });

    testWidgets('sem erro da Stripe não aparece o aviso de conferir', (t) async {
      await t.pumpWidget(MaterialApp(home: AdminLevantarJaScreen(fonte: _FonteFalsa())));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('levantar_ja_confirmar_stripe_l1')), findsNothing);
    });

    testWidgets('na fila depois de erro da Stripe: avisa para conferir antes de pagar', (t) async {
      await t.pumpWidget(MaterialApp(home: AdminLevantarJaScreen(fonte: _FonteFalsa(stripeErro: 'card_declined'))));
      await t.pumpAndSettle();
      expect(find.textContaining('Erro da Stripe: card_declined'), findsOneWidget);
      expect(find.byKey(const Key('levantar_ja_confirmar_stripe_l1')), findsOneWidget);
      expect(find.textContaining('NÃO foi feita antes de pagar'), findsOneWidget);
    });

    test('planilha: uma linha por levantamento, na ordem do cabeçalho', () {
      final linha = linhaCsvLevantarJa({
        'criado_em': '2026-12-06T10:00:00Z',
        'nome': 'Rui',
        'valor_cents': 2000,
        'via': 'fila',
        'estado': 'pago',
        'metodo': 'mbway',
        'comprovativo': 'MBW-1',
      });
      expect(linha.length, kCabecalhoCsvLevantarJa.length);
      expect(linha[5], '20,00');
      expect(linha[7], 'Pago');
      expect(linha[11], 'MBW-1');
    });

    test('a busca do menu acha "levantar" e "saque"', () {
      for (final q in ['levantar', 'saque', 'adiantamento']) {
        final r = adminMenuBuscar(adminMenuSections(), q);
        expect(r.map((e) => e.item.id), contains('dinheiro_levantar_ja'), reason: q);
      }
    });
  });

  group('PROPOSTAS SQL (sem DROP, ordem da Claude.ai 06/12 21:15)', () {
    for (final p in _partes) {
      test('${p.split('/').last}: sem DROP, sem ALTER FUNCTION, REVOKE só do que é novo', () {
        final linhas = _codigo(p);
        final codigo = linhas.join('\n');
        expect(linhas.where((l) => l.startsWith('drop') || l.contains('drop constraint')), isEmpty);
        expect(linhas.where((l) => l.startsWith('alter function')), isEmpty);
        final revFn = RegExp(r'revoke .* on function (public\.[a-z0-9_]+)');
        final revTab = RegExp(r'revoke .* on table (public\.[a-z0-9_]+)');
        for (final l in linhas.where((l) => l.startsWith('revoke'))) {
          final fn = revFn.firstMatch(l);
          final tab = revTab.firstMatch(l);
          if (fn != null) {
            expect(codigo, matches(RegExp('create (or replace )?function ${RegExp.escape(fn.group(1)!)}\\(')), reason: l);
          } else {
            expect(tab, isNotNull, reason: l);
            expect(codigo, matches(RegExp('create table (if not exists )?${RegExp.escape(tab!.group(1)!)}\\b')), reason: l);
          }
        }
      });
    }

    test('parte 2: mesma assinatura do acerto e desconto do levantado', () {
      final s = File(_partes[1]).readAsStringSync();
      expect(s, contains('CREATE OR REPLACE FUNCTION public.compute_driver_settlement(p_driver_id uuid, '
          'p_week_start timestamp with time zone DEFAULT NULL::timestamp with time zone, p_persist boolean DEFAULT false)'));
      expect(s, contains("AND l.estado <> 'recusado'"));
      expect(s, contains('- v_levantado, 2);'));
      expect(s, contains("'levantado_ja', v_levantado,"));
    });

    test('parte 3: ledger só por INSERT, payout emparelhado, nada em orders/drivers/bora_tokens', () {
      final c = _codigo(_partes[2]).join('\n');
      expect(c, isNot(contains('update public.ledger_entries')));
      expect(c, isNot(contains('delete from')));
      expect(c, isNot(contains('update public.orders')));
      expect(c, isNot(contains('update public.drivers')));
      expect(c, isNot(contains('bora_tokens')));
      expect(c, contains("'payout', 'payout:' || v_payout::text"));
      expect(c, contains("'payout_estorno:' || l.payout_id::text"));
      expect(c, contains("if not public._levantar_ja_bool('feature_levantar_ja') then"));
    });

    test('Edge Function: erro incerto da Stripe não passa para a fila (não paga duas vezes)', () {
      final s = File('supabase/functions/_propostas/levantar-ja-2026-12-06/index.ts').readAsStringSync();
      // Repete com a MESMA chave de idempotência, nunca com uma nova.
      expect(s, contains('{ idempotencyKey: prep.idempotency_key }'));
      expect(RegExp('idempotencyKey').allMatches(s).length, 1);
      expect(s, contains('tentativa <= 2'));
      expect(s, contains("tipo === 'StripeConnectionError'"));
      // Incerto devolve antes de gravar o resultado (que mandaria para a fila).
      final incerto = s.indexOf("erro: 'incerto_confirmar_na_stripe'");
      final resultado = s.indexOf("admin.rpc('levantar_ja_stripe_resultado'");
      expect(incerto, greaterThan(0));
      expect(resultado, greaterThan(incerto));
    });

    test('a prova local passou (saída guardada)', () {
      final saida = File('$_pasta/saida_prova.txt').readAsStringSync();
      expect(saida, contains('PROVA B30 COMPLETA'));
      expect(saida, contains('RESULT TUDO CERTO | levantado=10.00 acerto_antes=44.40 acerto_depois=34.40 ledger=-10.00'));
      expect(saida, contains('FIM: prova completa'));
      expect(saida, isNot(contains('FALHOU')));
    });
  });
}
