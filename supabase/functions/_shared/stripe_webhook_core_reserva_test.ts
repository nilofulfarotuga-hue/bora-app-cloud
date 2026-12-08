// Testes do núcleo do webhook (v39) na parte da RESERVA NO CARTÃO — missão cartao-reserva-terminar-2026-12-08.
// Stripe e Supabase SIMULADOS (pasta _simulados, ligada pelo mapa de imports). Nenhuma chamada real.
//
//   cd supabase/functions && deno test --allow-env --no-check \
//     --import-map=_shared/_simulados/imports.json _shared/stripe_webhook_core_reserva_test.ts

// sem bibliotecas da rede (a sessão da nuvem não as alcança): duas verificações simples
function assert(c: unknown, msg = 'falhou'): asserts c { if (!c) throw new Error(msg); }
function assertEquals(a: unknown, b: unknown) {
  if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`esperado ${JSON.stringify(b)}, veio ${JSON.stringify(a)}`);
}

Deno.env.set('SUPABASE_URL', 'http://banco.simulado');
Deno.env.set('SUPABASE_SERVICE_ROLE_KEY', 'sb_secret_simulada');
Deno.env.set('STRIPE_SECRET_KEY_EMPRESA', 'sk_test_simulada');
Deno.env.set('STRIPE_WEBHOOK_SECRET_EMPRESA', 'whsec_simulado');

const { tratarWebhookStripe } = await import('./stripe_webhook_core.ts');
const { chamadasBanco } = await import('https://esm.sh/@supabase/supabase-js@2') as unknown as {
  chamadasBanco: Array<{ tabela?: string; rpc?: string; ops: Array<[string, unknown[]]> }>;
};

// fetch simulado: anota as chamadas às outras funções e responde o que o teste mandar
let chamadasFuncoes: Array<{ url: string; corpo: unknown }> = [];
let respostaFinalize: { status: number; corpo: unknown } = { status: 200, corpo: { ok: true } };
globalThis.fetch = ((url: string | URL, init?: RequestInit) => {
  chamadasFuncoes.push({ url: String(url), corpo: init?.body ? JSON.parse(String(init.body)) : null });
  return Promise.resolve(new Response(JSON.stringify(respostaFinalize.corpo), { status: respostaFinalize.status }));
}) as typeof fetch;

let n = 0;
function evento(tipo: string, pi: Record<string, unknown>): Request {
  n++;
  const corpo = JSON.stringify({ id: `evt_${n}`, type: tipo, data: { object: { object: 'payment_intent', ...pi } } });
  return new Request('http://webhook', { method: 'POST', headers: { 'stripe-signature': 't=1,v1=ok' }, body: corpo });
}
function limpar() {
  chamadasFuncoes = [];
  chamadasBanco.length = 0;
  respostaFinalize = { status: 200, corpo: { ok: true } };
}
const finalizes = () => chamadasFuncoes.filter((c) => c.url.endsWith('/functions/v1/finalize-order-from-intent'));
const marcouPago = (orderId: string) => chamadasBanco.some((c) => c.tabela === 'orders' &&
  c.ops.some(([op, a]) => op === 'update' && (a[0] as Record<string, unknown>)?.payment_status === 'paid' &&
    'reserva_capturada_em' in (a[0] as Record<string, unknown>)) &&
  c.ops.some(([op, a]) => op === 'eq' && a[0] === 'id' && a[1] === orderId));

Deno.test('reserva: amount_capturable_updated chama o finalize e o pedido nasce', async () => {
  limpar();
  respostaFinalize = { status: 200, corpo: { ok: true, order_id: 'ped-1', reservado: true } };
  const r = await tratarWebhookStripe(evento('payment_intent.amount_capturable_updated', {
    id: 'pi_res_1', status: 'requires_capture', amount_capturable: 2500,
    metadata: { draft_id: 'draft-1', bora_reserva: '1', bora_conta: 'empresa' },
  }), 'empresa');
  assertEquals(r.status, 200);
  assertEquals(finalizes().length, 1);
  assertEquals(finalizes()[0].corpo, { payment_intent_id: 'pi_res_1' });
});

Deno.test('reserva: finalize no ar ainda antigo (409) → 500, a Stripe repete; o cliente não fica sem pedido calado', async () => {
  limpar();
  respostaFinalize = { status: 409, corpo: { error: 'pi_not_succeeded', status: 'requires_capture' } };
  const r = await tratarWebhookStripe(evento('payment_intent.amount_capturable_updated', {
    id: 'pi_res_2', status: 'requires_capture', metadata: { draft_id: 'draft-2', bora_reserva: '1' },
  }), 'empresa');
  assertEquals(r.status, 500);
});

Deno.test('reserva: finalize com erro 500 → 500 (a Stripe repete)', async () => {
  limpar();
  respostaFinalize = { status: 500, corpo: { error: 'reserva_nao_marcada' } };
  const r = await tratarWebhookStripe(evento('payment_intent.amount_capturable_updated', {
    id: 'pi_res_3', status: 'requires_capture', metadata: { draft_id: 'draft-3', bora_reserva: '1' },
  }), 'empresa');
  assertEquals(r.status, 500);
});

Deno.test('reserva de outro fluxo (limpeza, sem bora_reserva): nada a fazer, 200', async () => {
  limpar();
  const r = await tratarWebhookStripe(evento('payment_intent.amount_capturable_updated', {
    id: 'pi_limpeza', status: 'requires_capture', metadata: { kind: 'cleaning', booking_id: 'b-1' },
  }), 'empresa');
  assertEquals(r.status, 200);
  assertEquals(chamadasFuncoes.length, 0);
});

Deno.test('cobrança da reserva (succeeded com bora_reserva): o pedido fica pago mesmo que a função que cobra tenha caído', async () => {
  limpar();
  respostaFinalize = { status: 200, corpo: { ok: true, order_id: 'ped-4', idempotent: true } };
  const r = await tratarWebhookStripe(evento('payment_intent.succeeded', {
    id: 'pi_res_4', status: 'succeeded', amount_received: 2310, latest_charge: 'ch_4',
    metadata: { draft_id: 'draft-4', bora_reserva: '1' },
  }), 'empresa');
  assertEquals(r.status, 200);
  assertEquals(finalizes().length, 1);
  assert(marcouPago('ped-4'), 'o pedido devia passar a pago');
  assert(chamadasBanco.some((c) => c.rpc === 'registar_cobranca_stripe'), 'a cobrança devia ser gravada');
});

Deno.test('pagamento normal (sem reserva) no succeeded: igual a hoje, não mexe nas colunas da reserva', async () => {
  limpar();
  respostaFinalize = { status: 200, corpo: { ok: true, order_id: 'ped-5' } };
  const r = await tratarWebhookStripe(evento('payment_intent.succeeded', {
    id: 'pi_norm_5', status: 'succeeded', amount_received: 1800, latest_charge: 'ch_5',
    metadata: { draft_id: 'draft-5' },
  }), 'empresa');
  assertEquals(r.status, 200);
  assertEquals(finalizes().length, 1);
  assert(!marcouPago('ped-5'), 'pagamento normal não passa por marcarCobrado');
});
