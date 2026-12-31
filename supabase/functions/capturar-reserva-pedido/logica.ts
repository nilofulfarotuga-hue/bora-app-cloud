// supabase/functions/capturar-reserva-pedido/logica.ts — missão cancelar-escolha-reserva-2026-11-30 (B2)
// O que a função faz, sem nada de fora (nem bibliotecas da rede): o index.ts dá-lhe o cliente do banco, a
// chave da Stripe de cada pedido e a maneira de chamar outras funções. Assim prova-se tudo com a Stripe e o
// banco de brincar (logica_test.ts). Ver o cabeçalho do index.ts para o que cada ação quer dizer.

import {
  capturarReservaDoPedido, FILTRO_RESERVA_POR_TRATAR, lerConfigReserva, lerPedidoDaReserva,
  libertarReservaDoPedido, pedidoAvancouParaCobrar, pedidoMorreu, reservaQuaseACaducar, stripeChamar,
} from '../_shared/reserva_cartao.ts';

// deno-lint-ignore no-explicit-any
type Cliente = any;
// deno-lint-ignore no-explicit-any
type Pedido = Record<string, any>;

export interface Deps {
  admin: Cliente;
  /** a chave secreta da conta Stripe onde este pedido foi pago */
  chaveDoPedido: (o: Pedido) => string;
  /** chama outra Edge Function (notify-client, notify-driver, notify-partner); nunca rebenta */
  chamarFuncao: (destino: string, corpo: unknown) => Promise<unknown>;
}

const eur = (cents: number) => (cents / 100).toFixed(2).replace('.', ',');
const curto = (id: unknown) => String(id ?? '').slice(0, 8);

async function registar(d: Deps, orderId: string, estado: string, detalhe: unknown) {
  try {
    await d.admin.from('e2e_log').insert({
      fluxo: 'reserva_cartao', passo: orderId, estado, detalhe: JSON.stringify(detalhe).slice(0, 1000), device: 'edge',
    });
  } catch (_) { /* o registo é melhor-esforço */ }
}

async function alertar(d: Deps, tipo: string, resumo: string, orderId: string, payload: Record<string, unknown>) {
  const { error } = await d.admin.rpc('notify_admin_urgent_push', {
    p_event_type: tipo, p_summary: resumo.slice(0, 300), p_entity_type: 'order', p_entity_id: orderId,
    p_payload: payload, p_deep_link: `/admin/orders/${orderId}`,
  });
  if (error) console.error('[capturar-reserva] alerta ao admin falhou:', error.message, orderId);
}

/** A parte paga com saldo volta ao saldo (chave = id do pedido: nunca credita duas vezes). */
async function saldoDeVolta(d: Deps, o: Pedido, motivo: string): Promise<number> {
  const cents = Math.max(0, Number(o.wallet_applied_cents ?? 0));
  if (cents <= 0 || !o.user_id) return 0;
  const { data, error } = await d.admin.rpc('wallet_credit_refund_split', {
    p_order_id: String(o.id), p_user_id: o.user_id, p_total_cents: cents,
    p_reason: motivo.slice(0, 200), p_idempotency_key: String(o.id),
  });
  if (error) {
    await alertar(d, 'order_refund_failed',
      `Pedido #${curto(o.id)}: ${eur(cents)} € de saldo Bora não voltaram ao cliente (${error.message}).`, String(o.id), {});
    return 0;
  }
  return data?.already_applied ? 0 : cents;
}

/**
 * Caso raro: a cobrança e o cancelamento cruzaram-se e o pedido morto ficou cobrado.
 *   • Cancelado pelo SISTEMA (ninguém mais trata do dinheiro): devolve tudo ao cartão, uma vez só (chave
 *     fixa por pagamento), e avisa o admin.
 *   • Cancelado pelo cliente ou pelo admin: NÃO se devolve aqui. A função de cancelamento trata do
 *     reembolso com a escolha dele (saldo ou cartão); devolver também aqui podia dar o dinheiro duas vezes
 *     (cartão + saldo). Fica só o alerta urgente, para o admin conferir que o reembolso saiu.
 */
