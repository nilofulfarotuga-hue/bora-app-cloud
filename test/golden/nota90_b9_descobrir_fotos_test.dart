// nota-90-2026-12-05, bloco B9 "Descobrir": fotos em memória (sem emulador).
// A secção da página inicial, a coleção aberta e a lista pronta com o mercado
// escolhido, nos 3 tamanhos de ecrã, e em inglês no ecrã mais pequeno. Qualquer
// estouro (texto cortado, botão fora do ecrã) faz o teste falhar sozinho.
import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/descobrir.dart';
import 'package:bora_app/models/partner_product.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/screens/admin/admin_descobrir_screen.dart';
import 'package:bora_app/screens/client/descobrir/colecao_lojas_screen.dart';
import 'package:bora_app/screens/client/descobrir/lista_pronta_screen.dart';
import 'package:bora_app/services/admin_descobrir_service.dart';
import 'package:bora_app/services/descobrir_service.dart';
import 'package:bora_app/widgets/bora/bora_accent_button.dart';
import 'package:bora_app/widgets/home/descobrir_secao.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fabrica_de_fotos.dart';

RestaurantModel loja(String id, String nome, String tipo, double? nota,
        {BusinessCategory categoria = BusinessCategory.restaurant}) =>
    RestaurantModel(
      id: id,
      name: nome,
      phone: '',
      address: '',
      email: '',
      photoUrl: '',
      cuisineType: tipo,
      isPartner: categoria == BusinessCategory.restaurant,
      category: categoria,
      avgRating: nota,
    );

final asLojas = [
  loja('boom', 'Boom Burger', 'Hambúrgueres', 4.8),
  loja('fuku', 'Fuku Sushi', 'Sushi', 4.2),
  loja('goola', 'Goola Açaí', 'Açaí e sobremesas', 4.6),
  loja('sabores', 'Sabores do Brasil', 'Comida brasileira', 5.0),
  loja('pizzaria', 'Pizzaria Central', 'Pizzas e massas', null),
];
final continente = loja('continente-guarda', 'Continente', '', null,
    categoria: BusinessCategory.supermarket);
final pingoDoce = loja('pingodoce-guarda', 'Pingo Doce', '', null,
    categoria: BusinessCategory.supermarket);
final intermarche = loja('intermarche-guarda', 'Intermarché', '', null,
    categoria: BusinessCategory.supermarket);

const asColecoes = [
  ColecaoLojas(
      colecao: ColecaoDescobrir.aBombarHoje,
      janelaHoras: 72,
      lojaIds: ['boom', 'fuku', 'goola', 'sabores']),
  ColecaoLojas(
      colecao: ColecaoDescobrir.bemAvaliados,
      lojaIds: ['boom', 'sabores', 'goola']),
  ColecaoLojas(
      colecao: ColecaoDescobrir.osDaTerra,
      lojaIds: ['boom', 'fuku', 'sabores', 'goola', 'pizzaria']),
];

const pequenoAlmoco = ListaPronta(
  slug: 'pequeno-almoco',
  titulo: 'Pequeno-almoço',
  descricao: 'O básico para começar bem o dia.',
  icone: 'cafe',
  itens: [
    ItemListaPronta(nome: 'Leite', pesquisa: 'leite meio gordo', unidades: 2),
    ItemListaPronta(nome: 'Pão de forma', pesquisa: 'pão de forma'),
    ItemListaPronta(nome: 'Fiambre', pesquisa: 'fiambre fatiado'),
    ItemListaPronta(nome: 'Sumo de laranja', pesquisa: 'sumo de laranja'),
  ],
);
const churrasco = ListaPronta(
  slug: 'churrasco-de-domingo',
  titulo: 'Churrasco de domingo',
  descricao: 'Carne, pão e acompanhamentos para a brasa.',
  icone: 'brasa',
  itens: [ItemListaPronta(nome: 'Entrecosto', pesquisa: 'entrecosto')],
);

