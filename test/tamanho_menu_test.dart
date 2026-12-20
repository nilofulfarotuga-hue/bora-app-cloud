// fecho-20-12, bloco 2 — o tamanho do menu manda em tudo (Danilo, 20/12/2026).
// Provas: pedido da4dd1ab (McMenu McChicken Médio com "Fanta Laranja Zero Grande") e
// c5a69e82 (McMenu Big Mac Grande com "Fuze Tea Médio").
import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/models/product_option.dart';
import 'package:bora_app/services/tamanho_menu.dart';
import 'package:bora_app/widgets/driver_item_options.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ProductOptionItem _i(String id, String g, String nome) =>
    ProductOptionItem(id: id, groupId: g, name: nome);

List<ProductOptionGroup> _mcMenu() => [
      ProductOptionGroup(id: 'g1', productId: 'p', name: 'Selecione o Tamanho', isRequired: true, minChoices: 1, items: [
        ProductOptionItem(id: 'medio', groupId: 'g1', name: 'Médio (Medium)'),
        ProductOptionItem(id: 'grande', groupId: 'g1', name: 'Grande (Large)', priceAdd: 1.57),
      ]),
      ProductOptionGroup(id: 'g2', productId: 'p', name: 'Selecione o seu acompanhamento', items: [
        _i('bat', 'g2', 'Batata'),
        _i('sal', 'g2', 'Salada Mista'),
      ]),
      ProductOptionGroup(id: 'g3', productId: 'p', name: 'Selecione a sua bebida', items: [
        _i('cz', 'g3', 'Coca-Cola Zero Média'),
        _i('fz', 'g3', 'Fanta Laranja Zero Grande'),
        _i('ft', 'g3', 'Fuze Tea Pêssego Hibisco Zero Açúcar Médio'),
        _i('ag', 'g3', 'Água 0,5L'),
      ]),
    ];

void main() {
  test('tamanhoDoTexto reconhece médio, grande e pequeno', () {
    expect(tamanhoDoTexto('Médio (Medium)'), TamanhoMenu.medio);
    expect(tamanhoDoTexto('Coca-Cola Média'), TamanhoMenu.medio);
    expect(tamanhoDoTexto('Grande (Large)'), TamanhoMenu.grande);
    expect(tamanhoDoTexto('Fanta Laranja Zero Grande'), TamanhoMenu.grande);
    expect(tamanhoDoTexto('Pequeno'), TamanhoMenu.pequeno);
    expect(tamanhoDoTexto('Água 0,5L'), isNull);
    expect(tamanhoDoTexto('Batata'), isNull);
  });

  test('menu Grande só deixa escolher bebida grande (e as sem tamanho)', () {
    final g = _mcMenu();
    final t = tamanhoEscolhido(g, {'g1': {'grande'}});
    expect(t, TamanhoMenu.grande);
    final bebidas = itensVisiveis(g[2], t).map((i) => i.name).toList();
    expect(bebidas, ['Fanta Laranja Zero Grande', 'Água 0,5L']);
    expect(itensVisiveis(g[1], t).map((i) => i.name), ['Batata', 'Salada Mista']);
  });

  test('menu Médio não mostra a Fanta Grande (caso da4dd1ab)', () {
    final g = _mcMenu();
    final t = tamanhoEscolhido(g, {'g1': {'medio'}});
    final bebidas = itensVisiveis(g[2], t).map((i) => i.name).toList();
    expect(bebidas, isNot(contains('Fanta Laranja Zero Grande')));
    expect(bebidas, containsAll(['Coca-Cola Zero Média', 'Água 0,5L']));
  });

  test('sem tamanho escolhido mostra tudo; o grupo do tamanho nunca se filtra', () {
    final g = _mcMenu();
    expect(tamanhoEscolhido(g, {}), isNull);
    expect(itensVisiveis(g[2], null).length, 4);
    expect(itensVisiveis(g[0], TamanhoMenu.grande).length, 2);
  });

  test('defensivo: se o filtro esvaziasse o grupo, mostra tudo', () {
    final g = ProductOptionGroup(id: 'x', productId: 'p', name: 'Bebida', items: [_i('a', 'x', 'Sumo Médio')]);
    expect(itensVisiveis(g, TamanhoMenu.grande).length, 1);
  });

  testWidgets('estafeta: linha do menu Grande diz "GRANDE: bebida e batata grandes"', (tester) async {
    final item = CartItem(
      productId: 'p',
      name: 'McMenu Big Mac',
      price: 12.9,
      quantity: 1,
      selectedOptions: [
        SelectedOption(group: 'Selecione o Tamanho', items: ['Grande (Large)']),
        SelectedOption(group: 'Selecione a sua bebida', items: ['Fanta Laranja Zero Grande']),
      ],
    );
    expect(avisoTamanhoMenu(item), 'GRANDE: bebida e batata grandes');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AvisoTamanhoMenu(item: item))));
    expect(find.byKey(const Key('aviso_tamanho_menu')), findsOneWidget);
    expect(find.text('GRANDE: bebida e batata grandes'), findsOneWidget);
  });

  test('estafeta: menu Médio e produto sem menu', () {
    final medio = CartItem(productId: 'p', name: 'McMenu', price: 10, quantity: 1, selectedOptions: [
      SelectedOption(group: 'Tamanho', items: ['Médio']),
      SelectedOption(group: 'Bebida', items: ['Coca-Cola Média']),
    ]);
    expect(avisoTamanhoMenu(medio), 'MÉDIO: bebida e batata médias');
    final acai = CartItem(productId: 'q', name: 'Açaí', price: 5, quantity: 1, selectedOptions: [
      SelectedOption(group: 'Tamanho', items: ['Grande 500ml']),
    ]);
    expect(avisoTamanhoMenu(acai), isNull);
  });
}