async function devolverCobrancaDePedidoMorto(d: Deps, o: Pedido): Promise<{ ok: boolean; refund_id?: string; cents?: number; erro?: string; so_alerta?: boolean }> {
  const piId = String(o.payment_intent_id);
  if (String(o.cancellation_initiator ?? '') !== 'system') {
    await alertar(d, 'reserva_cobrada_pedido_cancelado',
      `Pedido #${curto(o.id)} foi cobrado no cartão no mesmo instante em que foi cancelado. Confere em Cancelamentos se o reembolso saiu; se não saiu, devolve.`,
      String(o.id), { payment_intent_id: piId });
    return { ok: true, so_alerta: true };
  }
  try {
    const r = await stripeChamar(d.chaveDoPedido(o), 'POST', '/v1/refunds',
      { payment_intent: piId, 'metadata[order_id]': String(o.id), 'metadata[motivo]': 'cobrado_em_pedido_morto' },
      `reserva-cobrada-pedido-morto-${piId}`);
    const cents = Math.max(0, Number(r.amount ?? 0));
    const agora = new Date().toISOString();
    const { error } = await d.admin.from('orders').update({
      refund_id: r.id, refund_method: 'stripe', refund_status: 'succeeded', refunded_at: agora,
      refund_amount: cents / 100, payment_status: 'refunded',
    }).eq('id', o.id);
    if (error) console.error('[capturar-reserva] reembolso feito mas não gravado:', error.message, o.id);
    // o reembolso total do pagamento já levou a gorjeta do carrinho
    await d.admin.from('tips').update({ status: 'refunded', refunded_at: agora, devolvida_para: 'meio',
      refund_reason: 'cobrada no instante em que o pedido foi cancelado (devolvida no reembolso total)' })
      .eq('order_id', o.id).eq('cobrada_junto', true).eq('stripe_payment_intent_id', piId).in('status', ['succeeded', 'pending', 'requires_action']);
    await alertar(d, 'reserva_cobrada_pedido_cancelado',
      `Pedido #${curto(o.id)} foi cobrado no mesmo instante em que foi cancelado. Devolvi ${eur(cents)} € ao cartão do cliente. Confere.`,
      String(o.id), { refund_id: r.id, cents });
    return { ok: true, refund_id: r.id, cents };
  } catch (e) {
    const erro = e instanceof Error ? e.message : String(e);
    await alertar(d, 'order_refund_failed',
      `🚨 Pedido #${curto(o.id)} CANCELADO mas COBRADO no cartão, e a devolução falhou (${erro}). Devolver à mão.`, String(o.id), { erro });
    return { ok: false, erro };
  }
}

/** libertar: o pedido morreu antes de ser cobrado → cancela-se a reserva na Stripe (custa zero). */
// deno-lint-ignore no-explicit-any
export async function libertar(d: Deps, orderId: string): Promise<Record<string, any>> {
  const o = await lerPedidoDaReserva(d.admin, orderId);
  if (!o) return { order_id: orderId, acao: 'pedido_nao_encontrado' };
  if (!pedidoMorreu(o)) return { order_id: orderId, acao: 'pedido_vivo_nao_se_liberta', status: o.status };
  const r = await libertarReservaDoPedido(d.admin, d.chaveDoPedido(o), orderId);
  let saldoCents = 0;
  // Regra de 07/10: cancelado pelo SISTEMA devolve tudo sozinho. Nos outros cancelamentos (cliente,
  // admin) é a função de cancelamento que trata do saldo, com a escolha e a taxa certas.
  if ((r.acao === 'libertada' || r.acao === 'ja_libertada') && String(o.cancellation_initiator ?? '') === 'system') {
    saldoCents = await saldoDeVolta(d, o, 'reserva do cartão libertada: pedido cancelado pelo sistema');
  }
  if (r.acao === 'ja_cobrada') {
    const dev = await devolverCobrancaDePedidoMorto(d, o);
    await registar(d, orderId, dev.ok ? 'ok' : 'erro', { acao: 'cobrado_em_pedido_morto', ...dev });
    return { order_id: orderId, acao: 'cobrado_em_pedido_morto', ...dev };
  }
  if (r.acao !== 'nao_reservada') await registar(d, orderId, 'ok', { acao: r.acao, reservado_cents: r.reservadoCents, saldo_cents: saldoCents });
  return { order_id: orderId, acao: r.acao, reservado_cents: r.reservadoCents, saldo_cents: saldoCents };
}

/**
 * O talão fechou a contar cobrar menos, mas o cartão já tinha sido cobrado por inteiro (a ronda e o talão
 * cruzaram-se): o que se cobrou a mais volta ao cartão, uma vez só (chave fixa por pagamento).
 */
