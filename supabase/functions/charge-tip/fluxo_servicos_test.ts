// A função inteira contra uma Stripe e uma base de brincar (nada sai para a rede):
//   deno test --allow-env --allow-net=esm.sh --allow-read supabase/functions/charge-tip/fluxo_servicos_test.ts
// Correr numa pasta sem package.json por cima (ver docs/missoes/avaliar-gorjeta-servicos.md).
import { assertEquals } from 'https://deno.land/std@0.224.0/assert/mod.ts';

Deno.env.set('SUPABASE_URL', 'http://base.test');
Deno.env.set('SUPABASE_ANON_KEY', 'anon-de-brincar');
Deno.env.set('SUPABASE_SERVICE_ROLE_KEY', 'servico-de-brincar');
Deno.env.set('STRIPE_SECRET_KEY', 'sk_test_de_brincar');
Deno.env.set('STRIPE_SECRET_KEY_EMPRESA', 'sk_test_de_brincar_empresa');

type Linha = Record<string, unknown>;
const CLI = '00000000-0000-4000-8000-0000000000c1';
const PRO = '00000000-0000-4000-8000-0000000000a1';
const base = (extra: Linha) => ({ client_user_id: CLI, payment_method: 'cash', stripe_payment_intent_id: null, stripe_account: 'pessoal', ...extra });
let ligadas = true;
let gorjetas: Linha[] = [];
let estadoPi = 'requires_action'; // o que a Stripe diz do pagamento já criado
let cancelar: 'deixa' | 'recusa' = 'deixa';
let stripePedidos: { via: string; corpo: URLSearchParams }[] = [];
const tabelas: Record<string, Linha[]> = {
  carwash_bookings: [
    base({ id: 'lav', status: 'delivered', washer_id: 'w' }),
    base({ id: 'lav-meio', status: 'in_progress', washer_id: 'w' }),
    base({ id: 'lav-alheia', status: 'completed', washer_id: 'w', client_user_id: PRO }),
  ],
  cleaning_bookings: [base({ id: 'lim', status: 'completed', cleaner_id: 'c', payment_method: 'mbway', stripe_payment_intent_id: 'pi_mbway' })],
  casa_pedidos: [base({ id: 'casa', estado: 'confirmado', profissional_id: 'h', payment_method: 'card', stripe_payment_intent_id: 'pi_cartao' })],
  washers: [{ id: 'w', user_id: PRO }], cleaners: [{ id: 'c', user_id: PRO }], casa_profissionais: [{ id: 'h', user_id: PRO }],
  users: [{ id: CLI, phone: '912345678', email: 'c@boraapp.test' }],
};

