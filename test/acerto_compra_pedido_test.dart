// Conta final da compra no pedido do cliente (07/12/2026, acerto-compra-mercado).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bora_app/widgets/acerto_compra_pedido.dart';

Widget _app(Map<String, dynamic>? a) =>
    MaterialApp(home: Scaffold(body: SingleChildScrollView(child: AcertoCompraLista(acerto: a))));

void main() {
  testWidgets('faltas maiores que acrescentados: mostra cada parte e o devolvido ao saldo', (t) async {
    await t.pumpWidget(_app({
      'acerto_via': 'carteira',
      'liquido_cents': -628,
      'total_final_cents': 4372,
      'linhas': [
        {'tipo': 'falta', 'nome': 'Pescada', 'cents': -1088},
        {'tipo': 'acrescentado', 'nome': 'Gelado', 'cents': 460},
      ],
    }));
    expect(find.text('Conta final da compra'), findsOneWidget);
    expect(find.textContaining('Não havia — devolvido'), findsOneWidget);
    expect(find.textContaining('Acrescentado'), findsOneWidget);
    expect(find.text('−10,88 €'), findsOneWidget);
    expect(find.text('+4,60 €'), findsOneWidget);
    expect(find.text('43,72 €'), findsOneWidget);
    expect(find.text('Devolvido ao saldo: 6,28 €'), findsOneWidget);
  });

  testWidgets('cartão cobrado: diz o que foi cobrado a mais', (t) async {
    await t.pumpWidget(_app({
      'acerto_via': 'cartao_cobrado',
      'liquido_cents': 460,
      'total_final_cents': 5460,
      'linhas': [
        {'tipo': 'acrescentado', 'nome': 'Gelado', 'cents': 460},
      ],
    }));
    expect(find.text('Cobrado a mais no cartão: 4,60 €'), findsOneWidget);
  });

  testWidgets('sem conta gravada não desenha nada', (t) async {
    await t.pumpWidget(_app(null));
    expect(find.text('Conta final da compra'), findsNothing);
    await t.pumpWidget(_app({'acerto_via': 'sem_diferenca', 'liquido_cents': 0, 'linhas': []}));
    expect(find.text('Conta final da compra'), findsNothing);
  });

  test('peso que desce aparece com sinal menos', () {
    expect(AcertoCompraLista.comSinal(-12), '−0,12 €');
    expect(AcertoCompraLista.comSinal(8), '+0,08 €');
  });
}