PartnerProduct? parse(Map<String, dynamic> m) => PartnerProduct(
      id: '${m['id']}',
      restaurantId: 'continente-guarda',
      name: '${m['name']}',
      description: '',
      price: (m['price'] as num).toDouble(),
      photoUrl: '',
      isAvailable: true,
    );

class FonteFalsa implements DescobrirFonte {
  @override
  Future<bool> ligado() async => true;
  @override
  Future<List<ColecaoLojas>> colecoes() async => asColecoes;
  @override
  Future<List<ListaPronta>> listas() async => const [pequenoAlmoco, churrasco];
  @override
  Future<ListaResolvida> resolver(String slug, String restaurantId,
          PartnerProduct? Function(Map<String, dynamic>) produto) async =>
      ListaResolvida.fromJson({
        'ok': true,
        'itens': [
          {
            'nome': 'Leite',
            'unidades': 2,
            'opcoes': [
              {
                'id': 'l1',
                'name': 'Leite Meio Gordo Fresco Vigor',
                'price': 1.99
              },
              {
                'id': 'l2',
                'name': 'Leite Meio Gordo Mimosa 1 L',
                'price': 0.95
              },
            ],
          },
          {
            'nome': 'Pão de forma',
            'unidades': 1,
            'opcoes': [
              {
                'id': 'p1',
                'name': 'Pão de Forma Shape com Côdea Continente',
                'price': 2.99,
              },
            ],
          },
          {'nome': 'Fiambre', 'unidades': 1, 'opcoes': []},
          {
            'nome': 'Sumo de laranja',
            'unidades': 1,
            'opcoes': [
              {'id': 's1', 'name': 'Sumo Laranja Capri-Sun', 'price': 6.9},
            ],
          },
        ],
      }, produto);
}

class FonteAdminFalsa implements AdminDescobrirFonte {
  @override
  Future<bool?> ligado() async => true;
  @override
  Future<void> definirLigado(bool valor) async {}
  @override
  Future<Map<String, dynamic>> config() async => {
        'minimo_lojas': 3,
        'para_o_frio': {
          'ligada': false,
          'termos': ['sopa', 'caldo', 'canja'],
        },
      };
  @override
  Future<void> gravarConfig(Map<String, dynamic> config) async {}
  @override
  Future<List<ColecaoLojas>> colecoes() async => const [
        ...asColecoes,
        ColecaoLojas(
            colecao: ColecaoDescobrir.baratosEBons,
            lojaIds: ['goola', 'boom'],
            visivel: false),
        ColecaoLojas(
            colecao: ColecaoDescobrir.paraOFrio,
            lojaIds: ['pizzaria', 'fuku', 'sabores'],
            ligada: false,
            visivel: false),
      ];
  @override
  Future<List<LojaDaTerraAdmin>> lojas() async => [
        for (final l in asLojas)
          LojaDaTerraAdmin(id: l.id, nome: l.name, daTerra: true),
        const LojaDaTerraAdmin(id: 'mc', nome: 'McDonald\'s', daTerra: false),
      ];
  @override
  Future<void> marcarDaTerra(String restaurantId, bool daTerra) async {}
  @override
  Future<List<ListaPronta>> listas() async => const [pequenoAlmoco, churrasco];
  @override
  Future<void> gravarLista(ListaPronta lista) async {}
}

Widget secao() => Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: DescobrirSecao(
          fonte: FonteFalsa(),
          lojas: asLojas,
          aoAbrirColecao: (_) {},
          aoAbrirLista: (_) {},
        ),
      ),
    );

Widget lista() => ListaProntaScreen(
      lista: pequenoAlmoco,
      fonte: FonteFalsa(),
      mercados: [continente, pingoDoce, intermarche],
      produto: parse,
      temOpcoes: (_) => false,
      encher: (_, __, ___) async => true,
    );

Future<void> escolheContinente(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('lista_mercado_continente-guarda')));
  await tester.pump();
}

