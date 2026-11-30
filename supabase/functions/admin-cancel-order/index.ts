// supabase/functions/admin-cancel-order/index.ts
// FASE 4 BUG 3 M3 — Admin order cancellation orchestrator.
// v14 (ronda 04/10 A.2, 05/10/2026): reembolsa o valor realmente cobrado pela Stripe e devolve
// à carteira a parte paga com carteira/tokens (_shared/cobranca_stripe.ts).
// v15 (28/10/2026, regra do Danilo 28/10 18:24): a parte paga com saldo volta 100% ao saldo
// (wallet_split_free_pct = 1); os tokens gastos voltam como TOKENS pelo gatilho do banco
// (trg_orders_devolver_tokens), nunca como saldo. Texto ao cliente diz o meio: MB Way na hora,
// cartão 5 a 10 dias úteis. PUBLICAR SÓ com o _shared/cobranca_stripe.ts novo.
// v16 (30/10/2026, missão gorjetas-taxa-2026-10-30, autorização do Danilo 30/10 13:40): a gorjeta do
// pedido volta inteira ao meio original (_shared/gorjeta_devolver.ts); a gorjeta cobrada no mesmo
// pagamento já não entra no reembolso da compra (cobranca_stripe v3). PUBLICAR com os dois _shared,
// depois da migração 20261030145000 (tips.cobrada_junto).
// v17 (30/11/2026, missão cancelar-escolha-reserva-2026-11-30, autorização do Danilo 30/11 05:09 "faz do
// jeito que a Uber faz" e "eu autorizo" às 05:33). Caso da cliente Isabel (pedido def452f4): esta função
// só sabia devolver ao cartão, e a Stripe não devolve a taxa num reembolso.
//   (a) refund_destination: 'carteira' = TUDO o que foi pago em dinheiro (Stripe + saldo) vai para o saldo
//       Bora, na hora, SEM reembolso na Stripe (refund_method='wallet'); a gorjeta acompanha. 'meio' ou
//       sem escolha = como na v16 (regra de 10/10: sem escolha vale o meio original).
//   (b) modo: 'previsao' — não cancela nada: diz ao painel quanto voltaria a cada sítio, a escolha do
//       cliente e a taxa que a Bora perde se devolver ao cartão (lida da Stripe).
//   (c) pedido com o valor só RESERVADO no cartão ('authorized'): liberta a reserva (custa zero) em vez
//       de reembolsar (_shared/reserva_cartao.ts).
//   (d) grava a escolha em orders.refund_destino antes de cancelar, para o aviso do banco dizer o destino.
// PUBLICAR DEPOIS das migrações 20261130060000 e 20261130061000, com os _shared do repo.

// @ts-nocheck
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.39.7';
import Stripe from 'https://esm.sh/stripe@14.21.0?target=deno';
import { corsHeaders } from '../_shared/cors.ts';
import { lerPagoDoPedido, repartirReembolso, totalPago } from '../_shared/cobranca_stripe.ts';
import { secretKey } from '../_shared/keys.ts';
import { devolverGorjetasDoPedido } from '../_shared/gorjeta_devolver.ts';
import { chamarFuncao } from '../_shared/chamadas.ts';
import { chaveSecreta, stripeDaLinha } from '../_shared/stripe_contas.ts';
import { libertarReservaDoPedido, PAGAMENTO_RESERVADO, stripeChamar } from '../_shared/reserva_cartao.ts'; // v17

// Duas contas Stripe (missão stripe-empresa-2026-11-01): o reembolso sai pela conta onde o pedido
// foi pago (orders.stripe_account) — _shared/stripe_contas.ts.

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const REASON_CODES = new Set([
  'client_request', 'partner_unable', 'driver_unavailable',
  'payment_failed', 'fraud_suspected', 'address_invalid',
  'food_quality_issue', 'system_error', 'other',
]);

function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

