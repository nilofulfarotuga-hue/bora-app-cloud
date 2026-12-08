import 'package:bora_app/widgets/admin/admin_checkin_niveis_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Painel (PT-BR): níveis de pedidos dos prêmios do check-in (08/12/2026).
void main() {
  const atual = {
    'dias': 30, 'ativo': true, 'pedidos_medio': 2, 'pedidos_grande': 3, 'pedidos_pequeno': 1,
    'medio_desde_cents': 650, 'grande_desde_cents': 1000, 'minimo_produtos_cents': 1000,
  };

  test('lê e devolve o jsonb do setting sem perder nada', () {
    expect(NiveisCheckin.fromJson(atual).toJson(), atual);
    expect(NiveisCheckin.fromJson(null).toJson(), atual, reason: 'sem valor: os padrões de 08/12');
  });

  test('validação', () {
    expect(NiveisCheckin.fromJson(atual).erro, isNull);
    expect(const NiveisCheckin(dias: 0).erro, contains('dias'));
    expect(const NiveisCheckin(medioDesdeCents: 1000, grandeDesdeCents: 1000).erro, contains('médio'));
    expect(const NiveisCheckin(pedidosGrande: 0).erro, contains('1 a 20'));
    expect(centsDeTexto('6,50'), 650);
    expect(centsDeTexto('10 €'), 1000);
    expect(centsDeTexto('abc'), isNull);
  });

  test('linhas da lista de clientes', () {
    expect(linhasPedidosCheckin(null), isEmpty);
    expect(
      linhasPedidosCheckin({
        'validos': 1,
        'espera': [
          {'titulo': '2 horas de limpeza ou uma lavagem exterior do carro', 'pedidos_precisos': 3, 'pedidos_faltam': 2},
        ],
      }),
      ['Pedidos válidos: 1', 'Esperando pedido: 2 horas de limpeza ou uma lavagem exterior do carro — faltam 2 de 3'],
    );
  });

  testWidgets('edita e salva os níveis', (t) async {
    Map<String, dynamic>? salvo;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: AdminCheckinNiveisCard(valor: atual, salvar: (v) async => salvo = v),
        ),
      ),
    ));
    expect(find.text('Níveis de pedidos dos prêmios (regra de 08/12/2026)'), findsOneWidget);
    expect(find.text('6,50'), findsOneWidget);
    await t.enterText(find.byKey(const Key('admin_niveis_pgrande')), '4');
    await t.enterText(find.byKey(const Key('admin_niveis_minimo')), '12,50');
    await t.ensureVisible(find.byKey(const Key('admin_niveis_salvar')));
    await t.tap(find.byKey(const Key('admin_niveis_salvar')));
    await t.pumpAndSettle();
    expect(salvo?['pedidos_grande'], 4);
    expect(salvo?['minimo_produtos_cents'], 1250);
    expect(salvo?['medio_desde_cents'], 650);

    salvo = null;
    t.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).removeCurrentSnackBar();
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('admin_niveis_medio')), '11');
    await t.ensureVisible(find.byKey(const Key('admin_niveis_salvar')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('admin_niveis_salvar')));
    await t.pumpAndSettle();
    expect(salvo, isNull, reason: 'médio acima do grande não se salva');
    expect(find.byKey(const Key('admin_niveis_erro')), findsOneWidget);
  });
}
