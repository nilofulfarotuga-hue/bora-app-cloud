// nota-90-2026-12-05, bloco B9: a secção "Descobrir" da página inicial.
//  - desligada (ou sem nada) não ocupa espaço;
//  - uma coleção só aparece com 3 lojas;
//  - nunca mostra contagens de pedidos: só nomes de lojas, pela ordem;
//  - o título de "A bombar" diz a verdade quando a janela alargou.
import 'package:bora_app/models/descobrir.dart';
import 'package:bora_app/models/partner_product.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/screens/client/descobrir/colecao_lojas_screen.dart';
import 'package:bora_app/services/descobrir_service.dart';
import 'package:bora_app/widgets/home/descobrir_secao.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FonteFalsa implements DescobrirFonte {
  FonteFalsa({
    this.estaLigado = true,
    this.asColecoes = const [],
    this.asListas = const [],
  });

  final bool estaLigado;
  final List<ColecaoLojas> asColecoes;
  final List<ListaPronta> asListas;
  int leuColecoes = 0;

  @override
  Future<bool> ligado() async => estaLigado;

  @override
  Future<List<ColecaoLojas>> colecoes() async {
    leuColecoes++;
    return asColecoes;
  }

  @override
  Future<List<ListaPronta>> listas() async => asListas;

  @override
  Future<ListaResolvida> resolver(String slug, String restaurantId,
          PartnerProduct? Function(Map<String, dynamic>) produto) async =>
      const ListaResolvida();
}

RestaurantModel loja(String id, String nome) => RestaurantModel(
      id: id,
      name: nome,
      phone: '',
      address: '',
      email: '',
      photoUrl: '',
      cuisineType: 'Comida',
      isPartner: true,
      category: BusinessCategory.restaurant,
    );

final lojas = [
  loja('boom', 'Boom Burger'),
  loja('fuku', 'Fuku Sushi'),
  loja('goola', 'Goola Açaí'),
  loja('sabores', 'Sabores do Brasil'),
];

const pequenoAlmoco = ListaPronta(
  slug: 'pequeno-almoco',
  titulo: 'Pequeno-almoço',
  itens: [
    ItemListaPronta(nome: 'Leite', pesquisa: 'leite meio gordo'),
    ItemListaPronta(nome: 'Pão de forma', pesquisa: 'pão de forma'),
  ],
);

Future<void> montar(
  WidgetTester tester,
  FonteFalsa fonte, {
  void Function(ColecaoComLojas)? aoAbrirColecao,
  void Function(ListaPronta)? aoAbrirLista,
}) async {
  // Largo o bastante para as filas horizontais desenharem todos os cartões.
  tester.view.physicalSize = const Size(2400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: DescobrirSecao(
          fonte: fonte,
          lojas: lojas,
          aoAbrirColecao: aoAbrirColecao,
          aoAbrirLista: aoAbrirLista,
        ),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('com o interruptor desligado não aparece nem lê coleções',
      (tester) async {
    final fonte = FonteFalsa(
      estaLigado: false,
      asColecoes: const [
        ColecaoLojas(
            colecao: ColecaoDescobrir.bemAvaliados,
            lojaIds: ['boom', 'fuku', 'goola']),
      ],
      asListas: const [pequenoAlmoco],
    );
    await montar(tester, fonte);
    expect(find.byKey(const Key('descobrir_secao')), findsNothing);
    expect(find.text('Descobrir'), findsNothing);
    expect(fonte.leuColecoes, 0);
  });

  testWidgets('ligado mas sem nada para mostrar: não ocupa espaço',
      (tester) async {
    await montar(
      tester,
      FonteFalsa(asColecoes: const [
        // só 2 lojas → a coleção não aparece → a secção também não.
        ColecaoLojas(
            colecao: ColecaoDescobrir.osDaTerra, lojaIds: ['boom', 'fuku']),
      ]),
    );
    expect(find.byKey(const Key('descobrir_secao')), findsNothing);
  });

  testWidgets('mostra só as coleções com 3 lojas, sem contagens de pedidos',
      (tester) async {
    await montar(
      tester,
      FonteFalsa(
        asColecoes: const [
          ColecaoLojas(
              colecao: ColecaoDescobrir.aBombarHoje,
              janelaHoras: 72,
              lojaIds: ['goola', 'boom', 'fuku', 'sabores']),
          ColecaoLojas(
              colecao: ColecaoDescobrir.bemAvaliados,
              lojaIds: ['boom', 'sabores', 'goola']),
          ColecaoLojas(
              colecao: ColecaoDescobrir.novosNoBora, lojaIds: ['boom', 'fuku']),
        ],
        asListas: const [
          pequenoAlmoco,
          ListaPronta(
            slug: 'so-pao',
            titulo: 'Só pão',
            itens: [ItemListaPronta(nome: 'Pão', pesquisa: 'pão')],
          ),
        ],
      ),
    );
    expect(find.byKey(const Key('descobrir_secao')), findsOneWidget);
    expect(find.byKey(const Key('descobrir_colecao_a_bombar_hoje')),
        findsOneWidget);
    expect(find.byKey(const Key('descobrir_colecao_bem_avaliados')),
        findsOneWidget);
    expect(
        find.byKey(const Key('descobrir_colecao_novos_no_bora')), findsNothing,
        reason: 'só 2 lojas');

    // A janela alargou para 72 h: o título não pode dizer "hoje".
    expect(find.text('A bombar esta semana'), findsOneWidget);
    expect(find.text('A bombar hoje'), findsNothing);
    // As primeiras lojas pela ordem do servidor.
    expect(find.text('Goola Açaí, Boom Burger, Fuku Sushi'), findsOneWidget);

    // Nenhum texto das coleções tem algarismos: não há contagens de pedidos.
    final textos = tester
        .widgetList<Text>(find.descendant(
          of: find.byKey(const Key('descobrir_colecoes')),
          matching: find.byType(Text),
        ))
        .map((t) => t.data ?? '');
    expect(textos, isNotEmpty);
    expect(textos.where((t) => RegExp(r'\d').hasMatch(t)), isEmpty);

    // A lista pronta aparece com o número de produtos (não é dado de pedidos).
    expect(find.byKey(const Key('descobrir_lista_pequeno-almoco')),
        findsOneWidget);
    expect(
        find.text('2 produtos · enche o carrinho num toque'), findsOneWidget);
    expect(find.text('1 produto · enche o carrinho num toque'), findsOneWidget);
  });

  testWidgets('tocar numa coleção abre as lojas pela ordem do servidor',
      (tester) async {
    await montar(
      tester,
      FonteFalsa(asColecoes: const [
        ColecaoLojas(
            colecao: ColecaoDescobrir.bemAvaliados,
            lojaIds: ['sabores', 'boom', 'goola']),
      ]),
    );
    await tester.tap(find.byKey(const Key('descobrir_colecao_bem_avaliados')));
    await tester.pumpAndSettle();

    expect(find.byType(ColecaoLojasScreen), findsOneWidget);
    final ecra =
        tester.widget<ColecaoLojasScreen>(find.byType(ColecaoLojasScreen));
    expect(ecra.lojas.map((l) => l.id), ['sabores', 'boom', 'goola']);
    final ys = [
      for (final id in ['sabores', 'boom', 'goola'])
        tester.getTopLeft(find.byKey(Key('colecao_loja_$id'))).dy,
    ];
    expect(ys[0] < ys[1] && ys[1] < ys[2], isTrue);
    expect(find.text('As melhores notas de quem já pediu'), findsOneWidget);
  });
}