// v15 (regra 28/10): o texto diz para onde volta cada parte — MB Way na hora, cartão 5 a 10 dias
// úteis, saldo já — e se os tokens usados voltaram (como tokens).
function refundClause(refundEur, status, d = null) {
  let txt = '';
  // v17 (c): o cartão só tinha o valor reservado — nada foi cobrado, nada a devolver por ele.
  if (d && d.reservaLibertada) {
    txt += ' O valor estava só reservado no teu cartão: a reserva foi libertada e não pagaste nada.';
    if (d.saldoEur > 0) txt += ` €${d.saldoEur.toFixed(2)} voltaram ao teu saldo Bora.`;
    if (d.tokens > 0) txt += ` Os ${d.tokens} tokens que usaste voltaram à tua conta.`;
    return txt;
  }
  // v17 (a): tudo no saldo Bora, já.
  if (d && d.destino === 'carteira' && d.saldoEur > 0) {
    txt += ` €${d.saldoEur.toFixed(2)} já estão no teu saldo Bora.`;
    if (d.tokens > 0) txt += ` Os ${d.tokens} tokens que usaste voltaram à tua conta.`;
    return txt;
  }
  if (status !== 'not_applicable') {
    if (d && (d.stripeEur > 0 || d.saldoEur > 0)) {
      if (d.stripeEur > 0) {
        txt += d.metodo === 'mbway'
          ? ` Devolvemos €${d.stripeEur.toFixed(2)} ao teu MB Way (normalmente na hora).`
          : ` Devolvemos €${d.stripeEur.toFixed(2)} ao teu cartão (pode demorar 5 a 10 dias úteis).`;
      }
      if (d.saldoEur > 0) txt += ` €${d.saldoEur.toFixed(2)} voltaram ao teu saldo Bora.`;
    } else if (refundEur && refundEur > 0) {
      txt += ` Reembolso de €${refundEur.toFixed(2)} em curso.`;
    }
  }
  if (d && d.tokens > 0) txt += ` Os ${d.tokens} tokens que usaste voltaram à tua conta.`;
  return txt;
}

function mapClientMessage(code, refundEur, refundStatus, freeReason, d = null) {
  const r = refundClause(refundEur, refundStatus, d);
  switch (code) {
    case 'client_request':
      return { title: 'Pedido cancelado', body: `O teu pedido foi cancelado conforme pedido.${r}` };
    case 'partner_unable':
      return { title: 'Pedido cancelado', body: `O parceiro não conseguiu completar o teu pedido.${r} Pedimos desculpa.` };
    case 'driver_unavailable':
      return { title: 'Pedido cancelado', body: `Não foi possível atribuir um estafeta ao teu pedido.${r} Pedimos desculpa.` };
    case 'payment_failed':
      return { title: 'Pedido cancelado', body: 'Houve um problema com o pagamento e o pedido foi cancelado. Sem cobrança.' };
    case 'fraud_suspected':
      return { title: 'Pedido cancelado', body: 'O teu pedido foi cancelado por motivos de segurança. Contacta o suporte se tens dúvidas.' };
    case 'address_invalid':
      return { title: 'Pedido cancelado', body: `A morada de entrega não é válida.${r} Verifica a morada e tenta de novo.` };
    case 'food_quality_issue':
      return { title: 'Pedido cancelado', body: `O teu pedido foi cancelado por questão de qualidade.${r} Pedimos desculpa.` };
    case 'system_error':
      return { title: 'Pedido cancelado', body: `Erro técnico no sistema.${r} Pedimos desculpa.` };
    case 'other':
    default:
      return { title: 'Pedido cancelado', body: `O teu pedido foi cancelado pela administração.${r} Contacta o suporte para mais detalhes.` };
  }
}

function mapDriverMessage(code) {
  switch (code) {
    case 'partner_unable':       return 'Pedido cancelado: parceiro indisponível';
    case 'driver_unavailable':   return 'Pedido cancelado: reatribuição necessária';
    case 'payment_failed':       return 'Pedido cancelado: problema de pagamento';
    case 'fraud_suspected':      return 'Pedido cancelado pelo suporte';
    case 'address_invalid':      return 'Pedido cancelado: morada inválida';
    case 'food_quality_issue':   return 'Pedido cancelado pelo suporte';
    case 'system_error':         return 'Pedido cancelado: erro técnico';
    case 'client_request':       return 'Pedido cancelado pelo cliente';
    case 'other':
    default:                     return 'Pedido cancelado pelo suporte';
  }
}

const PARTNER_MESSAGE = 'Pedido cancelado pelo administrador.';

