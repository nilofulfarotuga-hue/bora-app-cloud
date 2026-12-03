// ============================================================================
// cleaning-tempo-extra — cobra o «Precisa de mais tempo?» da limpeza
// ----------------------------------------------------------------------------
// ⚠️ LISTA VERMELHA — missão limpeza-extras-2026-11-30. Publicada pela Claude.ai a 30/11/2026 ("eu autorizo os três").
//    verify_jwt = true, depois da migração 20261130204526_limpeza_mais_tempo. Só cobra com tempo_extra_ligado.
//
// Quem chama: a app do cliente, com sessão, DEPOIS de a profissional aceitar (estado 'a_cobrar').
//   { action: 'cobrar', pedido_id, phone? }  → cartão guardado do plano (off_session) ou MB Way
//   { action: 'confirmar', pedido_id }       → relê o PaymentIntent (MB Way aprovado no telemóvel)
// 01/12/2026 (PROPOSTA-6, ainda NÃO publicada):
//   · 'cobrar' no cartão também pode vir da app da PROFISSIONAL logo ao aceitar (cobrança automática,
//     sem depender de o cliente ter a app aberta). O banco decide quem pode (para_cobrar → quem).
//   · { action: 'autenticar', pedido_id } → só o cliente: devolve o client_secret e o cartão para a app
//     confirmar o 3D Secure no telemóvel; depois a app chama 'confirmar'.
//   · { action: 'devolver', pedido_id }   → só admin, e só pedidos que o admin pôs em 'a_devolver'
//     (admin_cleaning_tempo_extra_devolver): devolução na Stripe com chave idempotente.
// O valor, a conta Stripe e a chave de idempotência vêm SEMPRE do banco
// (cleaning_tempo_extra_para_cobrar). A Stripe nunca cobra duas vezes: a chave é uma por pedido.
// O resultado grava-se em cleaning_tempo_extra_resultado; só com 'pago' a hora fica marcada.
// Erros para a app: genéricos.
// ============================================================================

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import type Stripe from 'https://esm.sh/stripe@14.21.0?target=deno';
import { chaveSecreta, exigirServidorOuUtilizador } from '../_shared/chaves.ts';
import { contaGravada, localizarPaymentIntent, stripePara } from '../_shared/stripe_contas.ts';
import {
  chaveDevolucaoValida, chaveValida, descricao, lerPedido, saidaComAutenticacao, saidaDoPi, telefoneE164,
} from './regras.ts';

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

  // ── DEVOLVER (admin) ──
  // 03/12/2026: o admin confere-se PRIMEIRO e o pedido lê-se pela RPC só de admin
  // (cleaning_tempo_extra_para_devolver, PROPOSTA-7). Antes passava pela para_cobrar, que só
  // conhece o cliente e a profissional: dava 404 ao admin e a devolução nunca chegava à Stripe.
  if (pedido.acao === 'devolver') {
    const { data: c, error: dErr } = await admin.rpc('cleaning_tempo_extra_para_devolver',
      { p_id: pedido.pedidoId, p_admin_user_id: user.id });
    if (dErr) {
      const m = String(dErr.message ?? '');
      if (m.includes('so_admin') || m.includes('forbidden')) return json({ error: 'so_admin' }, 403);
      return json({ error: 'pedido_nao_encontrado' }, 404);
    }
    if (c?.estado !== 'a_devolver') return json({ estado: c?.estado ?? 'desconhecido' });
    if (!c.payment_intent_id || !chaveDevolucaoValida(c.stripe_refund_key)) return json({ error: 'servidor' }, 500);
    const contaDev = contaGravada(c.stripe_account);
    try {
      const refund = await stripePara(contaDev).refunds.create(
        { payment_intent: String(c.payment_intent_id), metadata: { kind: 'cleaning_tempo_extra', pedido_id: pedido.pedidoId } },
        { idempotencyKey: c.stripe_refund_key });
      await admin.rpc('cleaning_tempo_extra_devolvido',
        { p_id: pedido.pedidoId, p_ok: true, p_refund_id: refund.id, p_erro: null });
      return json({ estado: 'devolvido' });
    } catch (e) {
      // deno-lint-ignore no-explicit-any
      const msg = String((e as any)?.message ?? e).slice(0, 300);
      console.error('[cleaning-tempo-extra] devolução falhou:', msg);
      await admin.rpc('cleaning_tempo_extra_devolvido',
        { p_id: pedido.pedidoId, p_ok: false, p_refund_id: null, p_erro: msg });
      return json({ estado: 'pago', error: 'devolucao_falhou' }, 502);
    }
  }

  const { data: c, error: cErr } = await admin.rpc('cleaning_tempo_extra_para_cobrar',
    { p_id: pedido.pedidoId, p_user_id: user.id });
  if (cErr) return json({ error: 'pedido_nao_encontrado' }, 404);

  if (c?.estado !== 'a_cobrar') return json({ estado: c?.estado ?? 'desconhecido' });
  // MB Way e a confirmação do 3D Secure são do cliente; a profissional só manda cobrar o cartão guardado.
  if (c.quem !== 'cliente' && (pedido.acao !== 'cobrar' || c.metodo !== 'card')) {
    return json({ error: 'so_o_cliente' }, 403);
  }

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
    const s = saidaComAutenticacao(pi.status, c.requer_autenticacao === true);
    if (s === 'succeeded') await gravar('succeeded', pi.id, null);
    if (s === 'failed') await gravar('failed', pi.id, 'pagamento recusado');
    return json({ estado: s === 'succeeded' ? 'pago' : s === 'failed' ? 'falhou' : 'a_cobrar', status: pi.status });
  }

  // ── AUTENTICAR (3D Secure): a app do cliente confirma o PI com o cartão guardado ──
  if (pedido.acao === 'autenticar') {
    if (c.metodo !== 'card' || !c.payment_intent_id || !c.payment_method_id) return json({ estado: 'a_cobrar' });
    const achado = await localizarPaymentIntent(String(c.payment_intent_id), conta);
    if (!achado) return json({ estado: 'a_cobrar' });
    const pi = achado.pi;
    if (pi.metadata?.kind !== 'cleaning_tempo_extra' || pi.metadata?.pedido_id !== pedido.pedidoId) {
      return json({ error: 'pi_nao_corresponde' }, 400);
    }
    if (pi.status === 'succeeded') {
      await gravar('succeeded', pi.id, null);
      return json({ estado: 'pago' });
    }
    return json({ estado: 'a_cobrar', status: 'requires_action', client_secret: pi.client_secret,
      payment_method_id: String(c.payment_method_id), stripe_account: conta });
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
    await gravar(s, pi.id, s === 'failed' ? 'pagamento recusado' : null);
    return json({ estado: s === 'succeeded' ? 'pago' : s === 'failed' ? 'falhou' : 'a_cobrar', status: pi.status });
  } catch (e) {
    // deno-lint-ignore no-explicit-any
    const err = e as any;
    const piId = err?.raw?.payment_intent?.id ?? null;
    if (err?.code === 'authentication_required') {
      // o banco pede 3D Secure: o servidor avisa o cliente para confirmar na app ('autenticar')
      await gravar('requires_action', piId, null);
      return json({ estado: 'a_cobrar', status: 'requires_action' });
    }
    const cartao = err?.type === 'StripeCardError';
    if (cartao) await gravar('failed', piId, String(err?.message ?? 'cartão recusado').slice(0, 300));
    console.error('[cleaning-tempo-extra] cobrança falhou:', err?.message ?? String(e));
    return json({ estado: cartao ? 'falhou' : 'a_cobrar', error: cartao ? 'cartao_recusado' : 'tenta_de_novo' }, cartao ? 402 : 503);
  }
});
