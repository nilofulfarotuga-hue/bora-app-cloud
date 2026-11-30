// ============================================================================
// cleaning-tempo-extra — cobra o «Precisa de mais tempo?» da limpeza
// ----------------------------------------------------------------------------
// ⚠️ LISTA VERMELHA — PROPOSTA (missão limpeza-extras-2026-11-30). NÃO publicada: a Claude.ai
//    revê, copia para supabase/functions/cleaning-tempo-extra/ e publica com verify_jwt = true,
//    depois de aplicar a PROPOSTA-4-mais-tempo.sql.
//
// Quem chama: a app do cliente, com sessão, DEPOIS de a profissional aceitar (estado 'a_cobrar').
//   { action: 'cobrar', pedido_id, phone? }  → cartão guardado do plano (off_session) ou MB Way
//   { action: 'confirmar', pedido_id }       → relê o PaymentIntent (MB Way aprovado no telemóvel)
// O valor, a conta Stripe e a chave de idempotência vêm SEMPRE do banco
// (cleaning_tempo_extra_para_cobrar). A Stripe nunca cobra duas vezes: a chave é uma por pedido.
// O resultado grava-se em cleaning_tempo_extra_resultado; só com 'pago' a hora fica marcada.
// Erros para a app: genéricos.
// ============================================================================

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import type Stripe from 'https://esm.sh/stripe@14.21.0?target=deno';
import { chaveSecreta, exigirServidorOuUtilizador } from '../_shared/chaves.ts';
import { contaGravada, localizarPaymentIntent, stripePara } from '../_shared/stripe_contas.ts';
import { chaveValida, descricao, lerPedido, saidaDoPi, telefoneE164 } from './regras.ts';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};
const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  const quem = await exigirServidorOuUtilizador(req, cors);
  if (quem.resposta) return quem.resposta;
  const user = quem.utilizador;
  if (!user) return json({ error: 'so_o_cliente' }, 403);   // só o cliente da reserva cobra

  const admin = createClient(supabaseUrl, chaveSecreta());

  const pedido = lerPedido(await req.json().catch(() => null));
  if (!pedido) return json({ error: 'pedido_invalido' }, 400);

  const { data: c, error: cErr } = await admin.rpc('cleaning_tempo_extra_para_cobrar',
    { p_id: pedido.pedidoId, p_user_id: user.id });
  if (cErr) return json({ error: 'pedido_nao_encontrado' }, 404);
  if (c?.estado !== 'a_cobrar') return json({ estado: c?.estado ?? 'desconhecido' });

  const conta = contaGravada(c.stripe_account);
  let stripe: Stripe;
  try {
    stripe = stripePara(conta);
  } catch (_) {
    return json({ error: 'stripe_indisponivel' }, 500);
  }

  const gravar = (outcome: string, piId: string | null, erro: string | null) =>
    admin.rpc('cleaning_tempo_extra_resultado', {
      p_id: pedido.pedidoId, p_outcome: outcome, p_payment_intent_id: piId, p_stripe_account: conta, p_erro: erro,
    });

  // ── CONFIRMAR: relê o PI (MB Way aprovado, ou cartão que pediu autenticação) ──
  if (pedido.acao === 'confirmar') {
    if (!c.payment_intent_id) return json({ estado: 'a_cobrar' });
    const achado = await localizarPaymentIntent(String(c.payment_intent_id), conta);
    if (!achado) return json({ estado: 'a_cobrar' });
    const pi = achado.pi;
    if (pi.metadata?.kind !== 'cleaning_tempo_extra' || pi.metadata?.pedido_id !== pedido.pedidoId) {
      return json({ error: 'pi_nao_corresponde' }, 400);
    }
    const s = saidaDoPi(pi.status);
    if (s === 'succeeded') await gravar('succeeded', pi.id, null);
    if (s === 'failed') await gravar('failed', pi.id, 'pagamento recusado');
    return json({ estado: s === 'succeeded' ? 'pago' : s === 'failed' ? 'falhou' : 'a_cobrar', status: pi.status });
  }

  // ── COBRAR ──
  const chave = c.stripe_idempotency_key;
  if (!chaveValida(chave)) return json({ error: 'servidor' }, 500);
  const base = {
    amount: Number(c.amount_cents),
    currency: 'eur',
    description: descricao(Number(c.horas)),
    metadata: { kind: 'cleaning_tempo_extra', pedido_id: pedido.pedidoId, booking_id: String(c.booking_id), user_id: user.id },
  };

  try {
    let pi: Stripe.PaymentIntent;
    if (c.metodo === 'card') {
      if (!c.customer_id || !c.payment_method_id) return json({ error: 'sem_cartao_guardado' }, 400);
      pi = await stripe.paymentIntents.create({
        ...base, customer: String(c.customer_id), payment_method: String(c.payment_method_id),
        off_session: true, confirm: true, payment_method_types: ['card'],
      }, { idempotencyKey: chave });
    } else {
      const tel = pedido.telefone ? telefoneE164(pedido.telefone) : null;
      if (!tel) return json({ error: 'phone_required' }, 400);
      pi = await stripe.paymentIntents.create({
        ...base, payment_method_types: ['mb_way'],
        payment_method_data: { type: 'mb_way', billing_details: { phone: tel } }, confirm: true,
      }, { idempotencyKey: chave });
    }
    const s = saidaDoPi(pi.status);
    await gravar(s === 'succeeded' ? 'succeeded' : s === 'failed' ? 'failed' : 'processing', pi.id,
      s === 'failed' ? 'pagamento recusado' : null);
    return json({ estado: s === 'succeeded' ? 'pago' : s === 'failed' ? 'falhou' : 'a_cobrar', status: pi.status,
      client_secret: s === 'requires_action' ? pi.client_secret : undefined });
  } catch (e) {
    // deno-lint-ignore no-explicit-any
    const err = e as any;
    const piId = err?.raw?.payment_intent?.id ?? null;
    if (err?.code === 'authentication_required') {
      await gravar('processing', piId, null);
      return json({ estado: 'a_cobrar', status: 'requires_action' });
    }
    const cartao = err?.type === 'StripeCardError';
    if (cartao) await gravar('failed', piId, String(err?.message ?? 'cartão recusado').slice(0, 300));
    console.error('[cleaning-tempo-extra] cobrança falhou:', err?.message ?? String(e));
    return json({ estado: cartao ? 'falhou' : 'a_cobrar', error: cartao ? 'cartao_recusado' : 'tenta_de_novo' }, cartao ? 402 : 503);
  }
});
