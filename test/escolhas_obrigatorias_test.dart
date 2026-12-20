// ESCOLHAS OBRIGATÓRIAS EM TODOS OS CAMINHOS (20/12/2026).
//
// Caso: o Rodrigo (pedido 32f3880d, McDonald's) pôs um Menu McCrispy no
// carrinho sem bebida nem acompanhamento. Regra: produto com grupo
// obrigatório nunca entra no carrinho nem é pago sem as escolhas.
//   1. `CartStore.addItem` recusa a linha sem escolhas;
//   2. o checkout volta a conferir cada linha (`primeiraFalta`);
//   3. o servidor (`create_order`) recusa (migração 20261220190000);
//   4. todo o sítio que chama `addItem` está numa lista conhecida.
import 'dart:convert';
import 'dart:io';

import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/models/order_service_type.dart';
import 'package:bora_app/models/product_option.dart';
import 'package:bora_app/services/opcoes_obrigatorias.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

ProductOptionGroup _g(String nome,
        {bool obrigatorio = true,
        int min = 1,
        int ordem = 0,
        bool disponivel = true}) =>
    ProductOptionGroup(
      id: 'g-$nome',
      productId: 'menu-mccrispy',
      name: nome,
      isRequired: obrigatorio,
      minChoices: min,
      sortOrder: ordem,
      items: [
        ProductOptionItem(
            id: 'i-$nome',
            groupId: 'g-$nome',
            name: 'Opção $nome',
            isAvailable: disponivel),
      ],
    );

final _gruposMenu = [
  _g('Selecione o Tamanho', ordem: 0),
  _g('Selecione o seu acompanhamento', ordem: 1),
  _g('Selecione a sua bebida', ordem: 2),
  _g('Deseja adicionar um molho?', obrigatorio: false, min: 0, ordem: 3),
];

List<Map<String, dynamic>> _json(List<ProductOptionGroup> gs) => [
      for (final g in gs)
        {
          'id': g.id,
          'product_id': g.productId,
          'name': g.name,
          'is_required': g.isRequired,
          'min_choices': g.minChoices,
          'max_choices': 1,
          'sort_order': g.sortOrder,
          'product_option_items': [
            for (final i in g.items)
              {
                'id': i.id,
                'name': i.name,
                'is_available': i.isAvailable,
              }
          ],
        }
    ];

CartItem _menu({List<SelectedOption> escolhas = const []}) => CartItem(
      productId: 'menu-mccrispy',
      name: 'Menu McCrispy',
      price: 9.0,
      basePrice: 7.8,
      selectedOptions: escolhas,
    );

const _todasEscolhas = [
  SelectedOption(group: 'Selecione o Tamanho', items: ['Opção Selecione o Tamanho']),
  SelectedOption(
      group: 'Selecione o seu acompanhamento',
      items: ['Opção Selecione o seu acompanhamento']),
  SelectedOption(
      group: 'Selecione a sua bebida', items: ['Opção Selecione a sua bebida']),
];

int _estado = 200;
List<Map<String, dynamic>> _servidor = const [];

