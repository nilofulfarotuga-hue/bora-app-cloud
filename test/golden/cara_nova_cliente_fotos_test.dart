// 07/12/2026 — missão fecho-tudo-2026-12-07, bloco A: CARA NOVA DO CLIENTE.
//
// Monta os 4 ecrãs VERDADEIROS (Início, Loja, Carrinho, Acompanhar o pedido)
// com o visual v2 e o interruptor `feature_cara_nova_cliente` LIGADO — é o
// próprio ecrã que pendura a cara nova, como na app — em claro e em escuro, e
// grava a foto em test/golden/_fotos/cara_nova_<ecrã>_<claro|escuro>.png.
//
// Como os outros goldens desta casa, a foto é GRAVADA (não comparada ao píxel
// entre máquinas): o teste falha se o ecrã rebentar a montar, estourar o
// layout ou falhar uma das regras do Danilo conferidas aqui:
//  · as categorias do Início ficam TODAS, na mesma ordem e com as mesmas
//    imagens que o v2 mostra (monta-se o v2 ao lado e compara-se);
//  · o laranja fica só no botão principal de cada ecrã;
//  · o "+" de um prato com QUALQUER grupo de opções abre a ficha;
//  · os tokens nunca passam de METADE dos que o cliente tem (a regra do ecrã
//    de pagamento, o passo a seguir ao carrinho, não se recalcula).
//
// Nada toca em produção: o servidor é o de brincar da fábrica B0.1.
import 'dart:io';

import 'package:bora_app/config/bora_tema.dart';
import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/convite.dart';
import 'package:bora_app/models/business_view_models.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/screens/cart_screen.dart';
import 'package:bora_app/screens/client_home_screen.dart';
import 'package:bora_app/screens/order_tracking_screen.dart';
import 'package:bora_app/screens/payment_method_screen.dart';
import 'package:bora_app/screens/product_detail_screen.dart';
import 'package:bora_app/screens/restaurant_menu_screen.dart';
import 'package:bora_app/services/convite_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/promessa_entrega_service.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:bora_app/widgets/bora/bora.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import 'nota90_b01_fabrica.dart';

const _loja = 'tasca-da-se';

/// Os interruptores com que se fotografa: cara nova, tempos justos, garantia
/// e pedido em grupo ligados (os números da garantia são os do painel).
/// 15/12/2026 (partilha-no-inicio): também o convite no topo do Início.
Map<String, Object?> _ligados({bool caraNova = true, bool conviteNoTopo = true}) => {
      InterruptoresApp.caraNovaCliente: caraNova,
      InterruptoresApp.conviteNoTopo: conviteNoTopo,
      InterruptoresApp.conviteLink: true,
      InterruptoresApp.temposJustos: true,
      InterruptoresApp.garantiaPontualidade: true,
      InterruptoresApp.garantiaTokens: 200,
      InterruptoresApp.garantiaAtrasoMin: 15,
      InterruptoresApp.pedidoGrupo: true,
    };

Future<void> _carregaSpaceGrotesk() async {
  final data =
      File('assets/fonts/SpaceGrotesk-VariableFont.ttf').readAsBytesSync();
  final loader = FontLoader('SpaceGrotesk')
    ..addFont(Future.value(ByteData.view(data.buffer)));
  await loader.load();
}

/// O convite por link como está no servidor a 15/12/2026 (5 € e 5 €, mínimo
/// de 10 €). Servidor falso: nada sai daqui.
class _ApiConvite implements ConviteApi {
  static const _regras = ConviteRegras(
    ativo: true,
    premioConvidaCents: 500,
    premioAmigoCents: 500,
    minimoCents: 1000,
    validadeDias: 30,
  );

  @override
  Future<ConviteRegras> regras() async => _regras;

  @override
  Future<ConviteEstado> meuEstado({String? aparelho}) async =>
      const ConviteEstado(
        codigo: 'BORA-ANA-1A2B',
        amigosEntraram: 0,
        primeirosPedidos: 0,
        aEspera: 0,
        naoContaram: 0,
        tokensGanhos: 0,
        regras: _regras,
      );

