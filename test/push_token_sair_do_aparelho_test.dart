// fecho-tudo 07/12/2026 · E2 — "a chamada da loja toca só nos aparelhos da loja".
//
// Caso: o telemóvel do Danilo entrou a 28/10 com a conta do dono da Boom!
// Burger; ao sair, o aparelho ficou inscrito na loja e a 07/12 tocava a
// chamada do PARCEIRO. Terminar sessão passa a desligar ESTE aparelho na
// conta que sai (RPC push_token_sair). Prova do servidor (gatilho
// trg_push_token_um_dono): supabase/tests/push_token_um_dono_prova_rollback.sql.

import 'package:bora_app/services/push_token_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    PushTokenService.sairRpcParaTeste = null;
    PushTokenService.tokenParaTeste = null;
  });

  test('sair da conta desliga o token deste aparelho no servidor', () async {
    final enviados = <String>[];
    PushTokenService.tokenParaTeste = () => 'token-do-telemovel';
    PushTokenService.sairRpcParaTeste = (t) async {
      enviados.add(t);
      return 2;
    };

    await PushTokenService.sairDoAparelho();

    expect(enviados, ['token-do-telemovel']);
  });

  test('sem token (aparelho sem avisos) não chama o servidor', () async {
    var chamadas = 0;
    PushTokenService.tokenParaTeste = () => null;
    PushTokenService.sairRpcParaTeste = (_) async => chamadas++;

    await PushTokenService.sairDoAparelho();

    expect(chamadas, 0);
  });

  test('falha do servidor nunca prende a saída da conta', () async {
    PushTokenService.tokenParaTeste = () => 'token-do-telemovel';
    PushTokenService.sairRpcParaTeste = (_) async => throw Exception('sem rede');

    await expectLater(PushTokenService.sairDoAparelho(), completes);
  });
}
