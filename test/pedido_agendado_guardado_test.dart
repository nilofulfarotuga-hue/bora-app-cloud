// 27/12/2026 (Danilo): o pedido agendado fica guardado e só toca na loja 1 hora
// antes da entrega (ninguém acorda à meia-noite com um pedido para amanhã).
import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/utils/pedido_agendado_pronto.dart';
import 'package:bora_app/widgets/partner/agendados_contagem.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

OrderModel _p(String id,
        {DateTime? para,
        OrderStatus status = OrderStatus.created,
        bool parceiro = true}) =>
    OrderModel(
      id: id,
      total: 14.10,
      serviceType: OrderServiceType.restaurant,
      status: status,
      isPartnerStore: parceiro,
      vendorName: 'Churrasqueira do Mileu',
      distanceKm: 0.883,
      scheduledFor: para,
    );

void main() {
  final para = DateTime.utc(2026, 12, 28, 13);
  final meiaNoite = DateTime.utc(2026, 12, 28);
  tearDown(() => BoraLang.notifier.value = AppLang.pt);

  test('toca 60 min antes; à meia-noite está guardado', () {
    expect(tocaNaLojaEm(para), DateTime.utc(2026, 12, 28, 12));
    final o = _p('a', para: para);
    expect(agendadoGuardado(o, meiaNoite), isTrue);
    expect(agendadoGuardado(o, DateTime.utc(2026, 12, 28, 11, 59)), isTrue);
    expect(agendadoGuardado(o, DateTime.utc(2026, 12, 28, 12)), isFalse);
  });

  test('não guarda: sem hora, já aceite, não parceiro, loja com fluxo próprio', () {
    expect(agendadoGuardado(_p('a'), meiaNoite), isFalse);
    expect(
        agendadoGuardado(
            _p('a', para: para, status: OrderStatus.preparing), meiaNoite),
        isFalse);
    expect(agendadoGuardado(_p('a', para: para, parceiro: false), meiaNoite),
        isFalse);
    expect(
        agendadoGuardado(_p('a', para: para), meiaNoite,
            lojaComFluxoProprio: true),
        isFalse);
  });

  test('o guardado vai para "Agendados"; na hora volta para cima', () {
    final o = _p('a', para: para);
    final antes = separarAgendados([o, _p('b')],
        guardado: (x) => agendadoGuardado(x, meiaNoite));
    expect(antes.agendados.map((x) => x.id), ['a']);
    expect(antes.agora.map((x) => x.id), ['b']);
    final naHora = separarAgendados([o],
        guardado: (x) => agendadoGuardado(x, DateTime.utc(2026, 12, 28, 12)));
    expect(naHora.agora.map((x) => x.id), ['a']);
  });

  testWidgets('a faixa diz quando toca (PT e EN)', (t) async {
    Future<void> abrir() => t.pumpWidget(MaterialApp(
        key: UniqueKey(),
        home: Scaffold(body: AvisoPedidoGuardado(pedido: _p('a', para: para)))));
    await abrir();
    expect(find.text('Pedido guardado. Avisamos com toque às 12:00 de 28/12.'),
        findsOneWidget);
    BoraLang.notifier.value = AppLang.en;
    await abrir();
    expect(find.text('Order saved. We will ring you at 12:00 on 28/12.'),
        findsOneWidget);
  });
}