// 31/10/2026 (A10): as três chamadas passam por chamarFuncao — uma resposta não-2xx ou uma exceção
// fica em e2e_log (edge-chamada-falhou) em vez de só voltar no JSON desta função.
async function chamarAviso(client, destino, payload) {
  const r = await chamarFuncao(client, 'admin-cancel-order', destino, payload);
  if (!r.ok) return { ok: false, reason: r.erro ?? 'erro' };
  const data = r.dados as { ok?: boolean; reason?: string } | null;
  if (data?.ok === false) return { ok: false, reason: data.reason ?? 'unknown' };
  return { ok: true };
}
const callNotifyClient = (client, payload) => chamarAviso(client, 'notify-client', payload);
const callNotifyDriver = (client, payload) => chamarAviso(client, 'notify-driver', payload);
const callNotifyPartner = (client, payload) => chamarAviso(client, 'notify-partner', payload);

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST')   return jsonResponse({ error: 'method_not_allowed' }, 405);

  const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const anonKey    = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
  const serviceKey = secretKey() ?? '';
  let stripeKey    = chaveSecreta('pessoal'); // duas contas: afinada abaixo pela conta do pedido
  if (!supabaseUrl || !anonKey || !serviceKey) {
    return jsonResponse({ error: 'server_misconfigured' }, 500);
  }

  let orderId = '';
  let reasonCode = '';
  let reason = '';
  let destino = 'meio';      // v17 (a): sem escolha = meio original (regra de 10/10)
  let destinoDado = false;
  let previsao = false;      // v17 (b)
  try {
    const body = await req.json();
    orderId    = (body?.order_id    ?? '').toString().trim();
    reasonCode = (body?.reason_code ?? '').toString().trim();
    reason     = (body?.reason      ?? '').toString().trim();
    previsao   = body?.modo === 'previsao';
    const d = (body?.refund_destination ?? '').toString().trim();
    if (d !== '' && d !== 'carteira' && d !== 'meio') {
      return jsonResponse({ error: 'invalid_refund_destination', detail: 'carteira | meio' }, 400);
    }
    if (d !== '') { destino = d; destinoDado = true; }
  } catch (_) {
    return jsonResponse({ error: 'invalid_body' }, 400);
  }
  if (!orderId || !UUID_RE.test(orderId)) return jsonResponse({ error: 'invalid_order_id' }, 400);
  if (!previsao) {
    if (!REASON_CODES.has(reasonCode))      return jsonResponse({ error: 'invalid_reason_code' }, 400);
    if (reason.length < 3)                  return jsonResponse({ error: 'reason_required', detail: 'min 3 chars' }, 400);
  }

  const authHeader = req.headers.get('Authorization') ?? '';
  const token = authHeader.replace(/^Bearer\s+/i, '').trim();
  if (!token) return jsonResponse({ error: 'missing_token' }, 401);

  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: userData, error: authError } = await userClient.auth.getUser();
  const caller = userData?.user;
  if (authError || !caller) return jsonResponse({ error: 'unauthorized' }, 401);

  const callerRole = (caller.app_metadata)?.role;
  if (callerRole !== 'admin') return jsonResponse({ error: 'admin_required' }, 403);

  const adminId    = caller.id;
  const adminEmail = caller.email ?? null;
  const admin = createClient(supabaseUrl, serviceKey);

  // v17 (b) — PREVISÃO: nada é cancelado, nada é devolvido.
  if (previsao) return await responderPrevisao(admin, orderId);

  // v17 (d) — a escolha fica no pedido ANTES do cancelamento, para o aviso do banco dizer o destino.
  // É só uma etiqueta: falhar a gravá-la (ex.: migração por aplicar) nunca trava o cancelamento.
  {
    const { error: destErr } = await admin.from('orders').update({ refund_destino: destino })
      .eq('id', orderId).not('status', 'in', '("cancelled","delivered","rejected")');
    if (destErr) console.error('[admin-cancel-order] refund_destino não gravado (segue):', destErr.message);
  }

  const { data: rpcData, error: rpcError } = await userClient.rpc('admin_cancel_order', {
    p_order_id: orderId, p_reason_code: reasonCode, p_reason: reason,
  });

  if (rpcError) {
    const msg = rpcError.message ?? 'rpc_failed';
    let httpStatus = 500;
    if (msg.startsWith('order_not_found')) httpStatus = 404;
    else if (msg.startsWith('order_already_delivered')) httpStatus = 409;
    else if (msg.startsWith('order_already_terminal'))  httpStatus = 409;
    else if (msg.startsWith('reason_required'))         httpStatus = 400;
    else if (msg.startsWith('reason_code_required'))    httpStatus = 400;
    else if (msg.startsWith('admin_required'))          httpStatus = 403;
    return jsonResponse({ error: 'rpc_error', detail: msg }, httpStatus);
  }

  const r = rpcData;
  if (!r || r.success !== true) return jsonResponse({ error: 'rpc_unexpected', detail: r }, 500);

  if (r.idempotent === true) {
    return jsonResponse({
      success: true, idempotent: true, order_id: orderId,
      message: 'already cancelled — no action taken',
      previous_status: r.previous_status, refund_status: r.refund_status,
    });
  }

  // v17 (a): sem conta de cliente não há saldo onde pôr o dinheiro → volta ao meio original.
  if (destino === 'carteira' && !r.user_id) {
    console.warn('[admin-cancel-order] pedido sem cliente: destino carteira passa a meio', orderId);
    destino = 'meio';
  }

  const totalNum   = Number(r.total ?? 0);
  const paymentPI  = r.payment_intent_id ?? null;
  const refundInit = r.refund_status ?? 'not_applicable';

  let refundResult = 'not_applicable';
  let stripeRefundId = null;
  let stripeError = null;
  let refundAmountEur = null;
  let carteiraCents = 0;
  let carteiraResult = 'not_applicable';

  // v14 (ronda 04/10 A.2, 05/10/2026): devolve o que foi REALMENTE pago, por fonte.
  // Antes mandava o total inteiro à Stripe: num pedido pago em parte com carteira/tokens
  // a Stripe recusava (mais do que o cobrado) e o reembolso ficava 'failed'; e um pedido
  // pago só com carteira/tokens (sem PI) nunca devolvia nada.
  // duas contas: a Stripe da conta onde este pedido foi pago
  const { data: contaRow } = await admin.from('orders').select('stripe_account').eq('id', orderId).maybeSingle();
  const { stripe, conta } = stripeDaLinha(contaRow);
  stripeKey = chaveSecreta(conta);

  // v17 (c) — o cartão só tinha o valor RESERVADO: liberta-se a reserva (custa zero). Faz-se depois do
  // cancelamento (a RPC acima) e ANTES de ler o pago. Se a cobrança entrou no mesmo instante
  // ('ja_cobrada'), o pedido ficou pago e segue o reembolso normal mais abaixo.
  let reservaLibertada = false;
  let reservaCents = 0;
  if (r.payment_status === PAGAMENTO_RESERVADO) {
    try {
      const lib = await libertarReservaDoPedido(admin, stripeKey, orderId);
      if (lib.acao === 'libertada' || lib.acao === 'ja_libertada') {
        reservaLibertada = true;
        reservaCents = lib.reservadoCents;
      }
    } catch (e) {
      // o gatilho do banco e a ronda capturar-reserva-pedido (2 em 2 min) libertam-na a seguir
      stripeError = `reserva_nao_libertada_agora: ${String(e?.message ?? e)}`;
      console.error('[admin-cancel-order]', stripeError);
    }
  }

  let pago = null;
  try { pago = await lerPagoDoPedido(admin, stripeKey, orderId); }
  catch (e) { stripeError = (stripeError ? stripeError + ' | ' : '') + `pago_nao_lido: ${String(e?.message ?? e)}`; }

  const { data: orderNow } = await admin.from('orders')
    .select('refund_status, refund_id, payment_method, tokens_applied_count').eq('id', orderId).maybeSingle();

  let stripeCentsFeitos = 0; // v15: hoisted para o texto ao cliente
  if (orderNow?.refund_status === 'succeeded') {
    refundResult = 'skipped';
    stripeRefundId = orderNow.refund_id ?? null;
  } else if (pago) {
    // Tudo o que foi pago em DINHEIRO (nunca acima do preço), repartido: Stripe até ao que ainda
    // se pode devolver lá; o resto (a parte paga com saldo) volta ao saldo. Os tokens não entram
    // aqui: voltam como tokens pelo gatilho do banco (v15, regra 28/10).
    const parteMeio = repartirReembolso(totalPago(pago), pago);
    // v17 (a) — destino 'carteira': o MESMO valor, mas todo para o saldo Bora e nada pela Stripe
    // (o dinheiro fica na conta da Bora; não há reembolso, não se perde a taxa). 'meio' = como na v16.
    const parte = destino === 'carteira'
      ? { stripeCents: 0, carteiraCents: parteMeio.stripeCents + parteMeio.carteiraCents }
      : parteMeio;
    // 1) cartão / MB Way
    if (paymentPI && parte.stripeCents > 0) {
      try {
        const refund = await stripe.refunds.create(
          { payment_intent: paymentPI, amount: parte.stripeCents },
          { idempotencyKey: `admin-cancel-v14-${orderId}-${parte.stripeCents}` },
        );
        stripeRefundId = refund.id;
        refundResult   = 'succeeded';
        stripeCentsFeitos = parte.stripeCents;
        // grava já o id: se o resto falhar, o banco sabe que o dinheiro saiu
        await admin.from('orders').update({ refund_id: refund.id, payment_status: 'refunded' }).eq('id', orderId);
      } catch (e) {
        stripeError = String(e?.message ?? e);
        refundResult = 'failed';
        console.error('[admin-cancel-order] stripe refund failed:', stripeError);
      }
    }
    // 2) parte paga com saldo: volta ao saldo, 100% (wallet_split_free_pct = 1, regra 28/10).
    //    A chave é o id do pedido: se outro caminho já devolveu, não devolve outra vez.
    //    Independente da Stripe: se a Stripe falhar, a carteira devolve-se na mesma.
    if (parte.carteiraCents > 0 && r.user_id) {
      const { data: w, error: we } = await admin.rpc('wallet_credit_refund_split', {
        p_order_id: orderId, p_user_id: r.user_id, p_total_cents: parte.carteiraCents,
        p_reason: `admin_cancel: ${reasonCode}`, p_idempotency_key: orderId,
      });
      if (we) { carteiraResult = 'failed'; stripeError = (stripeError ? stripeError + ' | ' : '') + `carteira: ${we.message}`; }
      else { carteiraResult = w?.already_applied ? 'already_applied' : 'succeeded'; carteiraCents = w?.already_applied ? 0 : parte.carteiraCents; }
    }

    const devolvidoCents = stripeCentsFeitos + carteiraCents;
    if (refundResult === 'failed') {
      // nada saiu pela Stripe: 'failed' com o valor da parte da Stripe, para o Reprocessar
      // (reprocess-refund lê refund_amount/refund_method) devolver o certo e não 0.
      await admin.from('orders').update({
        refund_status: 'failed',
        refund_amount: parte.stripeCents / 100, refund_method: 'stripe',
      }).eq('id', orderId);
    } else if (carteiraResult === 'failed') {
      // a Stripe já devolveu (refund_id gravado) e a carteira falhou: 'needs_review' — o
      // Reprocessar só pega em 'failed', por isso não devolve a parte da Stripe outra vez.
      // v17 (a): com destino 'carteira' nada saiu pela Stripe, mas fica 'needs_review' na mesma
      // (com o valor e o método), para ninguém "reprocessar" isto para o cartão por engano.
      await admin.from('orders').update(destino === 'carteira'
        ? { refund_status: 'needs_review', refund_method: 'wallet', refund_amount: parte.carteiraCents / 100 }
        : { refund_status: 'needs_review' }).eq('id', orderId);
    } else if (devolvidoCents > 0) {
      refundAmountEur = devolvidoCents / 100;
      const upd = {
        refund_amount: refundAmountEur,
        refund_method: stripeCentsFeitos > 0 ? 'stripe' : 'wallet',
        refund_status: 'succeeded', refunded_at: new Date().toISOString(),
      };
      // v17 (a): tudo foi para o saldo e nada saiu pela Stripe → o pedido fica 'refunded' (com a v16
      // era o ramo da Stripe que o marcava).
      if (destino === 'carteira' && stripeCentsFeitos === 0 && !reservaLibertada) upd.payment_status = 'refunded';
      const { error: ue } = await admin.from('orders').update(upd).eq('id', orderId);
      if (ue) console.error('[admin-cancel-order] update refund falhou:', ue.message);
    }
  }

  // v16 (gorjetas 30/10): a gorjeta do pedido volta INTEIRA, fora de qualquer taxa. O reembolso acima
  // já não a conta (_shared/cobranca_stripe.ts v3). v17 (a): vai para onde foi o resto — saldo Bora se o
  // destino é 'carteira', senão o meio original. Numa reserva libertada a gorjeta nunca foi cobrada
  // (o _shared/reserva_cartao.ts já a cancelou).
  const gorjeta = await devolverGorjetasDoPedido(admin, stripeKey, orderId, destino === 'carteira' ? 'carteira' : 'meio',
    `cancelado pela administração (${reasonCode})`, adminId);
  if (gorjeta.erros > 0) console.error('[admin-cancel-order] gorjeta por devolver (a conferência tenta outra vez):', JSON.stringify(gorjeta.itens));

  const userId       = r.user_id ?? null;
  const driverId     = r.assigned_driver_id ?? null;
  const vendorName   = r.vendor_name ?? '';

  let resolvedRestaurantId = null;
  const { data: orderRow } = await admin.from('orders').select('restaurant_id').eq('id', orderId).maybeSingle();
  resolvedRestaurantId = orderRow?.restaurant_id ?? null;

  const clientMsg = mapClientMessage(reasonCode, refundAmountEur ?? 0, refundAmountEur ? 'pending' : refundInit, reason, {
    stripeEur: refundAmountEur ? stripeCentsFeitos / 100 : 0,
    saldoEur: refundAmountEur ? carteiraCents / 100 : 0,
    metodo: orderNow?.payment_method ?? r.payment_method ?? null,
    tokens: Math.max(0, Number(orderNow?.tokens_applied_count ?? 0)),
    destino, reservaLibertada, // v17
  });
  if (gorjeta.devolvidaCents > 0) {
    clientMsg.body += gorjeta.carteiraCents > 0
      ? ` A gorjeta (€${(gorjeta.devolvidaCents / 100).toFixed(2)}) também voltou, inteira, ao teu saldo Bora.`
      : ` A gorjeta (€${(gorjeta.devolvidaCents / 100).toFixed(2)}) também voltou, inteira.`;
  }
  const driverShort = mapDriverMessage(reasonCode);

  const notifyTasks = [];
  if (userId) {
    notifyTasks.push(
      callNotifyClient(admin, { clientId: userId, orderId, title: clientMsg.title, body: clientMsg.body })
        .then((res) => ({ key: 'client', ...res })),
    );
  }
  if (driverId) {
    notifyTasks.push(
      callNotifyDriver(admin, { driverId, orderId, vendorName: driverShort, total: totalNum })
        .then((res) => ({ key: 'driver', ...res })),
    );
  }
  if (resolvedRestaurantId) {
    notifyTasks.push(
      callNotifyPartner(admin, { restaurantId: resolvedRestaurantId, orderId, items: PARTNER_MESSAGE, total: totalNum })
        .then((res) => ({ key: 'partner', ...res })),
    );
  }

  const notifyResults = await Promise.allSettled(notifyTasks);
  const notifySummary = {};
  for (const x of notifyResults) {
    if (x.status === 'fulfilled') notifySummary[x.value.key] = { ok: x.value.ok, reason: x.value.reason };
    else notifySummary['error'] = { ok: false, reason: String(x.reason) };
  }

  try {
    await admin.from('admin_audit_log').insert({
      admin_id: adminId, admin_email: adminEmail,
      action: 'order_cancel_complete', entity_type: 'order', entity_id: orderId,
      details: {
        previous_status: r.previous_status, reason_code: reasonCode,
        refund_result: refundResult, refund_id: stripeRefundId,
        refund_amount: refundAmountEur, refund_status_initial: refundInit,
        stripe_error: stripeError, notifications: notifySummary,
        carteira_result: carteiraResult, carteira_cents: carteiraCents,
        refund_destination: destino, refund_destination_escolhido: destinoDado, // v17 (a)
        reserva_libertada: reservaLibertada, reserva_cents: reservaCents,       // v17 (c)
        gorjeta_devolvida_cents: gorjeta.devolvidaCents, gorjeta_itens: gorjeta.itens,
        pago: pago ? { stripe_cents: pago.stripeCents, stripe_disponivel_cents: pago.stripeDisponivelCents, wallet_cents: pago.walletCents, tokens_cents: pago.tokensCents, total_cents: pago.totalCents } : null,
        total: totalNum, payment_method: r.payment_method,
        payment_intent_id: paymentPI,
      },
    });
  } catch (e) { console.error('[admin-cancel-order] audit insert failed:', e); }

  return jsonResponse({
    success: true, idempotent: false, order_id: orderId,
    previous_status: r.previous_status,
    refund: { result: refundResult, stripe_id: stripeRefundId, amount: refundAmountEur, error: stripeError },
    // v17: para onde foi (carteira | meio), quanto foi para o saldo e se era só uma reserva
    refund_destination: destino,
    carteira: { result: carteiraResult, cents: carteiraCents },
    reserva_libertada: reservaLibertada, reserva_cents: reservaCents,
    gorjeta_devolvida_cents: gorjeta.devolvidaCents,
    notifications: notifySummary,
  });
});

