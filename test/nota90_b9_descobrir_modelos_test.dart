// nota-90-2026-12-05, bloco B9 "Descobrir": modelos e regras puras.
//  - uma coleção só aparece com 3 lojas que a app conhece, pela ordem do
//    servidor;
//  - uma lista pronta vira linhas de carrinho pelo MESMO preço do "+" da loja
//    (`PricingService.applyMarkup`), e produto com opções nunca entra.
import 'package:bora_app/models/descobrir.dart';
import 'package:bora_app/models/partner_product.dart';
import 'package:bora_app/models/restaurant_model.dart';
import 'package:bora_app/screens/admin/admin_descobrir_screen.dart';
import 'package:bora_app/services/descobrir_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/pricing_service.dart';
import 'package:bora_app/services/promocoes_service.dart';
import 'package:bora_app/utils/lista_pronta_carrinho.dart';
import 'package:flutter_test/flutter_test.dart';

RestaurantModel loja(String id) => RestaurantModel(
      id: id,
      name: 'Loja $id',
      phone: '',
      address: '',
      email: '',
      photoUrl: '',
      cuisineType: '',
      isPartner: false,
      category: BusinessCategory.restaurant,
    );

PartnerProduct produto(
  String id, {
  double preco = 1.0,
  bool comOpcoes = false,
}) =>
    PartnerProduct(
      id: id,
      restaurantId: 'continente-guarda',
      name: 'Produto $id',
      description: '',
      price: preco,
      photoUrl: '',
      isAvailable: true,
      hasRequiredOptions: comOpcoes,
    );

