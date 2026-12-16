// 16/12/2026 (missão vendas-whatsapp): painel "Vendas pelo WhatsApp".
import 'package:bora_app/screens/admin/admin_vendas_whatsapp_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/vendas_whatsapp_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Falso extends VendasWhatsappService {
  bool? ligadoPedido;

  @override
  Future<Map<String, dynamic>> resumo() async =>
      {'ligado': false, 'conversas_ativas': 2, 'pedidos': 3, 'pedidos_entregues': 1, 'contas_criadas': 1, 'media_estrelas': 4.5};

  @override
  Future<List<VendaWhatsApp>> compras() async => [
        VendaWhatsApp({
          'id': 1, 'numero': '351911111111', 'loja': 'Ovos Fulfaro', 'metodo': 'dinheiro', 'estado': 'entregue',
          'total_cents': 1589, 'order_id': 'abcdef12-0000', 'avaliacao': 5, 'teste': false, 'conta_criada': true,
          'criado_em': '2026-12-16T10:00:00Z',
        }),
        VendaWhatsApp({'id': 2, 'numero': '351931992662', 'loja': 'Teste', 'metodo': 'mbway', 'estado': 'a_pagar', 'teste': true}),
      ];

  @override
  Future<List<ConversaVendaWhatsApp>> conversas() async => [
        ConversaVendaWhatsApp({'numero': '351922222222', 'passo': 'cad_morada', 'carrinho': [{}, {}], 'teste': false,
          'ultima_msg_em': '2026-12-16T10:05:00Z'}),
      ];

  @override
  Future<List<Map<String, dynamic>>> contasCriadas() async => [
        {'name': 'Ana Silva', 'phone': '+351911111111', 'email': 'wa351911111111@whatsapp.boraguarda.com', 'created_at': '2026-12-16T10:00:00Z'},
        {'name': 'Teste', 'phone': null, 'email': 'wa351931992662@boraapp.test', 'created_at': '2026-12-16T10:00:00Z'},
      ];

  @override
  Future<void> ligar(bool ligado) async => ligadoPedido = ligado;
}

void main() {
  test('rótulos e CSV em PT-BR, sem contas de dinheiro', () {
    expect(InterruptoresApp.vendasWhatsapp, 'vendas_whatsapp_ligado');
    expect(rotuloMetodoVenda('mbway'), 'MB Way (link)');
    expect(rotuloEstadoVenda('a_pagar'), 'Aguardando pagamento');
    expect(rotuloPassoVenda('cad_email'), 'Cadastro (1ª compra)');
    expect(eurosCents(1589), '15,89 €');
    final csv = csvVendasWhatsApp([VendaWhatsApp({'numero': '351', 'loja': 'A;B', 'metodo': 'dinheiro', 'estado': 'criado', 'total_cents': 100})]);
    expect(csv.split('\n').first, startsWith('data;numero;loja'));
    expect(csv, contains('"A;B"'));
  });

  testWidgets('mostra resumo, esconde testes e liga o interruptor', (t) async {
    final falso = _Falso();
    await t.pumpWidget(MaterialApp(home: AdminVendasWhatsappScreen(service: falso)));
    await t.pumpAndSettle();
    expect(find.text('Vendas pelo WhatsApp'), findsOneWidget);
    expect(find.text('Compras (1)'), findsOneWidget);           // a de teste fica escondida
    expect(find.text('Contas criadas (1)'), findsOneWidget);    // a @boraapp.test também
    expect(find.textContaining('Ovos Fulfaro · 15,89 €'), findsOneWidget);
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    expect(falso.ligadoPedido, true);
    await t.tap(find.byType(Checkbox));
    await t.pumpAndSettle();
    expect(find.text('Compras (2)'), findsOneWidget);
  });
}
