/// Porque é que o pagamento com cartão guardado não arrancou, dito ao cliente.
///
/// 27/12/2026 (missão aviso-atraso-hora-prometida). A 24/12 o banco recusou 7
/// vezes seguidas o cartão de um cliente e a app só dizia "Não foi possível
/// iniciar o pagamento. Tente novamente.", por isso ele continuou a tentar com o
/// mesmo cartão. O servidor (`create-payment-intent`) devolve o texto da Stripe em
/// `details`; aqui só se reconhece a recusa. Só texto: não decide valores nem
/// pagamentos.
library;

import '../l10n/tr.dart';

/// Marca que o `OrderStore` guarda em `lastCreateOrderError`.
const String kCartaoRecusado = 'CARD_DECLINED';

/// `true` quando o erro do servidor é o banco a recusar o cartão.
bool erroECartaoRecusado(Object erro) {
  final texto = erro.toString().toLowerCase();
  return texto.contains('stripe_create_failed') &&
      (texto.contains('declined') ||
          texto.contains('insufficient funds') ||
          texto.contains('expired card') ||
          texto.contains('card has expired'));
}

String get mensagemCartaoRecusado =>
    'O teu banco recusou este cartão e não foi cobrado nada. Escolhe outro cartão, MB WAY ou dinheiro.'
        .tr;
