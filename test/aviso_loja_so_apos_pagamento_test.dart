// Regra do Danilo (18/12/2026): a loja só recebe o pedido (ecrã, push, toque, chamada) depois de a Stripe aprovar
// o pagamento. A dinheiro continua como estava. Caso real: pedido ade6e5c0 da Jyosmi Sushi, MB WAY por aprovar.
import 'package:flutter_test/flutter_test.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/screens/admin/admin_orders_screen.dart';

OrderModel _pedido({
  String pagamento = 'mbway',
  String? estado,
  String status = 'created',
}) =>
    OrderModel.fromSupabase({
      'id': 'ade6e5c0-test',
      'status': status,
      'service_type': 'restaurant',
      'payment_method': pagamento,
      if (estado != null) 'payment_status': estado,
      'price': 18.5,
      'items': const [],
      'created_at': DateTime(2026, 12, 18, 21, 0).toIso8601String(),
    });

void main() {
  group('OrderModel.lojaPodeVer', () {
    test('MB WAY por aprovar (pending) não aparece à loja', () {
      final o = _pedido(estado: 'pending');
      expect(o.lojaPodeVer, isFalse);
      expect(o.aguardaPagamentoParaLoja, isTrue);
    });

    test('MB WAY a falhar não aparece à loja', () {
      expect(_pedido(estado: 'failed').lojaPodeVer, isFalse);
      expect(_pedido(estado: 'requires_action').lojaPodeVer, isFalse);
    });

    test('MB WAY e cartão pagos aparecem; cartão reservado (authorized) conta como pago', () {
      expect(_pedido(estado: 'paid').lojaPodeVer, isTrue);
      expect(_pedido(pagamento: 'card', estado: 'paid').lojaPodeVer, isTrue);
      expect(_pedido(pagamento: 'card', estado: 'authorized').lojaPodeVer, isTrue);
      expect(_pedido(estado: 'paid').aguardaPagamentoParaLoja, isFalse);
    });

    test('dinheiro toca logo, mesmo com pagamento pending', () {
      final o = _pedido(pagamento: 'cash', estado: 'pending');
      expect(o.lojaPodeVer, isTrue);
      expect(o.aguardaPagamentoParaLoja, isFalse);
    });

    test('pedido que já saiu de created nunca é "por pagar" para a loja', () {
      expect(_pedido(estado: 'pending', status: 'cancelled').aguardaPagamentoParaLoja, isFalse);
    });
  });

  group('selo "Aguardando pagamento" do painel admin', () {
    Map<String, dynamic> linha(String metodo, String estado, [String status = 'created']) =>
        {'payment_method': metodo, 'payment_status': estado, 'status': status};

    test('aparece só em pedido novo MB WAY/cartão por pagar', () {
      expect(pedidoAguardaPagamentoDaLoja(linha('mbway', 'pending')), isTrue);
      expect(pedidoAguardaPagamentoDaLoja(linha('card', 'requires_action')), isTrue);
      expect(pedidoAguardaPagamentoDaLoja(linha('mbway', 'paid')), isFalse);
      expect(pedidoAguardaPagamentoDaLoja(linha('card', 'authorized')), isFalse);
      expect(pedidoAguardaPagamentoDaLoja(linha('cash', 'pending')), isFalse);
      expect(pedidoAguardaPagamentoDaLoja(linha('mbway', 'pending', 'cancelled')), isFalse);
    });
  });
}
