import 'package:flutter_test/flutter_test.dart';
import 'package:bora_app/screens/admin/admin_receipts_screen.dart';

// 07/12/2026 (fecho-tudo, D1b): o diálogo "pagar talão" mostra o mesmo valor
// que o servidor paga — o reembolso, não o talão inteiro.
void main() {
  test('pedido a dinheiro com prémio: paga só o custo do prémio', () {
    expect(
      valorAPagarTalaoCents({
        'driver_typed_total_cents': 2550,
        'reimbursement_amount_cents': 861,
      }),
      861,
    );
  });

  test('MB WAY/cartão: os dois campos iguais', () {
    expect(
      valorAPagarTalaoCents({
        'driver_typed_total_cents': 4750,
        'reimbursement_amount_cents': 4750,
      }),
      4750,
    );
  });

  test('sem reembolso gravado: usa o talão', () {
    expect(valorAPagarTalaoCents({'driver_typed_total_cents': 737}), 737);
    expect(valorAPagarTalaoCents({}), 0);
  });
}
