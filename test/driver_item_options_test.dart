// BUG-OPCOES-ESTAFETA (2026-09-20) — teste de regressão do pedido REAL
// 9cba3644-5733-4fe4-9898-d24b896ff3f9 (McDonald's, McMenu Big Mac).
//
// A cliente escolheu: Médio · Coca-Cola Média · Batata · Chicken McNuggets 4 ·
// sem molho · sem ketchup · Big Mac sem pickles · Big Mac sem cebola. Tudo
// isso está gravado em orders.items (selected_options + selected_options_priced)
// mas o estafeta NÃO via nada: a lista de compras reconstruía o CartItem sem
// as opções (driver_map_screen._showShoppingListSheet).
//
// Este teste prova o caminho COMPLETO até à apresentação ao estafeta:
//   DB (row Supabase) → OrderModel.fromSupabase → CartItem.fromJson
//   → copyOrderItemsForDriverSheet (a cópia que a sheet usa)
//   → DriverItemOptions (o widget que a sheet renderiza).
//
// Grupos conforme os reais do McMenu Big Mac no catálogo (relatório
// FASE2_OPCOES_GLOVO_2026_06_09.md): Tamanho · Bebida · Acompanhamento ·
// Molho · Complemento · Ketchup · Sem Big Mac.
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/services/weight_portions.dart';
import 'package:bora_app/widgets/driver_item_options.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/models/product_option.dart';

/// Row equivalente à do pedido real 9cba3644: restaurante não-parceiro
/// (McDonald's), cash, um McMenu Big Mac com TODAS as escolhas da cliente
/// nos dois formatos que a DB grava.
Map<String, dynamic> _mcOrderRow() => {
      'id': '9cba3644-5733-4fe4-9898-d24b896ff3f9',
      'status': 'driverAccepted',
      'service_type': 'restaurant',
      'order_type': 'nonPartnerPurchase',
      'payment_method': 'cash',
      'price': 12.90,
      'vendor_name': "McDonald's",
      'is_partner_store': false,
      'items': [
        {
          'productId': '5a4f2567-c7ce-40a6-b720-67cd19317894',
          'name': 'McMenu Big Mac',
          'price': 12.90,
          'quantity': 1,
          'purchaseStatus': 'pending',
          'basePrice': 11.22,
          'selected_options': [
            {'group': 'Tamanho', 'items': ['Médio']},
            {'group': 'Bebida', 'items': ['Coca-Cola Média']},
            {'group': 'Acompanhamento', 'items': ['Batata']},
            {'group': 'Molho', 'items': ['Sem molho']},
            {'group': 'Complemento', 'items': ['Chicken McNuggets 4']},
            {'group': 'Ketchup', 'items': ['Sem ketchup']},
            {
              'group': 'Sem Big Mac',
              'items': ['Sem pickles', 'Sem cebola'],
            },
          ],
          'selected_options_priced': [
            {
              'group': 'Tamanho',
              'items': [
                {'name': 'Médio', 'price_add': 0},
              ]
            },
            {
              'group': 'Bebida',
              'items': [
                {'name': 'Coca-Cola Média', 'price_add': 0},
              ]
            },
            {
              'group': 'Acompanhamento',
              'items': [
                {'name': 'Batata', 'price_add': 0},
              ]
            },
            {
              'group': 'Molho',
              'items': [
                {'name': 'Sem molho', 'price_add': 0},
              ]
            },
            {
              'group': 'Complemento',
              'items': [
                {'name': 'Chicken McNuggets 4', 'price_add': 2.30},
              ]
            },
            {
              'group': 'Ketchup',
              'items': [
                {'name': 'Sem ketchup', 'price_add': 0},
              ]
            },
            {
              'group': 'Sem Big Mac',
              'items': [
                {'name': 'Sem pickles', 'price_add': 0},
                {'name': 'Sem cebola', 'price_add': 0},
              ]
            },
          ],
        },
      ],
    };

