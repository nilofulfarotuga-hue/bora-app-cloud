// nota-90-2026-12-05, bloco B9: uma lista pronta chega ao carrinho em 3 toques
// e em menos de 10 segundos.
//
// O teste conta os toques (abrir a lista, escolher o mercado, "Pôr tudo no
// carrinho") e o tempo, com um servidor falso que demora 2,5 s a resolver o
// catálogo (em produção, a 05/12/2026, o mesmo SELECT demorou 2,2 s para os 8
// produtos do "Pequeno-almoço" no Continente). O carrinho é um `CartStore`
// verdadeiro, cheio pelo mesmo
// `itensParaOCarrinho` que o ecrã usa em produção.
import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/models/descobrir.dart';
import 'package:bora_app/models/order_service_type.dart';
import 'package:bora_app/models/partner_product.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/screens/client/descobrir/lista_pronta_screen.dart';
import 'package:bora_app/services/descobrir_service.dart';
import 'package:bora_app/services/pricing_service.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:bora_app/utils/euros.dart';
import 'package:bora_app/utils/lista_pronta_carrinho.dart';
import 'package:bora_app/widgets/bora/bora_accent_button.dart';
import 'package:bora_app/widgets/home/descobrir_secao.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const demoraDoServidor = Duration(milliseconds: 2500);

const pequenoAlmoco = ListaPronta(
  slug: 'pequeno-almoco',
  titulo: 'Pequeno-almoço',
  descricao: 'O básico para começar bem o dia.',
  icone: 'cafe',
  itens: [
    ItemListaPronta(nome: 'Leite', pesquisa: 'leite meio gordo', unidades: 2),
    ItemListaPronta(nome: 'Pão de forma', pesquisa: 'pão de forma'),
    ItemListaPronta(nome: 'Fiambre', pesquisa: 'fiambre fatiado'),
    ItemListaPronta(nome: 'Cereais', pesquisa: 'cereais'),
  ],
);

RestaurantModel mercado(String id, String nome) => RestaurantModel(
      id: id,
      name: nome,
      phone: '',
      address: '',
      email: '',
      photoUrl: '',
      cuisineType: '',
      isPartner: false,
      category: BusinessCategory.supermarket,
    );

final continente = mercado('continente-guarda', 'Continente');
final auchan = mercado('auchan-guarda', 'Auchan');

PartnerProduct? parse(Map<String, dynamic> m) => PartnerProduct(
      id: '${m['id']}',
      restaurantId: '${m['restaurant_id']}',
      name: '${m['name']}',
      description: '',
      price: (m['price'] as num).toDouble(),
      photoUrl: '',
      isAvailable: true,
    );

Map<String, dynamic> p(String id, String nome, double preco) => {
      'id': id,
      'restaurant_id': 'continente-guarda',
      'name': nome,
      'price': preco,
    };

/// O que `descobrir_lista_do_mercado` devolve para o Continente.
Map<String, dynamic> respostaContinente() => {
      'ok': true,
      'itens': [
        {
          'nome': 'Leite',
          'unidades': 2,
          'opcoes': [
            p('leite-mimosa', 'Leite Meio Gordo Mimosa 1 L', 0.95),
            p('leite-continente', 'Leite Meio Gordo Continente 1 L', 0.86),
          ],
        },
        {
          'nome': 'Pão de forma',
          'unidades': 1,
          'opcoes': [p('pao-panrico', 'Pão de Forma Panrico', 1.99)],
        },
        // O mercado não tem fiambre: a linha fica de fora do carrinho.
        {'nome': 'Fiambre', 'unidades': 1, 'opcoes': []},
        {
          'nome': 'Cereais',
          'unidades': 1,
          'opcoes': [
            // Tem grupo de opções: nunca entra direto (regra do "+").
            p('cereais-com-opcoes', 'Cereais à escolha', 2.50),
            p('cereais-chocapic', 'Cereais Chocapic 375 g', 3.19),
          ],
        },
      ],
    };

