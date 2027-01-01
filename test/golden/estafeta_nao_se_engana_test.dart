// Missão estafeta-nao-se-engana (14/12/2026), bloco B6 — prova VISUAL da lista
// de compras do estafeta, um exemplo de cada loja (ordem do Danilo, 18:25:
// "é tudo, é mercado, McDonald's, Burger King, KFC… Um exemplo de cada loja").
//
// Caso real: pedido be861155 (Intermarché) — o cliente pediu Pantene 225 ml e o
// estafeta trouxe o de 500 ml. Agora o tamanho aparece em grande (etiqueta
// amarela), P/M/G num círculo vermelho com a palavra, a faixa vermelha quando a
// loja tem outros tamanhos, e as opções dos menus pela ordem do quiosque com
// passos numerados.
//
// A linha é feita com os MESMOS widgets do ecrã real (DriverLinhaCompraTexto,
// EtiquetaTamanho, FaixaOutrosTamanhos, DriverItemOptions) e os nomes dos
// produtos são os do catálogo de produção (lidos a 14/12/2026). O harness falha
// sozinho em qualquer estouro; o PNG do ecrã médio vai também para
// docs/missoes/estafeta-nao-se-engana/ para o Danilo ver.
import 'dart:io';

import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/models/product_option.dart';
import 'package:bora_app/services/tamanho_produto.dart';
import 'package:bora_app/widgets/driver_linha_compra.dart';
import 'package:bora_app/widgets/driver_tamanho_produto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fabrica_de_fotos.dart';

/// Uma linha da lista: o produto, o que o servidor diz do tamanho e a ordem
/// dos grupos do catálogo (para os menus).
class _Linha {
  const _Linha(this.item, {this.info, this.ordem});
  final CartItem item;
  final InfoItemEstafeta? info;
  final Map<String, int>? ordem;
}

CartItem _p(String id, String nome, double preco,
        {int qtd = 1,
        List<SelectedOption> opcoes = const [],
        bool pesoVariavel = false}) =>
    CartItem(
      productId: id,
      name: nome,
      price: preco,
      quantity: qtd,
      purchaseStatus: 'pending',
      basePrice: preco,
      selectedOptions: opcoes,
      variableWeight: pesoVariavel,
    );

InfoItemEstafeta _info(String id, String? tamanho, [List<String> outros = const []]) =>
    InfoItemEstafeta(productId: id, tamanho: tamanho, outrosTamanhos: outros);

/// Ordem dos grupos do Box Meal Coronel no catálogo depois da migração do B2
/// (sanduíche → ingredientes → acompanhamento → bebida → complemento → molho →
/// "Ainda tem espaço?" → sobremesa → talheres).
const _ordemKfc = <String, int>{
  'Escolha a Sanduíche': 0,
  'Escolha os Ingredientes Extra (não se fazem trocas de ingredientes)': 1,
  'Escolha o acompanhamento': 2,
  'Escolha a Bebida': 3,
  'Escolhe o Complemento': 4,
  'Escolha o Molho': 5,
  'Ainda tem espaço?': 6,
  'Pretende uma sobremesa?': 7,
  'Desejas adicionar talheres ao pedido?': 8,
};

const _ordemMcd = <String, int>{
  'Selecione o Tamanho': 0,
  'Selecione o seu Snack Wrap': 1,
  'Selecione o seu Snack Wrap 2': 2,
  'Selecione o seu acompanhamento': 3,
  'Selecione a sua bebida': 4,
  'Deseja adicionar um molho?': 5,
  'Deseja adicionar um complemento?': 6,
  'Deseja adicionar Ketchup?': 9,
};

const _ordemBk = <String, int>{
  'Carne': 0,
  'Acompanhamentos': 1,
  'Bebidas': 2,
};

