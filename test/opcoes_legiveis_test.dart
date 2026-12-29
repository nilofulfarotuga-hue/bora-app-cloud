// Missão opcoes-claras-estafeta (29/12/2026, pedido real 1fdc75fd — McDonald's):
// o estafeta não percebia "Extra McFlurry Snickers: Extra Cobertura Caramelo"
// nem "Sem Big Mac®: Sem Cebola". Os itens abaixo são os que estão gravados em
// orders.items desse pedido; os grupos das outras lojas vêm do catálogo real.
import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/models/product_option.dart';
import 'package:bora_app/services/opcoes_legiveis.dart';
import 'package:bora_app/services/tamanho_produto.dart';
import 'package:bora_app/widgets/driver_item_options.dart';
import 'package:bora_app/widgets/driver_linha_compra.dart';
import 'package:bora_app/widgets/driver_tamanho_produto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _snickers = 'mcd-7c649c52-2116-4eaf-822f-2e217f533960';

CartItem _item(String nome, String id, List<List<Object>> opcoes) =>
    CartItem.fromJson({
      'name': nome,
      'price': 5.0,
      'quantity': 1,
      'basePrice': 4.0,
      'productId': id,
      'purchaseStatus': 'pending',
      'selected_options': [
        for (final o in opcoes)
          {
            'group': o[0],
            'items': [o[1]]
          },
      ],
      'selected_options_priced': [
        // O servidor grava-as noutra ordem e com preço.
        for (final o in opcoes.reversed)
          {
            'group': o[0],
            'items': [
              {'name': o[1], 'price_add': o.length > 2 ? o[2] : 0}
            ]
          },
      ],
    });

final _bigMac = _item('McMenu® Big Mac®', 'mcd-f5cc70bf', [
  ['Selecione o Tamanho', 'Médio (Medium)'],
  ['Selecione o seu acompanhamento', 'Batata'],
  ['Selecione a sua bebida', 'Compal Pêssego'],
  ['Deseja adicionar um molho?', 'Sem molho'],
  ['Deseja adicionar um complemento?', 'Não, obrigado!'],
  ['Deseja adicionar Ketchup?', 'Sem Ketchup'],
  ['Sem Big Mac®', 'Sem Cebola'],
]);

final _mcFlurry = _item('McFlurry Snickers', _snickers, [
  ['Extra McFlurry Snickers', 'Extra Cobertura Caramelo', 0.83],
]);

final _happyMeal = _item('Happy Meal® Cheeseburger', 'mcd-64ba7f9f', [
  ['Selecione o seu acompanhamento', 'Batata Pequena'],
  ['Selecione a sua bebida', 'Bongo Manga'],
  ['Deseja adicionar uma sobremesa?', 'Não, obrigado!'],
  ['Selecione a sua oferta', 'Brinquedo'],
  ['Deseja adicionar Ketchup?', 'Sem Ketchup'],
  ['Sem Happy Meal® Cheeseburger', 'Sem Cebola'],
]);

List<String> _frases(CartItem i) =>
    linhasParaEstafeta(i).map((l) => l.frase()).toList();

List<String> _uma(String grupo, List<String> itens) =>
    linhasDasOpcoes([SelectedOption(group: grupo, items: itens)])
        .map((l) => l.frase())
        .toList();