  @override
  Future<ResultadoConvite> aplicar(String codigo,
          {String? aparelho,
          OrigemConvite origem = OrigemConvite.codigo}) async =>
      ResultadoConvite.erro;
}

const _laranjas = <int>{0xFFF97316, 0xFFEA580C};

bool _ehLaranja(Color? c) => c != null && _laranjas.contains(c.toARGB32());

Color? _corDe(Decoration? d) => d is BoxDecoration ? d.color : null;

/// O widget pinta laranja (fundo, ícone ou letra)?
bool _pintaLaranja(Widget w) {
  if (w is Container) return _ehLaranja(w.color) || _ehLaranja(_corDe(w.decoration));
  if (w is DecoratedBox) return _ehLaranja(_corDe(w.decoration));
  if (w is ColoredBox) return _ehLaranja(w.color);
  if (w is Material) return _ehLaranja(w.color);
  if (w is CircleAvatar) return _ehLaranja(w.backgroundColor);
  if (w is Icon) return _ehLaranja(w.color);
  if (w is Text) return _ehLaranja(w.style?.color);
  return false;
}

/// Quantas coisas laranja há no ecrã FORA do botão principal [botao].
List<String> _laranjasForaDe(Finder? botao) {
  final dentro = <Widget>{
    if (botao != null)
      for (final e in find
          .descendant(of: botao, matching: find.byWidgetPredicate((_) => true))
          .evaluate())
        e.widget,
  };
  return [
    for (final e in find.byWidgetPredicate(_pintaLaranja).evaluate())
      if (!dentro.contains(e.widget)) e.widget.toStringShort(),
  ];
}

/// As categorias do Início, pela ordem do ecrã: nome, imagem e cores.
List<String> _categorias() => [
      for (final e in find.byType(BoraTileCard).evaluate())
        () {
          final t = e.widget as BoraTileCard;
          return '${t.label}|${t.imageAsset ?? t.iconData}|${t.gradient}';
        }(),
    ];

OrderModel _pedidoEmPreparacao() => OrderModel(
      id: '7c1e2a90-4b3d-4f6e-9a21-0d5c8b7e6f31',
      total: 18.40,
      serviceType: OrderServiceType.restaurant,
      status: OrderStatus.preparing,
      createdAt: DateTime.utc(2026, 12, 7, 12),
      vendorName: 'Tasca da Sé',
      pickupLocation: const LatLng(40.5380, -7.2670),
      destination: const LatLng(40.5400, -7.2700),
      prepTimeMinutes: 20,
    );

final _inicio = EcraB01('01_inicio', () => const ClientHomeScreen());
final _lojaEcra = EcraB01(
  '02_loja',
  () => const RestaurantMenuScreen(
      restaurant: Restaurant(name: 'Tasca da Sé', isPartner: true, menu: []),
      restaurantId: _loja),
  carrinhoCheio: true,
);
final _carrinho =
    EcraB01('03_carrinho', () => const CartScreen(), carrinhoCheio: true);
