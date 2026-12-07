// nota-90 B35 (06/12/2026) — Entrega de vizinhos. DINHEIRO.
// As contas a sério estão provadas em SQL (docs/propostas/nota-90-2026-12-05/b35/correr_prova.sh,
// saída em saida_prova.txt). Aqui: o interruptor nasce desligado, as contas da app batem com as
// do servidor, o aviso do cliente nunca mostra o vizinho, o painel admin (PT-BR) vê, liga,
// edita e exporta, e as PROPOSTAs não têm nada que peça confirmação humana.
import 'dart:io';

import 'package:bora_app/screens/admin/admin_entrega_vizinhos_screen.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/services/entrega_vizinhos_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/widgets/entrega_vizinhos_aviso.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _p1 = 'supabase/migrations/PROPOSTA_20261206_nota90_b35_parte1_vizinhos_base.sql';
const _p2 = 'supabase/migrations/PROPOSTA_20261206_nota90_b35_parte2_encaixe_despacho.sql';

List<String> _codigo(String caminho) => File(caminho)
    .readAsLinesSync()
    .map((l) => l.trim().toLowerCase())
    .where((l) => l.isNotEmpty && !l.startsWith('--'))
    .toList();

Widget _app(Widget filho) => MaterialApp(home: Scaffold(body: filho));

