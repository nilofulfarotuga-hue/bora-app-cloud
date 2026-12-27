import 'package:bora_app/utils/mensagem_cartao.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('recusa do banco é reconhecida', () {
    expect(
        erroECartaoRecusado(Exception(
            'FunctionException(status: 502, details: {error: stripe_create_failed, details: Error: Your card was declined.})')),
        isTrue);
    expect(
        erroECartaoRecusado(Exception(
            'details: {error: stripe_create_failed, details: Error: Your card has insufficient funds.}')),
        isTrue);
  });

  test('outros erros não passam por cartão recusado', () {
    expect(erroECartaoRecusado(Exception('SocketException: Failed host lookup')),
        isFalse);
    expect(
        erroECartaoRecusado(Exception(
            'details: {error: stripe_create_failed, details: Error: No such customer})')),
        isFalse);
    expect(erroECartaoRecusado(Exception('STORE_CLOSED')), isFalse);
  });

  test('a mensagem diz que não foi cobrado nada', () {
    expect(mensagemCartaoRecusado, contains('não foi cobrado nada'));
  });
}
