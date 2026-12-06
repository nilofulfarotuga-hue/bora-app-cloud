// nota-90 b1 (06/12/2026): Apple Pay atrás do interruptor feature_apple_pay.
import 'dart:io';

import 'package:bora_app/config/ios_launch_flags.dart';
import 'package:bora_app/screens/admin/admin_apple_pay_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('applePayPara', () {
    test('iPhone com o interruptor desligado: sem Apple Pay', () {
      expect(applePayPara(ios: true, ligado: false), isNull);
    });
    test('iPhone com o interruptor ligado: Apple Pay em Portugal', () {
      final a = applePayPara(ios: true, ligado: true);
      expect(a, isNotNull);
      expect(a!.merchantCountryCode, 'PT');
    });
    test('forçado por APPLE_PAY_ENABLED: aparece mesmo desligado', () {
      expect(applePayPara(ios: true, ligado: false, forcado: true), isNotNull);
    });
    test('Android e site ficam como antes', () {
      expect(applePayPara(ios: false, ligado: false), isNotNull);
    });
  });

  test('o interruptor nasce desligado na app (sem resposta do servidor)', () {
    expect(InterruptoresApp.applePay, 'feature_apple_pay');
    expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.applePay),
        isFalse);
  });

  test('o painel lê o valor do interruptor', () {
    expect(applePayLigadoDe(true), isTrue);
    expect(applePayLigadoDe('true'), isTrue);
    expect(applePayLigadoDe('"true"'), isTrue);
    expect(applePayLigadoDe(false), isFalse);
    expect(applePayLigadoDe(null), isFalse);
    expect(applePayLigadoDe('sim'), isFalse);
  });

  test('Merchant ID igual na app e nos entitlements do iPhone', () {
    expect(kAppleMerchantId, 'merchant.pt.boraapp.bora');
    final ent = File('ios/Runner/Runner.entitlements').readAsStringSync();
    expect(ent, contains('<key>com.apple.developer.in-app-payments</key>'));
    expect(ent, contains('<string>$kAppleMerchantId</string>'));
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('Stripe.merchantIdentifier = kAppleMerchantId;'));
  });

  test('a porta única da folha do cartão acerta o Apple Pay antes de abrir', () {
    final f = File('lib/services/folha_cartao.dart').readAsStringSync();
    final acerto = f.indexOf('parametros = await comApplePayAtual(parametros);');
    final abrir = f.indexOf('.initPaymentSheet(paymentSheetParameters: parametros)');
    expect(acerto, greaterThan(0));
    expect(abrir, greaterThan(acerto));
  });

  test('a migração cria o interruptor desligado', () {
    final sql = File(
            'supabase/migrations/20261206102956_nota90_b1_feature_apple_pay.sql')
        .readAsStringSync();
    expect(sql, contains("('feature_apple_pay', 'false'::jsonb"));
  });
}