void main() {
  group('contas (iguais às do servidor, DINHEIRO.md)', () {
    test('metade da taxa arredonda o meio cêntimo para cima, como round() no Postgres', () {
      expect(metadeTaxaVizinhosCents(250), 125);
      expect(metadeTaxaVizinhosCents(295), 148);
      expect(metadeTaxaVizinhosCents(345), 173);
      expect(metadeTaxaVizinhosCents(0), 0);
      expect(metadeTaxaVizinhosCents(-10), 0);
    });

    test('devolução de A e desconto de B batem com a prova S1 e S2', () {
      // S1: 2,50 + 2,50 -> 1,25 de volta a cada um.
      expect(250 - metadeTaxaVizinhosCents(250), 125);
      // S2: A 2,95 -> devolve 1,47; B 3,45 -> 1,72 de desconto, paga 1,73.
      expect(295 - metadeTaxaVizinhosCents(295), 147);
      expect(345 - metadeTaxaVizinhosCents(345), 172);
      expect(eurosVizinhos(147), '1,47 €');
    });
  });

  test('interruptor nasce desligado e está na lista do painel', () async {
    expect(InterruptoresApp.entregaVizinhos, 'feature_entrega_vizinhos');
    final sql = File(_p1).readAsStringSync();
    expect(sql, contains("('feature_entrega_vizinhos', 'false'::jsonb"));
  });

  group('PROPOSTAs sem nada que peça confirmação humana', () {
    for (final f in [_p1, _p2]) {
      test(f, () {
        final linhas = _codigo(f);
        expect(linhas.where((l) => l.startsWith('drop') || l.contains('drop constraint')), isEmpty);
        expect(linhas.where((l) => l.startsWith('alter function')), isEmpty);
        // Nunca muda a assinatura da wallet_credit_generic nem as funções de despacho vivas.
        final tudo = linhas.join('\n');
        expect(tudo, isNot(contains('function public.wallet_credit_generic')));
        for (final viva in [
          'dispatch_fase_entrega',
          'dispatch_candidatos_entrega',
          '_preassign_to_offer',
          'driver_accept_offer',
          'quote_order_pricing',
          '_create_order_core',
          'post_order_to_ledger',
          'apply_order_financial_split',
        ]) {
          expect(tudo, isNot(contains('function public.$viva(')), reason: '$viva não se toca');
        }
        // Gatilhos só se não existirem: cada "create trigger X" vem depois de um
        // "if not exists (… tgname = 'X' …)".
        for (var i = 0; i < linhas.length; i++) {
          final m = RegExp(r'^create trigger ([a-z0-9_]+)').firstMatch(linhas[i]);
          if (m == null) continue;
          final antes = linhas.sublist(i < 3 ? 0 : i - 3, i).join(' ');
          expect(antes, contains("if not exists"), reason: 'create trigger ${m.group(1)} sem if not exists');
          expect(antes, contains("tgname = '${m.group(1)}'"), reason: 'create trigger ${m.group(1)} sem if not exists');
        }
        expect(tudo, isNot(contains('ledger_entries')));
        expect(tudo, isNot(contains('driver_earnings')));
      });
    }

    test('a carteira usa uma função NOVA com chave de idempotência', () {
      final sql = File(_p1).readAsStringSync();
      expect(sql, contains('create or replace function public.wallet_credit_vizinhos('));
      expect(sql, contains("v_chave := 'vizinhos:' || p_par_id::text || ':' || p_order_id;"));
    });

    test('a prova local passou (saida_prova.txt: 0 falhas, PRONTO B35)', () {
      final saida = File('docs/propostas/nota-90-2026-12-05/b35/saida_prova.txt').readAsStringSync();
      expect(saida, contains('PRONTO B35'));
      expect(saida, contains('== resultado: 0 falhas'));
      expect(saida, isNot(contains('FALHOU')));
    });

    test('fechar o par nunca trava o pedido: gatilho com BEGIN … EXCEPTION (prova S16)', () {
      final sql = File(_p1).readAsStringSync();
      final ini = sql.indexOf('create or replace function public._vizinhos_ao_mudar()');
      expect(ini, greaterThan(-1));
      final corpo = sql.substring(ini, sql.indexOf(r'$$;', ini));
      expect(corpo, contains('exception when others then'));
      expect(corpo, contains('perform public.vizinhos_fechar_par(v_par);'));
      final saida = File('docs/propostas/nota-90-2026-12-05/b35/saida_prova.txt').readAsStringSync();
      expect(saida, contains('ok  S16 carteira rebentou no fecho, mas os dois pedidos passaram a pickedUp'));
      expect(saida, contains('ok  S16 nenhuma linha de carteira a meio'));
    });

    test('readyForPickup conta como "ainda na loja" ao procurar o par (prova S15)', () {
      final sql = File(_p1).readAsStringSync();
      expect(sql, contains("o.status in ('created','preparing','readyForPickup','callingDriver','driverAccepted')"));
      final saida = File('docs/propostas/nota-90-2026-12-05/b35/saida_prova.txt').readAsStringSync();
      expect(saida, contains('ok  S15 pedido A em readyForPickup ainda pode juntar'));
    });
  });

  group('aviso do cliente (PT-PT)', () {
    testWidgets('desligado não mostra nada', (t) async {
      var chamadas = 0;
      await t.pumpWidget(_app(EntregaVizinhosAviso.checkout(
        restaurantId: 'loja-1',
        addressId: 'ad-1',
        taxaCents: 250,
        ligadoParaTeste: false,
        servico: EntregaVizinhosService(rpc: (f, p) async {
          chamadas++;
          return {'ok': true, 'elegivel': true};
        }),
      )));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('entrega_vizinhos_aviso')), findsNothing);
      expect(chamadas, 0);
    });

    testWidgets('checkout com vizinho: metade da taxa, sem nada do vizinho', (t) async {
      Map<String, dynamic>? pedido;
      await t.pumpWidget(_app(EntregaVizinhosAviso.checkout(
        restaurantId: 'loja-1',
        addressId: 'ad-1',
        taxaCents: 250,
        ligadoParaTeste: true,
        servico: EntregaVizinhosService(rpc: (f, p) async {
          expect(f, 'vizinhos_oferta_checkout');
          pedido = p;
          return {'ok': true, 'ligado': true, 'elegivel': true, 'parte_que_pagas': 0.5};
        }),
      )));
      await t.pumpAndSettle();
      expect(pedido!['p_restaurant_id'], 'loja-1');
      // Privacidade do vizinho: só a morada guardada do cliente vai ao servidor, nunca coordenadas.
      expect(pedido!['p_address_id'], 'ad-1');
      expect(pedido!.keys, isNot(contains('p_lat')));
      expect(pedido!.keys, isNot(contains('p_lng')));
      expect(
          find.text('Entrega de vizinhos: alguém perto de ti pediu nesta loja. Pagas só metade da taxa de entrega (1,25 €).'),
          findsOneWidget);
    });

    testWidgets('checkout com limite de perguntas ou morada de outro: nada', (t) async {
      for (final erro in ['limite', 'morada_nao_e_tua']) {
        await t.pumpWidget(_app(EntregaVizinhosAviso.checkout(
          key: ValueKey(erro),
          restaurantId: 'loja-1',
          addressId: 'ad-1',
          taxaCents: 250,
          ligadoParaTeste: true,
          servico: EntregaVizinhosService(rpc: (f, p) async => {'ok': false, 'error': erro}),
        )));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('entrega_vizinhos_aviso')), findsNothing);
      }
    });

    testWidgets('checkout sem vizinho ou servidor em baixo: nada', (t) async {
      await t.pumpWidget(_app(EntregaVizinhosAviso.checkout(
        restaurantId: 'loja-1',
        addressId: 'ad-1',
        taxaCents: 250,
        ligadoParaTeste: true,
        servico: EntregaVizinhosService(rpc: (f, p) async => throw Exception('sem rede')),
      )));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('entrega_vizinhos_aviso')), findsNothing);
    });

    testWidgets('pedido que saiu junto: mostra o que voltou à carteira', (t) async {
      await t.pumpWidget(_app(EntregaVizinhosAviso.pedido(
        orderId: 'B1',
        ligadoParaTeste: true,
        servico: EntregaVizinhosService(
            rpc: (f, p) async => {'ok': true, 'em_par': true, 'estado': 'juntos', 'devolvido_cents': 125}),
      )));
      await t.pumpAndSettle();
      expect(
          find.text(
              'Entrega de vizinhos: o teu pedido seguiu com outro da mesma loja. Devolvemos 1,25 € à tua carteira.'),
          findsOneWidget);
    });

    testWidgets('pedido em par que saiu separado: nada', (t) async {
      await t.pumpWidget(_app(EntregaVizinhosAviso.pedido(
        orderId: 'B7',
        ligadoParaTeste: true,
        servico: EntregaVizinhosService(
            rpc: (f, p) async => {'ok': true, 'em_par': true, 'estado': 'separados', 'devolvido_cents': 0}),
      )));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('entrega_vizinhos_aviso')), findsNothing);
    });
  });

  group('painel admin (PT-BR)', () {
    test('valores: limites iguais aos do servidor', () {
      expect(lerConfigVizinhos(janela: '10', raio: '400', fator: '1,3', prontos: '5'), {
        'janela_min': 10,
        'raio_estrada_m': 400,
        'fator_estrada': 1.3,
        'prontos_diferenca_min': 5,
        'teto_dia_cents': 1000,
        'teto_mes_cents': 15000,
        'max_pares_cliente_dia': 1,
      });
      expect(lerConfigVizinhos(janela: '10', raio: '5000', fator: '1,3', prontos: '5'), isNull);
      expect(lerConfigVizinhos(janela: '0', raio: '400', fator: '1,3', prontos: '5'), isNull);
      expect(lerConfigVizinhos(janela: '10', raio: '400', fator: 'x', prontos: '5'), isNull);
    });

    test('tetos: euros para cêntimos, dia ≤ mês, limites iguais aos do servidor', () {
      Map<String, num>? c(String dia, String mes, String pares) => lerConfigVizinhos(
          janela: '10', raio: '400', fator: '1,3', prontos: '5', tetoDiaEur: dia, tetoMesEur: mes, maxParesCliente: pares);
      final ok = c('12,50', '200', '2')!;
      expect(ok['teto_dia_cents'], 1250);
      expect(ok['teto_mes_cents'], 20000);
      expect(ok['max_pares_cliente_dia'], 2);
      expect(c('0', '0', '0')!['teto_dia_cents'], 0); // teto 0 = desliga o custo sem desligar o interruptor
      expect(c('300', '200', '1'), isNull); // dia maior que o mês
      expect(c('1001', '5000', '1'), isNull); // dia acima de 1000 €
      expect(c('10', '10001', '1'), isNull); // mês acima de 10000 €
      expect(c('10,005', '150', '1'), isNull); // meio cêntimo
      expect(c('-1', '150', '1'), isNull);
      expect(c('10', '150', '11'), isNull); // mais de 10 pares por cliente por dia
      expect(c('10', '150', '1,5'), isNull);
    });

    test('CSV com estado em PT-BR e euros com vírgula', () {
      final csv = csvVizinhos([
        {
          'criado_em': '06/12 12:06',
          'loja': 'Loja Um',
          'pedido_a': 'A1',
          'pedido_b': 'B1',
          'distancia_m': 289,
          'estado': 'juntos',
          'taxa_a_cents': 250,
          'taxa_b_cents': 250,
          'desconto_b_checkout_cents': 0,
          'devolvido_a_cents': 125,
          'devolvido_b_cents': 125,
          'motivo': 'saíram juntos com o mesmo estafeta',
        }
      ]);
      expect(csv.split('\n').first, startsWith('criado_em_lisboa;loja;pedido_a;pedido_b'));
      expect(csv, contains('"Saíram juntos";"2,50";"2,50";"0,00";"1,25";"1,25"'));
    });

    testWidgets('vê, liga, edita e exporta', (t) async {
      // Ecrã de computador (o painel é usado no PC): cabe tudo, com o cartão do teto.
      t.view.physicalSize = const Size(1280, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final gravacoes = <Map<String, dynamic>>[];
      var ligado = false;
      String? clip;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
        if (c.method == 'Clipboard.setData') clip = (c.arguments as Map)['text'] as String?;
        return null;
      });
      await t.pumpWidget(MaterialApp(
        home: AdminEntregaVizinhosScreen(
          ler: (dias) async => {
            'ok': true,
            'ligado': ligado,
            'config': {
              'janela_min': 10,
              'raio_estrada_m': 400,
              'fator_estrada': 1.3,
              'prontos_diferenca_min': 5,
              'teto_dia_cents': 1000,
              'teto_mes_cents': 15000,
              'max_pares_cliente_dia': 1,
            },
            'gasto': {'dia_cents': 250, 'mes_cents': 250, 'restante_cents': 750},
            'totais': {
              'pares': 1,
              'juntos': 1,
              'separados': 0,
              'cancelados': 0,
              'em_curso': 0,
              'devolvido_cents': 250,
              'desconto_checkout_cents': 0
            },
            'pares': [
              {
                'loja': 'Loja Um',
                'pedido_a': 'A1',
                'pedido_b': 'B1',
                'distancia_m': 289,
                'estado': 'juntos',
                'criado_em': '06/12 12:06',
                'devolvido_a_cents': 125,
                'devolvido_b_cents': 125,
                'desconto_b_checkout_cents': 0,
              }
            ],
          },
          configurar: ({bool? ligado, Map<String, dynamic>? config}) async {
            gravacoes.add({'ligado': ligado, 'config': config});
            return {'ok': true};
          },
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('Desligado'), findsOneWidget);
      expect(find.text('Loja Um · Saíram juntos'), findsOneWidget);
      expect(find.text('Custo para o Bora'), findsOneWidget);
      expect(find.text('2,50 €'), findsNWidgets(2)); // devolvido e custo

      ligado = true;
      await t.tap(find.byKey(const Key('admin_vizinhos_interruptor')));
      await t.pumpAndSettle();
      expect(gravacoes.last['ligado'], true);
      expect(find.text('Ligado'), findsOneWidget);

      await t.tap(find.byKey(const Key('admin_vizinhos_valores')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('admin_vizinhos_campo_1')), '300');
      await t.tap(find.byKey(const Key('admin_vizinhos_salvar')));
      await t.pumpAndSettle();
      expect((gravacoes.last['config'] as Map)['raio_estrada_m'], 300);
      expect((gravacoes.last['config'] as Map)['teto_dia_cents'], 1000); // teto vai sempre junto

      // Teto visível e editável no painel.
      expect(
          find.text('Hoje: 2,50 € de 10,00 € · mês: 2,50 € de 150,00 € · ainda dá: 7,50 €. '
              'Acabou o teto = sem pares novos e sem devolução.'),
          findsOneWidget);
      await t.tap(find.byKey(const Key('admin_vizinhos_valores')));
      await t.pumpAndSettle();
      expect(find.text('10,00'), findsOneWidget); // teto do dia em euros
      await t.enterText(find.byKey(const Key('admin_vizinhos_campo_4')), '5');
      await t.enterText(find.byKey(const Key('admin_vizinhos_campo_6')), '2');
      await t.tap(find.byKey(const Key('admin_vizinhos_salvar')));
      await t.pumpAndSettle();
      expect((gravacoes.last['config'] as Map)['teto_dia_cents'], 500);
      expect((gravacoes.last['config'] as Map)['max_pares_cliente_dia'], 2);
      final antes = gravacoes.length;
      await t.tap(find.byKey(const Key('admin_vizinhos_valores')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('admin_vizinhos_campo_4')), '500'); // dia > mês
      await t.tap(find.byKey(const Key('admin_vizinhos_salvar')));
      await t.pumpAndSettle();
      expect(gravacoes.length, antes); // recusado no painel, nada enviado

      await t.tap(find.byKey(const Key('admin_vizinhos_exportar')));
      await t.pumpAndSettle();
      expect(clip, contains('"A1";"B1";"289";"Saíram juntos"'));
    });

    test('está no menu do painel em Dinheiro, encontrável por "vizinhos"', () {
      final itens = [
        for (final s in adminMenuSections())
          for (final i in s.items) ...[i, ...i.filhos],
      ];
      final item = itens.where((i) => i.id == 'dinheiro_entrega_vizinhos').toList();
      expect(item, hasLength(1));
      expect(item.single.keywords, contains('vizinhos'));
    });
  });
}