// v17 (b) — PREVISÃO para o painel admin: o que aconteceria se o pedido fosse cancelado agora, por
// destino, e quanto a Bora perde de taxa da Stripe se o dinheiro voltar ao cartão / MB Way (a Stripe
// não devolve a taxa do pagamento original num reembolso). Não cancela nem devolve nada. A única escrita
// possível é a que a leitura do pago já fazia: gravar no pedido o valor que a Stripe cobrou, quando falta.
async function responderPrevisao(admin, orderId) {
  const { data: o, error } = await admin.from('orders')
    .select('id, status, payment_method, payment_status, payment_intent_id, refund_destino, tokens_applied_count, stripe_account, reserva_cents')
    .eq('id', orderId).maybeSingle();
  if (error || !o) return jsonResponse({ error: 'order_not_found' }, 404);
  const base = {
    success: true, previsao: true, order_id: orderId, status: o.status,
    payment_method: o.payment_method, payment_status: o.payment_status,
    escolha_cliente: o.refund_destino ?? null,
    tokens: Math.max(0, Number(o.tokens_applied_count ?? 0)),
  };
  if (o.payment_status === PAGAMENTO_RESERVADO) {
    // só reservado: cancelar liberta a reserva, não há reembolso nem taxa perdida
    return jsonResponse({ ...base, reservado: true, reserva_cents: Math.max(0, Number(o.reserva_cents ?? 0)),
      meio: { stripe_cents: 0, saldo_cents: 0 }, carteira: { saldo_cents: 0 }, taxa_stripe_cents: 0 });
  }
  let stripeKey = '';
  try { stripeKey = chaveSecreta(stripeDaLinha(o).conta); } catch (_) { /* sem chave desta conta */ }
  let pago = null;
  try { pago = await lerPagoDoPedido(admin, stripeKey, orderId); }
  catch (e) { return jsonResponse({ ...base, error: 'pago_nao_lido', detail: String(e?.message ?? e) }, 502); }
  const parte = repartirReembolso(totalPago(pago), pago);
  // A taxa que a Stripe cobrou neste pagamento (não volta num reembolso). Não se conseguir ler = null:
  // o painel mostra "não foi possível ler" em vez de inventar um número.
  let taxaCents = null;
  if (parte.stripeCents > 0 && pago.piId && stripeKey) {
    try {
      const pi = await stripeChamar(stripeKey, 'GET',
        `/v1/payment_intents/${encodeURIComponent(pago.piId)}?expand[]=latest_charge.balance_transaction`);
      const fee = Number(pi?.latest_charge?.balance_transaction?.fee);
      if (Number.isFinite(fee) && fee >= 0) taxaCents = Math.round(fee);
    } catch (e) { console.warn('[admin-cancel-order] taxa da Stripe não lida:', String(e?.message ?? e)); }
  } else if (parte.stripeCents === 0) {
    taxaCents = 0;
  }
  return jsonResponse({
    ...base, reservado: false,
    // destino 'meio': a parte da Stripe volta ao cartão/MB Way e a parte paga com saldo volta ao saldo
    meio: { stripe_cents: parte.stripeCents, saldo_cents: parte.carteiraCents },
    // destino 'carteira': o mesmo valor, todo no saldo Bora, sem reembolso na Stripe
    carteira: { saldo_cents: parte.stripeCents + parte.carteiraCents },
    taxa_stripe_cents: taxaCents,
  });
}
