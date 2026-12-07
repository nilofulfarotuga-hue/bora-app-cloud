// nota-90 B32 (06/12/2026) — Bora+ (assinatura com entrega grátis). DINHEIRO.
//
// O que se prova aqui (o dinheiro em si prova-se no Postgres local, em
// docs/propostas/nota-90-2026-12-05/b32/correr_prova.sh):
//   1. o modelo lê o que o servidor manda (preços, mínimo, assinatura, poupado);
//   2. o serviço chama as funções certas e traduz as recusas;
//   3. o ecrã do cliente (PT-PT): planos, IVA incluído, assinar abre o
//      pagamento, cancelar num toque com confirmação, assinante vê a poupança;
//   4. o painel admin (PT-BR): números do mês, interruptor, exportar CSV;
//   5. o interruptor nasce DESLIGADO na app;
//   6. as PROPOSTAs do B32 não têm DROP, ALTER FUNCTION nem REVOKE sobre coisas
//      que já existem, e não mexem no ganho do estafeta.
import 'dart:io';

import 'package:bora_app/l10n/strings_en.dart';
import 'package:bora_app/models/bora_mais.dart';
import 'package:bora_app/screens/admin/admin_bora_mais_screen.dart';
import 'package:bora_app/screens/bora_mais_screen.dart';
import 'package:bora_app/services/bora_mais_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _estadoServidor({Map<String, dynamic>? assinatura, bool ligado = true, bool gratis = false}) => {
      'ligado': ligado,
      'preco_mensal_cents': 499,
      'preco_anual_cents': 4999,
      'pedido_minimo_cents': 1500,
      'primeiro_mes_gratis': gratis,
      'dias_gratis': 30,
      'assinatura': assinatura,
      'poupado': assinatura == null ? 0 : 7.5,
      'entregas_gratis': assinatura == null ? 0 : 3,
    };

class _Falso {
  _Falso(this.estado);
  Map<String, dynamic> estado;
  final chamadas = <Map<String, dynamic>>[];
  final rpcs = <String>[];

  BoraMaisService servico() => BoraMaisService(
        rpc: (f, p) async {
          rpcs.add(f);
          return estado;
        },
        edge: (corpo) async {
          chamadas.add(corpo);
          switch (corpo['acao']) {
            case 'assinar':
              return {'id': 'a1', 'url': 'https://checkout.stripe.com/c/pay/cs_test_1'};
            case 'cancelar':
              estado = _estadoServidor(assinatura: {
                'id': 'a1', 'plano': 'mensal', 'estado': 'a_terminar', 'preco_cents': 499,
                'fim_periodo': '2027-01-06T10:00:00Z', 'cancelar_no_fim': true,
              });
              return {'estado': 'a_terminar', 'fim_periodo': '2027-01-06T10:00:00Z'};
            default:
              return {'ok': true};
          }
        },
        lerInterruptor: () async => true,
      );
}

Widget _app(Widget ecra) => MaterialApp(home: ecra);

/// Ecrã alto (telemóvel de 400 × 1600) para a lista caber toda sem rolar.
void _ecraAlto(WidgetTester t) {
  t.view.physicalSize = const Size(800, 3200);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
}

