// Lista de compras do estafeta legível (04/12/2026, missão
// compra-estafeta-legivel) — teste de regressão do pedido REAL 2266f65e
// (Burger King Guarda, não-parceiro, MB Way): o Danilo, ao balcão, via
// "Prémio Bora Todo Dia: Double Che…" e "King Fries (+ Cheddar + Bac…" (faltava
// o "+ Cebola"), o aviso laranja do prémio tapava o produto e o preço do
// prémio dizia "0,00 €". As notas do cliente não estavam na lista.
//
// Também os pedidos reais do McDonald's (02/12, McMenu Big Mac, 7 grupos) e do
// KFC (03/12, Box Meal Coronel, 6 grupos): todas as opções inteiras, uma por
// linha. Ecrã de 360 de largura e letra do sistema a 130 %.
//
// A folha é a VERDADEIRA (listaDeComprasParaTeste); o servidor é um falso em
// memória que responde à RPC estafeta_premios_do_pedido como a migração.
import 'dart:convert';

import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/screens/driver_map_screen.dart';
import 'package:bora_app/services/compra_rascunho_service.dart';
import 'package:bora_app/services/estafeta_premios_service.dart';
import 'package:bora_app/services/talao_nao_parceiro_service.dart';
import 'package:bora_app/utils/premio_checkin_linha.dart';
import 'package:bora_app/widgets/admin/admin_lista_compras_estafeta_section.dart';
import 'package:bora_app/widgets/driver_item_options.dart';
import 'package:bora_app/widgets/driver_linha_compra.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'golden/fabrica_de_fotos.dart';

