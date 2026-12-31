// favor-link-pagamento v2 - pede ao cliente, por MB Way, a compra de um Favor pago com cartao.
// 31/12/2026, ordem do Danilo (Favor 7b0be608, botija 44,90): o estafeta nunca leva o cartao do
// cliente. So o servidor chama. O valor vem de _favor_diferenca_devida. So sai dinheiro se o
// cliente aprovar na app MB Way. O webhook ja trata kind='errand_extra'.
// v1 usava Checkout da Stripe: a chave da empresa nao tem checkout_session_write.
import Stripe from 'https://esm.sh/stripe@14.21.0?target=deno';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const url = Deno.env.get('SUPABASE_URL') ?? '';
const MODE = (Deno.env.get('BORA_STRIPE_MODE') ?? 'live').toLowerCase() === 'test' ? 'test' : 'live';
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { 'Content-Type': 'application/json' } });
function dict(nome: string): Record<string, string> {
  try { const o = JSON.parse(Deno.env.get(nome) ?? '{}'); return (o && typeof o === 'object') ? o : {}; } catch { return {}; }
}
function chavesSecretas(): string[] {
  const d = Object.values(dict('SUPABASE_SECRET_KEYS')).filter((v) => typeof v === 'string' && v);
  const s = [Deno.env.get('SUPABASE_SECRET_KEY'), Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')].filter((v): v is string => !!v && v.startsWith('sb_secret_'));
  return [...new Set([...d, ...s])];
}
function chaveAdmin(): string {
  const d = dict('SUPABASE_SECRET_KEYS');
  return d['backend-2026-10'] ?? d['default'] ?? Object.values(d)[0] ?? Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
}
function papel(t: string): string | null {
  const p = t.split('.'); if (p.length !== 3) return null;
  try { const b = p[1].replace(/-/g, '+').replace(/_/g, '/'); return JSON.parse(atob(b + '='.repeat((4 - b.length % 4) % 4)))?.role ?? null; } catch { return null; }
}
async function doServidor(req: Request): Promise<boolean> {
  const apikey = req.headers.get('apikey') ?? '';
  const h = req.headers.get('authorization') ?? '';
  const bearer = /^bearer\s+/i.test(h) ? h.replace(/^bearer\s+/i, '').trim() : '';
  const aceites = chavesSecretas();
  for (const c of [apikey, bearer]) if (c && aceites.includes(c)) return true;
  if (bearer && papel(bearer) === 'service_role') {
    try {
      const r = await fetch(`${url}/auth/v1/admin/users?per_page=1`, { headers: { apikey: bearer, Authorization: `Bearer ${bearer}` } });
      return r.ok;
    } catch { return false; }
  }
  return false;
}
function stripeDaConta(conta: string): Stripe {
  const suf = conta === 'empresa' ? '_EMPRESA' : '';
  const k = (MODE === 'test' ? Deno.env.get(`STRIPE_TEST_SECRET_KEY${suf}`) : Deno.env.get(`STRIPE_SECRET_KEY${suf}`)) ?? '';
  if (!k.trim()) throw new Error(`stripe_chave_em_falta:${conta}`);
  return new Stripe(k.trim(), { apiVersion: '2023-10-16', httpClient: Stripe.createFetchHttpClient() });
}
function toE164(raw: string): string {
  const d = raw.replace(/[^\d+]/g, '');
  if (d.startsWith('+')) return d;
  if (d.startsWith('351')) return '+' + d;
  return '+351' + d;
}
const semNumeros = (m: string) => m.replace(/\+?\d[\d\s]{5,}\d/g, '***');

Deno.serve(async (req) => {
  if (!(await doServidor(req))) return json({ ok: false, error: 'forbidden' }, 403);
  // deno-lint-ignore no-explicit-any
  let body: any = {};
  try { body = await req.json(); } catch { /* vazio */ }
  if (body?.ping === true) return json({ pong: true });
  const admin = createClient(url, chaveAdmin(), { auth: { persistSession: false } });
  try {
    const orderId = String(body?.order_id ?? '');
    const { data: o, error } = await admin.from('orders')
      .select('id, user_id, service_type, status, stripe_account, client_phone, is_purchase_finalized, extra_charge_settled_at')
      .eq('id', orderId).maybeSingle();
    if (error || !o) return json({ ok: false, error: 'pedido_nao_encontrado' }, 404);
    if (o.service_type !== 'errand') return json({ ok: false, error: 'nao_e_favor' }, 400);

    if (body?.action === 'talao_upload') {
      const d = new Date();
      const path = `${d.getUTCFullYear()}/${String(d.getUTCMonth() + 1).padStart(2, '0')}/${orderId}/${d.getTime()}-servidor.jpg`;
      const { data, error: e } = await admin.storage.from('receipts').createSignedUploadUrl(path);
      if (e) return json({ ok: false, error: e.message }, 500);
      return json({ ok: true, path, signed_url: data.signedUrl });
    }
    if (body?.action !== 'mbway') return json({ ok: false, error: 'acao_invalida' }, 400);
    if (['cancelled', 'rejected'].includes(String(o.status))) return json({ ok: false, error: 'pedido_fechado' }, 400);
    if (!o.is_purchase_finalized) return json({ ok: false, error: 'compra_por_fechar' }, 400);
    if (o.extra_charge_settled_at) return json({ ok: false, error: 'ja_acertado' }, 400);
    const { data: devido, error: dErr } = await admin.rpc('_favor_diferenca_devida', { p_pedido: orderId });
    if (dErr || typeof devido !== 'number') return json({ ok: false, error: 'conta_ilegivel' }, 500);
    if (devido < 50 || devido > 10000) return json({ ok: false, error: 'valor_fora', devido_cents: devido }, 400);
    if (!o.client_phone) return json({ ok: false, error: 'sem_telefone' }, 400);

    // Nunca dois pedidos vivos ao mesmo tempo.
    const { data: ult } = await admin.from('favor_diferencas').select('id, estado, tentativa, criado_em')
      .eq('pedido_id', orderId).order('criado_em', { ascending: false }).limit(1).maybeSingle();
    if (ult?.estado === 'pago') return json({ ok: false, error: 'ja_pago' }, 400);
    if (ult?.estado === 'pedido' && Date.now() - Date.parse(ult.criado_em) < 5 * 60_000) return json({ ok: false, error: 'pedido_em_curso' }, 409);
    const tentativa = Math.max(100, Number(ult?.tentativa ?? 100)) + 1;
    const { data: linha, error: lErr } = await admin.from('favor_diferencas')
      .insert({ pedido_id: orderId, user_id: o.user_id, valor_cents: devido, tentativa, quem_pediu: 'servidor_cartao' }).select('id').single();
    if (lErr) return json({ ok: false, error: lErr.message }, 500);

    const conta = o.stripe_account === 'empresa' ? 'empresa' : 'pessoal';
    const pi = await stripeDaConta(conta).paymentIntents.create({
      amount: devido, currency: 'eur', payment_method_types: ['mb_way'],
      payment_method_data: { type: 'mb_way', billing_details: { phone: toE164(String(o.client_phone)) } },
      confirm: true,
      description: `Bora - compra do Favor ${orderId.slice(0, 8)}`,
      metadata: { kind: 'errand_extra', pedido_id: orderId, user_id: String(o.user_id), origem: 'compra_favor_cartao' },
    }, { idempotencyKey: `errand-extra-${orderId}-${tentativa}` });
    await admin.from('favor_diferencas').update({ payment_intent_id: pi.id, atualizado_em: new Date().toISOString() }).eq('id', linha.id);
    await admin.from('e2e_log').insert({ fluxo: 'favor-diferenca-mbway', passo: 'pedido_enviado', estado: pi.status, device: 'edge',
      detalhe: `pedido ${orderId} ${devido} cent pi=${pi.id} conta=${conta}`, run_id: '2026-12-31' });
    return json({ ok: true, payment_intent_id: pi.id, status: pi.status, amount_cents: devido });
  } catch (e) {
    const m = semNumeros(e instanceof Error ? e.message : String(e));
    console.error('[favor-link-pagamento]', m);
    return json({ ok: false, error: m }, 500);
  }
});