/// Um exemplo de cada loja (nome da loja → linhas).
final Map<String, (String, List<_Linha>)> kLojas = {
  'intermarche': (
    'Intermarché',
    [
      _Linha(
        _p('pan225', 'Pantene - Champô Nutri-Plex Anticaspa, 225ml', 3.87),
        info: _info('pan225', '225 ml'),
      ),
      _Linha(
        _p('carM', 'Carapau Médio', 6.99, pesoVariavel: true),
        info: _info('carM', 'MÉDIO', ['PEQUENO']),
      ),
    ]
  ),
  'continente': (
    'Continente',
    [
      _Linha(
        _p('cont-2210945', 'Leite UHT Inteiro Mimosa (emb. 1 lt)', 1.19, qtd: 6),
        info: _info('cont-2210945', '1 L', ['250 ml']),
      ),
    ]
  ),
  'auchan': (
    'Auchan',
    [
      _Linha(
        _p('auc-3045514', 'GEL BANHO COSMIA BIO:NUTRITIVO AZEITE 250ML', 3.59),
        info: _info('auc-3045514', '250 ml', ['750 ml']),
      ),
    ]
  ),
  'pingodoce': (
    'Pingo Doce',
    [
      _Linha(
        _p('pd-000000000000917194', 'Iogurte Natural Pack 8 Danone 120G', 2.05, qtd: 2),
        info: _info('pd-000000000000917194', 'pack 8 · 120 g'),
      ),
    ]
  ),
  'mcdonalds': (
    "McDonald's",
    [
      _Linha(
        _p('mcd1', 'McMenu® 2 Snack Wraps', 9.95, opcoes: const [
          SelectedOption(group: 'Selecione a sua bebida', items: ['Coca-Cola Média']),
          SelectedOption(group: 'Selecione o Tamanho', items: ['Médio']),
          SelectedOption(group: 'Selecione o seu Snack Wrap', items: ['Snack Wrap Chicken']),
          SelectedOption(group: 'Selecione o seu Snack Wrap 2', items: ['Snack Wrap Chicken']),
          SelectedOption(group: 'Selecione o seu acompanhamento', items: ['Batatas Médias']),
          SelectedOption(group: 'Deseja adicionar um molho?', items: ['Não, obrigado']),
          SelectedOption(group: 'Deseja adicionar Ketchup?', items: ['Sem ketchup']),
        ]),
        ordem: _ordemMcd,
      ),
    ]
  ),
  // 01/01/2027: o pedido real 640d4fbc, inteiro.
  'mcdonalds_640d4fbc': (
    "McDonald's",
    [
      _Linha(_p('mr0', 'McMenu Big Arch Bacon', 12.26, qtd: 1, opcoes: const [
        SelectedOption(group: 'Selecione o Tamanho', items: ['Médio (Medium)']),
        SelectedOption(group: 'Selecione o seu acompanhamento', items: ['Batata']),
        SelectedOption(group: 'Selecione a sua bebida', items: ['Sumol Ananás Médio']),
        SelectedOption(group: 'Deseja adicionar um molho?', items: ['Sem molho']),
        SelectedOption(group: 'Deseja adicionar um complemento?', items: ['Não, obrigado!']),
        SelectedOption(group: 'Deseja adicionar Ketchup?', items: ['Sem Ketchup']),
      ])),
      _Linha(_p('mr1', 'McMenu® Big Mac®', 6.53, qtd: 1, opcoes: const [
        SelectedOption(group: 'Selecione o Tamanho', items: ['Médio (Medium)']),
        SelectedOption(group: 'Selecione o seu acompanhamento', items: ['Batata']),
        SelectedOption(group: 'Selecione a sua bebida', items: ['Sumol Ananás Médio']),
        SelectedOption(group: 'Deseja adicionar um molho?', items: ['Sem molho']),
        SelectedOption(group: 'Deseja adicionar um complemento?', items: ['Não, obrigado!']),
        SelectedOption(group: 'Deseja adicionar Ketchup?', items: ['Sem Ketchup']),
        SelectedOption(group: 'Sem Big Mac®', items: ['Sem Cebola']),
      ])),
      _Linha(_p('mr2', 'Happy Meal® Cheeseburger', 5.0, qtd: 2, opcoes: const [
        SelectedOption(group: 'Selecione o seu acompanhamento', items: ['Batata Pequena']),
        SelectedOption(group: 'Selecione a sua bebida', items: ['Um Bongo 8 Frutos']),
        SelectedOption(group: 'Deseja adicionar uma sobremesa?', items: ['Não, obrigado!']),
        SelectedOption(group: 'Selecione a sua oferta', items: ['Brinquedo']),
        SelectedOption(group: 'Deseja adicionar Ketchup?', items: ['Sem Ketchup']),
      ])),
      _Linha(_p('mr3', 'Chicken Wings 6', 4.4, qtd: 1, opcoes: const [
        SelectedOption(group: 'Deseja adicionar um molho?', items: ['Sem molho']),
      ])),
      _Linha(_p('mr4', '10 Chicken McNuggets®', 4.2, qtd: 1, opcoes: const [
        SelectedOption(group: 'Deseja adicionar um molho?', items: ['Molho Maionese e Alho']),
      ])),
    ]
  ),
  'burgerking': (
    'Burger King',
    [
      _Linha(
        _p('bk1', 'Baby Burgers Menu', 8.50, opcoes: const [
          SelectedOption(group: 'Bebidas', items: ['Coca-Cola Zero']),
          SelectedOption(group: 'Carne', items: ['Carne']),
          SelectedOption(group: 'Acompanhamentos', items: ['Batatas King']),
        ]),
        ordem: _ordemBk,
      ),
    ]
  ),
  'kfc': (
    'KFC',
    [
      _Linha(
        // Pela ordem em que o checkout gravou (a errada); a lista mostra a do quiosque.
        _p('kfc1', 'Box Meal Coronel', 11.95, opcoes: const [
          SelectedOption(group: 'Escolhe o Complemento', items: ['2 Hot Wings']),
          SelectedOption(group: 'Escolha a Sanduíche', items: ['Coronel Original']),
          SelectedOption(group: 'Escolha a Bebida', items: ['Pepsi Média']),
          SelectedOption(
              group: 'Escolha os Ingredientes Extra (não se fazem trocas de ingredientes)',
              items: ['Bacon']),
          SelectedOption(group: 'Escolha o acompanhamento', items: ['Batatas Médias']),
          SelectedOption(group: 'Escolha o Molho', items: ['Molho BBQ']),
          SelectedOption(group: 'Pretende uma sobremesa?', items: ['Não']),
          SelectedOption(group: 'Ainda tem espaço?', items: ['Não, obrigado']),
          SelectedOption(group: 'Desejas adicionar talheres ao pedido?', items: ['Sim']),
        ]),
        ordem: _ordemKfc,
      ),
    ]
  ),
  'goola': (
    'Goola Açaí',
    [
      _Linha(
        _p('goola-big-bowl', 'Big Bowl', 11.55, opcoes: const [
          SelectedOption(group: 'Base', items: ['Açaí']),
          SelectedOption(group: 'Toppings', items: ['Banana', 'Granola', 'Sem leite condensado']),
        ]),
      ),
    ]
  ),
  'jyosmi': (
    'Jyosmi Sushi',
    [
      _Linha(
        _p('jyosmi-bsa07', 'Ice Tea Manga 33cl', 2.45, qtd: 2),
        info: _info('jyosmi-bsa07', '33 cl'),
      ),
      _Linha(_p('jyosmi-ta06', 'Frango Panado', 8.17), info: _info('jyosmi-ta06', null)),
    ]
  ),
  'ovos': (
    'Ovos Fulfaro',
    [
      _Linha(
        _p('ovos-l-tabuleiro-30', 'Ovos grandes (classe L) — 30 ovos', 7.90),
        info: _info('ovos-l-tabuleiro-30', 'GRANDE'),
      ),
    ]
  ),
  'farmacia': (
    'Farmácia da Sé',
    [
      _Linha(
        _p('fse-4611686018581478320', 'SKINCEUT CLEAN EQUALIZINGTONER 200ML', 51.30),
        info: _info('fse-4611686018581478320', '200 ml'),
      ),
    ]
  ),
};