void main() {
  setUpAll(() async {
    await carregaFonteInter();
    await carregaFontesSdk();
  });

  for (final t in kTamanhos) {
    testWidgets('secção Descobrir sem estourar em ${t.$1}', (tester) async {
      await fotografaTela(tester,
          nome: 'nota90_b9_descobrir_secao', tamanho: t, tela: secao());
      expect(find.byKey(const Key('descobrir_secao')), findsOneWidget);
      expect(find.byType(BoraAccentButton), findsNothing,
          reason: 'a secção não leva laranja: a home já tem o seu');
    });

    testWidgets('lista pronta com o mercado escolhido em ${t.$1}',
        (tester) async {
      await fotografaTela(tester,
          nome: 'nota90_b9_lista_pronta',
          tamanho: t,
          tela: lista(),
          interagir: escolheContinente);
      expect(
          find.byKey(const Key('lista_por_tudo_no_carrinho')), findsOneWidget);
      expect(find.byType(BoraAccentButton), findsOneWidget,
          reason: 'um só laranja no ecrã');
    });
  }

  testWidgets('lista pronta antes de escolher o mercado (pequeno)',
      (tester) async {
    await fotografaTela(tester,
        nome: 'nota90_b9_lista_pronta_inicio',
        tamanho: ('pequeno', kEcraPequeno),
        tela: lista());
    expect(find.text('2 × Leite'), findsOneWidget);
    expect(find.byType(BoraAccentButton), findsNothing);
  });

  testWidgets('coleção aberta: lojas pela ordem, sem laranja (pequeno)',
      (tester) async {
    await fotografaTela(tester,
        nome: 'nota90_b9_colecao',
        tamanho: ('pequeno', kEcraPequeno),
        tela: ColecaoLojasScreen(
          colecao: asColecoes.first,
          lojas: lojasDaColecao(asColecoes.first, asLojas),
          aoAbrirLoja: (_) {},
        ));
    expect(find.text('A bombar esta semana'), findsOneWidget);
    expect(find.byType(BoraAccentButton), findsNothing);
  });

  group('em inglês', () {
    setUp(() => BoraLang.notifier.value = AppLang.en);
    tearDown(() => BoraLang.notifier.value = AppLang.pt);

    testWidgets('secção em inglês cabe em 320 px', (tester) async {
      await fotografaTela(tester,
          nome: 'en_nota90_b9_descobrir_secao',
          tamanho: ('pequeno', kEcraPequeno),
          tela: secao());
      expect(find.text('Discover'), findsOneWidget);
      expect(find.text('Trending this week'), findsOneWidget);
      expect(find.text('Breakfast'), findsOneWidget);
    });

    testWidgets('lista pronta em inglês cabe em 320 px', (tester) async {
      await fotografaTela(tester,
          nome: 'en_nota90_b9_lista_pronta',
          tamanho: ('pequeno', kEcraPequeno),
          tela: lista(),
          interagir: escolheContinente);
      expect(find.text('Add everything to the cart'), findsOneWidget);
      expect(find.text('2 × Milk'), findsOneWidget);
    });
  });

  testWidgets('painel admin: aba Coleções sem estourar', (tester) async {
    await fotografaTela(tester,
        nome: 'nota90_b9_admin_descobrir',
        tamanho: ('painel', const Size(1100, 2000)),
        tela: AdminDescobrirScreen(fonte: FonteAdminFalsa()));
    expect(find.byKey(const Key('descobrir_interruptor')), findsOneWidget);
    expect(
        find.byKey(const Key('colecao_poucas_baratos_e_bons')), findsOneWidget);
  });

  testWidgets('painel admin no telemóvel: aba Listas prontas', (tester) async {
    await fotografaTela(tester,
        nome: 'nota90_b9_admin_listas',
        tamanho: ('medio', kEcraMedio),
        tela: AdminDescobrirScreen(fonte: FonteAdminFalsa()),
        interagir: (t) async {
      await t.tap(find.text('Listas prontas'));
      await t.pump(const Duration(milliseconds: 400));
    });
    expect(find.byKey(const Key('lista_nova')), findsOneWidget);
  });
}
