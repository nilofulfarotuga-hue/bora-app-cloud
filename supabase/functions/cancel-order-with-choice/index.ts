// supabase/functions/cancel-order-with-choice/index.ts
// FIX 2026-05-12: CASH antes de entrega não tem reembolso.
// v11 (2026-05-12 — Bug #1): cancel CASH/MBWay-não-pago → débito wallet (dívida), não simples cancel.
// v18 (2026-10-05 — ronda 04/10 A.1/A.2/A.6): trava atómica contra duplo toque; o que se pagou lê-se
//   da Stripe quando stripe_charge_cents está a 0; reembolso limitado ao pago e repartido por fonte
//   (MB Way também volta pela Stripe; carteira/tokens voltam à carteira).
// v19 (2026-10-28 — regra do Danilo 28/10 18:24, missao-geral-2026-10-28 bloco 2): por defeito o
//   dinheiro volta ao MESMO meio (sem refund_method = 'stripe'); 'wallet' = 100% saldo (setting
//   wallet_split_free_pct = 1). Os tokens gastos voltam como TOKENS pelo gatilho do banco
//   (trg_orders_devolver_tokens), só quando o servidor registou quais (tokens_applied_count > 0):
//   nesse caso a taxa sai do dinheiro e o valor dos tokens não entra no reembolso em dinheiro.
//   Textos: MB Way volta na hora, cartão 5 a 10 dias úteis; nada de "saldo livre + tokens".
//   PUBLICAR SÓ com o _shared/cobranca_stripe.ts novo (docs/propostas/missao-geral-2026-10-28/bloco2).
// v20 (2026-10-30 — missão gorjetas-taxa-2026-10-30, autorização do Danilo 30/10 13:40): a gorjeta do
//   pedido volta INTEIRA, fora da taxa, pelo caminho escolhido (_shared/gorjeta_devolver.ts); a
//   gorjeta cobrada no mesmo pagamento já não entra no reembolso da compra (_shared/cobranca_stripe.ts v3).
//   PUBLICAR com os dois _shared e DEPOIS da migração 20261030145000 (tips.cobrada_junto).
// v21 (2026-11-30 — missão cancelar-escolha-reserva-2026-11-30, autorização do Danilo 30/11 05:09 e
//   "eu autorizo" às 05:33): (a) guarda a escolha do cliente em orders.refund_destino ('carteira' | 'meio')
//   para o aviso do banco dizer o destino certo; (b) pedido com o valor só RESERVADO no cartão
//   ('authorized'): não há reembolso — ao cancelar, o gatilho trg_zz_reserva_cartao_avanca manda
//   libertar a reserva (capturar-reserva-pedido), e o texto ao cliente diz que não pagou nada.
//   Nenhuma conta muda. PUBLICAR DEPOIS das migrações 20261130060000 e 20261130061000.

import Stripe from 'https://esm.sh/stripe@14.21.0?target=deno';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { cobrarReservaAntesDeCancelar } from '../_shared/reserva_cartao.ts'; // v22
import { getCancelFees, computeCancelFeeEur } from '../_shared/platform_settings.ts';
import { corsHeaders } from '../_shared/cors.ts';
import { lerPagoDoPedido, repartirReembolso, totalPago } from '../_shared/cobranca_stripe.ts';
import { secretKey } from '../_shared/keys.ts';
import { devolverGorjetasDoPedido } from '../_shared/gorjeta_devolver.ts';
import { chamarFuncao } from '../_shared/chamadas.ts';
import { chaveSecreta, stripeDaLinha } from '../_shared/stripe_contas.ts';

// Duas contas Stripe (missão stripe-empresa-2026-11-01): o reembolso sai pela conta onde o pedido
// foi pago (orders.stripe_account) — _shared/stripe_contas.ts.

const json = (body: any, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });

