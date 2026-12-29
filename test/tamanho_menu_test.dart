// fecho-20-12, bloco 2 — o tamanho do menu manda em tudo (Danilo, 20/12/2026).
// Provas: pedido da71450d (McMenu McChicken Médio com "Fanta Laranja Zero Grande") e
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

  // Revisão do Juiz (20/12): no catálogo real o tamanho no nome da bebida é só a bebida base e há
  // erros (Fanta "Grande" nos McMenus). Filtrar por ele tirava a Coca-Cola do menu Grande.
  test('nenhuma bebida desaparece: Grande e Médio veem as mesmas bebidas', () {
    final g = _mcMenu();
    final grande = itensVisiveis(g[2], tamanhoEscolhido(g, {'g1': {'grande'}})).map((i) => i.id).toList();
    final medio = itensVisiveis(g[2], tamanhoEscolhido(g, {'g1': {'medio'}})).map((i) => i.id).toList();
    expect(grande, ['cz', 'fz', 'ft', 'ag']);
    expect(medio, grande);
    expect(itensVisiveis(g[1], TamanhoMenu.grande).map((i) => i.name), ['Batata', 'Salada Mista']);
  });

  test('num menu com tamanho a bebida mostra-se sem tamanho', () {
    expect(temGrupoDoTamanho(_mcMenu()), isTrue);
    expect(nomeSemTamanho('Coca-Cola Zero Média'), 'Coca-Cola Zero');
    expect(nomeSemTamanho('Fanta Laranja Zero Grande'), 'Fanta Laranja Zero');
    expect(nomeSemTamanho('Fuze Tea Pêssego Hibisco Zero Açúcar Médio'), 'Fuze Tea Pêssego Hibisco Zero Açúcar');
    expect(nomeSemTamanho('Batata Pequena'), 'Batata');
    expect(nomeSemTamanho('Batatas Médias'), 'Batatas');
    expect(tamanhoDoTexto('Batatas Grandes'), TamanhoMenu.grande);
    expect(nomeSemTamanho('Água 0,5L'), 'Água 0,5L');
    expect(nomeSemTamanho('Grande'), 'Grande'); // nunca vazio
  });

  test('sem grupo de tamanho não é menu com tamanho', () {
    final g = [ProductOptionGroup(id: 'x', productId: 'p', name: 'Bebida', items: [_i('a', 'x', 'Sumo Médio')])];
    expect(temGrupoDoTamanho(g), isFalse);
    expect(itensVisiveis(g[0], TamanhoMenu.grande).length, 1);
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

  testWidgets('estafeta: menu Grande não mostra "Fuze Tea Médio" (caso c5a69e82)', (tester) async {
    final item = CartItem(productId: 'p', name: 'McMenu Big Mac', price: 12.9, quantity: 1, selectedOptions: [
      SelectedOption(group: 'Selecione o Tamanho', items: ['Grande (Large)']),
      SelectedOption(group: 'Selecione o seu acompanhamento', items: ['Batata']),
      SelectedOption(group: 'Selecione a sua bebida', items: ['Fuze Tea Pêssego Hibisco Zero Açúcar Médio']),
    ]);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DriverItemOptions(item: item))));
    final texto = tester.widget<Text>(find.byType(Text).first).textSpan!.toPlainText();
    expect(texto, contains('Tamanho: Grande'));
    expect(texto, contains('Fuze Tea Pêssego Hibisco Zero Açúcar'));
    expect(texto, isNot(contains('Médio')));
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
