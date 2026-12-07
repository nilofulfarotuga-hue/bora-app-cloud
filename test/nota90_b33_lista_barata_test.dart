// nota-90-2026-12-05, bloco B33: "Lista mais barata da Guarda".
//
// O "Pronto" do bloco é a lista de 15 produtos de teste com a poupança certa.
// A conta é do servidor (`lista_mais_barata`) e está provada no Postgres local
// (docs/propostas/nota-90-2026-12-05/b33/: contas_a_mao.py + prova_b33.sql).
// Aqui usa-se a RESPOSTA REAL dessa prova (cenário A, tirada da base local:
// test/fixtures/nota90_b33_cenario_a.json) para provar que:
//  - a app lê a resposta e mostra a recomendação, o total e a poupança certos
//    (dividir Pingo Doce + Auchan = 51,68 €; poupa 3,67 €; 1,56 € face a só Auchan);
//  - em cima fica a opção que se pode ENCOMENDAR (tudo no Auchan, 53,24 €, poupa
//    2,11 €): a divisão por duas lojas ainda não se encomenda e aparece como "em breve";
//  - o preço por unidade que o servidor calcula é IGUAL ao do cartão do produto
//    na app (PricingService.applyMarkup), linha a linha, nas 54 linhas;
//  - "Pôr tudo no carrinho" leva os 15 produtos da loja certa com as unidades certas;
//  - a entrada da página inicial só aparece com o interruptor ligado;
//  - o painel admin mostra os números, liga/desliga e exporta.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bora_app/models/descobrir.dart';
import 'package:bora_app/models/lista_barata.dart';
import 'package:bora_app/models/partner_product.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/screens/admin/admin_lista_barata_screen.dart';
import 'package:bora_app/screens/client/lista_barata/lista_barata_screen.dart';
import 'package:bora_app/services/lista_barata_service.dart';
import 'package:bora_app/services/pricing_service.dart';
import 'package:bora_app/widgets/bora/bora_accent_button.dart';
import 'package:bora_app/widgets/home/lista_barata_entrada.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> cenarioA() => (jsonDecode(
        File('test/fixtures/nota90_b33_cenario_a.json').readAsStringSync())
    as Map)
    .cast<String, dynamic>();

const lista15 = '''leite meio gordo 1l x6
ovos 12 un
2x arroz agulha 1kg
2x esparguete 500g
azeite virgem extra 750ml
açúcar 1kg
pão de forma
manteiga 250g
iogurte natural 4x120g
bananas
café moído 250g
papel higiénico 12 rolos
detergente roupa
3x atum
6x água 1,5l''';

class FonteFalsa implements ListaBarataFonte {
  FonteFalsa({this.ligadoValor = true, Map<String, dynamic>? resposta})
      : resposta = resposta ?? cenarioA();

  final bool ligadoValor;
  final Map<String, dynamic> resposta;
  final List<List<ItemListaBarata>> pedidos = [];

  @override
  Future<bool> ligado() async => ligadoValor;

  @override
  Future<ResultadoListaBarata> comparar(List<ItemListaBarata> itens,
      {String origem = 'escrito'}) async {
    pedidos.add(itens);
    return ResultadoListaBarata.fromJson(resposta);
  }

  @override
  Future<LeituraFotoLista> lerFoto(Uint8List bytes, String mime) async =>
      const LeituraFotoLista(ok: false, motivo: 'rede');
}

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

PartnerProduct? parse(Map<String, dynamic> m) => PartnerProduct(
      id: '${m['id']}',
      restaurantId: '${m['restaurant_id']}',
      name: '${m['name']}',
      description: '',
      price: (m['price'] as num).toDouble(),
      photoUrl: '',
      isAvailable: true,
    );

