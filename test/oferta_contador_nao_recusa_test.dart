// fecho-tudo E3 (07/12/2026) — "tocava e ao carregar não aceitava".
//
// Prova no servidor (ofertas_prestador_log, 06–07/12): as 5 primeiras ofertas
// ao telemóvel do Danilo ficaram "recusou" 3–8 s depois de tocarem, sempre
// 52–57 s antes do fim dado pelo servidor (60 s). O único caminho automático
// para driver_reject_offer na app era o fim do contador do cartão da oferta,
// que conta pelo relógio do telemóvel. Este teste guarda que o fim do contador
// nunca volta a recusar e que o contador recomeça numa oferta nova.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _corpo(String fonte, String inicio, String fim) {
  final a = fonte.indexOf(inicio);
  if (a < 0) throw StateError('não encontrei "$inicio"');
  final b = fonte.indexOf(fim, a + inicio.length);
  if (b < 0) throw StateError('não encontrei "$fim" depois de "$inicio"');
  return fonte.substring(a, b);
}

void main() {
  // Sem linhas de comentário: só conta o código que corre.
  final fonte = File('lib/screens/driver_home_screen.dart')
      .readAsLinesSync()
      .where((l) => !l.trimLeft().startsWith('//'))
      .join('\n');
  final cartao = _corpo(
    fonte,
    'class _DriverOrderAlertCardState',
    'Widget build(BuildContext context)',
  );

  test('o fim do contador do cartão não chama a recusa', () {
    final contador = _corpo(cartao, 'void _startCountdown()', 'void dispose()');
    expect(contador.contains('widget.onReject()'), isFalse,
        reason: 'o relógio do telemóvel não pode recusar ofertas sozinho');
    expect(contador.contains('_handleRejectOrder'), isFalse);
    expect(contador.contains('rejectAvailableOrder'), isFalse);
  });

  test('oferta nova do mesmo pedido recomeça o contador', () {
    final atualizar =
        _corpo(cartao, 'void didUpdateWidget(', 'void dispose()');
    expect(atualizar.contains('driverOfferExpiresAt'), isTrue);
    expect(atualizar.contains('_startCountdown()'), isTrue);
  });

  test('a recusa continua só no botão Rejeitar do cartão', () {
    final cartaoTodo = _corpo(fonte, 'class _DriverOrderAlertCardState',
        'class _AvailableOrderCard ');
    expect('widget.onReject'.allMatches(cartaoTodo).length, 1,
        reason: 'só o botão Rejeitar chama a recusa');
    expect(cartaoTodo.contains('onPressed: widget.onReject'), isTrue);
  });
}