void main() {
  group('coleções', () {
    test('lê a linha do servidor: só a ordem das lojas, sem repetidos', () {
      final c = ColecaoLojas.fromJson({
        'colecao': 'a_bombar_hoje',
        'janela_horas': 72,
        'lojas': ['b', 'a', 'b', '', null, 'c'],
      })!;
      expect(c.colecao, ColecaoDescobrir.aBombarHoje);
      expect(c.lojaIds, ['b', 'a', 'c']);
      expect(c.janelaHoras, 72);
      expect(c.ligada, isTrue);
      expect(c.visivel, isTrue);
    });

    test('coleção que esta versão não conhece é ignorada', () {
      expect(
          ColecaoLojas.fromJson({'colecao': 'do_futuro', 'lojas': []}), isNull);
    });

    test('só aparece com 3 lojas conhecidas, pela ordem do servidor', () {
      final conhecidas = [loja('a'), loja('b'), loja('c'), loja('d')];
      final colecoes = [
        // 3 conhecidas (a "x" foi escondida entretanto) → aparece.
        const ColecaoLojas(
            colecao: ColecaoDescobrir.bemAvaliados,
            lojaIds: ['c', 'x', 'a', 'b']),
        // só 2 conhecidas → não aparece.
        const ColecaoLojas(
            colecao: ColecaoDescobrir.osDaTerra, lojaIds: ['a', 'x', 'y', 'b']),
        // desligada no painel → não aparece.
        const ColecaoLojas(
            colecao: ColecaoDescobrir.paraOFrio,
            lojaIds: ['a', 'b', 'c'],
            ligada: false),
        // o servidor diz que não é visível → não aparece.
        const ColecaoLojas(
            colecao: ColecaoDescobrir.novosNoBora,
            lojaIds: ['a', 'b', 'c'],
            visivel: false),
      ];
      final mostra = colecoesParaMostrar(colecoes, conhecidas);
      expect(mostra, hasLength(1));
      expect(mostra.single.colecao.colecao, ColecaoDescobrir.bemAvaliados);
      expect(mostra.single.lojas.map((l) => l.id), ['c', 'a', 'b']);
      expect(kMinimoLojasColecao, 3);
    });
  });

  group('listas prontas', () {
    test('lê a lista e segura as unidades entre 1 e 20', () {
      final l = ListaPronta.fromJson({
        'id': 'u1',
        'slug': 'pequeno-almoco',
        'titulo': 'Pequeno-almoço',
        'icone': 'cafe',
        'ordem': 1,
        'itens': [
          {'nome': 'Leite', 'pesquisa': 'leite meio gordo', 'unidades': 2},
          {'nome': 'Pão', 'unidades': 99},
          {'nome': '', 'pesquisa': 'sem nome'},
        ],
      })!;
      expect(l.itens.map((i) => i.nome), ['Leite', 'Pão']);
      expect(l.itens[0].unidades, 2);
      expect(l.itens[1].pesquisa, 'Pão', reason: 'sem pesquisa usa o nome');
      expect(l.itens[1].unidades, 20);
      expect(ListaPronta.fromJson({'slug': '', 'titulo': 'x'}), isNull);
    });

    test('lista resolvida: erro do servidor e marcas sem repetidos', () {
      PartnerProduct? parse(Map<String, dynamic> m) =>
          produto('${m['id']}', preco: (m['price'] as num).toDouble());

      final erro = ListaResolvida.fromJson(
          {'ok': false, 'erro': 'mercado_indisponivel'}, parse);
      expect(erro.erro, 'mercado_indisponivel');
      expect(erro.temProdutos, isFalse);

      final ok = ListaResolvida.fromJson({
        'ok': true,
        'itens': [
          {
            'nome': 'Leite',
            'unidades': 2,
            'opcoes': [
              {'id': 'l1', 'price': 0.89},
              {'id': 'l1', 'price': 0.89},
              {'id': 'l2', 'price': 0.95},
            ],
          },
          {'nome': 'Fiambre', 'unidades': 1, 'opcoes': []},
        ],
      }, parse);
      expect(ok.erro, isNull);
      expect(ok.linhas, hasLength(2));
      expect(ok.linhas[0].opcoes.map((p) => p.id), ['l1', 'l2']);
      expect(ok.linhas[0].unidades, 2);
      expect(ok.linhas[1].opcoes, isEmpty);
      expect(ok.temProdutos, isTrue);
    });

    test('o preço da linha de carrinho é o do PricingService, nunca outro', () {
      final escolhas = [
        EscolhaLista(produto: produto('l1', preco: 0.89), unidades: 2),
        EscolhaLista(produto: produto('m1', preco: 1.99), unidades: 1),
      ];
      final naoParceiro = itensParaOCarrinho(escolhas,
          lojaParceira: false, temOpcoes: (_) => false);
      expect(naoParceiro, hasLength(2));
      for (var i = 0; i < escolhas.length; i++) {
        final base = escolhas[i].produto.price;
        expect(naoParceiro[i].price, PricingService.applyMarkup(base, false));
        expect(naoParceiro[i].basePrice, base);
        expect(naoParceiro[i].quantity, escolhas[i].unidades);
        expect(precoMostrado(escolhas[i].produto, lojaParceira: false),
            naoParceiro[i].price,
            reason: 'o que se mostra é o que entra no carrinho');
      }
      final parceiro = itensParaOCarrinho(escolhas,
          lojaParceira: true, temOpcoes: (_) => false);
      expect(parceiro.first.price, PricingService.applyMarkup(0.89, true));
    });

    test('com promoção ativa na loja, a lista usa o preço promocional como o "+"',
        () async {
      final antes = PromocoesLoja.instance;
      addTearDown(() => PromocoesLoja.usarParaTeste(antes));
      PromocoesLoja.usarParaTeste(PromocoesLoja(
        buscar: (loja) async => loja == 'lidl'
            ? [
                {'product_id': 'l1', 'price': 2.56, 'discount_price': 2.29},
              ]
            : const [],
      ));
      await PromocoesLoja.instance.garantir('lidl');
      final escolhas = [
        EscolhaLista(produto: produto('l1', preco: 2.56), unidades: 1),
        EscolhaLista(produto: produto('m1', preco: 1.99), unidades: 1),
      ];
      final itens = itensParaOCarrinho(escolhas,
          lojaParceira: false, temOpcoes: (_) => false, lojaId: 'lidl');
      expect(itens[0].basePrice, 2.29,
          reason: 'o catálogo é o promocional, que o servidor cobra');
      expect(itens[0].price, PricingService.applyMarkup(2.29, false));
      expect(
          precoMostrado(escolhas[0].produto, lojaParceira: false, lojaId: 'lidl'),
          itens[0].price);
      expect(itens[1].basePrice, 1.99, reason: 'sem promoção fica o normal');
      // Sem loja (ou outra loja) fica o preço normal.
      expect(precoMostrado(escolhas[0].produto, lojaParceira: false),
          PricingService.applyMarkup(2.56, false));
    });

    test('produto com opções ou sem preço nunca entra direto (regra do "+")',
        () {
      final escolhas = [
        EscolhaLista(produto: produto('simples'), unidades: 1),
        EscolhaLista(produto: produto('marcado', comOpcoes: true), unidades: 1),
        EscolhaLista(produto: produto('com-grupo'), unidades: 1),
        EscolhaLista(produto: produto('gratis', preco: 0), unidades: 1),
      ];
      final itens = itensParaOCarrinho(escolhas,
          lojaParceira: false, temOpcoes: (id) => id == 'com-grupo');
      expect(itens.map((i) => i.productId), ['simples']);
    });
  });

  group('interruptor e tempo', () {
    test('feature_descobrir nasce desligado na app', () {
      InterruptoresApp.instance.definirParaTeste({});
      expect(InterruptoresApp.descobrir, 'feature_descobrir');
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.descobrir),
          isFalse);
    });

    test('o servidor tem menos de 10 s para resolver uma lista', () {
      expect(DescobrirService.limiteResolver,
          lessThan(const Duration(seconds: 10)));
    });
  });

  group('painel: texto ↔ produtos da lista', () {
    test('uma linha por produto: nome | o que procurar | unidades', () {
      final itens = itensDeTexto(
          'Leite | leite meio gordo | 2\n\nPão\nOvos | ovos classe m\nX||99');
      expect(itens.map((i) => i.nome), ['Leite', 'Pão', 'Ovos', 'X']);
      expect(itens[0].pesquisa, 'leite meio gordo');
      expect(itens[0].unidades, 2);
      expect(itens[1].pesquisa, 'Pão');
      expect(itens[1].unidades, 1);
      expect(itens[3].unidades, 20);
      expect(itensDeTexto(textoDeItens(itens)).map((i) => i.toJson()),
          itens.map((i) => i.toJson()));
    });

    test('o identificador sai do título, no formato que a tabela aceita', () {
      final formato = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');
      for (final (titulo, slug) in const [
        ('Pequeno-almoço', 'pequeno-almoco'),
        ('  Churrasco de Domingo! ', 'churrasco-de-domingo'),
        ('Lanche às 5', 'lanche-as-5'),
      ]) {
        expect(slugDeTitulo(titulo), slug);
        expect(formato.hasMatch(slug), isTrue);
      }
    });
  });
}