async function devolverCobradoAMais(d: Deps, o: Pedido, recebidoCents: number): Promise<number> {
  const certo = Math.max(0, Number(o.reserva_a_cobrar_cents ?? 0));
  const amais = recebidoCents - certo;
  if (certo <= 0 || amais <= 0) return 0;
  const piId = String(o.payment_intent_id);
  try {
    await stripeChamar(d.chaveDoPedido(o), 'POST', '/v1/refunds',
      { payment_intent: piId, amount: String(amais), 'metadata[order_id]': String(o.id), 'metadata[motivo]': 'acerto_do_talao' },
      `acerto-talao-${piId}`);
    return amais;
  } catch (e) {
    const erro = e instanceof Error ? e.message : String(e);
    await alertar(d, 'order_refund_failed',
      `Pedido #${curto(o.id)}: o cartão foi cobrado ${eur(amais)} € a mais do que o talão e a devolução falhou (${erro}). Devolver à mão.`,
      String(o.id), { erro, cents: amais });
    return 0;
  }
}

/** A reserva caiu e não há dinheiro: o pedido não pode seguir. Cancela, devolve o saldo, avisa todos. */
async function pedidoFicouSemPagamento(d: Deps, o: Pedido, erro: string | null) {
  const orderId = String(o.id);
  const agora = new Date().toISOString();
  // 31/12/2026: com o talão fechado a compra já está feita e paga na loja. Cancelar deixava o cliente sem
  // nada e a Bora com as compras: o pedido segue e o admin trata da cobrança.
  if (o.is_purchase_finalized === true) {
    if (!o.reserva_alertada_em) {
      await d.admin.from('orders').update({ reserva_alertada_em: agora }).eq('id', orderId);
      await alertar(d, 'reserva_cartao_falhou',
        `🚨 Pedido #${curto(orderId)}: a compra está feita mas o cartão não deixou cobrar (${erro ?? '?'}). O pedido segue. Cobrar ${eur(Number(o.reserva_a_cobrar_cents ?? o.reserva_cents ?? 0))} € ao cliente de outra forma.`,
        orderId, { erro, status: o.status, compra_feita: true });
    }
    return { cancelado: false, saldo_cents: 0 };
  }
  const { data: cancelado, error } = await d.admin.from('orders').update({
    status: 'cancelled', cancel_reason: 'payment_capture_failed', cancellation_initiator: 'system', cancelled_at: agora,
  }).eq('id', orderId).not('status', 'in', '("delivered","cancelled","rejected")').select('id');
  if (error) console.error('[capturar-reserva] pedido sem pagamento não ficou cancelado:', error.message, orderId);
  const cancelou = Array.isArray(cancelado) && cancelado.length > 0;
  const saldoCents = cancelou ? await saldoDeVolta(d, o, 'pedido cancelado: o banco não confirmou o pagamento') : 0;

  if (cancelou) {
    const corpo = 'O teu banco não confirmou o pagamento deste pedido, por isso foi cancelado. Não te foi cobrado nada.' +
      (saldoCents > 0 ? ` Os ${eur(saldoCents)} € de saldo Bora que usaste já voltaram.` : '') + ' Podes pedir outra vez.';
    if (o.user_id) {
      await d.chamarFuncao('notify-client', { clientId: o.user_id, orderId, title: 'Pedido cancelado', body: corpo });
    }
    if (o.assigned_driver_id) {
      await d.chamarFuncao('notify-driver',
        { driverId: o.assigned_driver_id, orderId, vendorName: 'Pedido cancelado: problema de pagamento. Não compres.', total: 0 });
    }
    if (o.restaurant_id && o.is_partner_store === true) {
      await d.chamarFuncao('notify-partner',
        { restaurantId: o.restaurant_id, orderId, items: 'Pedido cancelado: o pagamento do cliente não foi confirmado.', total: 0 });
    }
  }
  // um alerta por pedido (a ronda pode voltar a passar por aqui se o pedido não se pôde cancelar)
  if (o.reserva_alertada_em && !cancelou) return { cancelado: cancelou, saldo_cents: saldoCents };
  await d.admin.from('orders').update({ reserva_alertada_em: agora }).eq('id', orderId);
  await alertar(d, 'reserva_cartao_falhou',
    cancelou
      ? `Cobrança do pedido #${curto(orderId)} falhou de vez (${erro ?? '?'}). O pedido foi cancelado e o cliente${o.assigned_driver_id ? ' e o estafeta foram' : ' foi'} avisado${o.assigned_driver_id ? 's' : ''}.`
      : `🚨 Cobrança do pedido #${curto(orderId)} falhou de vez (${erro ?? '?'}) e o pedido já está em "${o.status}". Ver já.`,
    orderId, { erro, status: o.status, cancelado: cancelou });
  return { cancelado: cancelou, saldo_cents: saldoCents };
}

