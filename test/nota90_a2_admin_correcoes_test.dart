// nota-90 · Adendo 2 — correções do revisor de dinheiro (06/12/2026), no
// painel admin (PT-BR): convites EM REVISÃO com "Aprovar", prêmios a retirar
// (pedido reembolsado/cancelado) com "Retirar prêmio", e exportar o funil.
import 'package:bora_app/screens/admin/admin_convite_link_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _funil() => {
      'dias': 30,
      'totais': {
        'cliques': 10,
        'contas_criadas': 4,
        'primeiros_pedidos': 3,
        'pagos': 2,
        'a_espera': 0,
        'nao_contam': 1,
        'em_revisao': 1,
        'retirados': 3,
        'tokens_pagos': 4000,
        'cents_pagos': 2000,
      },
      'mes': {'pagos': 2, 'cents_pagos': 2000},
      'valores': {'ok': true, 'falta': <String>[]},
      'por_pessoa': [
        {
          'user_id': 'u1',
          'codigo': 'BORA-ANA-1A2B',
          'nome': 'Ana',
          'cliques': 10,
          'contas_criadas': 4,
          'primeiros_pedidos': 3,
          'pagos': 2,
          'a_espera': 0,
          'nao_contam': 1,
          'tokens_pagos': 2000,
        },
      ],
      'atencao': [
        {
          'invite_id': 'i-rev',
          'estado': 'revisao',
          'motivo': 'acima_de_n_convites',
          'codigo': 'BORA-ANA-1A2B',
          'quem_convidou': 'Ana',
          'convidado': 'Rui',
        },
        {
          'invite_id': 'i-morada',
          'estado': 'nao_conta',
          'motivo': 'mesma_morada',
          'codigo': 'BORA-ANA-1A2B',
          'quem_convidou': 'Ana',
          'convidado': 'Mãe da Ana',
        },
      ],
      'a_retirar': [
        {
          'invite_id': 'i-reemb',
          'pedido_id': 'P-77',
          'pedido_estado': 'delivered',
          'reembolso': 'refunded',
          'codigo': 'BORA-ANA-1A2B',
          'quem_convidou': 'Ana',
          'convidado': 'Bea',
          'tokens_convida': 1000,
          'tokens_amigo': 1000,
          'retirado_em': null,
          'tokens_premio': 2000,
          'tokens_por_usar': 1000,
          'tokens_retirados': 0,
          'tokens_gastos': 1000,
          'tokens_devolucao_possivel': 1000,
          'tokens_por_rever': 0,
          'tokens_expirados': 0,
        },
      ],
    };

Map<String, dynamic> _definicoes() => {
      kChaveConviteLink: false,
      'referral_revisao_acima_de': 5,
      'referral_mesma_morada_metros': 50,
    };

