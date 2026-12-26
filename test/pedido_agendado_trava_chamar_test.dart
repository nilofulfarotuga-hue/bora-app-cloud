// 26/12/2026 (caso Churrasqueira do Mileu, 9dfa9684): a loja carregou em
// "Chamar estafeta já" num pedido para o dia seguinte e chamou estafeta logo.
import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/utils/pedido_agendado_pronto.dart';
import 'package:bora_app/widgets/partner/agendados_contagem.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

OrderModel _pedido({DateTime? agendado}) => OrderModel(
      id: 'mileu',
      total: 16.55,
      serviceType: OrderServiceType.restaurant,
      status: OrderStatus.preparing,
      isPartnerStore: true,
      vendorName: 'Churrasqueira do Mileu',
      distanceKm: 0.883,
      scheduledFor: agendado,
    );

void main() {
  final marcada = DateTime.utc(2026, 12, 27, 13); // pronto 12:45, chama 12:30
  tearDown(() => BoraLang.notifier.value = AppLang.pt);

  test('cedo até às 12:30, depois já pode; sem hora marcada nunca trava', () {
    bool cedo(DateTime agora, {DateTime? para}) => cedoParaChamarEstafeta(
        scheduledFor: para, distanciaKm: 0.883, agora: agora);
    expect(cedo(DateTime.utc(2026, 12, 26, 13, 34), para: marcada), isTrue);
    expect(cedo(DateTime.utc(2026, 12, 27, 12, 29), para: marcada), isTrue);
    expect(cedo(DateTime.utc(2026, 12, 27, 12, 30), para: marcada), isFalse);
    expect(cedo(DateTime.utc(2026, 12, 26, 13, 34)), isFalse);
  });

  Future<void> abrir(WidgetTester t, OrderModel o, DateTime agora) =>
      t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: BotaoSoNaHoraAgendado(
            pedido: o,
            agora: () => agora,
            botao: const Text('BOTAO'),
          ),
        ),
      ));

  testWidgets('na véspera mostra o aviso em vez do botão', (t) async {
    await abrir(t, _pedido(agendado: marcada), DateTime.utc(2026, 12, 26, 13, 34));
    expect(find.text('BOTAO'), findsNothing);
    expect(
        find.text('Este pedido é agendado para 27/12 às 13:00. '
            'O estafeta é chamado sozinho às 12:30.'),
        findsOneWidget);
  });

  testWidgets('na hora, e nos pedidos normais, o botão aparece', (t) async {
    await abrir(t, _pedido(agendado: marcada), DateTime.utc(2026, 12, 27, 12, 30));
    expect(find.text('BOTAO'), findsOneWidget);
    await abrir(t, _pedido(), DateTime.utc(2026, 12, 26, 13, 34));
    expect(find.text('BOTAO'), findsOneWidget);
  });
}
