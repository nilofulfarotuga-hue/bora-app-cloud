// ferramentas-pacote (08/12/2026, missão ferramentas-bora-2026-12-08) — pacote de 60 minutos por 1,99 €
// para a Professora Bora e o Tradutor Bora (voz natural). AUTORIZO do Danilo 08/12/2026 22:23.
//
// Usa o MESMO caminho de pagamento que o Bora já tem no plano TVDE (tvde-plan-payment): PaymentIntent
// isolado, com chave de idempotência, e ativação só depois de confirmar na Stripe que está "succeeded",
// que é desta pessoa e que é deste tipo. Não toca no webhook nem na conta Stripe.
//  - Web (Professora/Tradutor): a pessoa é identificada pela "entrada" das ferramentas; só MB Way
//    (não precisa de formulário de cartão na página).
//  - Bora App: sessão Supabase (Authorization: Bearer) e cartão pelo PaymentSheet, ou MB Way.
// Ações: criar_mbway | criar_cartao | confirmar. Com o interruptor pacote_on desligado responde 'desligado'.
// Modo de teste: contas @boraapp.test usam a chave de TESTE da Stripe (nunca cobram); só elas podem
// usar 'teste_confirmar_cartao' (confirma com o cartão de teste pm_card_visa).
import Stripe from 'https://esm.sh/stripe@14.21.0?target=deno';

const ambiente = (n: string) => Deno.env.get(n) ?? '';
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { ...CORS, 'Content-Type': 'application/json' } });

const MODO_GERAL = (ambiente('BORA_STRIPE_MODE') || 'live').toLowerCase();
function stripePara(teste: boolean) {
  const chave = teste || MODO_GERAL === 'test' ? ambiente('STRIPE_TEST_SECRET_' + 'KEY') : ambiente('STRIPE_SECRET_' + 'KEY');
  if (!chave) return null;
  return new Stripe(chave, { apiVersion: '2023-10-16', httpClient: Stripe.createFetchHttpClient() });
}

async function sha256(txt: string): Promise<string> {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(txt));
  return [...new Uint8Array(d)].map((x) => x.toString(16).padStart(2, '0')).join('');
}

