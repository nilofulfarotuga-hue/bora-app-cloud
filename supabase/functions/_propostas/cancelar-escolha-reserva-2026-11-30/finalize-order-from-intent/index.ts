// PROPOSTA — supabase/functions/finalize-order-from-intent/index.ts — v18 (reservar no cartão e cobrar depois)
// Missão cancelar-escolha-reserva-2026-11-30 (autorização do Danilo 30/11/2026 05:09 e "eu autorizo"
// às 05:33). A pasta supabase/functions/finalize-order-from-intent/ está trancada (deny no
// .claude/settings.json); este ficheiro é a versão completa pronta a copiar para lá e publicar
// (verify_jwt=true, como hoje).
// Base: a v17 de supabase/functions/_propostas/stripe-duas-contas/. ⚠️ ANTES DE PUBLICAR: comparar com a
// versão NO AR (get_edge_function); se a do ar tiver mudanças que aqui não estão, levar só os blocos "v18".
//
// O que muda na v18 (e SÓ isto):
//   • Aceita também um pagamento em 'requires_capture' (o cartão tem o valor reservado, por cobrar),
//     mas só se o create-payment-intent o marcou como reserva (metadata.bora_reserva = '1'). Qualquer
//     outro estado continua a dar 409, como antes.
//   • Nesse caso o pedido nasce pelo create_order de sempre (que o marca 'paid') e passa logo a
//     'authorized' com o valor e a hora-limite da reserva (_shared/reserva_cartao.ts); a gorjeta do
//     carrinho que ia no mesmo pagamento fica 'pending' até à cobrança. Não se grava cobrança
//     (stripe_charge_cents fica a 0): ainda não se cobrou nada.
//   • Se marcar a reserva falhar, o pedido NÃO fica como pago: 500 para a Stripe repetir (o rascunho
//     já aponta para o pedido, por isso a repetição só volta a tentar marcar).
//   • O despacho é igual: o estafeta é chamado na mesma. A cobrança é da capturar-reserva-pedido.
//
// O que mudou na v17:
//   • O PaymentIntent lê-se na conta gravada no rascunho (payment_drafts.stripe_account), não na
//     chave "atual": um rascunho da empresa só existe na Stripe da empresa.
//   • Depois de create_order, grava orders.stripe_account = conta do rascunho (o pedido nasce a
//     saber onde o dinheiro entrou; é isso que os reembolsos usam).
// v15/v16 (autenticação pela regra da casa; registar_cobranca_stripe; dispatch) ficam intactos.

import Stripe from 'https://esm.sh/stripe@14.21.0?target=deno';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeaders } from '../_shared/cors.ts';
import { chamadaDoServidor, chamadaDeAdmin } from '../_shared/chaves.ts';
import { secretKey } from '../_shared/keys.ts';
import { stripeDaLinha } from '../_shared/stripe_contas.ts';
import { registarReservaDoPedido } from '../_shared/reserva_cartao.ts'; // v18

const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
const serviceKey = secretKey() || (Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '');