http.Response _json(Object? corpo, http.Request req) => http.Response(
      jsonEncode(corpo),
      200,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// estafeta_premios_do_pedido do servidor falso: o vale real do pedido
/// 2266f65e (custo 418 = 4,18 €). Fotos, NIF, saco, peso: nada a mostrar.
Future<http.Response> _responder(http.Request req) async {
  if (req.url.path.endsWith('/rpc/estafeta_premios_do_pedido')) {
    return _json([
      {
        'produto_id': 'premio-checkin-bk-double',
        'titulo': 'um Double Cheeseburger do Burger King',
        'quantidade': 1,
        'custo_cents': 418,
      }
    ], req);
  }
  return _json(req.url.path.contains('/rpc/') ? null : [], req);
}

Map<String, dynamic> _base(String id, String loja) => {
      'id': id,
      'status': 'driverAccepted',
      'service_type': 'restaurant',
      'is_partner_store': false,
      'payment_method': 'mbway',
      'price': 20,
      'vendor_name': loja,
      'customer_name': 'Cliente Teste',
      'customer_notes': 'SEM TALHERES\nsem picles e sem mostarda',
      'bag_count': 1,
    };

/// Os itens tal como estão em orders.items do pedido real 2266f65e.
OrderModel _pedidoBurgerKing() => OrderModel.fromSupabase({
      ..._base('2266f65e-teste', 'Burger King'),
      'items': [
        {
          'name': 'Prémio Bora Todo Dia: Double Cheeseburger',
          'price': 0,
          'quantity': 1,
          'basePrice': 0,
          'productId': 'premio-checkin-bk-double',
          'purchaseStatus': 'pending',
          'selected_options': [],
          'selected_options_priced': [],
        },
        {
          'name': 'King Fries (+ Cheddar + Bacon + Cebola)',
          'price': 4.5,
          'quantity': 1,
          'basePrice': 3.91,
          'productId': 'bk-9fb2e2b0-42c6-44a0-8287-de5bd062322b',
          'purchaseStatus': 'pending',
          'selected_options': [],
          'selected_options_priced': [],
        },
      ],
    });

/// McMenu Big Mac do pedido real bc3eba3d (McDonald's, 02/12).
OrderModel _pedidoMcDonalds() => OrderModel.fromSupabase({
      ..._base('bc3eba3d-teste', "McDonald's"),
      'customer_notes': 'SEM TALHERES',
      'items': [
        {
          'name': 'McMenu® Big Mac®',
          'price': 12.03,
          'quantity': 1,
          'basePrice': 6.87,
          'productId': 'mcd-f5cc70bf-0937-487d-9c0c-68b5c605bfd8',
          'purchaseStatus': 'pending',
          'selected_options': [
            {
              'group': 'Selecione o Tamanho',
              'items': ['Médio (Medium)']
            },
            {
              'group': 'Selecione a sua bebida',
              'items': ['Coca-Cola Média']
            },
            {
              'group': 'Selecione o seu acompanhamento',
              'items': ['Batata']
            },
            {
              'group': 'Deseja adicionar um molho?',
              'items': ['Molho Batatas']
            },
            {
              'group': 'Deseja adicionar um complemento?',
              'items': ['Chicken McNuggets® 4']
            },
            {
              'group': 'Deseja adicionar Ketchup?',
              'items': ['Sem Ketchup']
            },
            {
              'group': 'Sem Big Mac®',
              'items': ['Sem Queijo', 'Sem Pickles', 'Sem Cebola']
            },
          ],
          'selected_options_priced': [
            {
              'group': 'Selecione o Tamanho',
              'items': [
                {'name': 'Médio (Medium)', 'price_add': 0}
              ]
            },
            {
              'group': 'Deseja adicionar um complemento?',
              'items': [
                {'name': 'Chicken McNuggets® 4', 'price_add': 2.64}
              ]
            },
            {
              'group': 'Selecione o seu acompanhamento',
              'items': [
                {'name': 'Batata', 'price_add': 0}
              ]
            },
            {
              'group': 'Sem Big Mac®',
              'items': [
                {'name': 'Sem Pickles', 'price_add': 0},
                {'name': 'Sem Queijo', 'price_add': 0},
                {'name': 'Sem Cebola', 'price_add': 0},
              ]
            },
            {
              'group': 'Deseja adicionar Ketchup?',
              'items': [
                {'name': 'Sem Ketchup', 'price_add': 0}
              ]
            },
            {
              'group': 'Deseja adicionar um molho?',
              'items': [
                {'name': 'Molho Batatas', 'price_add': 0.95}
              ]
            },
            {
              'group': 'Selecione a sua bebida',
              'items': [
                {'name': 'Coca-Cola Média', 'price_add': 0}
              ]
            },
          ],
        },
      ],
    });

/// Box Meal Coronel do pedido real 587bb8b2 (KFC, 03/12).
OrderModel _pedidoKfc() => OrderModel.fromSupabase({
      ..._base('587bb8b2-teste', 'KFC'),
      'customer_notes': 'SEM TALHERES',
      'items': [
        {
          'name': 'Box Meal Coronel',
          'price': 23.54,
          'quantity': 1,
          'basePrice': 10.97,
          'productId': 'kfc-e79f3076-8e3a-4208-8abc-dc96b4f609ea',
          'purchaseStatus': 'pending',
          'selected_options': [
            {
              'group': 'Escolha a Sanduíche',
              'items': ['Coronel Double Zinger (Picante)']
            },
            {
              'group': 'Escolha o acompanhamento',
              'items': ['Kentucky Fries BBQ Bacon']
            },
            {
              'group': 'Escolhe o Complemento',
              'items': ['2 Hotwings']
            },
            {
              'group': 'Escolha a Bebida',
              'items': ['Sumol Ananás Lata 33cl']
            },
            {
              'group': 'Escolha o Molho',
              'items': ['DIP Barbecue']
            },
            {
              'group': 'Ainda tem espaço?',
              'items': ['Extra 4 Hot Wings']
            },
          ],
          'selected_options_priced': [
            {
              'group': 'Escolha o Molho',
              'items': [
                {'name': 'DIP Barbecue', 'price_add': 0}
              ]
            },
            {
              'group': 'Escolha o acompanhamento',
              'items': [
                {'name': 'Kentucky Fries BBQ Bacon', 'price_add': 2.44}
              ]
            },
            {
              'group': 'Ainda tem espaço?',
              'items': [
                {'name': 'Extra 4 Hot Wings', 'price_add': 4.25}
              ]
            },
            {
              'group': 'Escolha a Bebida',
              'items': [
                {'name': 'Sumol Ananás Lata 33cl', 'price_add': 0}
              ]
            },
            {
              'group': 'Escolha a Sanduíche',
              'items': [
                {'name': 'Coronel Double Zinger (Picante)', 'price_add': 2.81}
              ]
            },
            {
              'group': 'Escolhe o Complemento',
              'items': [
                {'name': '2 Hotwings', 'price_add': 0}
              ]
            },
          ],
        },
      ],
    });

/// Abre a folha verdadeira num ecrã de [largura] com a letra do sistema a
/// [escala]. Alguns cartões ficam a carregar contra o servidor falso: uns
/// quantos desenhos chegam (o pumpAndSettle nunca assentaria).
Future<void> _abrir(WidgetTester t, OrderModel pedido,
    {double largura = 360, double escala = 1.3}) async {
  t.view.physicalSize = Size(largura, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    builder: (c, child) => MediaQuery(
      data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(escala)),
      child: child!,
    ),
    home: Scaffold(body: listaDeComprasParaTeste(pedido)),
  ));
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Nenhum texto da linha do produto pode ser cortado (sem "…", sem limite de
/// linhas).
void _semCortes(WidgetTester t) {
  final textos = t.widgetList<Text>(find.descendant(
    of: find.byType(DriverLinhaCompraTexto),
    matching: find.byType(Text),
  ));
  expect(textos, isNotEmpty);
  for (final w in textos) {
    expect(w.maxLines, isNull, reason: 'texto com limite de linhas: $w');
    expect(w.overflow, isNot(TextOverflow.ellipsis),
        reason: 'texto cortado com "…": $w');
  }
  expect(find.textContaining('…'), findsNothing);
}

double _fundo(WidgetTester t, Finder f) => t.getRect(f).bottom;
double _topo(WidgetTester t, Finder f) => t.getRect(f).top;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // Fontes reais (Inter + Roboto): com a Ahem dos testes os textos ficam
    // mais largos e o "cabe/não cabe" deixava de ser o do telemóvel.
    await carregaFonteInter();
    await carregaFontesSdk();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:1',
      anonKey: 'teste',
      debug: false,
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
      httpClient: MockClient((req) async => _responder(req)),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CompraRascunhoService.limparParaTeste();
    CompraRascunhoService.enviarParaTeste =
        (b) async => {'ok': true, 'applied': true, 'seq': b['p_seq']};
    CompraRascunhoService.lerParaTeste =
        (_) async => {'ok': true, 'finalized': false, 'rascunho': null};
  });

  group('nome para o balcão', () {
    test('extras entre parênteses saem um por linha, nenhum perdido', () {
      final n = partirNomeCompra('King Fries (+ Cheddar + Bacon + Cebola)');
      expect(n.base, 'King Fries');
      expect(n.extras, ['+ Cheddar', '+ Bacon', '+ Cebola']);
    });

    test('o prémio perde o prefixo comprido (a etiqueta PRÉMIO diz o resto)',
        () {
      final n = partirNomeCompra('Prémio Bora Todo Dia: Double Cheeseburger');
      expect(n.base, 'Double Cheeseburger');
      expect(n.extras, isEmpty);
      expect(nomeSemPrefixoPremio('Prémio Bora Todo Dia: Whopper'), 'Whopper');
      expect(nomeSemPrefixoPremio('King Fries'), 'King Fries');
    });

    test('parênteses que não são extras ficam no nome', () {
      expect(partirNomeCompra('Coronel Double Zinger (Picante)').base,
          'Coronel Double Zinger (Picante)');
      expect(partirNomeCompra('Abóbora Cabotiá (ao peso)').extras, isEmpty);
      expect(partirNomeCompra('Box Meal Coronel').base, 'Box Meal Coronel');
    });
  });

  testWidgets(
      'pedido real 2266f65e (Burger King): nomes inteiros, "+ Cebola" à vista, '
      'prémio a 4,18 € sem tapar nada, notas do cliente no topo', (t) async {
    await _abrir(t, _pedidoBurgerKing());

    // Notas do cliente: cartão amarelo no topo, antes dos produtos.
    expect(find.text('O cliente pediu:'), findsOneWidget);
    expect(
        find.text('SEM TALHERES\nsem picles e sem mostarda'), findsOneWidget);
    expect(_fundo(t, find.byKey(const Key('notas_cliente_lista'))),
        lessThan(_topo(t, find.byType(DriverLinhaCompraTexto).first)));

    // Nome base em cima e cada extra na sua linha — nenhum perdido.
    expect(find.textContaining('King Fries'), findsOneWidget);
    expect(find.text('+ Cheddar'), findsOneWidget);
    expect(find.text('+ Bacon'), findsOneWidget);
    expect(find.text('+ Cebola'), findsOneWidget);
    // O prémio: nome completo, sem o prefixo, com a etiqueta PRÉMIO.
    expect(find.textContaining('Double Cheeseburger'), findsOneWidget);
    expect(find.textContaining('Prémio Bora Todo Dia'), findsNothing);
    expect(find.text('PRÉMIO'), findsOneWidget);
    // Quantidade à frente e grande.
    expect(find.text('1×'), findsNWidgets(2));
    _semCortes(t);

    // Preço do prémio = o que o estafeta paga no balcão (o vale), não 0,00 €.
    final precoPremio =
        find.byKey(const Key('premio_preco_premio-checkin-bk-double'));
    expect(t.widget<Text>(precoPremio).data, '4,18 €');
    // E o total a pagar na caixa já o conta (3,91 + 4,18).
    expect(t.widget<Text>(find.byKey(const Key('total_a_pagar_na_caixa'))).data,
        endsWith('8,09 €'));

    // O aviso laranja antigo desapareceu; ficou a linha curta por baixo dos
    // botões.
    expect(find.textContaining('a Bora paga-te este valor'), findsNothing);
    expect(find.text(DriverPremioRodape.texto), findsOneWidget);

    // "Não há" continua escondido no prémio: só a batata o tem.
    expect(find.text('Comprado'), findsNWidgets(2));
    expect(find.text('Não há'), findsOneWidget);

    // Os botões ficam SEMPRE por baixo do texto do produto.
    final comprados = find.text('Comprado');
    expect(_fundo(t, find.textContaining('Double Cheeseburger')),
        lessThanOrEqualTo(_topo(t, comprados.at(0))));
    expect(_topo(t, find.text(DriverPremioRodape.texto)),
        greaterThanOrEqualTo(_fundo(t, comprados.at(0))));
    expect(_fundo(t, find.text('+ Cebola')),
        lessThanOrEqualTo(_topo(t, comprados.at(1))));
    expect(_fundo(t, find.text(DriverPremioRodape.texto)),
        lessThanOrEqualTo(_topo(t, find.text('1×').at(1))));
    expect(t.takeException(), isNull);
  });

  for (final largura in [320.0, 360.0]) {
    testWidgets(
        "McMenu Big Mac (McDonald's, 7 grupos): todas as opções inteiras, uma "
        'por linha — ecrã $largura, letra a 130 %', (t) async {
      await _abrir(t, _pedidoMcDonalds(), largura: largura);
      expect(find.textContaining('McMenu® Big Mac®'), findsOneWidget);
      for (final linha in [
        'Selecione o Tamanho: Médio (Medium)',
        'Deseja adicionar um complemento?: Chicken McNuggets® 4',
        'Selecione o seu acompanhamento: Batata',
        'Sem Big Mac®: Sem Pickles, Sem Queijo, Sem Cebola',
        'Deseja adicionar Ketchup?: Sem Ketchup',
        'Deseja adicionar um molho?: Molho Batatas',
        // 20/12/2026 (fecho-20-12): num menu com tamanho a bebida vai sem tamanho.
        'Selecione a sua bebida: Coca-Cola',
      ]) {
        expect(find.textContaining(linha), findsOneWidget, reason: linha);
      }
      expect(find.textContaining('Coca-Cola Média'), findsNothing);
      final opcoesW = t.widget<Text>(find.descendant(
          of: find.byType(DriverItemOptions), matching: find.byType(Text)));
      // 14/12/2026: Text.rich (cores) — o texto inteiro vem do TextSpan.
      final opcoes = opcoesW.data ?? opcoesW.textSpan!.toPlainText();
      expect(opcoes.split('\n'), hasLength(7));
      _semCortes(t);
      expect(_fundo(t, find.byType(DriverItemOptions)),
          lessThanOrEqualTo(_topo(t, find.text('Comprado'))));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets(
      'Box Meal Coronel (KFC, 6 grupos): todas as opções inteiras, uma por '
      'linha — ecrã 360, letra a 130 %', (t) async {
    await _abrir(t, _pedidoKfc());
    expect(find.textContaining('Box Meal Coronel'), findsOneWidget);
    for (final linha in [
      'Escolha o Molho: DIP Barbecue',
      'Escolha o acompanhamento: Kentucky Fries BBQ Bacon',
      'Ainda tem espaço?: Extra 4 Hot Wings',
      'Escolha a Bebida: Sumol Ananás Lata 33cl',
      'Escolha a Sanduíche: Coronel Double Zinger (Picante)',
      'Escolhe o Complemento: 2 Hotwings',
    ]) {
      expect(find.textContaining(linha), findsOneWidget, reason: linha);
    }
    _semCortes(t);
    expect(_fundo(t, find.byType(DriverItemOptions)),
        lessThanOrEqualTo(_topo(t, find.text('Comprado'))));
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'painel admin (Bloco D): a mesma lista que o entregador vê, com o '
      'reembolso do talão', (t) async {
    t.view.physicalSize = const Size(900, 1600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final pedido = _pedidoBurgerKing();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: AdminListaComprasEstafetaSection(
            orderId: pedido.id,
            items: [for (final i in pedido.items) i.toJson()],
            notas: pedido.customerNotes,
            carregar: false,
          ),
        ),
      ),
    ));
    expect(find.text('Lista de compras (igual ao que o entregador vê)'),
        findsOneWidget);
    expect(find.text('O cliente pediu:'), findsOneWidget);
    expect(find.text('+ Cebola'), findsOneWidget);
    expect(find.textContaining('Double Cheeseburger'), findsOneWidget);
    expect(find.text('PRÉMIO'), findsOneWidget);
    expect(find.text('custo no balcão'), findsOneWidget);
    expect(find.text('Reembolso do talão ao entregador'), findsOneWidget);
    _semCortes(t);
    expect(t.takeException(), isNull);
    expect(estadoReembolsoAdmin('pending_admin'),
        'a pagar ao entregador (aguardando o admin)');
    expect(estadoReembolsoAdmin(null), 'sem talão ainda');
  });

  testWidgets('sem notas do cliente não aparece cartão nenhum', (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: DriverNotasClienteCartao(notas: '  '))));
    expect(find.text('O cliente pediu:'), findsNothing);
  });

  testWidgets('depois do talão: "A Bora devolve-te 8,09 €" em grande',
      (t) async {
    await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: AvisoBoraDevolve(cents: 809))));
    expect(find.text('8,09 €'), findsOneWidget);
    expect(find.text('no acerto da semana.'), findsOneWidget);
  });

  test('custo do prémio vem da RPC (custo × quantidade, somado por produto)',
      () {
    expect(
        EstafetaPremiosService.custosDasLinhas([
          {
            'produto_id': 'premio-checkin-bk-double',
            'custo_cents': 418,
            'quantidade': 1
          },
          {
            'produto_id': 'premio-checkin-whopper',
            'custo_cents': 500,
            'quantidade': 2
          },
          {
            'produto_id': 'premio-checkin-whopper',
            'custo_cents': 500,
            'quantidade': 1
          },
        ]),
        {'premio-checkin-bk-double': 418, 'premio-checkin-whopper': 1500});
    expect(EstafetaPremiosService.custosDasLinhas(null), isEmpty);
  });

  test('reembolso só aparece quando está "a receber" (pending_admin)', () {
    expect(
        TalaoNaoParceiroService.reembolsoDaLinha({
          'reimbursement_status': 'pending_admin',
          'reimbursement_amount_cents': 809,
        }),
        809);
    // Dinheiro sem prémio: liquidado com o dinheiro do cliente — nada a devolver.
    expect(
        TalaoNaoParceiroService.reembolsoDaLinha({
          'reimbursement_status': 'cash_settled',
          'reimbursement_amount_cents': 1250,
        }),
        isNull);
    expect(TalaoNaoParceiroService.reembolsoDaLinha(null), isNull);
  });
}
