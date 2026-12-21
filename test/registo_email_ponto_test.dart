import 'package:bora_app/utils/contact_validators.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('recusa emails que o fornecedor não entrega', () {
    for (final e in [
      'fulano2010.@gmail.com',
      '.fulano@gmail.com',
      'fu..lano@gmail.com',
      'fulano@gmail..com',
      'fulano@.gmail.com',
      'fulano@gmail.com.',
      'fulano',
      'fulano@gmail',
      '',
    ]) {
      expect(emailBemFormado(e), isFalse, reason: e);
    }
  });

  test('aceita emails normais', () {
    for (final e in [
      'fulano@gmail.com',
      'fu.la.no+bora@sapo.pt',
      ' Fulano_2@empresa.com.pt ',
    ]) {
      expect(emailBemFormado(e), isTrue, reason: e);
    }
  });
}