// deno-lint-ignore no-explicit-any
const json = (body: any, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });

  const autorizado = (await chamadaDoServidor(req)) || (await chamadaDeAdmin(req));
  if (!autorizado) return json({ error: 'unauthorized: admin only' }, 401);

  // deno-lint-ignore no-explicit-any
  let body: any;
  try { body = await req.json(); } catch (_) { return json({ error: 'invalid_body' }, 400); }
  const payment_intent_id = typeof body?.payment_intent_id === 'string' ? body.payment_intent_id : null;
  if (!payment_intent_id) return json({ error: 'payment_intent_id required' }, 400);

  const admin = createClient(supabaseUrl, serviceKey);

  const { data: draft, error: draftErr } = await admin
    .from('payment_drafts')
    .select('id, user_id, payload, amount_cents, used_at, order_id, expires_at, stripe_account')
    .eq('payment_intent_id', payment_intent_id)
    .maybeSingle();

  if (draftErr) {
    console.error('[finalize] draft lookup failed:', draftErr.message);
    return json({ error: 'draft_lookup_failed', details: draftErr.message }, 500);
  }
  if (!draft) {
    console.warn('[finalize] no draft for PI:', payment_intent_id);
    return json({ error: 'draft_not_found', payment_intent_id }, 404);
  }

  // v18 — o rascunho já tem pedido. Se o pagamento é uma reserva e o pedido ainda ficou 'paid' sem
  // cobrança (a marcação falhou da primeira vez), volta-se a marcar antes de responder.
  if (draft.used_at && draft.order_id) {
    const remarcar = await remarcarReservaSeFaltou(admin, draft, payment_intent_id);
    if (remarcar === 'falhou') return json({ error: 'reserva_nao_marcada', order_id: draft.order_id }, 500);
    console.log('[finalize] idempotent — order already created:', draft.order_id, 'reserva:', remarcar);
    return json({ ok: true, order_id: draft.order_id, idempotent: true });
  }

  // v17 — a Stripe da conta onde este rascunho foi pago.
  let stripe: Stripe;
  let conta: 'pessoal' | 'empresa';
  try {
    ({ stripe, conta } = stripeDaLinha(draft));
  } catch (e) {
    console.error('[finalize] sem chave Stripe da conta do rascunho:', draft.stripe_account, String(e));
    return json({ error: 'stripe_key_missing', conta: draft.stripe_account ?? 'pessoal' }, 500);
  }

  let pi: Stripe.PaymentIntent;
  try {
    // v18: expand latest_charge para ler a hora-limite da reserva (capture_before).
    pi = await stripe.paymentIntents.retrieve(payment_intent_id, { expand: ['latest_charge'] });
  } catch (e) {
    console.error('[finalize] PI retrieve failed:', e, 'conta=', conta);
    return json({ error: 'pi_retrieve_failed', details: String(e) }, 502);
  }
  // v18 — reserva: cartão com o valor reservado (por cobrar) E marcado como reserva pelo create-payment-intent.
  const eReserva = pi.status === 'requires_capture' && pi.metadata?.bora_reserva === '1';
  if (!eReserva && (pi.status !== 'succeeded' || !pi.latest_charge)) {
    console.warn('[finalize] PI not succeeded:', payment_intent_id, 'status=', pi.status);
    return json({ error: 'pi_not_succeeded', status: pi.status }, 409);
  }

  // deno-lint-ignore no-explicit-any
  const payload = draft.payload as Record<string, any>;
  payload.payment_already_confirmed = true;
  payload.payment_intent_id = payment_intent_id;

  const { data: rpcData, error: rpcErr } = await admin.rpc('create_order', { p_input: payload });
  if (rpcErr || !rpcData) {
    console.error('[finalize] create_order RPC failed:', rpcErr?.message);
    return json({ error: 'create_order_failed', details: rpcErr?.message }, 500);
  }
  // deno-lint-ignore no-explicit-any
  const orderId = (rpcData as any).order_id as string;

  // v17 — o pedido fica a saber em que conta Stripe o dinheiro entrou. Falhar aqui NÃO desfaz o
  // pedido: o webhook da conta certa também grava ao marcar pago, e a conferência avisa.
  if (conta !== 'pessoal') {
    const { error: contaErr } = await admin.from('orders').update({ stripe_account: conta }).eq('id', orderId);
    if (contaErr) console.error('[finalize] orders.stripe_account não gravado:', contaErr.message, orderId, conta);
    else console.log('[finalize] orders.stripe_account =', conta, orderId);
  }

  // v18 — reserva: marca-se o rascunho como usado PRIMEIRO (uma repetição do webhook já não cria outro
  // pedido) e depois o pedido passa de 'paid' a 'authorized'. Se a marcação falhar, o estafeta é chamado
  // na mesma (o cliente não fica à espera) mas a resposta no fim é 500: a Stripe repete e o ramo "já tem
  // pedido" lá em cima volta a marcar. Um pedido reservado nunca fica esquecido a contar como pago.
  let reservaPorMarcar = false;
  if (eReserva) {
    const { error: usoErr } = await admin.from('payment_drafts')
      .update({ used_at: new Date().toISOString(), order_id: orderId }).eq('id', draft.id);
    if (usoErr) console.error('[finalize] WARN: order created but draft mark failed:', usoErr.message);
    let marcou = false;
    try { marcou = await registarReservaDoPedido(admin, orderId, pi); }
    catch (e) { console.error('[finalize] reserva não marcada:', e, orderId); }
    reservaPorMarcar = !marcou;
    if (marcou) console.log('[finalize] pedido nasce RESERVADO (por cobrar):', orderId, pi.amount_capturable);
  }

  // v14 (ronda 04/10 A.1) — grava o que a Stripe cobrou mesmo. Falhar aqui NÃO desfaz o pedido.
  // v18: numa reserva ainda não se cobrou nada (amount_received = 0): não há o que gravar.
  if (!eReserva) {
    const { data: gravou, error: cobErr } = await admin.rpc('registar_cobranca_stripe', {
      p_order_id: orderId,
      p_payment_intent_id: payment_intent_id,
      p_cents: Number(pi.amount_received ?? 0),
    });
    if (cobErr) console.error('[finalize] registar_cobranca_stripe falhou:', cobErr.message, orderId);
    else console.log('[finalize] cobranca registada:', orderId, pi.amount_received, 'gravou:', gravou);
  }

  const { error: markErr } = await admin
    .from('payment_drafts')
    .update({ used_at: new Date().toISOString(), order_id: orderId })
    .eq('id', draft.id);
  if (markErr) {
    console.error('[finalize] WARN: order created but draft mark failed:', markErr.message);
  }

  const { data: orderRow, error: fetchErr } = await admin
    .from('orders')
    .select('status, is_partner_store, service_type')
    .eq('id', orderId)
    .single();

  if (fetchErr || !orderRow) {
    console.error('[finalize] order fetch failed after create:', fetchErr?.message);
    if (reservaPorMarcar) return json({ error: 'reserva_nao_marcada', order_id: orderId }, 500); // v18
    return json({ ok: true, order_id: orderId, dispatch_warning: 'order_fetch_failed' });
  }

  const isPartnerRestaurant = orderRow.is_partner_store === true && orderRow.service_type === 'restaurant';

  if (!isPartnerRestaurant && (orderRow.status === 'created' || orderRow.status === 'preparing')) {
    const { error: statusErr } = await admin
      .from('orders')
      .update({ status: 'callingDriver' })
      .eq('id', orderId)
      .in('status', ['created', 'preparing']);

    if (statusErr) {
      console.error('[finalize] status advance failed:', statusErr.message);
    } else {
      console.log('[finalize] order advanced to callingDriver:', orderId);
      try {
        const dispatchUrl = `${supabaseUrl}/functions/v1/dispatch-engine`;
        const dispatchRes = await fetch(dispatchUrl, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': `Bearer ${serviceKey}`,
          },
          body: JSON.stringify({ orderId }),
        });
        console.log('[finalize] dispatch invoked:', orderId, 'status:', dispatchRes.status);
      } catch (e) {
        console.error('[finalize] dispatch invoke failed:', e);
      }
    }
  } else {
    console.log('[finalize] dispatch not triggered (partner restaurant or non-pending status):', orderId);
  }

  // v18 — a reserva não ficou marcada: 500 para a Stripe repetir (o ramo "já tem pedido" volta a marcar).
  if (reservaPorMarcar) return json({ error: 'reserva_nao_marcada', order_id: orderId }, 500);
  return json({ ok: true, order_id: orderId, idempotent: false, stripe_account: conta, reservado: eReserva });
});