class FonteFalsa implements DescobrirFonte {
  FonteFalsa({this.falha = false, this.resposta});
  bool falha;
  Map<String, dynamic>? resposta;
  final pedidos = <String>[];

  @override
  Future<bool> ligado() async => true;
  @override
  Future<List<ColecaoLojas>> colecoes() async => const [];
  @override
  Future<List<ListaPronta>> listas() async => const [pequenoAlmoco];

  @override
  Future<ListaResolvida> resolver(String slug, String restaurantId,
      PartnerProduct? Function(Map<String, dynamic>) produto) async {
    pedidos.add('$slug@$restaurantId');
    await Future<void>.delayed(demoraDoServidor);
    if (falha) throw Exception('sem rede');
    return ListaResolvida.fromJson(resposta ?? respostaContinente(), produto);
  }
}

void main() {
  // O CartStore grava o carrinho em SharedPreferences.
  TestWidgetsFlutterBinding.ensureInitialized();

  bool temOpcoes(String id) => id == 'cereais-com-opcoes';

  late FonteFalsa fonte;
  late CartStore carrinho;
  late List<EscolhaLista> recebidas;
  late int toques;
  late Duration decorrido;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fonte = FonteFalsa();
    recebidas = [];
    toques = 0;
    decorrido = Duration.zero;
    carrinho = CartStore()
      ..configureSession(
        serviceType: OrderServiceType.storeShopping,
        isPartnerStore: false,
        vendorName: 'Continente',
        distanceKm: 2.0,
      );
  });

  Future<void> tocar(WidgetTester t, Finder alvo) async {
    toques++;
    await t.tap(alvo);
  }

  Future<void> esperar(WidgetTester t, Duration d) async {
    decorrido += d;
    await t.pump(d);
  }

  Future<void> montar(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: SingleChildScrollView(
            child: DescobrirSecao(
              fonte: fonte,
              lojas: const [],
              aoAbrirLista: (lista) => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => ListaProntaScreen(
                    lista: lista,
                    fonte: fonte,
                    mercados: [continente, auchan],
                    produto: parse,
                    temOpcoes: temOpcoes,
                    // O mesmo que `encherCarrinhoDaLista` faz depois de abrir
                    // o mercado: as linhas de `itensParaOCarrinho` no carrinho.
                    encher: (context, m, escolhas) async {
                      recebidas = escolhas;
                      for (final CartItem item in itensParaOCarrinho(escolhas,
                          lojaParceira: m.isPartner, temOpcoes: temOpcoes)) {
                        carrinho.addItem(item);
                      }
                      return true;
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump();
  }

  Future<void> abrirListaNoContinente(WidgetTester tester) async {
    await montar(tester);
    // Toque 1: abrir a lista.
    await tocar(
        tester, find.byKey(const Key('descobrir_lista_pequeno-almoco')));
    await esperar(tester, const Duration(milliseconds: 100));
    await esperar(tester, const Duration(milliseconds: 500));
    // Toque 2: escolher o mercado.
    await tocar(
        tester, find.byKey(const Key('lista_mercado_continente-guarda')));
    await esperar(tester, const Duration(milliseconds: 100));
    expect(find.text('A procurar os produtos…'), findsOneWidget);
    await esperar(tester, demoraDoServidor);
    await esperar(tester, const Duration(milliseconds: 100));
  }

  testWidgets('3 toques e menos de 10 s: abrir, escolher o mercado, encher',
      (tester) async {
    await abrirListaNoContinente(tester);
    expect(fonte.pedidos, ['pequeno-almoco@continente-guarda']);

    // Um produto já marcado por linha, com o preço do PricingService.
    expect(find.text('Leite Meio Gordo Mimosa 1 L'), findsOneWidget);
    expect(find.text(eur(PricingService.applyMarkup(0.95, false))),
        findsOneWidget);
    expect(find.text('2 × Leite'), findsOneWidget);
    expect(find.text('Não há neste mercado'), findsOneWidget);
    // O produto com opções não é escolhido nem aparece como marcado.
    expect(find.text('Cereais à escolha'), findsNothing);
    expect(find.text('Cereais Chocapic 375 g'), findsOneWidget);

    // Um único laranja no ecrã: o botão de encher.
    expect(find.byType(BoraAccentButton), findsOneWidget);

    // Toque 3: pôr tudo no carrinho.
    await tocar(tester, find.byKey(const Key('lista_por_tudo_no_carrinho')));
    await esperar(tester, const Duration(milliseconds: 100));

    expect(toques, 3);
    expect(decorrido, lessThan(const Duration(seconds: 10)));

    // Uma escolha por produto que o mercado tem (o fiambre ficou de fora).
    expect(recebidas.map((e) => e.produto.id),
        ['leite-mimosa', 'pao-panrico', 'cereais-chocapic']);
    expect(carrinho.items.map((i) => i.productId),
        ['leite-mimosa', 'pao-panrico', 'cereais-chocapic']);
    expect(carrinho.items.first.quantity, 2);
    expect(carrinho.totalItems, 4);
    for (final item in carrinho.items) {
      expect(item.price, PricingService.applyMarkup(item.basePrice!, false),
          reason: 'preço pelo caminho de sempre');
    }
    expect(carrinho.items.first.basePrice, 0.95);
  });

  testWidgets('trocar de marca: a outra marca é a que vai no carrinho',
      (tester) async {
    await abrirListaNoContinente(tester);
    await tester.tap(find.byKey(const Key('lista_trocar_0')));
    await tester.pumpAndSettle();
    expect(find.text('Escolhe a marca de Leite'), findsOneWidget);
    await tester.tap(find.byKey(const Key('lista_opcao_0_1')));
    await tester.pumpAndSettle();
    expect(find.text('Leite Meio Gordo Continente 1 L'), findsOneWidget);
    expect(find.text('Leite Meio Gordo Mimosa 1 L'), findsNothing);

    await tester.tap(find.byKey(const Key('lista_por_tudo_no_carrinho')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(carrinho.items.first.productId, 'leite-continente');
    expect(carrinho.items.first.price, PricingService.applyMarkup(0.86, false));
  });

  testWidgets('"Não levar este produto" tira a linha do carrinho',
      (tester) async {
    await abrirListaNoContinente(tester);
    await tester.tap(find.byKey(const Key('lista_trocar_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lista_nao_levar_1')));
    await tester.pumpAndSettle();
    expect(find.text('Não vai no carrinho'), findsOneWidget);

    await tester.tap(find.byKey(const Key('lista_por_tudo_no_carrinho')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(carrinho.items.map((i) => i.productId),
        ['leite-mimosa', 'cereais-chocapic']);
  });

  testWidgets('sem rede: o erro aparece no ecrã e dá para tentar de novo',
      (tester) async {
    fonte.falha = true;
    await abrirListaNoContinente(tester);
    expect(find.byKey(const Key('lista_erro')), findsOneWidget);
    expect(find.byKey(const Key('lista_por_tudo_no_carrinho')), findsNothing);

    fonte.falha = false;
    await tester.tap(find.text('Tentar de novo'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(demoraDoServidor);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('lista_erro')), findsNothing);
    expect(find.byKey(const Key('lista_por_tudo_no_carrinho')), findsOneWidget);
  });

  testWidgets('mercado sem os produtos da lista: diz e não mostra o botão',
      (tester) async {
    fonte.resposta = {
      'ok': true,
      'itens': [
        {'nome': 'Leite', 'unidades': 2, 'opcoes': []},
      ],
    };
    await abrirListaNoContinente(tester);
    expect(find.byKey(const Key('lista_sem_produtos')), findsOneWidget);
    expect(find.byKey(const Key('lista_por_tudo_no_carrinho')), findsNothing);
  });

  testWidgets('mercado indisponível: aviso próprio', (tester) async {
    fonte.resposta = {'ok': false, 'erro': 'mercado_indisponivel'};
    await abrirListaNoContinente(tester);
    expect(find.byKey(const Key('lista_mercado_indisponivel')), findsOneWidget);
  });
}