void main() {
  group('pedido 1fdc75fd', () {
    test('McMenu Big Mac', () {
      expect(_frases(_bigMac), [
        'Tamanho: Médio',
        'Acompanhamento: Batata',
        'Bebida: Compal Pêssego',
        'Sem cebola',
        'Não quer: molho, complemento, ketchup',
      ]);
    });

    test('McFlurry Snickers', () {
      expect(_frases(_mcFlurry), ['Extra: Cobertura Caramelo']);
    });

    test('Happy Meal Cheeseburger', () {
      expect(_frases(_happyMeal), [
        'Acompanhamento: Batata Pequena',
        'Bebida: Bongo Manga',
        'Oferta: Brinquedo',
        'Sem cebola',
        'Não quer: sobremesa, ketchup',
      ]);
    });

    testWidgets('no ecrã: McFlurry diz NORMAL, avisa do MINI e o extra é claro',
        (t) async {
      final info = EstafetaInfoItensService.deResposta([
        {
          'product_id': _snickers,
          'nome': 'McFlurry Snickers',
          'tamanho': 'NORMAL',
          'outros_tamanhos': ['MINI'],
        }
      ]);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DriverLinhaCompraTexto(item: _mcFlurry, info: info[_snickers]),
        ),
      ));
      expect(find.textContaining('McFlurry Snickers'), findsOneWidget);
      expect(find.text('NORMAL'), findsOneWidget);
      expect(
          find.text(
              'ATENÇÃO: nesta loja há outros tamanhos (MINI). Leva o NORMAL.'),
          findsOneWidget);
      expect(find.textContaining('Extra: Cobertura Caramelo'), findsOneWidget);
      expect(find.textContaining('Extra McFlurry'), findsNothing);
      expect(ConfirmarTamanhoDialogo.pergunta('NORMAL'), 'Pegaste o NORMAL?');
      expect(ConfirmarTamanhoDialogo.pergunta('225 ml'), 'Pegaste o de 225 ml?');
    });

    testWidgets('as recusas não levam número nem parecem uma compra', (t) async {
      await t.pumpWidget(
          MaterialApp(home: Scaffold(body: DriverItemOptions(item: _bigMac))));
      final texto = t.widget<Text>(find.byType(Text)).textSpan!.toPlainText();
      expect(texto.split('\n'), [
        '1. Tamanho: Médio',
        '2. Acompanhamento: Batata',
        '3. Bebida: Compal Pêssego',
        '4. Sem cebola',
        'Não quer: molho, complemento, ketchup',
      ]);
    });
  });

  test('todas as lojas: grupos reais do catálogo', () {
    // Burger King
    expect(_uma('Remover ingredientes Big King®', ['Sem Molho big king']),
        ['Sem molho big king']);
    expect(_uma('Adiciona extras Long Vegetal', ['EXTRA Bacon+Queijo']),
        ['Extra: Bacon+Queijo']);
    expect(_uma('Brinquedo', ['Sem Brinquedo']), ['Não quer: brinquedo']);
    expect(_uma('Salsas', ['Maionese com alho']), ['Molho: Maionese com alho']);
    // KFC
    expect(
        _uma('Escolha os Ingredientes Extra (não se fazem trocas de ingredientes)',
            ['Extra Bacon', 'Sem Queijo']),
        ['Extra: Bacon', 'Sem queijo']);
    expect(_uma('Ainda tem espaço?', ["Kentucky Fries O'Cheddar"]),
        ["Extra: Kentucky Fries O'Cheddar"]);
    expect(_uma('Escolha o Molho', ['Sem Opção']), ['Não quer: molho']);
    expect(_uma('Escolha a Opção', ['Sem Chantilly']), ['Sem chantilly']);
    expect(
        _uma('Mergulha a tua Sanduíche no Novo Molho XXL', ['Não, Obrigado']),
        ['Não quer: molho XXL']);
    expect(_uma('Deseja adicionar talheres ao pedido?', ['Faca + Garfo']),
        ['Talheres: Faca + Garfo']);
    // Doner Kebab, Boom Burger, Pôr do Sol
    expect(_uma('Extras e molhos', ['Extra Carne (+1,00 €)', 'Molho de Alho']),
        ['Extra: Carne (+1,00 €), Molho de Alho']);
    expect(_uma('Trocar o pão', ['Bolo do caco']), ['Trocar o pão: Bolo do caco']);
    expect(_uma('Refrigerante à escolha', ['Pepsi 33 cl']),
        ['Refrigerante: Pepsi 33 cl']);
    // McDonald's: a escolha já diz o grupo.
    expect(_uma('Deseja adicionar Ketchup?', ['Ketchup']), ['Ketchup']);
    expect(_uma('Deseja adicionar um molho?', ['Molho Batatas']),
        ['Molho Batatas']);
    // Guarda FC: o que o cliente escreveu nunca se perde.
    expect(
        linhasDasOpcoes([
          const SelectedOption(group: 'Nome', items: ['Com nome'], texto: 'SILVA')
        ]).single.frase(),
        'Nome: Com nome «SILVA»');
  });

  test('molhos do Burger King e do parceiro: "Sem molho" não é um passo', () {
    for (final g in ['Salsas', 'Salsas 2', 'Molhos', 'Molhos 3', 'Deseja adicionar molho?']) {
      expect(_uma(g, ['Sem molho']), ['Não quer: molho'], reason: g);
    }
    expect(_uma('Salsas 2', ['Ketchup']), ['Molho 2: Ketchup']);
    expect(_uma('Deseja adicionar a oferta de Mostarda?', ['Sem molho']),
        ['Não quer: molho']);
    expect(_uma('Pretende um acompanhamento?', ['Extra ½ Maçaroca']),
        ['Acompanhamento: Extra ½ Maçaroca']);
  });

  test('menu com duas peças: a remoção diz de qual é', () {
    expect(
        linhasDasOpcoes(const [
          SelectedOption(
              group: 'Remover ingredientes Whopper®', items: ['Sem Cebola']),
          SelectedOption(
              group: 'Remover ingredientes King Fusion™ Oreo®',
              items: ['Sem Bolacha']),
          SelectedOption(group: 'Adiciona extras Whopper®', items: ['EXTRA Bacon']),
        ]).map((l) => l.frase()).toList(),
        [
          'Sem cebola (Whopper®)',
          'Sem bolacha (King Fusion™ Oreo®)',
          'Extra: Bacon',
        ]);
  });

  test('grupos fora do padrão nunca dão uma frase ao contrário', () {
    expect(_uma('Deseja remover a cebola?', ['Sim']), ['Remover a cebola: Sim']);
    expect(_uma('Remover ingredientes', ['Nenhum']),
        ['Remover ingredientes: Nenhum']);
    expect(_uma('Sem glúten?', ['Pão sem glúten']), ['Sem glúten: Pão sem glúten']);
    expect(_uma('Ainda tem espaço?', ['Não, obrigado']), ['Não quer: extras']);
    expect(_uma('Molho', ['Extra picante']), ['Molho: Extra picante']);
    expect(_uma('Tamanho da bebida', ['Grande']), ['Tamanho da bebida: Grande']);
    expect(_uma('', ['Não']), ['Não']);
  });

  test('segurança: uma remoção verdadeira nunca passa a "não quer"', () {
    for (final (grupo, item) in [
      ('Sem Big Mac®', 'Sem Molho'),
      ('Remover ingredientes CBK', 'Sem Molho CBK'),
      ('Sem Água 0,33', 'Sem Gelo'),
      ('Extras', 'Sem Queijo'),
      ('Escolha a Sanduíche', 'Sem Queijo'),
      ('Deseja retirar ingredientes?', 'Sem Amendoim'),
      ('Deseja personalizar?', 'Sem Cebola'),
      ('Pretende Sabor Extra?', 'Sem Lactose'),
      ('Deseja adicionar um molho?', 'Sem cebola'),
      ('Quer um hambúrguer?', 'Sem glúten'),
      ('Deseja um gelado?', 'Sem amendoim'),
      ('Opção sem glúten', 'Sem glúten'),
      ('Lactose', 'Sem lactose'),
      ('Alergia a amendoim?', 'Sem amendoim'),
      ('Alergia a mostarda?', 'Sem mostarda'),
      ('Deseja um cachorro com mostarda?', 'Sem mostarda'),
      ('Quer um hambúrguer com molho?', 'Sem molho'),
      ('Deseja retirar ingredientes?', 'Amendoim'),
      ('Escolha os Ingredientes Extra (não se fazem trocas de ingredientes)', 'Sem Molho'),
    ]) {
      final l = linhasDasOpcoes([SelectedOption(group: grupo, items: [item])]);
      expect(l.single.tipo, TipoOpcao.remocao, reason: '$grupo: $item');
    }
    expect(_uma('Sem Big Mac®', ['Cebola']), ['Sem cebola']);
  });

  test('nenhuma escolha desaparece e o pedido gravado não muda', () {
    final antes = _bigMac.toJson().toString();
    final n = linhasDasOpcoes(_bigMac.selectedOptions)
        .fold<int>(0, (s, l) => s + l.escolhas.length);
    expect(n, _bigMac.selectedOptions.length);
    expect(_bigMac.toJson().toString(), antes);
    expect(linhasDasOpcoes(const []), isEmpty);
  });
}