// v18 — o pedido deste rascunho já existe. Se o pagamento é uma reserva e o pedido ficou 'paid' sem
// cobrança nem reserva marcada (a marcação falhou à primeira), marca-se agora. Pedidos normais saem
// logo, sem falar com a Stripe.
// deno-lint-ignore no-explicit-any
async function remarcarReservaSeFaltou(admin: any, draft: any, piId: string): Promise<'nada_a_fazer' | 'marcada' | 'falhou'> {
  try {
    if (draft?.payload?.reserva_cartao !== true) return 'nada_a_fazer';
    const { data: o, error } = await admin.from('orders')
      .select('id, payment_status, stripe_charge_cents, reserva_cents').eq('id', draft.order_id).maybeSingle();
    if (error) throw new Error(error.message);
    if (!o || o.payment_status !== 'paid' || Number(o.stripe_charge_cents ?? 0) > 0 || o.reserva_cents != null) {
      return 'nada_a_fazer';
    }
    const { stripe } = stripeDaLinha(draft);
    const pi = await stripe.paymentIntents.retrieve(piId, { expand: ['latest_charge'] });
    if (pi.status !== 'requires_capture' || pi.metadata?.bora_reserva !== '1') return 'nada_a_fazer';
    return (await registarReservaDoPedido(admin, String(o.id), pi)) ? 'marcada' : 'falhou';
  } catch (e) {
    console.error('[finalize] remarcar reserva falhou:', e, draft?.order_id);
    return 'falhou';
  }
}