// deno-lint-ignore no-explicit-any
async function rpc(nome: string, args: Record<string, unknown>): Promise<any> {
  const servico = ambiente('SUPABASE_SERVICE_ROLE_KEY');
  const r = await fetch(`${ambiente('SUPABASE_URL')}/rest/v1/rpc/${nome}`, {
    method: 'POST',
    headers: { apikey: servico, Authorization: `Bearer ${servico}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(args),
  });
  const t = await r.text();
  if (!r.ok) throw new Error(`${nome} ${r.status}: ${t.slice(0, 300)}`);
  return JSON.parse(t);
}

// deno-lint-ignore no-explicit-any
async function rest(caminho: string): Promise<any> {
  const servico = ambiente('SUPABASE_SERVICE_ROLE_KEY');
  const r = await fetch(`${ambiente('SUPABASE_URL')}/rest/v1/${caminho}`, {
    headers: { apikey: servico, Authorization: `Bearer ${servico}` },
  });
  return r.ok ? r.json() : null;
}

async function pessoa(req: Request, entradaTxt: string): Promise<string | null> {
  if (/^[0-9a-f]{64}$/.test(entradaTxt)) {
    const id = await rpc('ferramentas_quem', { p_entrada: await sha256(`ferramentas-entrada:${entradaTxt}`) });
    return typeof id === 'string' ? id : null;
  }
  const jwt = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '').trim();
  if (!jwt) return null;
  const r = await fetch(`${ambiente('SUPABASE_URL')}/auth/v1/user`, { headers: { apikey: ambiente('SUPABASE_ANON_KEY'), Authorization: `Bearer ${jwt}` } });
  if (!r.ok) return null;
  const u = await r.json();
  return typeof u?.id === 'string' ? u.id : null;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  try {
    // deno-lint-ignore no-explicit-any
    const b = (await req.json().catch(() => ({}))) as any;
    // nomes do contrato das páginas (docs/ferramentas/CONTRATO-SERVIDOR.md)
    if (b.action === 'pacote_mbway') b.action = 'criar_mbway';
    if (b.action === 'pacote_confirmar') b.action = 'confirmar';
    const userId = await pessoa(req, String(b.entrada ?? ''));
    if (!userId) return json({ ok: false, motivo: 'sem_conta' }, 401);
    const ferr = b.ferramenta === 'tradutor_premium' ? 'tradutor_premium' : 'professora';

    const defs = await rest(`ferramentas_definicoes?select=chave,valor&ativa=eq.true&chave=in.(pacote_on,pacote_minutos,pacote_preco_cents)`) ?? [];
    // deno-lint-ignore no-explicit-any
    const d = Object.fromEntries(defs.map((x: any) => [x.chave, x.valor]));
    const u = (await rest(`users?select=email,name,stripe_customer_id&id=eq.${userId}`))?.[0] ?? {};
    const teste = /@boraapp\.test$/i.test(String(u.email ?? ''));
    if (d.pacote_on !== true && !teste) return json({ ok: false, motivo: 'desligado' });
    // preço autorizado: 60 minutos por 199 cêntimos; outro valor = recusado
    if (Number(d.pacote_minutos) !== 60 || Number(d.pacote_preco_cents) !== 199) return json({ ok: false, motivo: 'preco_nao_autorizado' });
    const valor = 199;
    const stripe = stripePara(teste);
    if (!stripe) return json({ ok: false, motivo: 'servidor' }, 500);

    const pedido = String(b.pedido ?? '').replace(/[^A-Za-z0-9._:-]/g, '').slice(0, 80);
    const chaveIdem = (p: string) => `ferr-pacote-${p}-${userId}-${pedido || Math.floor(Date.now() / 600000)}`;
    const meta = { kind: 'ferramentas_pacote', user_id: userId, ferramenta: ferr, minutos: '60' };

    if (b.action === 'criar_mbway') {
      const dig = String(b.telefone ?? '').replace(/[^\d+]/g, '');
      if (dig.replace(/\D/g, '').length < 9) return json({ ok: false, motivo: 'telefone' });
      const e164 = dig.startsWith('+') ? dig : `+351${dig.replace(/^0/, '')}`;
      try {
        const pi = await stripe.paymentIntents.create({
          amount: valor, currency: 'eur',
          ...(u.stripe_customer_id && !teste ? { customer: u.stripe_customer_id } : {}),
          payment_method_types: ['mb_way'],
          payment_method_data: { type: 'mb_way', billing_details: { phone: e164 } },
          confirm: true, metadata: meta, description: 'Bora Ferramentas — 1 hora',
        }, { idempotencyKey: chaveIdem('mbway') });
        return json({ ok: true, payment_intent_id: pi.id, estado: pi.status, teste });
      } catch (e) {
        return json({ ok: false, motivo: 'mbway', detalhe: String((e as Error).message).slice(0, 200) });
      }
    }

    if (b.action === 'criar_cartao') {
      const pi = await stripe.paymentIntents.create({
        amount: valor, currency: 'eur',
        ...(u.stripe_customer_id && !teste ? { customer: u.stripe_customer_id } : {}),
        automatic_payment_methods: { enabled: true },
        metadata: meta, description: 'Bora Ferramentas — 1 hora',
      }, { idempotencyKey: chaveIdem('cartao') });
      return json({ ok: true, payment_intent_id: pi.id, client_secret: pi.client_secret, teste });
    }

    if (b.action === 'teste_confirmar_cartao') {
      if (!teste) return json({ ok: false, motivo: 'so_teste' }, 403);
      const pi = await stripe.paymentIntents.confirm(String(b.payment_intent_id ?? ''), { payment_method: 'pm_card_visa', return_url: 'https://boraguarda.com' });
      return json({ ok: true, estado: pi.status });
    }

    if (b.action === 'confirmar') {
      let pi: Stripe.PaymentIntent;
      try { pi = await stripe.paymentIntents.retrieve(String(b.payment_intent_id ?? '')); }
      catch { return json({ ok: false, motivo: 'pagamento_nao_encontrado' }); }
      if (pi.metadata?.kind !== 'ferramentas_pacote' || pi.metadata?.user_id !== userId) return json({ ok: false, motivo: 'pagamento_de_outro' }, 403);
      if (pi.status === 'processing' || pi.status === 'requires_action' || pi.status === 'requires_confirmation') return json({ ok: false, motivo: 'pendente', estado: pi.status });
      if (pi.status !== 'succeeded') return json({ ok: false, motivo: 'falhou', estado: pi.status });
      const pago = pi.amount_received || pi.amount;
      // em teste só se credita se o interruptor estiver ligado OU for conta de teste (para provar o caminho)
      const r = await rpc('ferramentas_creditar_pacote', { p_user: userId, p_ferr: pi.metadata.ferramenta || ferr, p_ref: pi.id, p_pago_cents: pago });
      return json({ ...r, teste });
    }
    return json({ ok: false, motivo: 'action' }, 400);
  } catch (e) {
    console.error('ferramentas-pacote', String((e as Error)?.message ?? e));
    return json({ ok: false, motivo: 'servidor' }, 500);
  }
});
