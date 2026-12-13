// Guarda FC (13/12/2026): link que enche o carrinho, demonstração e quadrado.
import 'dart:io';

import 'package:bora_app/models/partner_product.dart';
import 'package:bora_app/models/product_option.dart';
import 'package:bora_app/screens/admin/admin_vitrine_demo_card.dart';
import 'package:bora_app/services/link_carrinho.dart';
import 'package:bora_app/services/pricing_service.dart';
import 'package:bora_app/services/vitrine_demo.dart';
import 'package:flutter_test/flutter_test.dart';

PartnerProduct camisola(String id, {bool disponivel = true}) => PartnerProduct(
      id: id,
      restaurantId: kLojaGuardaFc,
      name: id == kGfcKitGr ? 'Camisola de guarda-redes 2026/27' : 'Camisola principal 2026/27',
      description: '',
      price: 20,
      photoUrl: '',
      isAvailable: disponivel,
    );

List<ProductOptionGroup> gruposDe(String pid) => [
      ProductOptionGroup(
        id: '$pid-tam',
        productId: pid,
        name: 'Tamanho',
        isRequired: true,
        minChoices: 1,
        items: [
          for (final t in ['S', 'M', 'L', 'XL', 'XXL'])
            ProductOptionItem(id: '$pid-$t', groupId: '$pid-tam', name: t),
        ],
      ),
      ProductOptionGroup(
        id: '$pid-nome',
        productId: pid,
        name: 'Nome',
        inputTipo: 'texto',
        inputMaxLen: 12,
        items: [ProductOptionItem(id: '$pid-n', groupId: '$pid-nome', name: 'Com nome', priceAdd: 5)],
      ),
      ProductOptionGroup(
        id: '$pid-num',
        productId: pid,
        name: 'Número',
        inputTipo: 'numero',
        inputMin: 1,
        inputMax: 99,
        items: [ProductOptionItem(id: '$pid-u', groupId: '$pid-num', name: 'Com número', priceAdd: 5)],
      ),
    ];

ResultadoLink montar(String query, {bool partner = true}) => montarItensDoLink(
      LinkCarrinho.ler(query),
      produtos: [camisola(kGfcKitPrincipal), camisola(kGfcKitGr)],
      grupos: {kGfcKitPrincipal: gruposDe(kGfcKitPrincipal), kGfcKitGr: gruposDe(kGfcKitGr)},
      isPartnerStore: partner,
    );

