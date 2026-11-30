import { assertEquals } from 'https://deno.land/std@0.224.0/assert/mod.ts';
import { chaveValida, descricao, lerPedido, saidaDoPi, telefoneE164 } from './regras.ts';

const ID = '0f8fad5b-d9cb-469f-a165-70867728950e';

Deno.test('lerPedido aceita cobrar e confirmar com uuid', () => {
  assertEquals(lerPedido({ action: 'cobrar', pedido_id: ID })?.acao, 'cobrar');
  assertEquals(lerPedido({ action: 'confirmar', pedido_id: ID, phone: ' 912345678 ' })?.telefone, '912345678');
  assertEquals(lerPedido({ action: 'apagar', pedido_id: ID }), null);
  assertEquals(lerPedido({ action: 'cobrar', pedido_id: '1; drop' }), null);
  assertEquals(lerPedido(null), null);
});

Deno.test('chave da Stripe só com a forma do banco', () => {
  assertEquals(chaveValida('cleaning-tempo-extra-' + ID), true);
  assertEquals(chaveValida('cleaning-plan-visit-' + ID + '-a1'), false);
  assertEquals(chaveValida(undefined), false);
});

Deno.test('estado do PaymentIntent', () => {
  assertEquals(saidaDoPi('succeeded'), 'succeeded');
  assertEquals(saidaDoPi('requires_action'), 'requires_action');
  assertEquals(saidaDoPi('requires_payment_method'), 'failed');
  assertEquals(saidaDoPi('processing'), 'processing');
  assertEquals(saidaDoPi(undefined), 'processing');
});

Deno.test('telefone MB Way', () => {
  assertEquals(telefoneE164('912 345 678'), '+351912345678');
  assertEquals(telefoneE164('+351912345678'), '+351912345678');
  assertEquals(telefoneE164('00351912345678'), '+351912345678');
  assertEquals(telefoneE164('123'), null);
});

Deno.test('descrição do recibo', () => {
  assertEquals(descricao(2), 'Bora · Limpeza · Tempo extra +2 h');
});