void main() {
  late List<(String, String)> aprovados;
  late List<(String, String)> retirados;
  late List<(String, List<String>, List<List<Object?>>)> exportados;

  Future<void> abrir(WidgetTester tester) async {
    aprovados = [];
    retirados = [];
    exportados = [];
    tester.view.physicalSize = const Size(1400, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AdminConviteLinkTab(
          carregarFunil: () async => _funil(),
          carregarDefinicoes: () async => _definicoes(),
          gravarInterruptor: (v) async {},
          gravarValor: (c, v, m) async {},
          reavaliar: (id) async => {'estado': 'ignorado'},
          aprovar: (id, m) async {
            aprovados.add((id, m));
            return {'estado': 'pago'};
          },
          retirarPremio: (id, m) async {
            retirados.add((id, m));
            return {
              'estado': 'retirado',
              'tokens_premio': 2000,
              'tokens_retirados': 1000,
              'tokens_retirados_agora': 1000,
              'tokens_gastos': 1000,
              'tokens_devolucao_possivel': 1000,
              'tokens_por_rever': 0,
              'tokens_expirados': 0,
            };
          },
          exportar: (a, c, l) async => exportados.add((a, c, l)),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> confirmar(WidgetTester tester, String motivo) async {
    await tester.enterText(
        find.byKey(const ValueKey('convite-acao-motivo')), motivo);
    await tester.tap(find.byKey(const ValueKey('convite-acao-confirmar')));
    await tester.pumpAndSettle();
  }

  testWidgets('mostra em revisão, retirados e os valores novos de antifraude',
      (tester) async {
    await abrir(tester);
    expect(
        find.textContaining(
            'Em revisão: quem convidou já tem muitos convites pagos'),
        findsOneWidget);
    expect(
        find.textContaining(
            'Não conta: o pedido do amigo foi entregue no mesmo endereço de quem convidou'),
        findsOneWidget);
    expect(find.text('Revisão a partir de N convites pagos'), findsOneWidget);
    expect(find.text('Mesmo endereço (metros)'), findsOneWidget);
    expect(find.text('50'), findsOneWidget);
    expect(find.text('Prêmios retirados'), findsOneWidget);
    // Só o convite em revisão tem "Aprovar"; o que não conta não tem botão.
    expect(find.byKey(const ValueKey('convite-aprovar-i-rev')), findsOneWidget);
    expect(find.byKey(const ValueKey('convite-aprovar-i-morada')), findsNothing);
    expect(find.byKey(const ValueKey('convite-reavaliar-i-rev')), findsNothing);
  });

  testWidgets('Aprovar pede motivo e só grava com ele', (tester) async {
    await abrir(tester);
    await tester.tap(find.byKey(const ValueKey('convite-aprovar-i-rev')));
    await tester.pumpAndSettle();
    await confirmar(tester, ' ');
    expect(aprovados, isEmpty);
    expect(find.text('Sem motivo (mínimo 3 letras) não faço nada.'),
        findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('convite-aprovar-i-rev')));
    await tester.pumpAndSettle();
    await confirmar(tester, 'conheço o cliente');
    expect(aprovados, [('i-rev', 'conheço o cliente')]);
    expect(find.text('Aprovado e pago agora.'), findsOneWidget);
  });

  testWidgets('Retirar prêmio do pedido reembolsado, com motivo',
      (tester) async {
    await abrir(tester);
    expect(find.textContaining('Pedido P-77: reembolsado · 2000 tokens pagos'),
        findsOneWidget);
    expect(
        find.textContaining(
            'Retirados 0 · Gastos 1000 (1000 em pedido ainda aberto: podem voltar) · Por usar 1000 (de 2000 tokens do prêmio)'),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('convite-retirar-i-reemb')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(retirados, isEmpty, reason: 'cancelar não retira nada');

    await tester.tap(find.byKey(const ValueKey('convite-retirar-i-reemb')));
    await tester.pumpAndSettle();
    await confirmar(tester, 'pedido reembolsado');
    expect(retirados, [('i-reemb', 'pedido reembolsado')]);
    expect(
        find.text(
            'Prêmio retirado: saíram 1000 tokens agora. Retirados 1000 · Gastos 1000 (1000 em pedido ainda aberto: podem voltar) (de 2000 tokens do prêmio). Se esse pedido for cancelado e os tokens voltarem, o convite volta para a lista: retire de novo.'),
        findsOneWidget);
  });

  test('tokens usados sem registro certo ficam por rever, nunca retirados',
      () {
    final aviso = resumoRetiradaPtBr({
      'estado': 'retirado',
      'tokens_premio': 2000,
      'tokens_retirados': 1000,
      'tokens_retirados_agora': 1000,
      'tokens_gastos': 0,
      'tokens_devolucao_possivel': 0,
      'tokens_por_rever': 1000,
      'tokens_expirados': 0,
    });
    expect(
        aviso,
        'Prêmio retirado: saíram 1000 tokens agora. Retirados 1000 · Gastos 0 · Por rever à mão 1000 (de 2000 tokens do prêmio). '
        '1000 tokens foram usados sem registro certo (app antiga): não dá para saber o que é do prêmio, então nada disso foi retirado. Confira à mão.');
  });

  test('retirar de novo sem nada novo: nada para retirar, com as contas', () {
    expect(
        resumoRetiradaPtBr({
          'estado': 'nada_a_retirar',
          'tokens_premio': 2000,
          'tokens_retirados': 2000,
          'tokens_retirados_agora': 0,
          'tokens_gastos': 0,
        }),
        'Nada para retirar agora. Retirados 2000 · Gastos 0 (de 2000 tokens do prêmio).');
    expect(
        resumoRetiradaPtBr({'estado': 'ignorado', 'motivo': 'nao_foi_pago'}),
        'Nada mudou: esse convite não foi pago.');
  });

  testWidgets('Exportar (CSV) leva o funil por pessoa e o que acompanhar',
      (tester) async {
    await abrir(tester);
    await tester.tap(find.byKey(const ValueKey('convite-admin-exportar')));
    await tester.pumpAndSettle();
    final (arquivo, cabecalho, linhas) = exportados.single;
    expect(arquivo, startsWith('bora_convites_funil_'));
    expect(cabecalho.first, 'linha');
    expect(linhas.length, 4);
    expect(linhas[0].take(3), ['pessoa', 'Ana', 'BORA-ANA-1A2B']);
    expect(linhas[1].first, 'revisao');
    expect(linhas.last.first, 'a_retirar');
    expect(linhas.last.last, 'P-77');
    expect(find.textContaining('Exportado: bora_convites_funil_'),
        findsOneWidget);
  });
}