final _acompanhar = EcraB01(
    '04_acompanhar_pedido', () => OrderTrackingScreen(order: _pedidoEmPreparacao()));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final conviteDeSempre = ConviteEntrada.instance;
  setUpAll(() async {
    await preparaFabricaB01();
    await _carregaSpaceGrotesk();
  });

  setUp(() {
    InterruptoresApp.instance.definirParaTeste(_ligados());
    ConviteEntrada.instance =
        ConviteEntrada(api: _ApiConvite(), ligado: () async => true);
    PromessaEntregaService.instance.esquecer();
    PromessaEntregaService.instance.leitorDeLojas = (lat, lng) async => [
          {'restaurant_id': _loja, 'de_min': 35, 'ate_min': 45, 'fonte': 'teste'},
        ];
    // Um prato com um grupo de opções (opcional chega): o "+" abre a ficha.
    respostasExtraB01['/rest/v1/product_option_groups'] = [
      {
        'product_id': 'p3',
        'sort_order': 0,
        'product_option_items': [
          {'name': 'Meia dose', 'is_available': true, 'sort_order': 0},
          {'name': 'Dose', 'is_available': true, 'sort_order': 1},
        ],
      },
    ];
    respostasExtraB01['/rpc/get_user_tokens'] = 640;
  });

  tearDown(() {
    ConviteEntrada.instance = conviteDeSempre;
    BoraLang.notifier.value = AppLang.pt;
    respostasExtraB01.clear();
    PromessaEntregaService.instance.esquecer();
    InterruptoresApp.instance.esquecer();
  });

  final visuais = <String, BoraTema>{
    'claro': BoraTema.v2Claro,
    'escuro': BoraTema.v2Escuro,
  };

  Future<void> foto(
    WidgetTester tester,
    EcraB01 ecra,
    String visual, {
    Future<void> Function(WidgetTester tester)? confere,
    String prefixo = 'cara_nova_',
  }) async {
    final erros = await fotografaEcraB01(
      tester,
      ecra: ecra,
      tema: temaDados(visuais[visual]!),
      sufixo: visual,
      prefixo: prefixo,
      depoisDaFoto: confere,
    );
    expect(erros, isEmpty, reason: '${ecra.nome} ($visual) lançou: $erros');
  }

  for (final visual in visuais.keys) {
    testWidgets('Início ($visual): cara nova, categorias todas e iguais',
        (tester) async {
      // 1) O v2 de hoje, para saber as categorias que o cliente já conhece.
      InterruptoresApp.instance.definirParaTeste(_ligados(caraNova: false));
      var antes = <String>[];
      await foto(tester, _inicio, visual, prefixo: 'cara_nova_ref_v2_',
          confere: (tester) async {
        expect(find.byKey(const Key('cara_nova_cabecalho_inicio')), findsNothing,
            reason: 'com o interruptor desligado fica o Início de sempre');
        antes = _categorias();
      });
      // 2) A cara nova.
      InterruptoresApp.instance.definirParaTeste(_ligados());
      await foto(tester, _inicio, visual, confere: (tester) async {
        expect(find.byKey(const Key('cara_nova_cabecalho_inicio')),
            findsOneWidget);
        expect(find.byKey(const Key('cara_nova_morada')), findsOneWidget);
        expect(find.byKey(const Key('cara_nova_pesquisa')), findsOneWidget);
        final depois = _categorias();
        expect(antes.length, greaterThanOrEqualTo(12),
            reason: 'as categorias de base têm de estar todas');
        expect(depois, antes,
            reason: 'mesmas categorias, mesma ordem, mesmas imagens');
        expect(depois.first, startsWith('Restaurantes|'));
        // 15/12/2026 (partilha-no-inicio): no sítio da "Chega a horas" vai
        // o convite com o botão que abre logo a partilha.
        await tester.scrollUntilVisible(
            find.byKey(const Key('faixa_partilha_convite_botao')), 200,
            scrollable: find.byType(Scrollable).first);
        // A faixa inteira a meio da foto (sem arrastar: o arrasto tem inércia).
        await Scrollable.ensureVisible(
            tester.element(find.byKey(const Key('faixa_partilha_convite'))),
            alignment: 0.45);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.text('Partilha o teu link e ganha 5\u00A0€.'), findsOneWidget);
        expect(find.text('Partilhar o meu link'), findsOneWidget);
        expect(find.byKey(const Key('faixa_garantia_pontualidade')),
            findsNothing);
        expect(find.text('Chega a horas ou ganhas 1 €.'), findsNothing);
        expect(find.byKey(const ValueKey('convite-faixa')), findsNothing,
            reason: 'o convite não aparece duas vezes');
        await gravaFotoAtualB01(tester,
            File('$kPastaFotos/cara_nova_01_inicio_convite_$visual.png'));
        expect(_laranjasForaDe(null), isEmpty,
            reason: 'no Início não há laranja sólido fora do botão principal');
      });
    });

    testWidgets('Início ($visual): convite no topo desligado → volta a garantia',
        (tester) async {
      InterruptoresApp.instance
          .definirParaTeste(_ligados(conviteNoTopo: false));
      await foto(tester, _inicio, visual, prefixo: 'cara_nova_sem_convite_topo_',
          confere: (tester) async {
        await tester.scrollUntilVisible(
            find.byKey(const Key('faixa_garantia_pontualidade')), 200,
            scrollable: find.byType(Scrollable).first);
        expect(find.text('Chega a horas ou ganhas 1 €.'), findsOneWidget);
        expect(find.byKey(const Key('faixa_partilha_convite')), findsNothing);
        expect(find.byKey(const ValueKey('convite-faixa')), findsOneWidget,
            reason: 'a linha pequena do convite fica como estava');
      });
    });

    testWidgets('Início em EN ($visual): o convite cabe sem estourar',
        (tester) async {
      BoraLang.notifier.value = AppLang.en;
      await foto(tester, _inicio, visual, prefixo: 'cara_nova_en_',
          confere: (tester) async {
        await tester.scrollUntilVisible(
            find.byKey(const Key('faixa_partilha_convite_botao')), 200,
            scrollable: find.byType(Scrollable).first);
        // A faixa inteira a meio da foto (sem arrastar: o arrasto tem inércia).
        await Scrollable.ensureVisible(
            tester.element(find.byKey(const Key('faixa_partilha_convite'))),
            alignment: 0.45);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.text('Share your link and get 5\u00A0€.'), findsOneWidget);
        expect(find.text('Share my link'), findsOneWidget);
        await gravaFotoAtualB01(tester,
            File('$kPastaFotos/cara_nova_en_01_inicio_convite_$visual.png'));
      });
    });

    // 16/12/2026 (titulos-escuro): os títulos das faixas do Início (Pede outra
    // vez, Os mais pedidos, Novidades, cozinhas, Todas as lojas) estão direto
    // sobre o fundo da página. Em escuro eram letra escura em fundo escuro.
    // Agora cada título e o "Ver tudo" têm contraste de pelo menos 4,5 contra o
    // fundo do ecrã, em claro e em escuro, em PT e em EN.
    for (final lingua in [AppLang.pt, AppLang.en]) {
      final en = lingua == AppLang.en;
      testWidgets(
          'Início ${en ? 'em EN ' : ''}($visual): títulos das faixas lêem-se '
          '(contraste ≥ 4,5)', (tester) async {
        BoraLang.notifier.value = lingua;
        final novidades = en ? 'New on Bora' : 'Novidades';
        final verTudo = en ? 'See all' : 'Ver tudo';
        final titulos = en
            ? const [
                'Order again',
                'Most ordered in Guarda',
                'Popular in Guarda',
                'New on Bora',
                'All stores',
                'For you',
              ]
            : const [
                'Pede outra vez',
                'Os mais pedidos da Guarda',
                'Populares na Guarda',
                'Novidades',
                'Todas as lojas',
                'Para ti',
              ];
        await foto(tester, _inicio, visual,
            prefixo: en ? 'cara_nova_en_' : 'cara_nova_',
            confere: (tester) async {
          await tester.scrollUntilVisible(find.text(novidades), 200,
              scrollable: find.byType(Scrollable).first);
          await Scrollable.ensureVisible(tester.element(find.text(novidades)),
              alignment: 0.3);
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          final tema = BoraTema.of(tester.element(find.text(novidades)));
          expect(tema.ehCaraNova, isTrue,
              reason: 'o Início fotografado é o da cara nova');
          expect(tema.escuro, visual == 'escuro');
          final vistos = <String>[];
          for (final t in [...titulos, verTudo]) {
            for (final e in find.text(t).evaluate()) {
              final p = tester.renderObject<RenderParagraph>(
                  find.descendant(
                      of: find.byWidget(e.widget),
                      matching: find.byType(RichText)));
              final cor = p.text.style?.color;
              expect(cor, isNotNull, reason: '"$t" sem cor');
              final r = razaoDeContraste(cor!, tema.fundo);
              expect(r, greaterThanOrEqualTo(4.5),
                  reason: '"$t" ($visual) = ${r.toStringAsFixed(2)}:1 contra '
                      'o fundo da página');
              vistos.add('$t ${r.toStringAsFixed(1)}');
            }
          }
          // O "Ver tudo" (só nas faixas das cozinhas, que estes dados não
          // têm) é um TextButton: a cor dele é a dos TextButton do tema.
          final corVerTudo = Theme.of(tester.element(find.text(novidades)))
              .textButtonTheme
              .style
              ?.foregroundColor
              ?.resolve(<WidgetState>{});
          expect(corVerTudo, isNotNull);
          expect(razaoDeContraste(corVerTudo!, tema.fundo),
              greaterThanOrEqualTo(4.5),
              reason: '"$verTudo" ($visual) tem de se ler sobre o fundo');
          expect(vistos.where((v) => v.startsWith('$novidades ')),
              isNotEmpty,
              reason: 'o título "$novidades" tem de estar no ecrã');
          // ignore: avoid_print
          print('titulos-escuro ($visual, ${en ? 'en' : 'pt'}): $vistos');
          await gravaFotoAtualB01(
              tester,
              File('$kPastaFotos/cara_nova_${en ? 'en_' : ''}'
                  '01_inicio_titulos_$visual.png'));
        });
      });
    }

    testWidgets('Loja ($visual): só "Ver carrinho" é laranja; "+" abre a ficha',
        (tester) async {
      await foto(tester, _lojaEcra, visual, confere: (tester) async {
        final botao = find.byKey(const Key('loja_ver_carrinho'));
        expect(botao, findsOneWidget);
        expect(find.byType(BoraAccentButton), findsOneWidget);
        expect(_laranjasForaDe(botao), isEmpty);
        expect(find.byKey(const Key('cara_nova_pedir_em_grupo')),
            findsOneWidget);
        expect(find.text('Chega'), findsOneWidget);

        // O "+" do Bacalhau (tem grupo de opções) abre a ficha.
        final cartao = find.ancestor(
          of: find.text('Bacalhau à Brás').first,
          matching: find.byWidgetPredicate(
              (w) => w.runtimeType.toString() == '_GlovoProductCard'),
        );
        expect(cartao, findsWidgets);
        final mais =
            find.descendant(of: cartao.first, matching: find.byIcon(Icons.add));
        await tester.ensureVisible(mais.first);
        await tester.pump();
        final carrinho = Provider.of<CartStore>(
            tester.element(find.byType(RestaurantMenuScreen)),
            listen: false);
        final itensAntes = carrinho.totalItems;
        await tester.tap(mais.first);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(ProductDetailScreen), findsOneWidget,
            reason: 'prato com opções: o "+" abre a ficha');
        expect(carrinho.totalItems, itensAntes,
            reason: 'nunca entra no carrinho sem escolher');
      });
    });

    testWidgets('Carrinho ($visual): hora de chegada e um só laranja',
        (tester) async {
      await foto(tester, _carrinho, visual, confere: (tester) async {
        expect(find.byKey(const Key('cara_nova_chegada_carrinho')),
            findsOneWidget);
        expect(find.byKey(const Key('cara_nova_garantia_carrinho')),
            findsOneWidget);
        final botao = find.byType(BoraAccentButton);
        expect(botao, findsOneWidget,
            reason: 'um só botão principal laranja');
        expect(_laranjasForaDe(botao), isEmpty);
      });
    });

    testWidgets('Acompanhar ($visual): "Chega às" grande, sem laranja',
        (tester) async {
      await foto(tester, _acompanhar, visual, confere: (tester) async {
        expect(find.byKey(const Key('cara_nova_eta')), findsOneWidget);
        expect(find.byType(BoraAccentButton).evaluate().length, lessThanOrEqualTo(1));
        final botao = find.byType(BoraAccentButton);
        expect(_laranjasForaDe(botao.evaluate().isEmpty ? null : botao),
            isEmpty);
      });
    });
  }

  testWidgets(
      'tokens: no pagamento (o passo a seguir ao carrinho) nunca mais de '
      'METADE dos tokens do cliente', (tester) async {
    final pagamento = EcraB01(
        '05_pagamento_tokens', () => const PaymentMethodScreen(),
        carrinhoCheio: true);
    await foto(tester, pagamento, 'claro', confere: (tester) async {
      final slider = find.byType(Slider);
      expect(slider, findsOneWidget,
          reason: 'com 640 tokens o ecrã mostra a escolha dos tokens');
      final max = tester.widget<Slider>(slider).max;
      expect(max, greaterThan(0));
      expect(max, lessThanOrEqualTo(320),
          reason: 'tem 640 tokens: no máximo 320 (metade)');
    });
  });
}