const resp = (b: unknown, status = 200) => new Response(JSON.stringify(b), { status, headers: { 'Content-Type': 'application/json' } });
const verdadeiro = globalThis.fetch;
globalThis.fetch = async (alvo: string | URL | Request, init?: RequestInit) => {
  const req = new Request(alvo, init);
  const u = new URL(req.url);
  if (u.hostname === 'api.stripe.com') {
    const corpo = new URLSearchParams(await req.text());
    if (req.method === 'POST') stripePedidos.push({ via: u.pathname, corpo });
    if (u.pathname === '/v1/payment_intents/pi_cartao') return resp({ id: 'pi_cartao', payment_method: 'pm_guardado', customer: 'cus_1' });
    if (u.pathname === '/v1/payment_intents/pi_mbway') return resp({ id: 'pi_mbway', payment_method: 'pm_do_mbway', customer: 'cus_1' });
    if (u.pathname === '/v1/payment_intents') {
      const pago = corpo.get('off_session') === 'true';
      return resp({ id: 'pi_novo', client_secret: 'segredo', status: pago ? 'succeeded' : corpo.has('payment_method_data[type]') ? 'requires_action' : 'requires_payment_method', metadata: { bora_conta: 'pessoal' } });
    }
    if (u.pathname === '/v1/payment_intents/pi_novo/cancel') {
      if (cancelar === 'recusa') return resp({ error: { type: 'invalid_request_error', message: 'nao se cancela' } }, 400);
      estadoPi = 'canceled';
      return resp({ id: 'pi_novo', status: 'canceled' });
    }
    if (u.pathname === '/v1/payment_intents/pi_novo') return resp({ id: 'pi_novo', status: estadoPi, metadata: { kind: 'tip', tip_id: gorjetas.at(-1)?.id, bora_conta: 'pessoal' }, latest_charge: { balance_transaction: { fee: 28 } } });
    return resp({ id: 'cus_1' });
  }
  if (u.hostname !== 'base.test') return verdadeiro(req);
  if (u.pathname === '/auth/v1/user') return resp({ id: CLI, aud: 'authenticated', email: 'c@boraapp.test' });
  const tabela = u.pathname.replace('/rest/v1/', '');
  const um = req.headers.get('accept')?.includes('vnd.pgrst.object');
  const id = u.searchParams.get('id')?.replace('eq.', '');
  if (tabela === 'platform_settings') {
    const v: Record<string, unknown> = { tips_enabled: ligadas, tip_max_cents: 5000 };
    const k = u.searchParams.get('key')?.replace('eq.', '') ?? '';
    const l = k in v ? [{ value: v[k] }] : [];
    return resp(um ? l[0] : l, um && !l.length ? 406 : 200);
  }
  if (tabela === 'tips') {
    const corpo = req.method === 'GET' ? {} : await req.json() as Linha;
    if (req.method === 'POST') {
      if (gorjetas.some((g) => g.target === corpo.target && g.servico_id === corpo.servico_id && !['failed', 'cancelled'].includes(String(g.status)))) {
        return resp({ code: '23505', message: 'duplicate key value violates unique constraint "tips_uma_viva_por_servico"' }, 409);
      }
      gorjetas.push({ created_at: new Date().toISOString(), ...corpo, id: `tip${gorjetas.length + 1}` });
      return resp(um ? { id: gorjetas.at(-1)!.id } : [{ id: gorjetas.at(-1)!.id }], 201);
    }
    const f = u.searchParams;
    const passa = (g: Linha) => ['id', 'target', 'servico_id', 'client_user_id'].every((k) => !f.get(k) || `eq.${g[k]}` === f.get(k))
      && (!f.get('status') || (f.get('status')!.startsWith('not.in.') ? !f.get('status')!.slice(8, -1).split(',').includes(String(g.status))
        : f.get('status')!.slice(4, -1).replaceAll('"', '').split(',').includes(String(g.status))))
      && (!f.get('stripe_fee_cents') || g.stripe_fee_cents == null);
    const l = gorjetas.filter(passa);
    if (req.method === 'PATCH') { l.forEach((g) => Object.assign(g, corpo)); return resp(l.map((g) => ({ id: g.id }))); }
    return resp(um ? (l[0] ?? { code: 'PGRST116', details: 'The result contains 0 rows' }) : l, um && !l.length ? 406 : 200);
  }
  const l = (tabelas[tabela] ?? []).filter((x) => !id || x.id === id);
  return resp(um ? (l[0] ?? { code: 'PGRST116', message: '0 rows', details: 'The result contains 0 rows' }) : l, um && !l.length ? 406 : 200);
};

let atender: (r: Request) => Promise<Response>;
// deno-lint-ignore no-explicit-any
(Deno as any).serve = (h: typeof atender) => { atender = h; return {}; };
await import('./index.ts');

async function dar(corpo: Linha) {
  stripePedidos = [];
  const r = await atender(new Request('http://f.test', { method: 'POST', headers: { Authorization: 'Bearer x' }, body: JSON.stringify({ action: 'create', moment: 'after', amountCents: 200, ...corpo }) }));
  return { estado: r.status, ...(await r.json()) };
}
const confirmar = (tipId: unknown) => dar({ action: 'confirm', tipId });
const cobrancas = () => stripePedidos.filter((p) => p.via === '/v1/payment_intents');
const op = { sanitizeResources: false, sanitizeOps: false };

Deno.test('lavagem paga em dinheiro: MB WAY escolhido pelo cliente', op, async () => {
  gorjetas = [];
  const r = await dar({ target: 'lavagem', id: 'lav', method: 'mbway' });
  assertEquals([r.estado, r.method, r.status], [200, 'mbway', 'requires_action'], JSON.stringify(r));
  const [p] = cobrancas();
  assertEquals([p.corpo.get('amount'), p.corpo.get('payment_method_data[type]'), p.corpo.get('metadata[target]'), p.corpo.get('metadata[kind]')], ['200', 'mb_way', 'lavagem', 'tip']);
  const g = gorjetas[0];
  assertEquals([g.target, g.servico_id, g.order_id, g.tvde_ride_id, g.provider_user_id, g.moment, g.amount_cents], ['lavagem', 'lav', null, null, PRO, 'after', 200]);
  // Aprovada no telemóvel e o cliente toca outra vez: reconhece-se como paga, nada de novo é cobrado.
  estadoPi = 'succeeded';
  const outra = await dar({ target: 'lavagem', id: 'lav', method: 'card' });
  assertEquals([outra.estado, outra.error, cobrancas().length, gorjetas.length, gorjetas[0].status], [409, 'already_tipped', 0, 1, 'succeeded']);
  estadoPi = 'requires_action';
});