void main() {
  group('modelo', () {
    test('lê o estado sem assinatura', () {
      final e = BoraMaisEstado.fromMap(_estadoServidor());
      expect(e.ligado, isTrue);
      expect(e.assinante, isFalse);
      expect(e.precoMensalCents, 499);
      expect(e.precoAnualCents, 4999);
      expect(e.pedidoMinimoCents, 1500);
      // 12 × 4,99 = 59,88; 59,88 − 49,99 = 9,89.
      expect(e.poupancaAnualCents, 989);
    });

    test('lê a assinatura a terminar', () {
      final e = BoraMaisEstado.fromMap(_estadoServidor(assinatura: {
        'id': 'a1', 'plano': 'anual', 'estado': 'a_terminar', 'preco_cents': 4999,
        'fim_periodo': '2027-12-06T00:00:00Z', 'cancelar_no_fim': true,
      }));
      expect(e.assinante, isTrue);
      expect(e.assinatura!.anual, isTrue);
      expect(e.assinatura!.aTerminar, isTrue);
      expect(e.poupado, 7.5);
      expect(e.entregasGratis, 3);
    });

    test('lixo do servidor vale "desligado, sem assinatura"', () {
      final e = BoraMaisEstado.fromMap('lixo');
      expect(e.ligado, isFalse);
      expect(e.assinante, isFalse);
      expect(BoraMaisEstado.fromMap({'assinatura': {'id': ''}}).assinante, isFalse);
    });

    test('data em hora de Lisboa', () {
      expect(dataBoraMais(DateTime.utc(2027, 1, 6, 23, 30)), '06/01/2027');
      expect(dataBoraMais(DateTime.utc(2027, 7, 6, 23, 30)), '07/07/2027'); // verão: +1 h
      expect(dataBoraMais(null), '—');
    });
  });

  group('serviço', () {
    test('assinar manda o plano e a marca das duas contas Stripe', () async {
      final f = _Falso(_estadoServidor());
      final url = await f.servico().assinar('anual');
      expect(url.host, 'checkout.stripe.com');
      expect(f.chamadas.single, {'acao': 'assinar', 'plano': 'anual', 'stripe_contas_v2': true});
    });

    test('recusa do servidor vira frase em PT-PT', () async {
      final s = BoraMaisService(
        rpc: (f, p) async => {},
        edge: (c) async => throw const BoraMaisErro('ja_assinante'),
      );
      await expectLater(s.assinar('mensal'),
          throwsA(isA<BoraMaisErro>().having((e) => e.mensagem, 'mensagem', 'Já tens o Bora+ ativo.')));
    });

    test('sem endereço de pagamento conta como falha de rede', () async {
      final s = BoraMaisService(rpc: (f, p) async => {}, edge: (c) async => {'url': ''});
      await expectLater(s.assinar('mensal'), throwsA(isA<BoraMaisErro>().having((e) => e.codigo, 'codigo', 'rede')));
    });

    test('estado vem da função bora_mais_estado', () async {
      final f = _Falso(_estadoServidor());
      await f.servico().estado();
      expect(f.rpcs, ['bora_mais_estado']);
    });

    test('interruptor que rebenta vale desligado', () async {
      final s = BoraMaisService(lerInterruptor: () async => throw Exception('x'));
      expect(await s.ligado(), isFalse);
    });
  });

  test('o interruptor nasce DESLIGADO na app', () {
    InterruptoresApp.instance.esquecer();
    expect(InterruptoresApp.boraMais, 'feature_bora_mais');
    expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.boraMais), isFalse);
  });

  group('ecrã do cliente (PT-PT)', () {
    testWidgets('sem assinatura: dois planos, IVA incluído, termos; assinar abre o pagamento', (t) async {
      _ecraAlto(t);
      final f = _Falso(_estadoServidor());
      Uri? aberto;
      await t.pumpWidget(_app(BoraMaisScreen(servico: f.servico(), abrirUrl: (u) async {
        aberto = u;
        return true;
      })));
      await t.pumpAndSettle();
      expect(find.text('Entrega grátis, sempre que pedires'), findsOneWidget);
      expect(find.text('Sem taxa de entrega em pedidos a partir de 15,00 €.'), findsOneWidget);
      expect(find.text('4,99 € por mês'), findsOneWidget);
      expect(find.text('49,99 € por ano'), findsOneWidget);
      expect(find.text('Poupas 9,89 €'), findsOneWidget);
      expect(find.text('IVA incluído no preço.'), findsOneWidget);
      expect(find.byKey(const Key('bora_mais_termos')), findsOneWidget);
      expect(find.byKey(const Key('bora_mais_mes_gratis')), findsNothing);

      await t.tap(find.byKey(const Key('bora_mais_plano_anual')));
      await t.pump();
      await t.ensureVisible(find.byKey(const Key('bora_mais_assinar')));
      await t.tap(find.byKey(const Key('bora_mais_assinar')));
      await t.pumpAndSettle();
      expect(f.chamadas.single['plano'], 'anual');
      expect(aberto?.host, 'checkout.stripe.com');
    });

    testWidgets('primeiro mês grátis só aparece quando o servidor diz', (t) async {
      final f = _Falso(_estadoServidor(gratis: true));
      await t.pumpWidget(_app(BoraMaisScreen(servico: f.servico(), abrirUrl: (_) async => true)));
      await t.pumpAndSettle();
      expect(find.text('Os primeiros 30 dias são grátis.'), findsOneWidget);
    });

    testWidgets('desligado e sem assinatura: não deixa assinar', (t) async {
      final f = _Falso(_estadoServidor(ligado: false));
      await t.pumpWidget(_app(BoraMaisScreen(servico: f.servico(), abrirUrl: (_) async => true)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('bora_mais_indisponivel')), findsOneWidget);
      expect(find.byKey(const Key('bora_mais_assinar')), findsNothing);
    });

    testWidgets('assinante: vê a poupança e cancela num toque (fica até ao fim)', (t) async {
      final f = _Falso(_estadoServidor(assinatura: {
        'id': 'a1', 'plano': 'mensal', 'estado': 'ativa', 'preco_cents': 499,
        'fim_periodo': '2027-01-06T10:00:00Z', 'cancelar_no_fim': false,
      }));
      await t.pumpWidget(_app(BoraMaisScreen(servico: f.servico(), abrirUrl: (_) async => true)));
      await t.pumpAndSettle();
      expect(find.text('Bora+ ativo'), findsOneWidget);
      expect(find.text('Renova a 06/01/2027.'), findsOneWidget);
      expect(find.text('Já poupaste 7,50 € em 3 entregas.'), findsOneWidget);
      expect(find.byKey(const Key('bora_mais_assinar')), findsNothing);

      await t.ensureVisible(find.byKey(const Key('bora_mais_cancelar')));
      await t.tap(find.byKey(const Key('bora_mais_cancelar')));
      await t.pumpAndSettle();
      expect(find.text('Continuas com entrega grátis até 06/01/2027 e não voltas a pagar.'), findsOneWidget);
      await t.tap(find.byKey(const Key('bora_mais_confirmar_cancelar')));
      await t.pumpAndSettle();
      expect(f.chamadas.last['acao'], 'cancelar');
      expect(find.text('Cancelado. Tens o Bora+ até 06/01/2027.'), findsWidgets);
      expect(find.byKey(const Key('bora_mais_cancelar')), findsNothing);
    });

    // Revisão 07/12 (assinatura órfã): pagou no navegador e a app perdeu o regresso.
    testWidgets('pagamento por confirmar: ao abrir confere na Stripe e mostra o Bora+ ativo', (t) async {
      _ecraAlto(t);
      final f = _Falso({..._estadoServidor(), 'por_confirmar': true});
      final servico = BoraMaisService(
        rpc: (fn, p) async => f.estado,
        edge: (corpo) async {
          f.chamadas.add(corpo);
          // O servidor leu a sessão paga e sincronizou.
          f.estado = _estadoServidor(assinatura: {
            'id': 'a1', 'plano': 'mensal', 'estado': 'ativa', 'preco_cents': 499,
            'fim_periodo': '2027-01-06T10:00:00Z', 'cancelar_no_fim': false,
          });
          return {'estado': 'ativa'};
        },
        lerInterruptor: () async => true,
      );
      await t.pumpWidget(_app(BoraMaisScreen(servico: servico, abrirUrl: (_) async => true)));
      await t.pumpAndSettle();
      expect(f.chamadas.map((c) => c['acao']), ['confirmar']);
      expect(find.text('Bora+ ativo'), findsOneWidget);
      expect(find.byKey(const Key('bora_mais_assinar')), findsNothing);
    });

    testWidgets('sem nada por confirmar não chama a Stripe ao abrir', (t) async {
      final f = _Falso(_estadoServidor());
      await t.pumpWidget(_app(BoraMaisScreen(servico: f.servico(), abrirUrl: (_) async => true)));
      await t.pumpAndSettle();
      expect(f.chamadas, isEmpty);
    });

    testWidgets('pagamento em falta: sem "Assinar", cancela já', (t) async {
      _ecraAlto(t);
      final f = _Falso(_estadoServidor(assinatura: {
        'id': 'a1', 'plano': 'mensal', 'estado': 'falhou', 'preco_cents': 499,
        'fim_periodo': '2027-01-06T10:00:00Z', 'cancelar_no_fim': false,
      }));
      await t.pumpWidget(_app(BoraMaisScreen(servico: f.servico(), abrirUrl: (_) async => true)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('bora_mais_em_falta')), findsOneWidget);
      expect(find.text('O último pagamento falhou'), findsOneWidget);
      expect(find.byKey(const Key('bora_mais_assinar')), findsNothing);
      expect(find.byKey(const Key('bora_mais_ativo')), findsNothing);
      await t.ensureVisible(find.byKey(const Key('bora_mais_cancelar')));
      await t.tap(find.byKey(const Key('bora_mais_cancelar')));
      await t.pumpAndSettle();
      expect(find.text('Cancelas já e não voltamos a tentar cobrar.'), findsOneWidget);
      await t.tap(find.byKey(const Key('bora_mais_confirmar_cancelar')));
      await t.pumpAndSettle();
      expect(f.chamadas.last['acao'], 'cancelar');
    });

    test('recusas novas do servidor viram frase em PT-PT com inglês', () {
      for (final c in ['pagamento_em_falta', 'por_conferir']) {
        final m = BoraMaisErro(c).mensagem;
        expect(m, isNot(const BoraMaisErro('rede').mensagem), reason: c);
        expect(kStringsEn.containsKey(m), isTrue, reason: m);
      }
    });

    test('todas as frases do ecrã têm inglês', () {
      for (final k in [
        'Bora+', 'Assinar Bora+', 'Cancelar Bora+', 'Bora+ ativo', 'IVA incluído no preço.',
        '{0} por mês', '{0} por ano', 'Poupas {0}', 'Renova a {0}.',
        'Cancelado. Tens o Bora+ até {0}.', 'Já poupaste {0} em {1} entregas.',
      ]) {
        expect(kStringsEn.containsKey(k), isTrue, reason: k);
      }
    });
  });

  group('painel admin (PT-BR)', () {
    final resumo = {
      'ligado': false,
      'config': {
        'preco_mensal_cents': 499, 'preco_anual_cents': 4999, 'pedido_minimo_cents': 1500,
        'primeiro_mes_gratis': false, 'dias_gratis': 30,
      },
      'ativas': 12, 'em_teste': 0, 'a_terminar': 2, 'com_falha': 1,
      'receita_mes_cents': 5988, 'iva_mes_cents': 1120, 'custo_entregas_mes_cents': 4500,
      'entregas_gratis_mes': 18, 'saldo_mes_cents': 368,
    };
    final lista = [
      {
        'email': 'ana@exemplo.pt', 'user_id': 'u1', 'plano': 'mensal', 'estado': 'ativa',
        'preco_cents': 499, 'pago_cents': 998, 'fim_periodo': '2027-01-06T10:00:00Z',
        'entregas_gratis': 4, 'poupado': 10.0, 'teste': false,
      },
    ];

    testWidgets('mostra os números do mês e liga pelo interruptor', (t) async {
      _ecraAlto(t);
      bool? ligou;
      await t.pumpWidget(_app(AdminBoraMaisScreen(
        lerResumo: () async => resumo,
        lerLista: () async => lista,
        configurar: ({bool? ligado, Map<String, dynamic>? config}) async {
          ligou = ligado;
          return {'ok': true};
        },
      )));
      await t.pumpAndSettle();
      expect(find.text('Bora+ (assinatura)'), findsOneWidget);
      expect(find.byKey(const Key('admin_bora_mais_ativas')), findsOneWidget);
      expect(find.text('59,88 €'), findsOneWidget);
      expect(find.text('45,00 €'), findsOneWidget);
      expect(find.text('3,68 €'), findsOneWidget);
      expect(find.textContaining('ana@exemplo.pt'), findsOneWidget);
      await t.tap(find.byKey(const Key('admin_bora_mais_interruptor')));
      await t.pumpAndSettle();
      expect(ligou, isTrue);
    });

    testWidgets('revisão 07/12: mostra os reembolsos e disputas do mês', (t) async {
      _ecraAlto(t);
      await t.pumpWidget(_app(AdminBoraMaisScreen(
        lerResumo: () async => {...resumo, 'reembolsos_mes_cents': 499},
        lerLista: () async => lista,
        configurar: ({bool? ligado, Map<String, dynamic>? config}) async => {'ok': true},
      )));
      await t.pumpAndSettle();
      expect(find.text('Reembolsos e disputas'), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const Key('admin_bora_mais_reembolsos'))).data, '4,99 €');
    });

    testWidgets('cabe num telemóvel estreito (360 px) sem transbordar', (t) async {
      t.view.physicalSize = const Size(720, 1600);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(_app(AdminBoraMaisScreen(
        lerResumo: () async => resumo,
        lerLista: () async => lista,
        configurar: ({bool? ligado, Map<String, dynamic>? config}) async => {'ok': true},
      )));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('Assinantes ativos'), findsOneWidget);
    });

    test('CSV com cabeçalho e valores em euros', () {
      final csv = csvBoraMais(lista);
      final linhas = csv.trim().split('\n');
      expect(linhas.first, startsWith('email;user_id;plano;estado;preco_eur;pago_eur'));
      expect(linhas[1], contains('"ana@exemplo.pt"'));
      expect(linhas[1], contains('"4,99"'));
      expect(linhas[1], contains('"9,98"'));
      expect(linhas[1], contains('"10,00"'));
      expect(linhas[1], contains('"ativa"'));
    });

    test('preço escrito à mão vira cêntimos', () {
      expect(centsDeTexto('4,99'), 499);
      expect(centsDeTexto('49.99 €'), 4999);
      expect(centsDeTexto('abc'), isNull);
      expect(centsDeTexto('-1'), isNull);
    });
  });

  group('PROPOSTAs do B32', () {
    final ficheiros = Directory('supabase/migrations')
        .listSync()
        .whereType<File>()
        .where((f) => RegExp(r'PROPOSTA_20261206_nota90_b32_.*\.sql$').hasMatch(f.path))
        .toList();

    test('são três: tabelas/funções, entrega grátis no preço, ronda', () {
      expect(ficheiros.length, 3);
    });

    for (final f in ficheiros) {
      final nome = f.uri.pathSegments.last;
      final codigo = f
          .readAsLinesSync()
          .map((l) => l.trim().toLowerCase())
          .where((l) => l.isNotEmpty && !l.startsWith('--'))
          .toList();

      test('$nome: sem DROP, sem ALTER FUNCTION', () {
        expect(codigo.where((l) => l.startsWith('drop') || l.contains('drop constraint')), isEmpty);
        expect(codigo.where((l) => l.startsWith('alter function')), isEmpty);
      });

      test('$nome: REVOKE só em funções criadas no próprio ficheiro', () {
        final todo = codigo.join('\n');
        for (final l in codigo.where((l) => l.startsWith('revoke'))) {
          final m = RegExp(r'on function (public\.[a-z0-9_]+)').firstMatch(l);
          expect(m, isNotNull, reason: l);
          expect(todo, contains('create or replace function ${m!.group(1)}('), reason: l);
        }
      });
    }

    test('a parte 2 não toca no ganho do estafeta nem nas zonas protegidas', () {
      final p2 = File('supabase/migrations/PROPOSTA_20261206_nota90_b32_parte2_entrega_gratis.sql')
          .readAsLinesSync()
          .where((l) => !l.trim().startsWith('--'))
          .join('\n');
      expect(p2, isNot(contains('driver_earnings')));
      expect(p2, isNot(contains('pricing_calculate')));
      expect(p2, isNot(contains('ledger_entries')));
      expect(p2, isNot(contains('bora_tokens')));
      expect(p2, contains("'v_free1 := public.entrega_gratis_1o_pedido(v_user_id, v_pricing.delivery_fee);'"));
      expect(p2, contains('aparece % vezes (esperava 1). Nada aplicado.'));
    });

    test('o interruptor nasce false na parte 1', () {
      final p1 = File('supabase/migrations/PROPOSTA_20261206_nota90_b32_parte1_bora_mais.sql').readAsStringSync();
      expect(p1, contains("VALUES ('feature_bora_mais', 'false'::jsonb,"));
      expect(p1, contains("'primeiro_mes_gratis', false"));
      expect(p1, contains("'preco_mensal_cents', 499"));
      expect(p1, contains("'preco_anual_cents', 4999"));
      expect(p1, contains("'pedido_minimo_cents', 1500"));
    });

    // Revisão 07/12 (assinatura órfã): pago no navegador, a app perdeu o regresso.
    test('nunca se anula um "por pagar" que já chegou à Stripe; a ronda confere-o', () {
      final p1 = File('supabase/migrations/PROPOSTA_20261206_nota90_b32_parte1_bora_mais.sql').readAsStringSync();
      expect(p1, contains("WHERE user_id = p_user AND estado = 'por_pagar'\n"
          '     AND stripe_checkout_session_id IS NULL AND stripe_subscription_id IS NULL;'));
      expect(p1, contains("'erro', 'por_conferir'"));
      expect(p1, contains("'erro', 'pagamento_em_falta'"));
      expect(p1, contains("OR (estado = 'por_pagar'\n"
          '          AND (stripe_checkout_session_id IS NOT NULL OR stripe_subscription_id IS NOT NULL))'));
      expect(p1, contains("estado IN ('por_pagar', 'em_teste', 'ativa', 'a_terminar', 'falhou')"));
      expect(p1, contains("'por_confirmar', EXISTS"));
    });

    test('a Edge Function lê a sessão antiga, expira-a antes de abrir outra e cancela a que falhou', () {
      final ef = File('supabase/functions/bora-mais/index.ts').readAsStringSync();
      final assinar = ef.substring(ef.indexOf("if (acao === 'assinar')"), ef.indexOf("if (acao === 'confirmar')"));
      expect(assinar, contains('await resolverPorPagar(admin, atual, true);'));
      expect(assinar.indexOf('resolverPorPagar'), lessThan(assinar.indexOf("rpc('bora_mais_iniciar'")));
      expect(assinar, contains("json({ error: 'pagamento_em_falta' }, 409)"));
      expect(ef, contains('stripe.checkout.sessions.expire('));
      expect(ef, contains("if (l.estado === 'por_pagar')"));
      final cancelar = ef.substring(ef.indexOf("if (acao === 'cancelar')"));
      expect(cancelar, contains("if (a.estado === 'falhou')"));
      expect(ef, contains('stripe.invoices.voidInvoice('));
    });
  });
}