String _ler(String caminho) => File(caminho).readAsStringSync();

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:1',
      anonKey: 'teste',
      debug: false,
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
      httpClient: MockClient((req) async {
        final corpo = req.url.path.endsWith('/product_option_groups')
            ? jsonEncode(_servidor)
            : '[]';
        return http.Response(corpo, _estado,
            request: req,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    OpcoesObrigatorias.limpar();
    _estado = 200;
    _servidor = _json(_gruposMenu);
  });

  group('gruposEmFalta (a regra)', () {
    test('menu sem nenhuma escolha: faltam os 3 grupos obrigatórios, por ordem',
        () {
      expect(OpcoesObrigatorias.gruposEmFalta(_gruposMenu, const []), [
        'Selecione o Tamanho',
        'Selecione o seu acompanhamento',
        'Selecione a sua bebida',
      ]);
    });

    test('sem bebida: falta só a bebida', () {
      final escolhas = _todasEscolhas.sublist(0, 2);
      expect(OpcoesObrigatorias.gruposEmFalta(_gruposMenu, escolhas),
          ['Selecione a sua bebida']);
    });

    test('tudo escolhido: nada falta (o molho opcional não conta)', () {
      expect(
          OpcoesObrigatorias.gruposEmFalta(_gruposMenu, _todasEscolhas), isEmpty);
    });

    test('is_required com min_choices 0 pede pelo menos 1 escolha', () {
      final g = _g('Bebida', min: 0);
      expect(OpcoesObrigatorias.minimoExigido(g), 1);
      expect(OpcoesObrigatorias.gruposEmFalta([g], const []), ['Bebida']);
    });

    test('grupo sem opções disponíveis não bloqueia ninguém', () {
      final g = _g('Bebida', disponivel: false);
      expect(OpcoesObrigatorias.gruposEmFalta([g], const []), isEmpty);
    });

    test('min_choices 2 pede 2 escolhas', () {
      final g = _g('Molhos', min: 2);
      expect(
          OpcoesObrigatorias.gruposEmFalta(
              [g], const [SelectedOption(group: 'Molhos', items: ['A'])]),
          ['Molhos']);
      expect(
          OpcoesObrigatorias.gruposEmFalta(
              [g], const [SelectedOption(group: 'Molhos', items: ['A', 'B'])]),
          isEmpty);
    });

    test('mensagem PT-PT', () {
      expect(OpcoesObrigatorias.mensagemFalta(['Bebida', 'Tamanho']),
          'Falta escolher: Bebida, Tamanho');
    });
  });

  group('CartStore.addItem (o carrinho recusa)', () {
    CartStore carrinho() => CartStore()
      ..configureSession(
          serviceType: OrderServiceType.restaurant, vendorName: 'McDonald\'s');

    test('menu com grupo obrigatório e sem escolhas NÃO entra', () {
      OpcoesObrigatorias.registar({'menu-mccrispy'});
      final cart = carrinho();
      final entrou = cart.addItem(_menu());
      expect(entrou, isFalse);
      expect(cart.items, isEmpty);
      expect(cart.ultimaRecusaPorEscolha, 'Menu McCrispy');
    });

    test('o mesmo menu com as escolhas entra', () {
      OpcoesObrigatorias.registar({'menu-mccrispy'});
      final cart = carrinho();
      final entrou = cart.addItem(_menu(escolhas: _todasEscolhas));
      expect(entrou, isTrue);
      expect(cart.items, hasLength(1));
      expect(cart.ultimaRecusaPorEscolha, isNull);
    });

    test('produto sem grupos obrigatórios entra direto (bebida avulsa)', () {
      OpcoesObrigatorias.registar({'menu-mccrispy'});
      final cart = carrinho();
      final entrou = cart.addItem(CartItem(
          productId: 'coca-cola-33', name: 'Coca-Cola', price: 2.0));
      expect(entrou, isTrue);
      expect(cart.items, hasLength(1));
    });
  });

  group('checkout (primeiraFalta)', () {
    test('o carrinho com o menu sem bebida é travado com "Falta escolher"',
        () async {
      final falta = await OpcoesObrigatorias.primeiraFalta(
          [_menu(escolhas: _todasEscolhas.sublist(0, 2))]);
      expect(falta, isNotNull);
      expect(falta!.mensagem, 'Falta escolher: Selecione a sua bebida');
      expect(falta.produto, 'Menu McCrispy');
    });

    test('o menu completo passa', () async {
      expect(
          await OpcoesObrigatorias.primeiraFalta(
              [_menu(escolhas: _todasEscolhas)]),
          isNull);
    });

    test('um produto sem grupos passa', () async {
      _servidor = const [];
      expect(
          await OpcoesObrigatorias.primeiraFalta(
              [CartItem(productId: 'agua', name: 'Água', price: 1)]),
          isNull);
    });

    test('erro de rede nunca bloqueia um pedido bom (o servidor decide)',
        () async {
      _estado = 500;
      expect(await OpcoesObrigatorias.primeiraFalta([_menu()]), isNull);
    });
  });

  group('todos os caminhos que juntam ao carrinho', () {
    // Cada ficheiro de `lib/` que chama `addItem(` tem de estar aqui. Um
    // ficheiro novo faz este teste falhar: obriga a rever o caminho novo
    // (abrir a ficha / levar as escolhas) antes de o dar por pronto.
    const caminhos = <String, String>{
      'lib/screens/product_detail_screen.dart': 'ficha do produto (junta com as escolhas; "Adicionar" só ativo com os grupos completos)',
      'lib/screens/restaurant_menu_screen.dart': '"+" do cartão, destaque, lista de secção, caminho antigo (todos abrem a ficha com opções)',
      'lib/screens/store_products_screen.dart': '"+" da loja/mercado e variantes',
      'lib/widgets/market/market_product_card.dart': 'cartão do mercado (lupa, favoritos, faixas)',
      'lib/widgets/juntar_mais_tira.dart': '"Juntar mais" no carrinho',
      'lib/widgets/checkin/premio_opcoes_sheet.dart': 'prémio do check-in (leva as escolhas)',
      'lib/screens/camisola_gfc_ficha.dart': 'camisola do Guarda FC (leva as escolhas)',
      'lib/screens/client/assistant/assistant_encher_carrinho.dart': 'Amigo Bora (artigos com opções ficam para o cliente escolher na loja)',
      'lib/screens/client/descobrir/encher_carrinho_da_lista.dart': 'listas prontas / lista barata',
      'lib/services/reorder_service.dart': 'pedir de novo / repetir pedido',
      'lib/stores/pedido_grupo_store.dart': 'pedido em grupo (linhas com escolhas)',
    };

    test('a lista de ficheiros que chamam addItem não mudou sem revisão', () {
      final achados = <String>{};
      for (final f in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        final caminho = f.path.replaceAll('\\', '/');
        if (caminho == 'lib/stores/cart_store.dart') continue;
        final texto = f.readAsStringSync();
        final linhas = texto.split('\n').where((l) {
          final t = l.trimLeft();
          return !t.startsWith('//') && !t.startsWith('///');
        });
        if (linhas.any((l) => RegExp(r'\baddItem\(').hasMatch(l))) {
          achados.add(caminho);
        }
      }
      expect(achados, caminhos.keys.toSet(),
          reason: 'Caminho novo para o carrinho: abre a ficha quando há '
              'opções e acrescenta-o a esta lista.');
    });

    test('cada caminho sem escolhas guarda-se com opções, ou leva escolhas',
        () {
      const guardas = [
        'temOpcoes',
        'hasRequiredOptions',
        'selectedOptions',
        'podeEntrarDireto',
        '_selected',
        'SelectedOption',
        'ultimaRecusaPorEscolha',
      ];
      for (final caminho in caminhos.keys) {
        final texto = _ler(caminho);
        expect(guardas.any(texto.contains), isTrue,
            reason: '$caminho chama addItem sem nenhuma guarda de opções');
      }
    });

    test('o carrinho é a rede de segurança para todos', () {
      final fonte = _ler('lib/stores/cart_store.dart');
      expect(fonte, contains('OpcoesObrigatorias.exigeEscolha(item.productId)'));
      expect(fonte, contains('bool addItem(CartItem item)'));
    });

    test('o "+" e a lupa/favoritos/faixas/home passam pelos cartões com guarda',
        () {
      // Lupa (global_search), favoritos e faixas da home abrem a loja ou a
      // ficha; não chamam addItem diretamente (ver teste da lista acima).
      for (final c in [
        'lib/screens/global_search_screen.dart',
        'lib/screens/client_favorites_screen.dart',
      ]) {
        if (File(c).existsSync()) {
          expect(_ler(c).contains('addItem('), isFalse,
              reason: '$c não deve juntar ao carrinho sem passar pela ficha');
        }
      }
    });

    test('checkout valida antes de pagar', () {
      final fonte = _ler('lib/screens/cart_screen.dart');
      final a = fonte.indexOf('OpcoesObrigatorias.primeiraFalta(');
      final b = fonte.indexOf('garantirContactoDoCliente(');
      expect(a, isNonNegative);
      expect(a, lessThan(b),
          reason: 'a validação das escolhas vem antes do contacto/pagamento');
    });

    test('a ficha exige pelo menos 1 escolha nos grupos obrigatórios', () {
      final fonte = _ler('lib/screens/product_detail_screen.dart');
      expect(fonte, contains('OpcoesObrigatorias.minimoExigido(g)'));
    });
  });

  group('servidor', () {
    test('create_order valida as escolhas antes de qualquer conta', () {
      final sql = _ler(
          'supabase/migrations/20261220190000_escolhas_obrigatorias_servidor.sql');
      expect(sql, contains('ESCOLHA_OBRIGATORIA: Falta escolher'));
      final a = sql.indexOf('perform public._validar_escolhas_obrigatorias(p_input)');
      final b = sql.indexOf('_create_order_core(p_input)');
      expect(a, isNonNegative);
      expect(a, lessThan(b));
      // Nunca deixar dinheiro cobrado sem pedido.
      expect(sql, contains("payment_already_confirmed"));
      // Não mexe em preços nem na conta.
      expect(sql.contains('create or replace function public._create_order_core'),
          isFalse);
    });

    test('o robô do WhatsApp só vende produtos sem grupos de opções', () {
      final fonte = _ler('supabase/functions/vendas-whatsapp/index.ts');
      expect(fonte, contains("from('product_option_groups').select('product_id')"));
      expect(fonte, contains('!comOpcoes.has('));
    });
  });
}