/// A linha como no ecrã real (pendente): foto 72 px, texto, botão Comprado.
class _LinhaDaLista extends StatelessWidget {
  const _LinhaDaLista({required this.linha});
  final _Linha linha;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: Colors.grey.shade200,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.image_outlined, color: Colors.grey),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DriverLinhaCompraTexto(
                  item: linha.item,
                  info: linha.info,
                  ordemGrupos: linha.ordem,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: () {},
              icon: const Icon(Icons.check),
              label: const Text('Comprado'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Lista extends StatelessWidget {
  const _Lista({required this.loja, required this.linhas});
  final String loja;
  final List<_Linha> linhas;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Lista de compras — $loja',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              for (final l in linhas) _LinhaDaLista(linha: l),
            ],
          ),
        ),
      ),
    );
  }
}

/// O diálogo aberto por cima da lista (para a foto).
class _ComDialogo extends StatelessWidget {
  const _ComDialogo({required this.dialogo});
  final Widget dialogo;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black54,
      body: Center(child: dialogo),
    );
  }
}

void _copiaParaDocs(String nome) {
  final origem = File('test/golden/_fotos/${nome}_medio.png');
  if (!origem.existsSync()) return;
  final dir = Directory('docs/missoes/estafeta-nao-se-engana');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  origem.copySync('${dir.path}/$nome.png');
}

