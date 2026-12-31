// 31/12/2026: o cartão só é cobrado depois do talão, pelo valor certo.
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/widgets/acerto_compra_pedido.dart';
import 'package:bora_app/widgets/ajustes_peso_pedido.dart';
import 'package:bora_app/widgets/aviso_cartao_reservado.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget w) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w)));

void main() {
  test('só conta como compra do estafeta em loja não-parceira de mercado ou restaurante', () {
    bool c(bool parceira, OrderServiceType s) =>
        estafetaCompra(lojaParceira: parceira, servico: s);
    expect(c(false, OrderServiceType.storeShopping), isTrue);
    expect(c(false, OrderServiceType.restaurant), isTrue);
    expect(c(true, OrderServiceType.restaurant), isFalse);
    expect(c(false, OrderServiceType.errand), isFalse);
  });

  test('peso mais leve com o cartão só reservado: paga o valor final, não vai para o saldo', () {
    expect(AjustesPesoLista.fraseDoPagamento(PaymentMethod.card, -50, soReservado: true),
        'Saiu mais barato: só te cobramos o valor final.');
    expect(AjustesPesoLista.fraseDoPagamento(PaymentMethod.card, -50, acerto: 'cartao_a_menos'),
        'Saiu mais barato: só te cobramos o valor final.');
    expect(AjustesPesoLista.fraseDoPagamento(PaymentMethod.mbway, -50),
        contains('carteira Bora'));
  });

  testWidgets('conta final: diz que cobrou menos e nunca diz "devolvido"', (t) async {
    await t.pumpWidget(_app(const AcertoCompraLista(acerto: {
      'acerto_via': 'cartao_a_menos',
      'liquido_cents': -277,
      'total_final_cents': 4067,
      'linhas': [
        {'tipo': 'falta', 'nome': 'Amendoim', 'cents': -277}
      ],
    })));
    expect(find.textContaining('Cobrado a menos no cartão: 2,77'), findsOneWidget);
    expect(find.textContaining('Não havia — não pagas'), findsOneWidget);
    expect(find.textContaining('evolvido'), findsNothing);
  });

  testWidgets('aviso no pagamento só aparece quando o servidor confirma', (t) async {
    await t.pumpWidget(_app(AvisoCobraDepoisDaCompra(ler: () async => false)));
    await t.pump();
    expect(find.byKey(const Key('aviso_cobra_depois_da_compra')), findsNothing);
    await t.pumpWidget(_app(AvisoCobraDepoisDaCompra(key: UniqueKey(), ler: () async => true)));
    await t.pump();
    expect(find.textContaining('Cobramos depois de a compra estar feita'), findsOneWidget);
  });
}
