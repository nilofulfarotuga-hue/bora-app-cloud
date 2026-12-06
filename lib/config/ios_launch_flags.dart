import 'package:flutter/foundation.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/interruptores_app.dart';

/// Interruptores da primeira versão iOS (missão `ios-lancamento`, 2026-09-07).
///
/// O Android e a web não mudam de comportamento: tudo aqui só actua quando a
/// plataforma corrente é iOS.

/// APPLE PAY (nota-90 b1, 06/12/2026).
///
/// Até aqui ficava desligado no iOS (v1, 07/09): mostrar o botão sem Merchant
/// ID nem certificado dá um botão que falha — reprovação 2.1 na App Store.
/// A 06/12 a Claude.ai criou o Merchant ID `merchant.pt.boraapp.bora`, ligou o
/// Apple Pay no App ID e regenerou o perfil; o certificado vai para o Stripe.
///
/// Agora quem manda é o interruptor `platform_settings.feature_apple_pay`
/// (painel admin → "Apple Pay"), que nasce DESLIGADO. A porta única da folha do
/// cartão ([comApplePayAtual], chamada em `folha_cartao.dart`) lê-o mesmo antes
/// de abrir, por isso ligar/desligar no painel vale no pagamento seguinte, sem
/// versão nova. Nenhum preço muda: é o mesmo PaymentIntent do cartão.
///
/// `--dart-define=APPLE_PAY_ENABLED=true` continua a forçar o botão (testes).
const bool applePayEnabled = bool.fromEnvironment('APPLE_PAY_ENABLED');

/// Merchant ID da Apple (tem de ser igual ao de `ios/Runner/Runner.entitlements`).
const String kAppleMerchantId = 'merchant.pt.boraapp.bora';

/// `defaultTargetPlatform` em vez de `Platform.isIOS`: `dart:io` não existe na
/// web, e este ficheiro é importado por ecrãs que também correm na web.
bool get _isIOS => defaultTargetPlatform == TargetPlatform.iOS;

/// Regra pura: que Apple Pay passar ao `PaymentSheet`.
///
/// No iOS só com o interruptor ligado (ou forçado por `APPLE_PAY_ENABLED`);
/// desligado devolve `null` e o Stripe não desenha o botão. Fora do iOS
/// mantém-se o que já existia (no Android o Stripe ignora este campo).
PaymentSheetApplePay? applePayPara({
  required bool ios,
  required bool ligado,
  bool forcado = false,
}) =>
    (ios && !ligado && !forcado)
        ? null
        : const PaymentSheetApplePay(merchantCountryCode: 'PT');

/// Configuração de Apple Pay com o último valor lido do interruptor (sem
/// esperar pelo servidor). Os ecrãs usam isto a montar os parâmetros; a porta
/// única corrige com [comApplePayAtual] antes de abrir.
PaymentSheetApplePay? get boraApplePay => applePayPara(
      ios: _isIOS,
      ligado: InterruptoresApp.instance.ligadoAgora(InterruptoresApp.applePay),
      forcado: applePayEnabled,
    );

/// Lê o interruptor no servidor e acerta o Apple Pay dos [parametros].
/// Fora do iOS devolve-os iguais. Nunca lança (sem resposta = desligado).
Future<SetupPaymentSheetParameters> comApplePayAtual(
    SetupPaymentSheetParameters parametros) async {
  if (!_isIOS) return parametros;
  final ligado =
      await InterruptoresApp.instance.ligado(InterruptoresApp.applePay);
  return parametros.copyWith(
    applePay: applePayPara(ios: true, ligado: ligado, forcado: applePayEnabled),
  );
}

/// Interruptor 5.2.1 (missão `ios-lancamento`, 2026-09-07) —
/// `platform_settings.ios_hide_nonpartner_logos`.
///
/// Todos os mercados (Continente, Auchan, Lidl…) são NÃO-parceiros e os seus
/// logótipos vêm de crawlers — a Bora não tem acordo de marca com eles. No
/// Android está assim há meses sem reclamação, mas a revisão da Apple é mais
/// estrita com uso de marca registada de terceiros sem parceria formal
/// (Guideline 5.2.1). Nasceu DESLIGADO em `platform_settings`; só passa a
/// esconder depois de [carregarIosHideNonPartnerLogos] ler `true` do servidor
/// — sem leitura (offline, erro), o estado seguro é mostrar o logótipo, igual
/// ao que já acontece hoje.
bool _hideNonPartnerLogos = false;
bool _hideNonPartnerLogosCarregado = false;

/// Esconder o logótipo desta loja nesta sessão? Só no iOS, só com o
/// interruptor ligado no servidor, e nunca para uma loja parceira.
bool shouldHideStoreLogo({required bool isPartner}) =>
    _isIOS && _hideNonPartnerLogos && !isPartner;

/// Lê o interruptor uma vez por sessão. Idempotente — repetir não custa nada.
Future<void> carregarIosHideNonPartnerLogos({bool forcar = false}) async {
  if (_hideNonPartnerLogosCarregado && !forcar) return;
  if (!_isIOS) {
    _hideNonPartnerLogosCarregado = true;
    return;
  }
  try {
    final linha = await Supabase.instance.client
        .from('platform_settings')
        .select('value')
        .eq('key', 'ios_hide_nonpartner_logos')
        .maybeSingle();

    // LINHA VAZIA NÃO É "FALSO" — É "AINDA NÃO SE PODE LER" (2026-09-08).
    //
    // `platform_settings` tem RLS com uma única política de leitura, para
    // **autenticados**. Esta função é chamada do `main()`, antes de haver
    // sessão, e nessa altura o pedido devolve `HTTP 200` com `[]` — sem erro
    // nenhum, por isso o `catch` nunca dispara. O código antigo lia esse vazio
    // como `false`, marcava como carregado, e nunca mais tentava: o
    // interruptor 5.2.1 ficava desligado para sempre, mesmo com `true` no
    // servidor.
    //
    // Medido a 2026-09-08 contra a produção:
    //   anónimo      -> HTTP 200, corpo `[]`
    //   autenticado  -> HTTP 200, corpo `[{"value":true}]`
    //
    // Agora, sem linha, fica por carregar e volta a tentar-se depois de entrar
    // (ver o `onAuthStateChange` em `main.dart`). O estado seguro entretanto
    // continua a ser mostrar o logótipo.
    if (linha == null) {
      debugPrint('[ios_launch_flags] ios_hide_nonpartner_logos ainda não é '
          'legível (sem sessão?) — tenta-se outra vez depois de entrar.');
      return;
    }

    final v = linha['value'];
    _hideNonPartnerLogos = v is bool ? v : '$v'.toLowerCase() == 'true';
    _hideNonPartnerLogosCarregado = true;
  } catch (e) {
    debugPrint('[ios_launch_flags] falhou a ler ios_hide_nonpartner_logos: $e');
  }
}