type Tier = 'before_dispatch' | 'after_accept' | 'after_pickup' | 'invalid';
function tier(status: string): Tier {
  switch (status) {
    case 'created':
    case 'preparing':
    case 'callingDriver':
      return 'before_dispatch';
    case 'driverAccepted':
      return 'after_accept';
    case 'pickedUp':
    case 'onTheWay':
      return 'after_pickup';
    default:
      return 'invalid';
  }
}
Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });

  const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
  const serviceKey = secretKey() ?? '';
  if (!supabaseUrl || !serviceKey || !anonKey) {
    return json({ error: 'server_misconfigured' }, 500);
  }

  let orderId: string | undefined;
  let reason: string | undefined;
  let refundMethod: 'stripe' | 'wallet' | undefined;
  try {
    const body = await req.json();
    orderId = body?.order_id;
    reason = typeof body?.reason === 'string' ? body.reason : undefined;
    // v19 (regra 28/10): sem escolha = volta ao meio original (cartão/MB Way)
    refundMethod = body?.refund_method ?? 'stripe';
  } catch (_) {
    return json({ error: 'invalid_body' }, 400);
  }
  if (!orderId) return json({ error: 'order_id required' }, 400);
  if (!reason || reason.trim().length < 3) return json({ error: 'reason_required' }, 400);
  if (refundMethod !== 'stripe' && refundMethod !== 'wallet') {
    return json({ error: 'refund_method must be "stripe" or "wallet"' }, 400);
  }

  const authHeader = req.headers.get('Authorization') ?? '';
  const token = authHeader.replace(/^Bearer\s+/i, '').trim();
  if (!token) return json({ error: 'missing_token' }, 401);

  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: userData, error: authError } = await userClient.auth.getUser();
  const user = userData?.user;
  if (authError || !user) return json({ error: 'unauthorized' }, 401);

  const admin = createClient(supabaseUrl, serviceKey);

  const { data: order, error: orderErr } = await admin
    .from('orders')
    .select(
      'id, user_id, status, payment_method, payment_intent_id, payment_status, stripe_account, ' +
        'total, estimated_total, final_total, customer_total, refund_amount, ' +
        'stripe_charge_cents, wallet_applied_cents, tokens_applied_value_cents, tokens_applied_count, ' +
        'refund_status',
    )
    .eq('id', orderId)
    .maybeSingle();
  if (orderErr || !order) return json({ error: 'order_not_found' }, 404);
  if (order.user_id !== user.id) return json({ error: 'not_your_order' }, 403);

  const t = tier(order.status);
  if (t === 'invalid') {
    return json({ error: 'cannot_cancel_at_status', status: order.status }, 409);
  }

  // v21 (b): o cartão só tem o valor reservado (por cobrar)? Então a Stripe não cobrou nada.
  let soReservado = order.payment_status === 'authorized';
  // v21 (a): a escolha fica no pedido antes do cancelamento (o aviso do banco lê-a). É só uma
  // etiqueta: falhar a gravá-la nunca trava o cancelamento.
  if (order.payment_method !== 'cash') {
    const { error: destErr } = await admin.from('orders')
      .update({ refund_destino: refundMethod === 'wallet' ? 'carteira' : 'meio' })
      .eq('id', orderId).eq('user_id', user.id);
    if (destErr) console.error('[cancel-with-choice] refund_destino não gravado (segue):', destErr.message);
  }

  // v18 (ronda 04/10 A.6): trava contra duplo toque — reserva atómica do pedido
  // (refund_status -> 'processing' só se ainda não estiver). O segundo toque leva 409.
  const refundStatusAntes = order.refund_status ?? null;
  const { data: reservado, error: resErr } = await admin.from('orders')
    .update({ refund_status: 'processing' })
    .eq('id', orderId).eq('user_id', user.id).neq('status', 'cancelled')
    // 'needs_review' = já saiu dinheiro e falhou o resto: não se deixa tentar outra vez
    .or('refund_status.is.null,refund_status.not.in.(processing,needs_review)')
    .select('id');
  if (resErr) return json({ error: 'db_reserve_failed', details: resErr.message }, 500);
  if (!reservado || reservado.length === 0) return json({ error: 'cancellation_in_progress' }, 409);
  const libertar = async () => {
    await admin.from('orders').update({ refund_status: refundStatusAntes })
      .eq('id', orderId).eq('refund_status', 'processing');
  };

  const totalEur = Number(
    order.customer_total ?? order.final_total ?? order.total ?? order.estimated_total ?? 0,
  );
  const fees = await getCancelFees();
  const fee = Number(computeCancelFeeEur(t, totalEur, fees).toFixed(2));

  // FIX 2026-05-12: Calcular quanto cliente REALMENTE pagou
  // v18 (ronda 04/10 A.1): stripe_charge_cents vem da Stripe quando está a 0 (lerPagoDoPedido).
  // duas contas: a Stripe da conta onde este pedido foi pago
  const { stripe, conta } = stripeDaLinha(order);
  // v22 (31/12/2026): só se cobra depois do talão; cancelar com taxa enquanto o estafeta compra cobra antes.
  if (soReservado && fee > 0 && order.payment_intent_id) {
    try { if (await cobrarReservaAntesDeCancelar(admin, chaveSecreta(conta), orderId)) soReservado = false; }
    catch (e) { await libertar(); return json({ error: 'paid_unknown', details: String(e) }, 502); }
  }
  let pago;
  try { pago = await lerPagoDoPedido(admin, chaveSecreta(conta), orderId); }
  catch (e) { await libertar(); return json({ error: 'paid_unknown', details: String(e) }, 502); }
  const paidCents = totalPago(pago);
  const nothingToRefund = paidCents === 0;
  // v19 (regra 28/10): os tokens gastos voltam como TOKENS (gatilho do banco) quando o servidor
  // registou quais (tokens_applied_count > 0). Então a taxa sai do dinheiro: o valor dos tokens
  // tira-se da base do reembolso em dinheiro. Pedidos antigos (contagem 0) ficam como estavam.
  const tokensDevolvidos = Math.max(0, Number(order.tokens_applied_count ?? 0));
  const tokensVoltamCents = tokensDevolvidos > 0
    ? Math.max(0, Number(order.tokens_applied_value_cents ?? 0)) : 0;
  // nunca devolve mais do que se pagou
  const refundCents = Math.min(
    Math.max(0, Math.round((totalEur - fee) * 100) - tokensVoltamCents), paidCents);
  const refundEur = refundCents / 100;

  let stripeRefundId: string | undefined;
  let devolvidoCents = 0;
  let stripeDevolvidoCents = 0; // v19: parte que volta ao cartão/MB Way (para o texto)
  let walletResult: any = null;
  let refundExecuted = false;
  let chargeMissing = false;

  // v11: débito wallet para CASH/MBWay-não-pago
  let cancelFeeDebited = false;
  let cancelFeeDebitResult: any = null;

  if (nothingToRefund) {
    // CASH ou MBWay não-pago → débito wallet (dívida), sem reembolso
    const isUnpaid =
      order.payment_method === 'cash' ||
      (order.payment_method === 'mbway' && order.payment_status !== 'paid');

    if (fee > 0 && isUnpaid) {
      const { data: debitRpc, error: debitErr } = await admin.rpc(
        'wallet_debit_cancel_fee',
        {
          p_user_id: user.id,
          p_order_id: orderId,
          p_fee_cents: Math.round(fee * 100),
          p_tier: t,
        },
      );
      if (debitErr) {
        // Hard floor excedido → cancelar SEM débito + alertar (não bloquear cancelamento)
        console.error('[cancel-with-choice] wallet_debit_cancel_fee failed:', debitErr);
        // 31/10/2026 (A10): a falha fica em e2e_log (edge-chamada-falhou), nunca em silêncio.
        await chamarFuncao(admin, 'cancel-order-with-choice', 'notify-admin-urgent', {
          kind: 'wallet_cancel_floor_exceeded',
          order_id: orderId,
          user_id: user.id,
          fee_cents: Math.round(fee * 100),
          tier: t,
          error: debitErr.message,
        });
        chargeMissing = true; // fallback comportamento legado
      } else {
        cancelFeeDebited = true;
        cancelFeeDebitResult = debitRpc;
      }
    } else {
      // Sem fee ou pagamento já refundable noutro caminho — fallback simple cancel
      console.log('[cancel-with-choice] no payment + no fee, simple cancel', {
        orderId, payment_method: order.payment_method, status: order.status,
      });
      chargeMissing = true;
    }
  } else if (refundEur <= 0) {
    // 100% retido
  } else {
    // v18 (ronda 04/10 A.2): cada parte volta pela fonte. 'stripe' = até ao que a Stripe
    // cobrou (cartão OU MB Way) volta ao meio de pagamento; o que foi pago com carteira/
    // tokens volta à carteira. 'wallet' = tudo para a carteira.
    let carteiraCents = refundCents;
    if (refundMethod === 'stripe') {
      const parte = repartirReembolso(refundCents, pago);
      carteiraCents = parte.carteiraCents;
      if (parte.stripeCents > 0 && order.payment_intent_id) {
        try {
          const idempotencyKey = `refund-${order.payment_intent_id}-${parte.stripeCents}`;
          const refund = await stripe.refunds.create(
            { payment_intent: order.payment_intent_id, amount: parte.stripeCents },
            { idempotencyKey },
          );
          stripeRefundId = refund.id;
          refundExecuted = true;
          devolvidoCents += parte.stripeCents;
          stripeDevolvidoCents = parte.stripeCents;
          // grava já o id: se o resto falhar, o banco sabe que o dinheiro saiu
          await admin.from('orders').update({ refund_id: refund.id }).eq('id', orderId);
        } catch (e) {
          console.error('[cancel-with-choice] stripe failed:', e);
          await libertar();
          return json({ error: 'refund_failed', details: String(e) }, 502);
        }
      } else if (carteiraCents <= 0) {
        chargeMissing = true;
      }
    }
    if (carteiraCents > 0) {
      const { data: walletRpc, error: walletErr } = await admin.rpc(
        'wallet_credit_refund_split',
        {
          p_order_id: orderId,
          p_user_id: user.id,
          p_total_cents: carteiraCents,
          p_reason: `Cancelamento pedido ${orderId}: ${reason}`,
        },
      );
      if (walletErr) {
        console.error('[cancel-with-choice] wallet RPC failed:', walletErr);
        if (!stripeRefundId) await libertar();
        // a Stripe já devolveu: 'needs_review' (o Reprocessar só pega em 'failed')
        else await admin.from('orders').update({ refund_status: 'needs_review' }).eq('id', orderId);
        return json({ error: 'wallet_credit_failed', details: walletErr.message, refund_id: stripeRefundId ?? null }, 500);
      }
      walletResult = walletRpc;
      refundExecuted = true;
      if (!walletRpc?.already_applied) devolvidoCents += carteiraCents;
    }
  }

  const now = new Date().toISOString();
  const newPaymentStatus = cancelFeeDebited
    ? 'cancelled_with_debt'
    : chargeMissing
      ? 'cancelled_no_charge'
      : refundEur <= 0
        ? 'refunded'
        : fee > 0
          ? 'partial_refund'
          : 'refunded';

  const updatePayload: Record<string, any> = {
    status: 'cancelled',
    cancel_reason: reason,
    cancel_fee: cancelFeeDebited ? fee : (nothingToRefund ? 0 : fee),
    cancelled_at: now,
    payment_status: newPaymentStatus,
    cancellation_initiator: 'client',
  };
  if (refundExecuted) {
    updatePayload.refund_amount = devolvidoCents / 100;
    updatePayload.refund_method = stripeRefundId ? 'stripe' : 'wallet';
    updatePayload.refund_status = stripeRefundId ? 'pending' : 'completed';
    if (stripeRefundId) updatePayload.refund_id = stripeRefundId;
  } else {
    // v18: tira a reserva da trava
    updatePayload.refund_status = refundStatusAntes;
  }

  const { error: updateErr } = await admin
    .from('orders')
    .update(updatePayload)
    .eq('id', orderId)
    .eq('user_id', user.id);

  if (updateErr) {
    console.error('[cancel-with-choice] update failed:', updateErr);
    if (refundExecuted) await admin.from('orders').update({ refund_status: 'needs_review' }).eq('id', orderId);
    else await libertar();
    return json({ error: 'db_update_failed', details: updateErr.message }, 500);
  }

  // v20 (gorjetas 30/10, autorização do Danilo 30/10 13:40): a gorjeta volta INTEIRA, fora da taxa
  // de cancelamento, pelo caminho que o cliente escolheu para o resto (saldo Bora ou meio original).
  // O reembolso da compra acima já não a conta (_shared/cobranca_stripe.ts v3). Nunca falha o pedido.
  const gorjeta = await devolverGorjetasDoPedido(
    admin, chaveSecreta(conta), orderId,
    refundMethod === 'wallet' ? 'carteira' : 'meio', `cancelado pelo cliente: ${reason}`.slice(0, 150), user.id,
  );
  if (gorjeta.erros > 0) console.error('[cancel-with-choice] gorjeta por devolver (a conferência tenta outra vez):', JSON.stringify(gorjeta.itens));

  try {
    let title = 'Reembolso processado';
    let message: string;
    if (cancelFeeDebited) {
      title = 'Pedido cancelado';
      message =
        `Pedido cancelado. Taxa de cancelamento €${fee.toFixed(2)} foi adicionada como dívida na tua conta. ` +
        `Será cobrada no próximo pedido.`;
    } else if (soReservado && !stripeRefundId) {
      // v21 (b): só reservado — a reserva é libertada, nada foi cobrado; o saldo usado (se houve) volta.
      title = 'Pedido cancelado';
      message = 'O valor estava só reservado no teu cartão: a reserva foi libertada e não pagaste nada.' +
        ((walletResult && !walletResult.already_applied && Number(walletResult.free_cents ?? 0) > 0)
          ? ` O saldo que usaste (€${(Number(walletResult.free_cents) / 100).toFixed(2)}) voltou ao teu saldo Bora.` : '');
    } else if (nothingToRefund) {
      title = 'Pedido cancelado';
      message = 'O pedido foi cancelado. Como ainda não tinhas pago, não há reembolso a processar.';
    } else if (chargeMissing) {
      title = 'Pedido cancelado';
      message =
        'O pedido foi cancelado. Não houve cobrança no MB Way nem no cartão, por isso não há reembolso a processar.';
    } else if (stripeRefundId) {
      // v19 (regra 28/10): MB Way volta na hora; cartão 5 a 10 dias úteis.
      const meio = order.payment_method === 'mbway'
        ? `Devolvemos €${(stripeDevolvidoCents / 100).toFixed(2)} ao teu MB Way. Normalmente chega na hora.`
        : `Devolvemos €${(stripeDevolvidoCents / 100).toFixed(2)} ao teu cartão. Pode demorar 5 a 10 dias úteis a aparecer no extrato.`;
      const saldo = (walletResult && !walletResult.already_applied && Number(walletResult.free_cents ?? 0) > 0)
        ? ` A parte que pagaste com saldo (€${(Number(walletResult.free_cents) / 100).toFixed(2)}) voltou ao teu saldo Bora.`
        : '';
      message = meio + saldo;
    } else if (walletResult) {
      // v19 (regra 28/10): 100% em saldo, já disponível (sem "saldo livre + tokens").
      const tokensSplit = Number(walletResult.tokens_count ?? 0);
      message = `€${(Number(walletResult.free_cents ?? 0) / 100).toFixed(2)} no teu saldo Bora. Já podes usar.` +
        (tokensSplit > 0 ? ` Mais ${tokensSplit} tokens.` : '');
    } else {
      message = 'Pedido cancelado.';
    }
    if (tokensDevolvidos > 0) {
      message += ` Os ${tokensDevolvidos} tokens que usaste voltaram à tua conta, com a mesma validade.`;
    }
    if (gorjeta.devolvidaCents > 0) {
      message += ` A gorjeta (€${(gorjeta.devolvidaCents / 100).toFixed(2)}) também voltou` +
        (gorjeta.carteiraCents > 0 ? ' ao teu saldo Bora.' : ', inteira.');
    }
    // 31/10/2026 (A10): notify-client lê `clientId` (com `user_id` dava 400 calado); falha → e2e_log.
    await chamarFuncao(admin, 'cancel-order-with-choice', 'notify-client', {
      clientId: user.id, user_id: user.id, orderId, title, body: message,
      data: { order_id: orderId, refund_method: refundExecuted ? refundMethod : null,
              charge_missing: chargeMissing,
              cancel_fee_debited: cancelFeeDebited },
    });
  } catch (e) {
    console.warn('[cancel-with-choice] notify failed (non-fatal):', e);
  }

  return json({
    ok: true,
    tier: t,
    fee_eur: cancelFeeDebited || !nothingToRefund ? fee : 0,
    refund_eur: refundExecuted ? refundEur : 0,
    refund_method: refundExecuted ? refundMethod : null,
    refund_id: stripeRefundId ?? null,
    charge_missing: chargeMissing,
    nothing_to_refund: nothingToRefund,
    cancel_fee_debited: cancelFeeDebited,
    cancel_fee_debit: cancelFeeDebitResult,
    wallet: walletResult,
    tokens_devolvidos: tokensDevolvidos, // v19: tokens que voltam como tokens (gatilho do banco)
    gorjeta_devolvida_cents: gorjeta.devolvidaCents, // v20: gorjeta inteira, fora da taxa
    reserva_libertada: soReservado && !stripeRefundId, // v21: o cartão só tinha o valor reservado; nada foi cobrado
  });
});
