// 23/12/2026 — a cliente da Casa tocou em "Nova mensagem" e nada abriu, e não
// achou o telefone do profissional. Skill `falar-com-o-profissional`.
import 'dart:io';

import 'package:bora_app/models/casa_models.dart';
import 'package:bora_app/screens/client/casa/casa_acrescentar_sheet.dart';
import 'package:bora_app/screens/servico_aviso_destino.dart';
import 'package:bora_app/stores/casa_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

CasaPedido _pedido() => CasaPedido.fromJson({
      'id': 'p1',
      'servico_nome': 'Montar móvel médio',
      'estado': 'aceite',
      'total_cents': 4000,
      'pode_acrescentar': true,
      'acrescentados': [
        {
          'id': 'p2',
          'servico_nome': 'Prateleiras',
          'estado': 'procura',
          'total_cents': 4000,
        },
      ],
    });

void main() {
  test('o tipo do aviso diz a categoria', () {
    expect(categoriaDoAviso('casa_status'), 'casa');
    expect(categoriaDoAviso('cleaning_chat'), 'limpeza');
    expect(categoriaDoAviso('carwash_chat'), 'lavagem');
    expect(categoriaDoAviso('appointment_reminder'), 'marcacao');
    expect(categoriaDoAviso('cashback'), isNull);
    expect(categoriaDoAviso(null), isNull);
  });

  test('sino, push e arranque a frio abrem os serviços', () {
    String ler(String p) => File(p).readAsStringSync();
    expect(ler('lib/screens/notifications_screen.dart'),
        contains('abrirServicoDoSino(context, categoria'));
    expect(ler('lib/main.dart'), contains('abrirServicoDoPush(ctxCasa'));
    expect(ler('lib/services/notification_service.dart'),
        contains('_avisoServicoAFrioEntregue = true'));
    expect(ler('lib/screens/orders_screen.dart'), contains('ServicosEmCurso()'));
  });

  testWidgets('acrescentar: exige o material e manda ao servidor uma vez',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final pedidos = <Map<String, dynamic>>[];
    final config = CasaConfig.fromJson(
        {'visivel': true, 'enabled': true, 'max_cash_cents': 4000});
    final store = CasaStore.comServidor(config: config, rpc: (fn, params) async {
      switch (fn) {
        case 'casa_servicos_para_acrescentar':
          return [
            {
              'id': 's1',
              'oficio': 'fixacao',
              'nome': 'Varão de cortinado',
              'modo': 'fixo',
              'preco_cents': 3000,
              'min_quantidade': 1,
              'max_quantidade': 4,
              'perguntas': [
                {'id': 'material', 'texto': 'Tens o material?'},
              ],
            },
          ];
        case 'casa_acrescentar_servico':
          pedidos.add(params);
          return {'id': 'p3', 'estado': 'procura', 'total_cents': 3000};
      }
      return null;
    });
    CasaPedido? novo;
    await tester.pumpWidget(ChangeNotifierProvider<CasaStore>.value(
      value: store,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: CasaCartaoAcrescentar(
              pedido: _pedido(),
              onAbrir: (_) {},
              onAcrescentar: () async =>
                  novo = await abrirCasaAcrescentar(context, _pedido()),
            ),
          ),
        ),
      ),
    ));
    expect(find.text('Prateleiras'), findsOneWidget);
    await tester.tap(find.byKey(const Key('casa_acrescentar')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Varão de cortinado'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('casa_acrescentar_confirmar')));
    await tester.pumpAndSettle();
    expect(pedidos, isEmpty, reason: 'sem confirmar o material não pede');

    await tester.tap(find.byKey(const Key('casa_acrescentar_material')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('casa_acrescentar_confirmar')));
    await tester.pumpAndSettle();
    expect(pedidos, hasLength(1));
    expect(pedidos.single['p_pedido_id'], 'p1');
    expect(pedidos.single['p_servico_id'], 's1');
    expect(pedidos.single['p_payment_method'], 'cash');
    expect(novo?.id, 'p3');
  });
}