void main() {
  group('lerListaEscrita', () {
    test('a lista de 15 lê-se com as unidades certas', () {
      final itens = lerListaEscrita(lista15);
      expect(itens.length, 15);
      expect(itens.first, const ItemListaBarata(nome: 'leite meio gordo 1l', unidades: 6));
      expect(itens[2], const ItemListaBarata(nome: 'arroz agulha 1kg', unidades: 2));
      expect(itens[13], const ItemListaBarata(nome: 'atum', unidades: 3));
      expect(itens[14], const ItemListaBarata(nome: 'água 1,5l', unidades: 6));
      // Um número sem "x" é parte do produto, não quantidade.
      expect(itens[1], const ItemListaBarata(nome: 'ovos 12 un', unidades: 1));
      expect(itens[8], const ItemListaBarata(nome: 'iogurte natural 4x120g', unidades: 1));
    });

    test('marcadores, linhas vazias, repetidos e limites', () {
      final itens = lerListaEscrita('- leite\n• pão\n\n1. ovos\nleite\nLEITE x3;atum x99\n x');
      expect(itens, const [
        ItemListaBarata(nome: 'leite', unidades: 5),
        ItemListaBarata(nome: 'pão', unidades: 1),
        ItemListaBarata(nome: 'ovos', unidades: 1),
        ItemListaBarata(nome: 'atum', unidades: 20),
      ]);
      final muitos = lerListaEscrita(List.generate(50, (i) => 'produto $i').join('\n'));
      expect(muitos.length, kListaBarataMaxItens);
      expect(lerListaEscrita('   \n\n'), isEmpty);
    });

    test('escreverLista volta ao mesmo texto que se lê', () {
      final itens = lerListaEscrita(lista15);
      expect(lerListaEscrita(escreverLista(itens)), itens);
    });
  });

  group('resposta do servidor (cenário A da prova local)', () {
    final r = ResultadoListaBarata.fromJson(cenarioA());

    test('recomendação, total e poupança certos', () {
      expect(r.ok, isTrue);
      expect(r.nItens, 15);
      expect(r.recomendacao, 'duas_lojas');
      expect(r.dividir, isTrue);
      expect(r.totalCents, 5168);
      expect(r.poupancaCents, 367);
      expect(r.poupancaVsUmaLojaCents, 156);
      expect(r.maisCara, 'continente-guarda');
      expect(r.maisCaraTotalCents, 5535);
      expect(r.umaLoja, 'auchan-guarda');
      expect(r.umaLojaTotalCents, 5324);
      expect(r.umaLojaCobertura, 15);
      expect(r.maisCaraUmaLoja, 'continente-guarda');
      expect(r.poupancaUmaLojaCents, 211);
      final d = r.duasLojas!;
      expect(d.lojas, ['pingodoce-guarda', 'auchan-guarda']);
      expect(d.subtotalCents, 5018);
      expect(d.taxaExtraCents, 150);
      expect(d.totalCents, 5168);
      expect(d.km, 1.99);
      expect(d.partes['pingodoce-guarda'], [1, 2, 6, 7, 9, 10, 11, 15]);
      expect(d.partes['auchan-guarda'], [3, 4, 5, 8, 12, 13, 14]);
      expect(r.naoEncontrados, isEmpty);
      expect({for (final l in r.lojas) l.id: l.totalCents}, {
        'continente-guarda': 5535,
        'pingodoce-guarda': 5525,
        'auchan-guarda': 5324,
        'mercadona-guarda': 2273,
      });
    });

    test('as contas batem: total = soma das linhas; dividir = mais barata de cada + taxa', () {
      for (final l in r.lojas) {
        expect(l.linhas.fold<int>(0, (s, x) => s + x.linhaCents), l.totalCents,
            reason: l.id);
        for (final x in l.linhas) {
          expect(x.linhaCents, x.precoCents * x.unidades);
        }
      }
      final d = r.duasLojas!;
      var sub = 0;
      for (var i = 1; i <= 15; i++) {
        final linhas = [
          for (final id in d.lojas)
            for (final x in r.loja(id)!.linhas)
              if (x.i == i) x.linhaCents,
        ];
        sub += linhas.reduce((a, b) => a < b ? a : b);
      }
      expect(sub, d.subtotalCents);
      expect(d.subtotalCents + d.taxaExtraCents, r.totalCents);
      expect(r.maisCaraTotalCents! - r.totalCents!, r.poupancaCents);
      // A poupança da opção que se encomenda (uma loja) é a mesma conta.
      expect(r.maisCaraTotalCents! - r.umaLojaTotalCents!, r.poupancaUmaLojaCents);
    });

    test('servidor sem os campos de uma loja: com recomendação de uma loja usa a poupança dela', () {
      final uma = ResultadoListaBarata.fromJson({
        'ok': true,
        'recomendacao': 'uma_loja',
        'total_cents': 5324,
        'uma_loja': {'loja': 'auchan-guarda', 'cobertura': 15, 'total_cents': 5324},
        'mais_cara': {'loja': 'continente-guarda', 'total_cents': 5535},
        'poupanca_cents': 211,
      });
      expect(uma.poupancaUmaLojaCents, 211);
      expect(uma.maisCaraUmaLoja, 'continente-guarda');
      // Com a divisão recomendada e sem o campo, não se inventa a poupança.
      final dividir = Map<String, dynamic>.of(cenarioA())
        ..remove('poupanca_uma_loja_cents')
        ..remove('mais_cara_uma_loja');
      final semCampo = ResultadoListaBarata.fromJson(dividir);
      expect(semCampo.poupancaUmaLojaCents, isNull);
      expect(semCampo.maisCaraUmaLoja, isNull);
    });

    test('preço do servidor = preço do cartão na app (PricingService), nas 54 linhas', () {
      var n = 0;
      for (final l in r.lojas) {
        for (final x in l.linhas) {
          final p = x.produto;
          // Só o leite do Pingo Doce tem promoção ATIVA na prova (o arroz do
          // Auchan tem uma que já acabou).
          final base = p['id'] == 'p-leite-1l'
              ? (p['discount_price'] as num).toDouble()
              : (p['price'] as num).toDouble();
          final app = (PricingService.applyMarkup(base, false) * 100).round();
          expect(x.precoCents, app, reason: '${p['id']} $base');
          n++;
        }
      }
      expect(n, 54);
    });

    test('recusas do servidor', () {
      final f = ResultadoListaBarata.fromJson({'ok': false, 'erro': 'limite_do_dia'});
      expect(f.ok, isFalse);
      expect(f.erro, 'limite_do_dia');
    });
  });

  group('ecrã', () {
    Future<void> abrir(WidgetTester tester, FonteFalsa fonte,
        List<(RestaurantModel, List<EscolhaLista>)> recebidas) async {
      tester.view.physicalSize = const Size(900, 7000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: ListaBarataScreen(
          fonte: fonte,
          lojas: [
            mercado('continente-guarda', 'Continente'),
            mercado('pingodoce-guarda', 'Pingo Doce'),
            mercado('auchan-guarda', 'Auchan'),
            mercado('mercadona-guarda', 'Mercadona'),
          ],
          produto: parse,
          temOpcoes: (_) => false,
          encher: (context, m, escolhas) async {
            recebidas.add((m, escolhas));
            return true;
          },
        ),
      ));
    }

    testWidgets('lista de 15 → em cima tudo no Auchan 53,24 € (o que se encomenda); dividir 51,68 € em breve',
        (tester) async {
      final fonte = FonteFalsa();
      final recebidas = <(RestaurantModel, List<EscolhaLista>)>[];
      await abrir(tester, fonte, recebidas);

      await tester.enterText(find.byKey(const Key('lista_barata_texto')), lista15);
      await tester.tap(find.byKey(const Key('lista_barata_comparar')));
      await tester.pumpAndSettle();

      expect(fonte.pedidos.single.length, 15);
      // O cartão de cima mostra só o que se pode pagar hoje: tudo no Auchan.
      final cartao = find.byKey(const Key('lista_barata_recomendado'));
      expect(find.descendant(of: cartao, matching: find.text('Tudo no Auchan')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('lista_barata_total'))).data, '53,24 €');
      expect(find.text('Poupas 2,11 € em relação ao Continente.'), findsOneWidget);
      expect(find.text('Poupas 3,67 € em relação ao Continente.'), findsNothing);
      expect(find.descendant(of: cartao, matching: find.text('51,68 €')), findsNothing);
      // A divisão aparece como "em breve", com a conta certa.
      expect(
          find.text('Em breve: dividir por Pingo Doce e Auchan numa só entrega, '
              '51,68 € com 1,50 € pela segunda loja.'),
          findsOneWidget);
      expect(find.text('Seriam 1,56 € a menos do que levar tudo no Auchan.'), findsOneWidget);
      expect(find.text('Dividido por duas lojas (em breve)'), findsOneWidget);
      expect(find.byKey(const Key('lista_barata_dividir_em_breve')), findsOneWidget);
      expect(find.byKey(const Key('lista_barata_parte_pingodoce-guarda')), findsOneWidget);
      expect(find.byKey(const Key('lista_barata_parte_auchan-guarda')), findsOneWidget);
      expect(find.byKey(const Key('lista_barata_loja_mercadona-guarda')), findsOneWidget);
      expect(find.text('9 de 15 produtos'), findsOneWidget);
      // Um laranja só no ecrã.
      expect(find.byType(BoraAccentButton), findsOneWidget);

      await tester.tap(find.byKey(const Key('lista_barata_por_no_carrinho')));
      await tester.pumpAndSettle();
      expect(recebidas.single.$1.id, 'auchan-guarda');
      final escolhas = recebidas.single.$2;
      expect(escolhas.length, 15);
      expect(escolhas.first.produto.id, 'a-leite-1l');
      expect(escolhas.first.unidades, 6);
      expect(escolhas.last.produto.id, 'a-agua');
      expect(escolhas.last.unidades, 6);
    });

    testWidgets('lista vazia não chama o servidor', (tester) async {
      final fonte = FonteFalsa();
      await abrir(tester, fonte, []);
      await tester.tap(find.byKey(const Key('lista_barata_comparar')));
      await tester.pumpAndSettle();
      expect(fonte.pedidos, isEmpty);
      expect(find.byKey(const Key('lista_barata_erro')), findsOneWidget);
    });

    testWidgets('servidor desligado → aviso, sem resultados', (tester) async {
      final fonte = FonteFalsa(resposta: {'ok': false, 'erro': 'desligado'});
      await abrir(tester, fonte, []);
      await tester.enterText(find.byKey(const Key('lista_barata_texto')), 'atum');
      await tester.tap(find.byKey(const Key('lista_barata_comparar')));
      await tester.pumpAndSettle();
      expect(find.text('A lista mais barata não está disponível de momento.'), findsOneWidget);
      expect(find.byType(BoraAccentButton), findsNothing);
    });
  });

  group('entrada da página inicial', () {
    testWidgets('desligado: não aparece', (tester) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: ListaBarataEntrada(fonte: FonteFalsa(ligadoValor: false)))));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lista_barata_entrada')), findsNothing);
    });

    testWidgets('ligado: aparece e abre', (tester) async {
      var abriu = 0;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ListaBarataEntrada(fonte: FonteFalsa(), aoAbrir: () => abriu++))));
      await tester.pumpAndSettle();
      expect(find.text('Lista mais barata da Guarda'), findsOneWidget);
      await tester.tap(find.byKey(const Key('lista_barata_entrada')));
      expect(abriu, 1);
    });
  });

  group('painel admin', () {
    testWidgets('mostra os números, liga e exporta a planilha', (tester) async {
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fonte = _AdminFalso();
      await tester.pumpWidget(MaterialApp(home: AdminListaBarataScreen(fonte: fonte)));
      await tester.pumpAndSettle();
      expect(find.text('8'), findsWidgets);
      expect(find.text('3,67 €'), findsOneWidget);
      // A economia da divisão é teórica; a de uma loja (a real) aparece à parte.
      expect(find.text('Economia média (teórica, 2 lojas)'), findsOneWidget);
      expect(find.text('Economia real média (1 loja)'), findsOneWidget);
      expect(find.text('2,11 €'), findsOneWidget);
      expect(find.text('6,33 €'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const Key('admin_lista_barata_taxa'))).controller!.text, '1,50');

      await tester.tap(find.byKey(const Key('admin_lista_barata_ligado')));
      await tester.pumpAndSettle();
      expect(fonte.definicoes.single, {'ligado': true});

      await tester.tap(find.byKey(const Key('admin_lista_barata_exportar')));
      await tester.pumpAndSettle();
      expect(fonte.exportadas.single.single, [
        isA<String>(),
        '11111111',
        'escrita',
        15,
        15,
        'duas lojas',
        'pingodoce-guarda + auchan-guarda',
        '51,68',
        '1,50',
        '55,35',
        '3,67',
        '2,11',
      ]);
    });

    testWidgets('mudar a taxa pede confirmação (dinheiro)', (tester) async {
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fonte = _AdminFalso();
      await tester.pumpWidget(MaterialApp(home: AdminListaBarataScreen(fonte: fonte)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('admin_lista_barata_taxa')), '2,00');
      await tester.tap(find.byKey(const Key('admin_lista_barata_salvar')));
      await tester.pumpAndSettle();
      expect(find.text('Isto mexe em dinheiro'), findsOneWidget);
      await tester.tap(find.byKey(const Key('admin_lista_barata_confirmar_taxa')));
      await tester.pumpAndSettle();
      expect(fonte.definicoes.single['taxaCents'], 200);
    });
  });
}

