// 14/12/2026 — missão carrinho-cartao-arrastar (pedido do Danilo, por voz,
// com foto do carrinho no iPhone): "Esse cartão, quando tá do pagamento, para
// finalizar, cobre mais da metade da tela [...] o cliente [...] pode rolar
// para baixo e depois rolar para cima para terminar. É para arrumar no
// aplicativo todo, em todas as lojas."
//
// O carrinho é um ecrã só (lib/screens/cart_screen.dart) para todas as lojas.
// Este teste monta o CartScreen VERDADEIRO com a fábrica dos goldens
// (servidor de brincar, nada em produção, nenhum pedido criado, nenhum
// estafeta chamado) e prova:
//  1. com 5 produtos o cartão abre a ~62% do ecrã;
//  2. arrastado para baixo (pela pega) fica só pega + total + botão: os
//     produtos ficam à vista, o último não fica atrás do cartão, e o
//     "Finalizar pedido" continua à vista e clicável;
//  3. arrastar para cima volta a abrir; tocar na pega alterna;
//  4. o rato também arrasta (web/computador), pela pega e pelo conteúdo;
//  5. o botão que leva a um campo dentro do cartão sobe-o primeiro;
//  6. a nota com o teclado aberto fica à vista (ecrã pequeno);
//  7. fotos: 4 lojas (parceira, não-parceira, mercado, semanal) × ecrã
//     pequeno (375×667) e grande (430×932) × claro e escuro × aberto e em
//     baixo, gravadas em test/golden/_fotos/carrinho_cartao_*.png.
import 'dart:io';

import 'package:bora_app/config/bora_tema.dart';
import 'package:bora_app/models/cart_item.dart';
import 'package:bora_app/models/order_service_type.dart';
import 'package:bora_app/screens/cart_screen.dart';
import 'package:bora_app/services/entrega_semanal.dart';
import 'package:bora_app/stores/cart_store.dart';
import 'package:bora_app/widgets/customer_note_field.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'golden/nota90_b01_fabrica.dart';

const _pequeno = Size(375, 667);
const _grande = Size(430, 932);

final _pega = find.byKey(const Key('carrinho_pega_cartao'));
final _finalizar = find.text('Finalizar pedido');
final _total = find.text('Total a pagar');

/// O que o servidor (`entrega_semanal_opcoes`) responde à loja semanal (o
/// mesmo molde de test/entrega_semanal_test.dart).
const Map<String, Object?> _opcoesSemanal = {
  'ligado': true,
  'modo_diario': false,
  'levantar': {
    'disponivel': true,
    'texto': 'Levantar na loja do clube — Estádio Municipal da Guarda'
  },
  'taxa_entrega': 2.5,
  'taxa_servico': 0.99,
  'corte_texto': 'Encomendas até domingo às 23:59',
  'datas': [
    {
      'data': '2026-12-15',
      'rotulo': 'terça-feira, 15 de dezembro',
      'janelas': [
        {'id': 'manha', 'nome': 'Manhã', 'inicio': '09:00', 'fim': '13:00'},
        {'id': 'tarde', 'nome': 'Tarde', 'inicio': '14:00', 'fim': '18:00'},
      ],
    },
  ],
  'rapida': {'disponivel': false, 'taxa': 0},
};

/// Uma loja do teste: id, nome, tipo e os produtos do carrinho.
class _Loja {
  const _Loja(this.nome, this.id, this.vendor, this.tipo, this.parceira,
      this.produtos,
      {this.saco = 0});
  final String nome;
  final String id;
  final String vendor;
  final OrderServiceType tipo;
  final bool parceira;
  final List<(String, double, int, bool)> produtos; // nome, preço, qtd, ao peso
  final double saco;
}

const _parceira = _Loja('parceira', 'tasca-da-se', 'Tasca da Sé',
    OrderServiceType.restaurant, true, [
  ('Bacalhau à Brás', 11.50, 1, false),
  ('Caldo verde', 3.50, 2, false),
  ('Arroz de pato', 12.00, 1, false),
  ('Pudim', 3.00, 1, false),
  ('Água 50 cl', 1.20, 2, false),
]);

const _naoParceira = _Loja('nao_parceira', 'burger-inventado',
    'Burger Inventado', OrderServiceType.restaurant, false, [
  ('Hambúrguer da casa', 9.20, 2, false),
  ('Batata frita', 2.88, 2, false),
  ('Refrigerante', 2.30, 2, false),
], saco: 0.30);

const _mercado = _Loja('mercado', 'auchan-guarda', 'Auchan',
    OrderServiceType.storeShopping, false, [
  ('Queijo Boursin', 2.89, 1, false),
  ('Banana', 1.49, 1, true),
  ('Leite meio-gordo 1 L', 0.89, 6, false),
  ('Pão de forma', 1.79, 1, false),
  ('Iogurte natural', 0.45, 4, false),
], saco: 0.20);