void main() {
  group('ler o link', () {
    test('cada add começa uma linha; os outros parâmetros vão para a linha de cima', () {
      final l = LinkCarrinho.ler(
          '?add=$kGfcKitPrincipal&kit=principal&tam=M&nome=SILVA&num=7&qtd=2&add=$kGfcKitGr&tam=XL&demo=abc12345ef');
      expect(l.linhas, hasLength(2));
      expect(l.linhas[0].tam, 'M');
      expect(l.linhas[0].nome, 'SILVA');
      expect(l.linhas[0].num, '7');
      expect(l.linhas[0].qtd, '2');
      expect(l.linhas[1].productId, kGfcKitGr);
      expect(l.linhas[1].tam, 'XL');
      expect(l.linhas[1].nome, isNull);
      expect(l.chaveDemo, 'abc12345ef');
    });

    test('sem add não há carrinho; parâmetros antes do primeiro add ficam de fora', () {
      final l = LinkCarrinho.ler('tam=M&nome=SILVA');
      expect(l.vazio, isTrue);
      expect(LinkCarrinho.ler(null).vazio, isTrue);
      expect(LinkCarrinho.ler('demo=abc12345ef').chaveDemo, 'abc12345ef');
    });

    test('nome com espaço codificado e máximo de 10 linhas', () {
      expect(LinkCarrinho.ler('add=x&nome=JO%C3%83O+S').linhas.single.nome, 'JOÃO S');
      final muitas = List.filled(12, 'add=$kGfcKitPrincipal&tam=M').join('&');
      final l = LinkCarrinho.ler(muitas);
      expect(l.linhas, hasLength(LinkCarrinho.maxLinhas));
      expect(l.cortadas, 2);
      expect(montar(muitas).avisos.first, contains('mais de 10'));
    });
  });

  group('encher o carrinho', () {
    test('camisola com tamanho, nome e número: preço do servidor (20 + 5 + 5)', () {
      final r = montar('add=$kGfcKitPrincipal&tam=m&nome=silva&num=07&qtd=2&preco=1');
      expect(r.avisos, isEmpty);
      final it = r.itens.single;
      expect(it.productId, kGfcKitPrincipal);
      expect(it.quantity, 2);
      expect(it.basePrice, 20);
      expect(it.price, PricingService.applyMarkup(30, true));
      expect(it.selectedOptions.map((o) => o.group), ['Tamanho', 'Nome', 'Número']);
      expect(it.selectedOptions[0].items, ['M']);
      expect(it.selectedOptions[1].texto, 'SILVA');
      expect(it.selectedOptions[2].texto, '7');
    });

    test('o preço segue a regra da loja (não-parceira com a margem), nunca o link', () {
      final r = montar('add=$kGfcKitPrincipal&tam=L', partner: false);
      expect(r.itens.single.price, PricingService.applyMarkup(20, false));
    });

    test('kit=gr escolhe a camisola de guarda-redes', () {
      final r = montar('add=$kGfcKitPrincipal&kit=gr&tam=S');
      expect(r.itens.single.productId, kGfcKitGr);
    });

    test('valores inválidos: ignorados com aviso', () {
      final r = montar('add=$kGfcKitPrincipal&kit=azul&tam=M&nome=R2D2&num=150&qtd=50');
      final it = r.itens.single;
      expect(it.productId, kGfcKitPrincipal);
      expect(it.quantity, 1);
      expect(it.price, PricingService.applyMarkup(20, true));
      expect(it.selectedOptions.map((o) => o.group), ['Tamanho']);
      expect(r.avisos, hasLength(4));
    });

    test('sem tamanho, tamanho que não existe, produto de fora ou esgotado: a linha não entra', () {
      expect(montar('add=$kGfcKitPrincipal').itens, isEmpty);
      expect(montar('add=$kGfcKitPrincipal&tam=XS').itens, isEmpty);
      expect(montar('add=boom-hamburguer&tam=M').itens, isEmpty);
      final esgotado = montarItensDoLink(LinkCarrinho.ler('add=$kGfcKitGr&tam=M'),
          produtos: [camisola(kGfcKitGr, disponivel: false)],
          grupos: {kGfcKitGr: gruposDe(kGfcKitGr)},
          isPartnerStore: true);
      expect(esgotado.itens, isEmpty);
      expect(esgotado.avisos.single, contains('esgotado'));
    });

    test('vários add: as duas camisolas no carrinho', () {
      final r = montar('add=$kGfcKitPrincipal&tam=M&add=$kGfcKitGr&tam=XL&nome=COSTA');
      expect(r.itens.map((i) => i.productId), [kGfcKitPrincipal, kGfcKitGr]);
      expect(r.itens[1].price, PricingService.applyMarkup(25, true));
    });
  });

  group('demonstração', () {
    test('a chave só aceita letras e números (8 a 64)', () {
      expect(VitrineDemo.chaveValida('3f9a1c0b7e2d4a6f8b10'), isTrue);
      expect(VitrineDemo.chaveValida('curta'), isFalse);
      expect(VitrineDemo.chaveValida("abc12345'; drop"), isFalse);
    });

    test('o painel mostra o link no formato que a app lê', () {
      final link = linkDemonstracao(kLojaGuardaFc, 'abc12345ef');
      expect(link, 'https://app.boraguarda.com/#/loja/guarda-fc-loja?demo=abc12345ef');
      expect(LinkCarrinho.ler(link.split('#/loja/guarda-fc-loja').last).chaveDemo, 'abc12345ef');
    });
  });

  test('quadrado Guarda FC: ladrilho cheio no sítio das categorias', () {
    final f = File('assets/categories/cat_guarda_fc.png');
    expect(f.existsSync(), isTrue);
    final b = f.readAsBytesSync();
    // PNG 1024×1024 como os outros ladrilhos novos (largura/altura no IHDR).
    expect(b.sublist(1, 4), 'PNG'.codeUnits);
    int u32(int o) => (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
    expect(u32(16), 1024);
    expect(u32(20), 1024);
    final home = File('lib/screens/client_home_screen.dart').readAsStringSync();
    expect(home, contains("'assets/categories/cat_guarda_fc.png'"));
    expect(home, contains('restaurantById(kLojaGuardaFc)'));
  });
}
