// 28/10/2026 (missao-geral, Bloco 1, C3) — a "conta curta" do dinheiro.
//
// Caso real de 28/10: pedido de 14,35 € pago quase todo com saldo Bora e
// tokens. O estafeta via "RECEBER 14,35 €" e o cliente só devia 3,31 €. O
// valor a cobrar já vem certo do modelo (`totalToCollectCash`, servidor
// primeiro); isto só EXPLICA de onde vem, numa linha:
//
//   "Total 14,35 € · já pago com saldo/tokens 11,04 € · RECEBER 3,31 €"
//
// Só apresentação: nenhuma conta de preço muda aqui.
//
// 15/12/2026 (estafeta-sem-total, decisão do Danilo): o estafeta deixa de ver
// o total do cliente e quanto ele pagou com saldo/tokens. A linha passa a ser
//
//   "Parte já paga na app · RECEBER 3,31 €"
//
// (com a dívida anterior no meio quando há — é do próprio cliente, a cobrar).
// A linha antiga só volta com o interruptor `estafeta_ve_total_cliente`.
import '../l10n/tr.dart';
import '../models/order_model.dart';
import 'euros.dart';
import 'favor_passos.dart' show favorComDinheiroDeCasa;

/// Total do pedido sem a dívida anterior: o final do talão quando existe,
/// senão o preço da criação.
double _totalDoPedido(OrderModel o) => o.finalTotal ?? o.total;

/// A linha curta para o estafeta, ou null quando não há nada a explicar:
/// pagamento que não é dinheiro, nada pago antes com saldo/tokens/crédito de
/// menu, ou Favor em que o estafeta leva o dinheiro de casa (aí a conta é a
/// do troco, no cartão do Favor).
///
/// RECEBER é sempre [OrderModel.totalToCollectCash] — o mesmo número da faixa
/// laranja — que já inclui a dívida anterior; quando há dívida, ela aparece
/// na linha para a conta bater.
///
/// [comTotal] (interruptor `estafeta_ve_total_cliente`, desligado por
/// defeito) devolve a linha antiga, com o total e o que já foi pago.
String? contaCurtaDinheiro(OrderModel o, {bool comTotal = false}) {
  if (o.paymentMethod != PaymentMethod.cash) return null;
  if (favorComDinheiroDeCasa(o)) return null;
  final jaPago = o.jaPagoSemDinheiro;
  if (jaPago <= 0) return null;
  final divida = o.debtCollectedCents > 0
      ? 'dívida anterior {0}'.trArgs([eur(o.debtCollectedCents / 100.0)])
      : null;
  final receber = 'RECEBER {0}'.trArgs([eur(o.totalToCollectCash)]);
  final partes = <String>[
    if (comTotal) ...[
      'Total ${eur(_totalDoPedido(o))}',
      'já pago com saldo/tokens ${eur(jaPago)}',
    ] else
      'Parte já paga na app'.tr,
    if (divida != null) divida,
    receber,
  ];
  return partes.join(' · ');
}

/// 30/11/2026 (pedido 531f02be): aviso ao estafeta de que o pedido a dinheiro
/// já foi pago em parte online e por isso só fecha com o código do cliente.
/// O valor a cobrar é [OrderModel.totalToCollectCash] (servidor primeiro:
/// `cash_total_due`). null quando o pedido é 100% dinheiro ou não é dinheiro.
String? avisoCodigoPagoOnline(OrderModel o) {
  if (!o.pagoEmParteOnline) return null;
  final cobrar = o.totalToCollectCash;
  if (cobrar <= 0) {
    return 'Já está tudo pago online. Não cobras nada: '
        'pede o código de entrega ao cliente.';
  }
  return 'Parte já foi paga online (saldo/tokens). Cobra só ${eur(cobrar)} '
      'em dinheiro e pede o código de entrega ao cliente.';
}

/// 05/11/2026 (caso do pedido 9124cfa5): pago por cartão ou MB Way com tokens,
/// saldo ou crédito — o valor que saiu de facto, para o cliente ver a conta
/// fechar (total menos desconto = pago). Só mostra o que já está no pedido; não
/// muda nada do que se cobra. null em dinheiro, sem desconto ou ainda por pagar.
double? pagoPorCartaoOuMbWay(OrderModel o) {
  if (o.paymentMethod == PaymentMethod.cash) return null;
  if (o.paymentStatus != PaymentStatus.paid) return null;
  final jaPago = o.jaPagoSemDinheiro;
  if (jaPago <= 0) return null;
  final pago = (o.finalTotal ?? o.total) - jaPago;
  return pago < 0 ? 0 : pago;
}

/// Para os ecrãs do cliente: quanto paga em dinheiro à porta e quanto já
/// pagou com saldo/tokens/crédito de menu. null quando não é dinheiro ou não
/// há nada pago antes (aí o "Total" já é o que paga).
({double emDinheiro, double jaPago})? dinheiroDoCliente(OrderModel o) {
  if (o.paymentMethod != PaymentMethod.cash) return null;
  // 29/10 (revisor): Favor com o dinheiro levado de casa é a conta do troco,
  // não um "paga em dinheiro" — como no contaCurtaDinheiro.
  if (favorComDinheiroDeCasa(o)) return null;
  final jaPago = o.jaPagoSemDinheiro;
  if (jaPago <= 0) return null;
  return (emDinheiro: o.totalToCollectCash, jaPago: jaPago);
}