const _semanal = _Loja('semanal', 'guarda-fc-loja', 'Guarda FC — Loja',
    OrderServiceType.restaurant, true, [
  ('Camisola oficial 2026', 45.00, 1, false),
  ('Cachecol do clube', 12.00, 2, false),
]);

const _lojas = [_parceira, _naoParceira, _mercado, _semanal];

/// O carrinho de [loja], com a conta já feita à mão (aqui não há servidor de
/// preços; nada disto é dinheiro real).
Future<CartStore> Function() _carrinhoDe(_Loja loja) => () async {
      // Cada loja com as opções dela (só a semanal tem dia/janela) e sem o
      // carrinho guardado pelo teste anterior (o CartStore relê-o ao nascer).
      respostasExtraB01['/rpc/entrega_semanal_opcoes'] =
          loja == _semanal ? _opcoesSemanal : const {'ligado': false};
      await EntregaSemanalEstado.instance.verificarLoja(loja.id, forcar: true);
      await (await SharedPreferences.getInstance()).remove('bora_cart_v1');
      final cart = CartStore()
        ..updateDeliveryAddress(
          street: 'Praça Inventada 1',
          city: 'Guarda',
          postalCode: '6300-000',
          location: const LatLng(40.5400, -7.2700),
        )
        ..configureSession(
          serviceType: loja.tipo,
          isPartnerStore: loja.parceira,
          vendorName: loja.vendor,
          vendorRestaurantId: loja.id,
          distanceKm: 1.2,
          pickupLocation: const LatLng(40.5380, -7.2670),
          deliveryLocation: const LatLng(40.5400, -7.2700),
        );
      var i = 0;
      for (final (nome, preco, qtd, peso) in loja.produtos) {
        cart.addItem(CartItem(
          productId: '${loja.id}-${i++}',
          name: nome,
          price: preco,
          quantity: qtd,
          variableWeight: peso,
        ));
      }
      cart.chamarQuoteParaTeste = (_) async => {
            'service_type': cart.serviceType.name,
            'subtotal': cart.subtotal,
            'service_fee': 0.99,
            'delivery_fee': 2.50,
            'bag_fee': loja.saco,
            'apartment_surcharge': 0,
            'small_order_fee': 0,
            'customer_total': cart.subtotal + 0.99 + 2.50 + loja.saco,
          };
      await cart.quoteOrderPricing();
      return cart;
    };