Deno.test('MB WAY recusado: diz logo que falhou e deixa tentar com cartão', op, async () => {
  gorjetas = []; cancelar = 'deixa'; estadoPi = 'requires_payment_method';
  const r = await dar({ target: 'lavagem', id: 'lav', method: 'mbway' });
  assertEquals((await confirmar(r.tipId)).status, 'failed');
  assertEquals(gorjetas[0].status, 'failed');
  const d = await dar({ target: 'lavagem', id: 'lav', method: 'card' });
  assertEquals([d.estado, d.method, gorjetas.length], [200, 'card', 2], JSON.stringify(d));
});

Deno.test('folha do cartão largada a meio: cancela-se na Stripe ANTES de cobrar de novo', op, async () => {
  gorjetas = []; cancelar = 'deixa'; estadoPi = 'requires_payment_method';
  await dar({ target: 'limpeza', id: 'lim', method: 'card' });
  const d = await dar({ target: 'limpeza', id: 'lim', method: 'mbway' });
  assertEquals(d.estado, 200, JSON.stringify(d));
  const vias = stripePedidos.map((p) => p.via).filter((v) => v.startsWith('/v1/payment_intents'));
  assertEquals(vias, ['/v1/payment_intents/pi_novo/cancel', '/v1/payment_intents']);
  assertEquals(gorjetas.map((g) => g.status), ['failed', 'requires_action']);
});

Deno.test('pagamento anterior que já não se cancela, ou a ser criado agora: espera, não cobra', op, async () => {
  gorjetas = []; cancelar = 'recusa'; estadoPi = 'processing';
  await dar({ target: 'limpeza', id: 'lim', method: 'card' });
  const d = await dar({ target: 'limpeza', id: 'lim', method: 'card' });
  assertEquals([d.error, cobrancas().length], ['tip_in_progress', 0]);
  delete gorjetas[0].stripe_payment_intent_id;
  assertEquals((await dar({ target: 'limpeza', id: 'lim', method: 'card' })).error, 'tip_in_progress');
  cancelar = 'deixa'; estadoPi = 'requires_action';
});

Deno.test('dinheiro, a meio, de outro, valores e interruptor: nada é cobrado', op, async () => {
  gorjetas = [];
  const casos: [Linha, string][] = [
    [{ target: 'lavagem', id: 'lav' }, 'cash_not_supported_here'],
    [{ target: 'lavagem', id: 'lav-meio', method: 'card' }, 'service_not_finished'],
    [{ target: 'lavagem', id: 'lav-alheia', method: 'card' }, 'service_not_yours'],
    [{ target: 'casa', id: 'nao-ha', method: 'card' }, 'service_not_found'],
    [{ target: 'casa', id: 'casa', amountCents: 5001 }, 'amount_invalid'],
    [{ target: 'casa', id: 'casa', amountCents: 49 }, 'amount_invalid'],
    [{ target: 'barbearia', id: 'x', method: 'card' }, 'target_and_id_required'],
  ];
  for (const [c, erro] of casos) {
    const r = await dar(c);
    assertEquals([r.error, cobrancas().length], [erro, 0], JSON.stringify(c));
  }
  ligadas = false;
  assertEquals((await dar({ target: 'casa', id: 'casa' })).error, 'tips_disabled');
  ligadas = true;
  assertEquals(gorjetas.length, 0);
});

Deno.test('Casa paga com cartão: usa o cartão do serviço e grava a taxa exata', op, async () => {
  gorjetas = [];
  const r = await dar({ target: 'casa', id: 'casa', method: 'card' });
  assertEquals([r.estado, r.status], [200, 'succeeded'], JSON.stringify(r));
  assertEquals(cobrancas()[0].corpo.get('payment_method'), 'pm_guardado');
  assertEquals([gorjetas[0].status, gorjetas[0].stripe_fee_cents], ['succeeded', 28]);
});

Deno.test('limpeza paga por MB WAY e gorjeta com cartão: folha da Stripe, não o meio antigo', op, async () => {
  gorjetas = [];
  const r = await dar({ target: 'limpeza', id: 'lim', method: 'card' });
  assertEquals([r.estado, r.clientSecret], [200, 'segredo'], JSON.stringify(r));
  assertEquals(cobrancas()[0].corpo.get('payment_method'), null);
});
