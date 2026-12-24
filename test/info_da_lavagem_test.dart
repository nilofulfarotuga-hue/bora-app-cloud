import 'package:bora_app/models/carwash_models.dart';
import 'package:bora_app/widgets/info_da_lavagem.dart';
import 'package:flutter_test/flutter_test.dart';

CarwashBooking _b(Map<String, dynamic> extra) => CarwashBooking.fromSupabase({
      'id': 'b1',
      'client_user_id': 'u',
      'status': 'accepted',
      'service_type': 'full',
      'total_cents': 2000,
      ...extra,
    });

void main() {
  test('para agora diz até que horas chegar', () {
    final b = _b({'when_mode': 'now', 'eta_at': '2026-12-24T17:12:00'});
    expect(quandoDaLavagem(b), 'É para agora · chegar até às 17:12');
  });

  test('marcada diz o dia e a hora', () {
    final b = _b({'when_mode': 'later', 'scheduled_at': '2026-12-26T09:05:00'});
    expect(quandoDaLavagem(b), 'Marcada para 26/12 às 09:05');
  });

  test('dinheiro manda cobrar, pago na app manda não cobrar', () {
    expect(pagamentoDaLavagem(_b({'payment_method': 'cash'})),
        'Receber 20,00 € em dinheiro');
    expect(
        pagamentoDaLavagem(
            _b({'payment_method': 'card', 'payment_status': 'held'})),
        'Já pago na app (20,00 €) · não cobrar');
  });
}