/// Deixa as animações do cartão acabar (sem pumpAndSettle: o carrinho tem
/// temporizadores que nunca "assentam").
Future<void> _assenta(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

double _alturaEcra(WidgetTester t) =>
    t.view.physicalSize.height / t.view.devicePixelRatio;

/// Topo do cartão (o da pega), em píxeis lógicos.
double _topoCartao(WidgetTester t) => t.getTopLeft(_pega).dy;

/// Fração do ecrã que o cartão ocupa.
double _fracao(WidgetTester t) => (_alturaEcra(t) - _topoCartao(t)) / _alturaEcra(t);

/// Um ponto no início do conteúdo do cartão (logo abaixo da pega).
Offset _inicioDoConteudo(WidgetTester t) =>
    t.getBottomLeft(_pega) + Offset(t.getSize(_pega).width / 2, 12);

/// O botão está inteiro dentro do ecrã e responde ao toque.
void _botaoAVistaEClicavel(WidgetTester t) {
  expect(_finalizar.hitTestable(), findsOneWidget,
      reason: 'o "Finalizar pedido" tem de estar sempre à vista e clicável');
  final r = t.getRect(find.ancestor(
      of: _finalizar, matching: find.byType(ElevatedButton)).first);
  expect(r.bottom, lessThanOrEqualTo(_alturaEcra(t) - 16 + 0.5),
      reason: '16 px de folga em baixo (contrato BoraBottomActionBar)');
  expect(r.top, greaterThanOrEqualTo(0));
}

Future<void> _monta(
  WidgetTester tester, {
  required _Loja loja,
  required Size tamanho,
  required Future<void> Function(WidgetTester tester) confere,
  BoraTema? tema,
  String nome = 'teste',
}) async {
  final erros = await fotografaEcraB01(
    tester,
    ecra: EcraB01('carrinho_$nome', () => const CartScreen()),
    tema: temaDados(tema ?? BoraTema.v2Claro),
    sufixo: 'x',
    prefixo: '_tmp_cartao_',
    tamanho: tamanho,
    carrinho: _carrinhoDe(loja),
    depoisDaFoto: confere,
  );
  final tmp = File('$kPastaFotos/_tmp_cartao_carrinho_${nome}_x.png');
  if (tmp.existsSync()) tmp.deleteSync();
  expect(erros, isEmpty, reason: 'o carrinho lançou: $erros');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(preparaFabricaB01);
  tearDown(respostasExtraB01.clear);

  group('cartão do pagamento arrastável (5 produtos, ecrã pequeno)', () {
    testWidgets('abre a ~62%, desce até pega+total+botão e volta a subir',
        (tester) async {
      await _monta(tester, loja: _parceira, tamanho: _pequeno, nome: 'arrasto',
          confere: (t) async {
        // 1) Ao abrir: ~62% do ecrã, como antes.
        expect(_fracao(t), closeTo(0.62, 0.02),
            reason: 'o cartão abre a ~62% do ecrã');
        _botaoAVistaEClicavel(t);
        final abertoTopo = _topoCartao(t);

        // 2) Arrasta para baixo pela pega.
        await t.drag(_pega, const Offset(0, 500));
        await _assenta(t);
        final emBaixoTopo = _topoCartao(t);
        expect(emBaixoTopo, greaterThan(abertoTopo + 150));
        // Fica só a pega, o total e o botão.
        expect(_total.hitTestable(), findsOneWidget);
        _botaoAVistaEClicavel(t);
        expect(find.text('Subtotal').hitTestable(), findsNothing,
            reason: 'em baixo o resumo fica escondido');
        final alturaEmBaixo = _alturaEcra(t) - emBaixoTopo;
        expect(alturaEmBaixo, lessThan(200),
            reason: 'em baixo é só pega + total + botão ($alturaEmBaixo px)');
        // Os produtos ficam à vista e a lista rola até ao último, que nunca
        // fica escondido atrás do cartão.
        expect(find.text('Bacalhau à Brás').hitTestable(), findsOneWidget);
        await t.scrollUntilVisible(find.text('Água 50 cl'), 120,
            scrollable: find.descendant(
                of: find.byKey(const Key('carrinho_lista_produtos')),
                matching: find.byType(Scrollable)));
        await t.drag(find.byKey(const Key('carrinho_lista_produtos')),
            const Offset(0, -2000));
        await _assenta(t);
        expect(t.getRect(find.text('Água 50 cl')).bottom,
            lessThanOrEqualTo(_topoCartao(t)),
            reason: 'o último produto fica por cima do cartão em baixo');
        expect(find.text('Água 50 cl').hitTestable(), findsOneWidget);

        // 3) Arrasta para cima: volta a abrir (encaixa a ~62%).
        await t.drag(_pega, const Offset(0, -260));
        await _assenta(t);
        expect(_fracao(t), closeTo(0.62, 0.03),
            reason: 'arrastado para cima encaixa outra vez aberto');
        _botaoAVistaEClicavel(t);
        // Puxado com força para cima: sobe até ~90% (há muitas opções).
        await t.fling(_pega, const Offset(0, -400), 2000);
        await _assenta(t);
        expect(_fracao(t), greaterThan(0.7));
        _botaoAVistaEClicavel(t);
      });
    });

    testWidgets('tocar na pega alterna entre aberto e em baixo', (tester) async {
      await _monta(tester, loja: _parceira, tamanho: _pequeno, nome: 'toque',
          confere: (t) async {
        final aberto = _topoCartao(t);
        await t.tap(_pega);
        await _assenta(t);
        expect(_topoCartao(t), greaterThan(aberto + 150), reason: 'baixou');
        _botaoAVistaEClicavel(t);
        await t.tap(_pega);
        await _assenta(t);
        expect(_topoCartao(t), closeTo(aberto, 2), reason: 'voltou a abrir');
        // O leitor de ecrã sabe o que a pega faz.
        expect(
            find.bySemanticsLabel('Mostrar ou esconder os detalhes do pagamento'),
            findsOneWidget);
      });
    });

    testWidgets('com o rato (web/computador) também arrasta', (tester) async {
      await _monta(tester, loja: _parceira, tamanho: _pequeno, nome: 'rato',
          confere: (t) async {
        final aberto = _topoCartao(t);
        // Pela pega.
        await t.drag(_pega, const Offset(0, 500), kind: PointerDeviceKind.mouse);
        await _assenta(t);
        expect(_topoCartao(t), greaterThan(aberto + 150),
            reason: 'o rato arrasta a pega');
        _botaoAVistaEClicavel(t);
        await t.drag(_pega, const Offset(0, -260), kind: PointerDeviceKind.mouse);
        await _assenta(t);
        expect(_topoCartao(t), closeTo(aberto, 4));
        // Pelo conteúdo (no início): o rato também baixa o cartão.
        await t.dragFrom(_inicioDoConteudo(t), const Offset(0, 500),
            kind: PointerDeviceKind.mouse);
        await _assenta(t);
        expect(_topoCartao(t), greaterThan(aberto + 150),
            reason: 'o rato arrasta pelo conteúdo do cartão');
        _botaoAVistaEClicavel(t);
      });
    });

    testWidgets('com o dedo, pelo conteúdo do cartão, também desce',
        (tester) async {
      await _monta(tester, loja: _parceira, tamanho: _pequeno, nome: 'dedo',
          confere: (t) async {
        final aberto = _topoCartao(t);
        await t.dragFrom(_inicioDoConteudo(t), const Offset(0, 500));
        await _assenta(t);
        expect(_topoCartao(t), greaterThan(aberto + 150));
        _botaoAVistaEClicavel(t);
      });
    });

    testWidgets('a nota com o teclado aberto fica à vista', (tester) async {
      await _monta(tester, loja: _parceira, tamanho: _pequeno, nome: 'teclado',
          confere: (t) async {
        final campo = find.descendant(
            of: find.byType(CustomerNoteField), matching: find.byType(TextField));
        await t.ensureVisible(campo);
        await _assenta(t);
        await t.tap(campo);
        // O teclado abre (260 px de um telemóvel pequeno).
        t.view.viewInsets =
            FakeViewPadding(bottom: 260 * t.view.devicePixelRatio);
        addTearDown(t.view.resetViewInsets);
        await _assenta(t);
        await _assenta(t);
        final r = t.getRect(campo);
        final topoTeclado = _alturaEcra(t) - 260;
        expect(r.bottom, lessThanOrEqualTo(topoTeclado),
            reason: 'o campo da nota não fica tapado pelo teclado');
        expect(r.top, greaterThanOrEqualTo(t.getBottomLeft(_pega).dy - 0.5),
            reason: 'o campo fica dentro do cartão, à vista');
        expect(r.bottom,
            lessThanOrEqualTo(t.getTopLeft(_total).dy + 0.5),
            reason: 'nem tapado pelo total/botão');
        _botaoAVistaEClicavel(t);
        expect(t.getRect(_finalizar).bottom, lessThanOrEqualTo(topoTeclado));
        await t.enterText(campo, 'sem cebola');
        expect(find.text('sem cebola'), findsOneWidget);
      });
    });

    testWidgets(
        'loja semanal sem dia escolhido: o botão sobe o cartão e mostra o cartão do dia',
        (tester) async {
      await _monta(tester, loja: _semanal, tamanho: _pequeno, nome: 'semanal',
          confere: (t) async {
        final aberto = _topoCartao(t);
        await t.tap(_pega);
        await _assenta(t);
        expect(_topoCartao(t), greaterThan(aberto + 100), reason: 'em baixo');
        await t.tap(_finalizar);
        await _assenta(t);
        await _assenta(t);
        expect(_topoCartao(t), closeTo(aberto, 4),
            reason: 'o "Finalizar" subiu o cartão para mostrar o que falta');
        expect(find.text('Escolha o dia e a hora da entrega.'), findsWidgets);
      });
    });
  });

  group('fotos', () {
    final visuais = {'claro': BoraTema.v2Claro, 'escuro': BoraTema.v2Escuro};
    final tamanhos = {'pequeno': _pequeno, 'grande': _grande};
    for (final loja in _lojas) {
      for (final tam in tamanhos.entries) {
        for (final vis in visuais.entries) {
          testWidgets('${loja.nome} · ${tam.key} · ${vis.key}', (tester) async {
            final base = 'carrinho_cartao_${loja.nome}_${tam.key}_${vis.key}';
            await _monta(tester,
                loja: loja,
                tamanho: tam.value,
                tema: vis.value,
                nome: base, confere: (t) async {
              _botaoAVistaEClicavel(t);
              await gravaFotoAtualB01(
                  t, File('$kPastaFotos/${base}_aberto.png'));
              await t.drag(_pega, const Offset(0, 900));
              await _assenta(t);
              _botaoAVistaEClicavel(t);
              expect(find.text(loja.produtos.first.$1).hitTestable(),
                  findsOneWidget,
                  reason: 'em baixo os produtos ficam à vista');
              await gravaFotoAtualB01(
                  t, File('$kPastaFotos/${base}_em_baixo.png'));
            });
            for (final pos in ['aberto', 'em_baixo']) {
              final f = File('$kPastaFotos/${base}_$pos.png');
              expect(f.existsSync(), isTrue);
              expect(f.lengthSync(), greaterThan(15000));
            }
          });
        }
      }
    }
  });
}