class _AdminFalso implements AdminListaBarataFonte {
  final List<Map<String, Object?>> definicoes = [];
  final List<List<List<dynamic>>> exportadas = [];
  bool ligado = false;

  @override
  Future<Map<String, dynamic>> resumo(int dias) async => {
        'ligado': ligado,
        'definicoes': {
          'lojas': ['continente-guarda', 'pingodoce-guarda', 'auchan-guarda', 'mercadona-guarda'],
          'taxa_loja_extra_cents': 150,
          'max_km_entre_lojas': 2,
          'fotos_por_dia': 5,
          'comparacoes_por_dia': 30,
        },
        'comparacoes': 8,
        'clientes': 3,
        'duas_lojas': 2,
        'por_foto': 1,
        'poupanca_media_cents': 367,
        'poupanca_total_cents': 1200,
        'poupanca_uma_loja_media_cents': 211,
        'poupanca_uma_loja_total_cents': 633,
        'sem_resultado': 0,
        'fotos_hoje': 2,
        'por_loja': [
          {'loja': 'auchan-guarda', 'vezes': 5},
        ],
      };

  @override
  Future<List<Map<String, dynamic>>> lista(int dias) async => [
        {
          'criado_em': '2026-12-06T21:00:00Z',
          'cliente': '11111111',
          'origem': 'escrito',
          'n_itens': 15,
          'n_encontrados': 15,
          'recomendacao': 'duas_lojas',
          'lojas': ['pingodoce-guarda', 'auchan-guarda'],
          'total_cents': 5168,
          'taxa_extra_cents': 150,
          'mais_cara_cents': 5535,
          'poupanca_cents': 367,
          'poupanca_uma_loja_cents': 211,
        },
      ];

  @override
  Future<void> definir({
    bool? ligado,
    List<String>? lojas,
    int? taxaCents,
    double? maxKm,
    int? fotosPorDia,
    int? comparacoesPorDia,
  }) async {
    if (ligado != null) {
      this.ligado = ligado;
      definicoes.add({'ligado': ligado});
    } else {
      definicoes.add({'taxaCents': taxaCents, 'maxKm': maxKm, 'lojas': lojas});
    }
  }

  @override
  Future<void> exportar(List<List<dynamic>> linhas) async => exportadas.add(linhas);
}