void main() {
  setUpAll(() async {
    await carregaFonteInter();
    await carregaFontesSdk();
    gravaVersaoHarness();
  });

  for (final e in kLojas.entries) {
    final nome = 'estafeta_compras_${e.key}';
    for (final tam in kTamanhos) {
      testWidgets('lista de compras ${e.value.$1} cabe (${tam.$1})', (tester) async {
        await fotografaTela(
          tester,
          nome: nome,
          tela: _Lista(loja: e.value.$1, linhas: e.value.$2),
          tamanho: tam,
        );
        expect(File('test/golden/_fotos/${nome}_${tam.$1}.png').existsSync(), isTrue);
        if (tam.$1 == 'medio') _copiaParaDocs(nome);
      });
    }
  }

  group('o que a missão manda ver', () {
    testWidgets('Pantene mostra "225 ml" em grande, Carapau "M" vermelho + faixa PEQUENO',
        (tester) async {
      await fotografaTela(
        tester,
        nome: 'estafeta_compras_intermarche_prova',
        tela: _Lista(loja: 'Intermarché', linhas: kLojas['intermarche']!.$2),
        tamanho: kTamanhos[1],
      );
      expect(find.text('225 ml'), findsOneWidget);
      final etiqueta = tester.widget<Text>(find.text('225 ml'));
      expect(etiqueta.style!.fontSize, greaterThanOrEqualTo(22));
      expect(find.byKey(const Key('tamanho_pmg')), findsOneWidget);
      expect(find.text('M'), findsOneWidget);
      expect(find.text('MÉDIO'), findsOneWidget);
      expect(find.byKey(const Key('faixa_outros_tamanhos')), findsOneWidget);
      expect(find.textContaining('PEQUENO'), findsOneWidget);
    });

    testWidgets('KFC Box Meal Coronel: só o que é para pegar, pela ordem do quiosque',
        (tester) async {
      await fotografaTela(
        tester,
        nome: 'estafeta_compras_kfc_prova',
        tela: _Lista(loja: 'KFC', linhas: kLojas['kfc']!.$2),
        tamanho: kTamanhos[1],
      );
      final rich = find.byWidgetPredicate((w) =>
          w is RichText && w.text.toPlainText().contains('Coronel Original'));
      expect(rich, findsOneWidget);
      final texto = tester.widget<RichText>(rich).text.toPlainText();
      final ordem = [
        'Coronel Original',
        '+ Bacon',
        '2 Hot Wings',
        'Molho BBQ',
        'Talheres: Sim',
      ];
      var ultimo = -1;
      for (final passo in ordem) {
        final i = texto.indexOf(passo);
        expect(i, greaterThan(ultimo), reason: 'fora de ordem: $passo\n$texto');
        ultimo = i;
      }
    });

    testWidgets('confirmação "Pegaste o de 225 ml?" e aviso do talão cabem',
        (tester) async {
      await fotografaTela(
        tester,
        nome: 'estafeta_confirmar_tamanho',
        tela: const _ComDialogo(dialogo: ConfirmarTamanhoDialogo(
            tamanho: '225 ml', nome: 'Pantene - Champô Nutri-Plex Anticaspa, 225ml')),
        tamanho: kTamanhos[1],
      );
      expect(find.text('Pegaste o de 225 ml?'), findsOneWidget);
      expect(find.text('Sim, é o de 225 ml'), findsOneWidget);
      expect(find.text('Não, voltar'), findsOneWidget);
      _copiaParaDocs('estafeta_confirmar_tamanho');

      await fotografaTela(
        tester,
        nome: 'estafeta_aviso_talao',
        tela: const _ComDialogo(
          dialogo: AvisoTamanhoTalaoDialogo(
            linhas: [('Pantene - Champô Nutri-Plex Anticaspa, 225ml', '225 ml', '500 ml')],
          ),
        ),
        tamanho: kTamanhos[1],
      );
      expect(
          find.textContaining(
              'O talão mostra 500 ml e o pedido era 225 ml. Volta à caixa e troca antes de sair.'),
          findsOneWidget);
      expect(find.text('Vou trocar'), findsOneWidget);
      expect(find.text('Fica assim'), findsOneWidget);
      _copiaParaDocs('estafeta_aviso_talao');
    });
  });
}
