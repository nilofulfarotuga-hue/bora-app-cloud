// nota-90 (B1, 05/12/2026): a frase que o cliente lê quando o MB WAY recusa o pedido.
//
// Lido na Stripe (conta da empresa), pagamentos MB WAY de 03/11 a 05/12: 39 pagos e 11
// por pagar. Dos 11: 4 "payment_method_customer_decline" (recusado na app do banco),
// 2 "payment_method_provider_decline" (o MB WAY recusa à nascença: pedidos 01e28f4a e
// 2faa329d, o mesmo cliente duas vezes em 8 s com o mesmo número), 1 expirado e 4
// cancelados pela app. No caso do provider_decline o cliente lia "O MB WAY não aceitou o
// pedido de pagamento neste momento" e repetia com o mesmo número.
import 'package:bora_app/utils/mensagem_mbway.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Textos tal como a Stripe os devolve (last_payment_error.message).
  const recusaDoMbway =
      'The PaymentIntent was declined by the provider. Provide a new payment method to attempt to fulfill this PaymentIntent again.';
  const recusaDoCliente =
      'The customer did not approve the PaymentIntent. Provide a new payment method to attempt to fulfill this PaymentIntent again.';

  test('o MB WAY recusa o número → manda confirmar o número e o limite, não "neste momento"', () {
    final frase = mensagemErroMbway(status: 500, erro: recusaDoMbway);
    expect(frase, contains('recusou o pedido para este número'));
    expect(frase, contains('limite'));
    expect(frase, isNot(contains('neste momento')));
    expect(frase, contains(mbwayCarrinhoContinua), reason: 'o carrinho não se perde');
  });

  test('o cliente recusa na app do banco → diz que foi recusado na app MB WAY', () {
    final frase = mensagemErroMbway(status: 500, erro: recusaDoCliente);
    expect(frase, contains('recusado na app MB WAY'));
    expect(frase, contains(mbwayCarrinhoContinua));
  });

  test('um erro do servidor que não é recusa continua com a frase geral', () {
    expect(mensagemErroMbway(status: 500, erro: 'qualquer coisa do servidor'),
        contains('neste momento'));
  });
}