/** capturar: o pedido avançou → cobra o valor reservado. */
// deno-lint-ignore no-explicit-any
export async function capturar(d: Deps, orderId: string, motivo: string): Promise<Record<string, any>> {
  const antes = await lerPedidoDaReserva(d.admin, orderId);
  if (!antes) return { order_id: orderId, acao: 'pedido_nao_encontrado' };
  if (pedidoMorreu(antes)) return await libertar(d, orderId);
  const r = await capturarReservaDoPedido(d.admin, d.chaveDoPedido(antes), orderId);
  if (r.acao === 'nao_reservada' || r.acao === 'pedido_nao_encontrado' || r.acao === 'libertada') {
    return { order_id: orderId, acao: r.acao };
  }

  if (r.acao === 'capturada' || r.acao === 'ja_capturada') {
    // O pedido pode ter morrido enquanto a Stripe cobrava: então o dinheiro tem de voltar.
    const depois = await lerPedidoDaReserva(d.admin, orderId);
    if (depois && pedidoMorreu(depois)) {
      const dev = await devolverCobrancaDePedidoMorto(d, depois);
      await registar(d, orderId, dev.ok ? 'ok' : 'erro', { acao: 'cobrado_em_pedido_morto', ...dev });
      return { order_id: orderId, acao: 'cobrado_em_pedido_morto', ...dev };
    }
    const devolvido = depois ? await devolverCobradoAMais(d, depois, r.recebidoCents) : 0;
    await registar(d, orderId, 'ok', { acao: r.acao, cents: r.recebidoCents, motivo, ...(devolvido > 0 ? { devolvido_cents: devolvido } : {}) });
    return { order_id: orderId, acao: r.acao, cents: r.recebidoCents, ...(devolvido > 0 ? { devolvido_cents: devolvido } : {}) };
  }

  if (r.acao === 'falhou_definitivo') {
    const fim = await pedidoFicouSemPagamento(d, antes, r.erro);
    await registar(d, orderId, 'erro', { acao: r.acao, erro: r.erro, ...fim });
    return { order_id: orderId, acao: r.acao, erro: r.erro, ...fim };
  }

  // falha passageira: fica reservado; à 3.ª seguida o admin é avisado (uma vez)
  if (r.tentativas >= 3 && !antes.reserva_alertada_em) {
    await d.admin.from('orders').update({ reserva_alertada_em: new Date().toISOString() }).eq('id', orderId);
    await alertar(d, 'reserva_cartao_a_falhar',
      `Não estou a conseguir cobrar o pedido #${curto(orderId)} (${r.tentativas} tentativas: ${r.erro ?? '?'}). Continuo a tentar de 2 em 2 minutos.`,
      orderId, { tentativas: r.tentativas, erro: r.erro });
  }
  await registar(d, orderId, 'erro', { acao: r.acao, tentativas: r.tentativas, erro: r.erro });
  return { order_id: orderId, acao: r.acao, tentativas: r.tentativas, erro: r.erro };
}

/** varrer: a ronda — apanha o que o gatilho não conseguiu e cobra as reservas quase a caducar. */
// deno-lint-ignore no-explicit-any
export async function varrer(d: Deps, agora = new Date()): Promise<Record<string, any>> {
  const config = await lerConfigReserva(d.admin);
  const { data, error } = await d.admin.from('orders')
    .select('id, status, is_partner_store, service_type, is_purchase_finalized, reserva_expira_em, created_at')
    .or(FILTRO_RESERVA_POR_TRATAR)
    .gte('created_at', new Date(agora.getTime() - 10 * 86_400_000).toISOString())
    .order('created_at', { ascending: true }).limit(100);
  if (error) return { erro: error.message };
  const feitos: unknown[] = [];
  let a_espera = 0;
  for (const o of (data ?? []) as Pedido[]) {
    try {
      if (pedidoMorreu(o)) feitos.push(await libertar(d, String(o.id)));
      else if (pedidoAvancouParaCobrar(o, config.cobraNoTalao)) feitos.push(await capturar(d, String(o.id), 'ronda: pedido avançou'));
      else if (reservaQuaseACaducar(o, config, agora)) feitos.push(await capturar(d, String(o.id), 'ronda: reserva quase a caducar'));
      else a_espera++;
    } catch (e) {
      const erro = e instanceof Error ? e.message : String(e);
      feitos.push({ order_id: o.id, acao: 'erro', erro });
      await registar(d, String(o.id), 'erro', { acao: 'ronda', erro });
    }
  }
  return { vistos: (data ?? []).length, a_espera, feitos };
}