void main() {
  test(
      'DB → modelo: as escolhas do pedido 9cba3644 chegam inteiras ao OrderModel',
      () {
    final order = OrderModel.fromSupabase(_mcOrderRow());
    expect(order.items, hasLength(1));
    final item = order.items.single;

    expect(item.name, 'McMenu Big Mac');
    expect(item.basePrice, 11.22);

    // selected_options (escolhas puras do checkout)
    final grupos = item.selectedOptions.map((o) => o.group).toList();
    expect(grupos, [
      'Tamanho',
      'Bebida',
      'Acompanhamento',
      'Molho',
      'Complemento',
      'Ketchup',
      'Sem Big Mac',
    ]);
    expect(
        item.selectedOptions.firstWhere((o) => o.group == 'Bebida').items,
        ['Coca-Cola Média']);
    expect(
        item.selectedOptions
            .firstWhere((o) => o.group == 'Sem Big Mac')
            .items,
        ['Sem pickles', 'Sem cebola']);

    // selected_options_priced (versão do servidor com preço)
    expect(item.selectedOptionsPriced, hasLength(7));

    // SEM DUPLICAÇÃO: displayOptions prefere a versão com preço do servidor
    // e nunca junta as duas (7 grupos, não 14).
    expect(item.displayOptions, hasLength(7));
    expect(item.displayOptions, same(item.selectedOptionsPriced));
  });

  test(
      'REGRESSÃO: a cópia da lista de compras preserva as opções e o basePrice '
      '(o bug de 2026-09-20 descartava-as aqui)', () {
    final order = OrderModel.fromSupabase(_mcOrderRow());
    final sheetItems = copyOrderItemsForDriverSheet(order.items);
    final sheetItem = sheetItems.single;

    // As escolhas sobrevivem à cópia defensiva que a sheet recebe.
    expect(sheetItem.displayOptions, hasLength(7));
    expect(sheetItem.basePrice, 11.22);
    expect(
        sheetItem.displayOptions
            .firstWhere((o) => o.group == 'Complemento')
            .items,
        ['Chicken McNuggets 4 (+2,30 €)']);
    expect(
        sheetItem.displayOptions.firstWhere((o) => o.group == 'Molho').items,
        ['Sem molho']);
    expect(
        sheetItem.displayOptions
            .firstWhere((o) => o.group == 'Sem Big Mac')
            .items,
        ['Sem pickles', 'Sem cebola']);

    // A cópia é defensiva: marcar comprado na sheet não mexe no pedido.
    sheetItem.purchaseStatus = 'bought';
    expect(order.items.single.purchaseStatus, 'pending');
    expect(identical(sheetItem, order.items.single), isFalse);
  });

  testWidgets(
      'apresentação ao estafeta: o McMenu Big Mac mostra tamanho, bebida, '
      'acompanhamento, complemento, molhos e remoções', (tester) async {
    final order = OrderModel.fromSupabase(_mcOrderRow());
    final sheetItem = copyOrderItemsForDriverSheet(order.items).single;

    // A MESMA disposição da lista de compras: nome em cima, opções por baixo.
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${WeightPortions.displayName(sheetItem)} × ${sheetItem.quantity}',
              ),
              DriverItemOptions(item: sheetItem),
            ],
          ),
        ),
      ),
    ));

    expect(find.text('McMenu Big Mac × 1'), findsOneWidget);
    expect(find.textContaining('Médio'), findsOneWidget);
    // 20/12/2026 (fecho-20-12): num menu com tamanho a bebida vai sem tamanho; o tamanho do menu manda.
    expect(find.textContaining('Coca-Cola'), findsOneWidget);
    expect(find.textContaining('Coca-Cola Média'), findsNothing);
    expect(find.textContaining('Batata'), findsOneWidget);
    expect(
        find.textContaining('Chicken McNuggets 4'),
        findsOneWidget);
    // 29/12/2026 (opcoes-claras): recusas juntas no fim, remoções sem o produto.
    expect(find.textContaining('Não quer'), findsNothing);
    expect(find.textContaining('SEM PICKLES, SEM CEBOLA'), findsOneWidget);
    expect(find.textContaining('Sem Big Mac'), findsNothing);

    // SEM DUPLICAÇÃO no texto renderizado: cada grupo aparece UMA vez
    // (displayOptions não juntou selected_options com selected_options_priced).
    final textoOpcoes = tester.widget<Text>(find.descendant(
      of: find.byType(DriverItemOptions),
      matching: find.byType(Text),
    ));
    // 14/12/2026: Text.rich (cores) — o texto inteiro vem do TextSpan.
    final dados = textoOpcoes.data ?? textoOpcoes.textSpan!.toPlainText();
    for (final grupo in [
      'Médio',
      'Coca-Cola',
      'Batata',
      'McNuggets',
      'SEM PICKLES',
    ]) {
      expect(dados.split(grupo).length - 1, 1,
          reason: '"$grupo" devia aparecer exatamente 1 vez em:\n$dados');
    }
    expect(tester.takeException(), isNull);
  });

  test(
      'sem selected_options_priced cai nas selected_options (pedido antigo '
      'com opções gravadas antes do T1)', () {
    final row = _mcOrderRow();
    (row['items'] as List).single.remove('selected_options_priced');
    final order = OrderModel.fromSupabase(row);
    final item = order.items.single;

    expect(item.selectedOptionsPriced, isEmpty);
    expect(item.displayOptions, hasLength(7));
    expect(
        item.displayOptions
            .firstWhere((o) => o.group == 'Complemento')
            .items,
        ['Chicken McNuggets 4']); // nome puro, sem preço
  });

  testWidgets(
      'pedido ANTIGO sem opções nenhumas: não mostra nada nem parte '
      '(compatibilidade)', (tester) async {
    final order = OrderModel.fromSupabase({
      'id': '00000000-0000-0000-0000-000000000001',
      'status': 'driverAccepted',
      'service_type': 'restaurant',
      'payment_method': 'cash',
      'price': 6.50,
      'vendor_name': "McDonald's",
      'items': [
        {
          'productId': '899e5e6b-7fa0-4a27-a86e-2fe3aa1426f1',
          'name': 'Big Mac',
          'price': 6.50,
          'quantity': 2,
          'purchaseStatus': 'pending',
        },
      ],
    });
    final sheetItem = copyOrderItemsForDriverSheet(order.items).single;

    expect(sheetItem.displayOptions, isEmpty);
    expect(sheetItem.selectedOptionsPriced, isEmpty);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            const Text('Big Mac × 2'),
            DriverItemOptions(item: sheetItem),
          ],
        ),
      ),
    ));
    expect(find.text('Big Mac × 2'), findsOneWidget);
    expect(find.byType(Text).evaluate(), hasLength(1)); // só o nome
    expect(find.textContaining('Tamanho:'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('produto ao peso: a porção vai no nome e NÃO se repete nas '
      'opções', (tester) async {
    final item = CartItem(
      productId: '7c6144bc-421b-44d3-8edb-17bdd5c842d1',
      name: 'Abóbora Cabotiá (ao peso)',
      price: 2.85,
      selectedOptions: const [
        SelectedOption(
            group: 'Escolhe a quantidade', items: ['500 g (meio quilo)']),
        SelectedOption(group: 'Extras', items: ['Sem sal']),
      ],
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${WeightPortions.displayName(item)} × 1'),
              DriverItemOptions(item: item),
            ],
          ),
        ),
      ),
    ));

    expect(
        find.text('Abóbora Cabotiá (ao peso) — 500 g (meio quilo) × 1'),
        findsOneWidget);
    expect(find.textContaining('Escolhe a quantidade:'), findsNothing);
    expect(find.textContaining('SEM SAL'), findsOneWidget);
    expect(find.textContaining('Extras:'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // ── A6 ronda-fecho (2026-09-23): grátis E pagas, juntas ─────────────────

  test('optionsForDriver junta as escolhas grátis com os extras pagos: um '
      'grupo que está nas duas listas entra UMA vez (na versão com preço), '
      'pela ordem do checkout (14/12/2026: já não vão os pagos à frente), a '
      'porção ao peso sai', () {
    final item = CartItem(
      productId: '5a4f2567-c7ce-40a6-b720-67cd19317894',
      name: 'McMenu Big Mac',
      price: 12.90,
      selectedOptions: const [
        SelectedOption(group: 'Molho', items: ['Sem molho']),
        SelectedOption(group: 'Complemento', items: ['Chicken McNuggets 4']),
        SelectedOption(
          group: 'Sem Big Mac',
          items: ['Sem pickles', 'Sem cebola'],
        ),
      ],
      selectedOptionsPriced: const [
        SelectedOption(
          group: 'Complemento',
          items: ['Chicken McNuggets 4 (+2,30 €)'],
        ),
      ],
    );

    // 14/12/2026 (estafeta-nao-se-engana, KFC "vem ao contrário"): a ordem é
    // a do checkout (a do ecrã do produto), não "pagos primeiro".
    final opts = optionsForDriver(item);
    expect(opts.map((o) => o.group), ['Molho', 'Complemento', 'Sem Big Mac']);
    expect(opts[1].items, ['Chicken McNuggets 4 (+2,30 €)']); // com preço
    expect(opts[0].items, ['Sem molho']);
    expect(opts[2].items, ['Sem pickles', 'Sem cebola']);

    // O que o getter partilhado faz (e por isso não serve ao estafeta):
    // só a lista com preço → 1 grupo, "Sem cebola" escondido.
    expect(item.displayOptions, hasLength(1));

    // Porção ao peso nas duas listas: sai das duas (já vai no nome).
    final aoPeso = CartItem(
      productId: '7c6144bc-421b-44d3-8edb-17bdd5c842d1',
      name: 'Abóbora Cabotiá (ao peso)',
      price: 2.85,
      selectedOptions: const [
        SelectedOption(
          group: WeightPortions.kGroupName,
          items: ['500 g (meio quilo)'],
        ),
      ],
      selectedOptionsPriced: const [
        SelectedOption(
          group: WeightPortions.kGroupName,
          items: ['500 g (meio quilo) (+1,43 €)'],
        ),
      ],
    );
    expect(optionsForDriver(aoPeso), isEmpty);
    expect(
      WeightPortions.displayName(aoPeso),
      'Abóbora Cabotiá (ao peso) — 500 g (meio quilo) (+1,43 €)',
    );
  });

  testWidgets(
    'REGRESSÃO: escolhas grátis SÓ em selected_options + extra pago SÓ em '
    'selected_options_priced → o estafeta vê as duas, cada grupo uma vez',
    (tester) async {
      final row = _mcOrderRow();
      final rawItem = (row['items'] as List).single as Map<String, dynamic>;
      // Servidor a gravar com preço SÓ o grupo pago. CartItem.displayOptions
      // (que o histórico do cliente e o painel do parceiro usam) devolve só
      // isto — e escondia ao estafeta "Sem cebola", "Sem molho", a bebida...
      rawItem['selected_options_priced'] = [
        {
          'group': 'Complemento',
          'items': [
            {'name': 'Chicken McNuggets 4', 'price_add': 2.30},
          ],
        },
      ];
      final order = OrderModel.fromSupabase(row);
      final sheetItem = copyOrderItemsForDriverSheet(order.items).single;
      expect(sheetItem.displayOptions, hasLength(1)); // o porquê do bug
      expect(sheetItem.selectedOptions, hasLength(7)); // o que estava gravado

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${WeightPortions.displayName(sheetItem)} × ${sheetItem.quantity}',
                  ),
                  DriverItemOptions(item: sheetItem),
                ],
              ),
            ),
          ),
        ),
      );

      // O extra pago, com o preço cobrado.
      expect(
        find.textContaining('Chicken McNuggets 4'),
        findsOneWidget,
      );
      // As escolhas grátis que displayOptions escondia.
      expect(find.textContaining('Médio'), findsOneWidget);
      // 20/12/2026 (fecho-20-12): num menu com tamanho a bebida vai sem tamanho; o tamanho do menu manda.
    expect(find.textContaining('Coca-Cola'), findsOneWidget);
    expect(find.textContaining('Coca-Cola Média'), findsNothing);
      expect(find.textContaining('Batata'), findsOneWidget);
      expect(find.textContaining('Não quer'), findsNothing);
      expect(find.textContaining('SEM PICKLES, SEM CEBOLA'), findsOneWidget);

      // Cada grupo UMA vez — o "Complemento" que está nas duas listas não se
      // repete, e o nome puro (sem preço) não aparece uma 2.ª vez.
      final textoW = tester.widget<Text>(
        find.descendant(
          of: find.byType(DriverItemOptions),
          matching: find.byType(Text),
        ),
      );
      // 14/12/2026: Text.rich (cores) — o texto inteiro vem do TextSpan.
      final dados = textoW.data ?? textoW.textSpan!.toPlainText();
      for (final grupo in [
        'Médio',
        'Coca-Cola',
        'Batata',
        'McNuggets',
        'SEM PICKLES',
      ]) {
        expect(
          dados.split(grupo).length - 1,
          1,
          reason: '"$grupo" devia aparecer exatamente 1 vez em:\n$dados',
        );
      }
      expect(
        dados.split('Chicken McNuggets 4').length - 1,
        1,
        reason: 'o complemento pago não pode repetir-se sem preço:\n$dados',
      );
      expect(tester.takeException(), isNull);
    },
  );

  // ── 14/12/2026 (estafeta-nao-se-engana, B2): a ordem do quiosque ────────

  CartItem boxMealKfc() => CartItem(
        productId: 'kfc-box-meal-coronel',
        name: 'Box Meal Coronel',
        price: 11.50,
        // Como o servidor grava: os pagos numa lista, os grátis noutra.
        selectedOptions: const [
          SelectedOption(group: 'Escolha o Molho', items: ['DIP Barbecue']),
          SelectedOption(
              group: 'Escolha o acompanhamento',
              items: ['Kentucky Fries BBQ Bacon']),
          SelectedOption(
              group: 'Escolha a Sanduíche',
              items: ['Coronel Double Zinger (Picante)']),
          SelectedOption(group: 'Escolhe o Complemento', items: ['2 Hotwings']),
          SelectedOption(
              group: 'Desejas adicionar talheres ao pedido?',
              items: ['Não, obrigado']),
        ],
        selectedOptionsPriced: const [
          SelectedOption(
              group: 'Escolha a Bebida', items: ['Sumol Ananás Lata 33cl']),
          SelectedOption(
              group: 'Ainda tem espaço?', items: ['Extra 4 Hot Wings (+2,50 €)']),
        ],
      );

  const ordemKfc = <String, int>{
    'Escolha a Sanduíche': 0,
    'Escolha os Ingredientes Extra (não se fazem trocas de ingredientes)': 1,
    'Escolha o acompanhamento': 2,
    'Escolha a Bebida': 3,
    'Escolhe o Complemento': 4,
    'Escolha o Molho': 5,
    'Ainda tem espaço?': 6,
    'Pretende uma sobremesa?': 7,
    'Desejas adicionar talheres ao pedido?': 8,
  };

  test('B2: com a ordem do catálogo, a Box Meal sai pela ordem do quiosque', () {
    final opts = optionsForDriver(boxMealKfc(), ordemGrupos: ordemKfc);
    expect(opts.map((o) => o.group), [
      'Escolha a Sanduíche',
      'Escolha o acompanhamento',
      'Escolha a Bebida',
      'Escolhe o Complemento',
      'Escolha o Molho',
      'Ainda tem espaço?',
      'Desejas adicionar talheres ao pedido?',
    ]);
    // Cada grupo uma vez e, nos que têm preço, a versão com preço.
    expect(opts.where((o) => o.group == 'Ainda tem espaço?').single.items,
        ['Extra 4 Hot Wings (+2,50 €)']);
  });

  test('B2: grupos que não estão no catálogo vão para o fim; o Tamanho vai '
      'sempre em primeiro', () {
    final item = CartItem(
      productId: 'mc-menu',
      name: 'McMenu Big Mac',
      price: 9.0,
      selectedOptions: const [
        SelectedOption(group: 'Grupo antigo', items: ['X']),
        SelectedOption(group: 'Selecione a sua bebida', items: ['Coca-Cola']),
        SelectedOption(group: 'Selecione o Tamanho', items: ['Médio (Medium)']),
        SelectedOption(group: 'Selecione o seu acompanhamento', items: ['Batata']),
      ],
    );
    final opts = optionsForDriver(item, ordemGrupos: const {
      'Selecione o seu acompanhamento': 2,
      'Selecione a sua bebida': 3,
      'Selecione o Tamanho': 9, // mesmo mal arrumado no catálogo, vai à frente
    });
    expect(opts.map((o) => o.group), [
      'Selecione o Tamanho',
      'Selecione o seu acompanhamento',
      'Selecione a sua bebida',
      'Grupo antigo',
    ]);
    // Sem catálogo: Tamanho à frente e o resto pela ordem do checkout.
    expect(optionsForDriver(item).map((o) => o.group), [
      'Selecione o Tamanho',
      'Grupo antigo',
      'Selecione a sua bebida',
      'Selecione o seu acompanhamento',
    ]);
  });

  testWidgets('B2: só o que é para pegar, uma coisa por linha; "Não, obrigado" '
      'não aparece', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DriverItemOptions(item: boxMealKfc(), ordemGrupos: ordemKfc),
      ),
    ));
    final t = tester.widget<Text>(find.descendant(
        of: find.byType(DriverItemOptions), matching: find.byType(Text)));
    final linhas = t.textSpan!.toPlainText().split('\n');
    expect(linhas, [
      'Coronel Double Zinger (Picante)',
      'Kentucky Fries BBQ Bacon',
      'Sumol Ananás Lata 33cl',
      '2 Hotwings',
      'DIP Barbecue',
      '+ 4 Hot Wings',
    ]);
    // 01/01/2027: o que não se pede não se mostra; letra grande.
    expect(t.textSpan!.toPlainText(), isNot(contains('talheres')));
    expect(t.style!.fontSize, greaterThanOrEqualTo(16));
    expect(ehRemocao('Sem pickles'), isTrue);
    expect(ehRemocao('Semente'), isFalse);
    expect(ehRespostaNao('Não'), isTrue);
    expect(ehRespostaNao('Não, obrigado'), isTrue);
    expect(ehRespostaNao('Não sei'), isFalse);
  });

  testWidgets('B2: remoção "Sem …" a vermelho e um só grupo sem número',
      (tester) async {
    final item = CartItem(
      productId: 'bk-whopper',
      name: 'Whopper',
      price: 6.0,
      selectedOptions: const [
        SelectedOption(
            group: 'Remover ingredientes Whopper®',
            items: ['Sem cebola', 'Sem picles']),
      ],
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: DriverItemOptions(item: item)),
    ));
    final t = tester.widget<Text>(find.descendant(
        of: find.byType(DriverItemOptions), matching: find.byType(Text)));
    expect(t.textSpan!.toPlainText(),
        'SEM CEBOLA, SEM PICLES');
    TextStyle? cebola;
    t.textSpan!.visitChildren((s) {
      if (s is TextSpan && s.text == 'SEM CEBOLA, SEM PICLES') cebola = s.style;
      return cebola == null;
    });
    expect(cebola!.color, const Color(0xFFB91C1C));
  });

  // ── 01/01/2027: pedido real 640d4fbc (McDonald's) ───────────────────────
  CartItem mc(String nome, List<(String, String)> ops) => CartItem(
        productId: 'mcd-640d4fbc',
        name: nome,
        price: 7.9,
        selectedOptions: [
          for (final (g, e) in ops) SelectedOption(group: g, items: [e]),
        ],
      );
  List<String> pegar(CartItem i, {bool visivel = true}) =>
      linhasParaPegar(i, tamanhoJaVisivel: visivel)
          .map((l) => l.texto)
          .toList();

  test('pedido 640d4fbc: cada produto diz só o que é para pegar', () {
    final bigMac = mc('McMenu® Big Mac®', const [
      ('Selecione o Tamanho', 'Médio (Medium)'),
      ('Selecione o seu acompanhamento', 'Batata'),
      ('Selecione a sua bebida', 'Sumol Ananás Médio'),
      ('Deseja adicionar um molho?', 'Sem molho'),
      ('Deseja adicionar um complemento?', 'Não, obrigado!'),
      ('Deseja adicionar Ketchup?', 'Sem Ketchup'),
      ('Sem Big Mac®', 'Sem Cebola'),
    ]);
    expect(avisoTamanhoMenu(bigMac), 'MÉDIO');
    expect(pegar(bigMac), ['Batata', 'Sumol Ananás', 'SEM CEBOLA']);
    expect(
        pegar(mc('Happy Meal® Cheeseburger', const [
          ('Selecione o seu acompanhamento', 'Batata Pequena'),
          ('Selecione a sua bebida', 'Um Bongo 8 Frutos'),
          ('Deseja adicionar uma sobremesa?', 'Não, obrigado!'),
          ('Selecione a sua oferta', 'Brinquedo'),
          ('Deseja adicionar Ketchup?', 'Sem Ketchup'),
        ])),
        ['Batata Pequena', 'Um Bongo 8 Frutos', 'Brinquedo']);
    expect(
        pegar(mc('Chicken Wings 6',
            const [('Deseja adicionar um molho?', 'Sem molho')])),
        isEmpty);
    expect(
        pegar(mc('10 Chicken McNuggets®',
            const [('Deseja adicionar um molho?', 'Molho Maionese e Alho')])),
        ['Molho Maionese e Alho']);
  });

  test('o nome do grupo só fica quando a escolha sozinha não se percebe', () {
    List<String> uma(String g, String e, {bool visivel = true}) =>
        pegar(mc('X', [(g, e)]), visivel: visivel);
    expect(uma('Trocar o pão', 'Bolo do caco'), ['Trocar o pão: Bolo do caco']);
    expect(uma('Deseja adicionar talheres ao pedido?', 'Sim'),
        ['Talheres: Sim']);
    expect(uma('Molho', 'Extra picante'), ['Molho: Extra picante']);
    expect(uma('Alergia a amendoim?', 'Sem amendoim'), ['SEM AMENDOIM']);
    expect(uma('Deseja remover a cebola?', 'Sim').single.toUpperCase(),
        'REMOVER A CEBOLA: SIM');
    expect(uma('Tasa SDR PT', 'Tasa SDR PT'), isEmpty);
    // O tamanho nunca se perde.
    expect(uma('Tamanho', 'Familiar'), ['Familiar']);
    expect(uma('Tamanho', 'Média (18 peças)'), ['Média (18 peças)']);
    expect(uma('Tamanho', 'Grande', visivel: false), ['Grande']);
    expect(uma('Tamanho', 'Grande'), isEmpty);
    expect(uma('Tamanho da bebida', 'Grande'), ['Tamanho da bebida: Grande']);
  });
}
