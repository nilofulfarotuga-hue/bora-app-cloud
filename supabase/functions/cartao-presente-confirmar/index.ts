// supabase/functions/cartao-presente-confirmar/index.ts
// v1 (2026-12-05 — missão nota-90, bloco B14); v2 (2026-12-06: modo 'devolucoes'). NÃO PUBLICADA: quem publica é o dono,
// depois de aplicar a PROPOSTA_20261205_nota90_b14_presente_cartao.sql.
//
// ⚠️ MEXE EM DINHEIRO: é a ÚNICA porta que passa um cartão-presente de 'por_pagar' a 'pago'.
// Não toca no stripe-webhook (zona protegida): em vez de esperar o aviso da Stripe, vai LER
// o estado do pagamento à Stripe pelo id (a fonte da verdade) e só então chama a base.
//
// Dois modos:
//   • app, com sessão — corpo { cartao_id, action? }. Só o comprador do cartão.
//       action = 'desistir' → cancela o pagamento na Stripe e, só se a Stripe disser
//       "cancelado", anula o cartão (deixa de contar para o limite do dia).
//   • servidor (cron de 15 em 15 min) — corpo { modo: 'pendentes' }: percorre os cartões
//       'por_pagar' que ficaram a meio (a app fechou antes de confirmar).
//   • servidor (cron de hora a hora, v2 de 06/12/2026) — corpo { modo: 'devolucoes' }:
//       percorre os cartões pagos/resgatados/expirados dos últimos 180 dias e LÊ na Stripe
//       se o pagamento foi devolvido (amount_refunded) ou contestado (disputed). Se sim,
//       chama cartao_presente_stripe_devolvido, que TRAVA o cartão por resgatar (ninguém o
//       resgata depois de o dinheiro ter voltado ao comprador) ou avisa o painel se já foi
//       resgatado. Fecha o buraco "devolução feita direto na Stripe" SEM tocar no
//       stripe-webhook (zona protegida). Só lê a Stripe: nunca devolve nem cobra nada.
//
// Regras de dinheiro (todas repetidas na base, em cartao_presente_marcar_pago):
//   • só marca 'pago' com o pagamento 'succeeded', em euros, com o valor recebido IGUAL ao
//     valor do cartão e com o id do cartão nos metadados do pagamento;
//   • repetir a chamada não faz nada (idempotente);
//   • um cartão só é anulado depois de a Stripe confirmar o pagamento cancelado. Pago depois
//     de anulado nunca vira 'pago' sozinho: a base abre um aviso crítico no painel.
// Esta função nunca credita carteiras: o crédito só acontece no resgate.

import Stripe from 'https://esm.sh/stripe@14.21.0?target=deno';
import { createClient, SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeaders } from '../_shared/cors.ts';
import { chamadaDoServidor, utilizadorDoPedido } from '../_shared/chaves.ts';
import { secretKey } from '../_shared/keys.ts';
import { stripeDaLinha } from '../_shared/stripe_contas.ts';

type Cartao = {
  id: string;
  comprador_id: string;
  estado: string;
  valor_cents: number;
  payment_intent_id: string | null;
  stripe_account: string | null;
  criado_em: string;
};

const COLUNAS = 'id, comprador_id, estado, valor_cents, payment_intent_id, stripe_account, criado_em';
const HORA_MS = 60 * 60 * 1000;
const DIA_MS = 24 * HORA_MS;

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });

/** O pagamento é mesmo o deste cartão, em euros e pelo valor certo? */
function pagamentoBate(pi: Stripe.PaymentIntent, c: Cartao): boolean {
  return pi.metadata?.cartao_presente_id === c.id &&
    pi.currency === 'eur' &&
    pi.amount === c.valor_cents;
}

async function marcarPago(admin: SupabaseClient, c: Cartao, pi: Stripe.PaymentIntent): Promise<string> {
  if (!pagamentoBate(pi, c)) {
    console.error(`[cartao-presente-confirmar] pagamento ${pi.id} não bate com o cartão ${c.id}`);
    // Sem valor recebido a base NÃO marca pago e abre o aviso crítico no painel.
    await admin.rpc('cartao_presente_marcar_pago', {
      p_id: c.id,
      p_payment_intent_id: pi.id,
      p_valor_recebido_cents: null,
    });
    return 'por_rever';
  }
  const { data, error } = await admin.rpc('cartao_presente_marcar_pago', {
    p_id: c.id,
    p_payment_intent_id: pi.id,
    p_valor_recebido_cents: pi.amount_received,
  });
  if (error) throw new Error('marcar_pago: ' + error.message);
  if (data?.ok) return String(data.estado ?? 'pago');
  return String(data?.erro ?? 'por_rever');
}

async function marcarCancelado(admin: SupabaseClient, c: Cartao, motivo: string): Promise<string> {
  const { data, error } = await admin.rpc('cartao_presente_marcar_cancelado', { p_id: c.id, p_motivo: motivo });
  if (error) throw new Error('marcar_cancelado: ' + error.message);
  return data?.ok ? 'cancelado' : 'por_pagar';
}

/**
 * Vai à Stripe e põe o cartão no estado que a Stripe disser.
 * `desistir` = pedir à Stripe para cancelar um pagamento que ainda não foi pago.
 */
async function resolver(admin: SupabaseClient, c: Cartao, desistir: boolean, motivo: string): Promise<string> {
  if (c.estado !== 'por_pagar') return c.estado;
  if (!c.payment_intent_id) {
    // Sem pagamento ligado, a app nunca recebeu o segredo: não pode ser pago.
    return desistir ? await marcarCancelado(admin, c, motivo) : 'por_pagar';
  }
  const { stripe } = stripeDaLinha(c); // duas contas: a conta onde o pagamento foi criado
  let pi = await stripe.paymentIntents.retrieve(c.payment_intent_id);
  if (pi.status === 'succeeded') return await marcarPago(admin, c, pi);
  if (pi.status === 'canceled') return await marcarCancelado(admin, c, 'pagamento_cancelado_na_stripe');
  if (!desistir) return 'por_pagar';
  try {
    pi = await stripe.paymentIntents.cancel(c.payment_intent_id);
  } catch (_) {
    // Não deixou cancelar (por exemplo, acabou de ser pago): ler outra vez e decidir.
    pi = await stripe.paymentIntents.retrieve(c.payment_intent_id);
  }
  if (pi.status === 'succeeded') return await marcarPago(admin, c, pi);
  if (pi.status === 'canceled') return await marcarCancelado(admin, c, motivo);
  return 'por_pagar';
}

/**
 * O que a Stripe diz que voltou para trás neste pagamento: contestação (o banco do
 * comprador abriu disputa) ou devolução (total ou parcial). Só lê.
 */
async function verDevolucao(c: Cartao): Promise<{ cents: number; motivo: 'reembolso' | 'contestacao' | null }> {
  const { stripe } = stripeDaLinha(c);
  const pi = await stripe.paymentIntents.retrieve(c.payment_intent_id!, { expand: ['latest_charge'] });
  // Segurança: se não for o pagamento deste cartão, não decide nada (a base também recusa).
  if (pi.metadata?.cartao_presente_id !== c.id) return { cents: 0, motivo: null };
  const charge = pi.latest_charge && typeof pi.latest_charge === 'object' ? pi.latest_charge as Stripe.Charge : null;
  if (!charge) return { cents: 0, motivo: null };
  if (charge.disputed) return { cents: charge.amount, motivo: 'contestacao' };
  if ((charge.amount_refunded ?? 0) > 0) return { cents: charge.amount_refunded, motivo: 'reembolso' };
  return { cents: 0, motivo: null };
}

async function rondaDevolucoes(admin: SupabaseClient): Promise<Response> {
  const desde = new Date(Date.now() - 180 * DIA_MS).toISOString();
  const { data: linhas, error } = await admin
    .from('cartoes_presente')
    .select(COLUNAS)
    .in('estado', ['pago', 'resgatado', 'expirado'])
    .not('payment_intent_id', 'is', null)
    .is('stripe_devolvido_em', null)
    .gt('pago_em', desde)
    // Os que há mais tempo não se veem primeiro: em 50 por hora, roda por todos.
    .order('stripe_verificado_em', { ascending: true, nullsFirst: true })
    .limit(50);
  if (error) return json({ error: 'leitura_falhou', details: error.message }, 500);

  const contagem: Record<string, number> = {};
  for (const c of (linhas ?? []) as Cartao[]) {
    let fim = 'erro';
    try {
      const d = await verDevolucao(c);
      const { data, error: rpcErr } = await admin.rpc('cartao_presente_stripe_devolvido', {
        p_id: c.id,
        p_payment_intent_id: c.payment_intent_id,
        p_devolvido_cents: d.cents,
        p_motivo: d.motivo,
      });
      if (rpcErr) throw new Error('stripe_devolvido: ' + rpcErr.message);
      fim = String(data?.acao ?? data?.erro ?? 'erro');
    } catch (e) {
      console.error(`[cartao-presente-confirmar] devolucoes ${c.id}:`, e instanceof Error ? e.message : String(e));
    }
    contagem[fim] = (contagem[fim] ?? 0) + 1;
  }
  return json({ ok: true, vistos: (linhas ?? []).length, ...contagem });
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });

  const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const serviceKey = secretKey() ?? '';
  if (!supabaseUrl || !serviceKey) return json({ error: 'server_misconfigured' }, 500);

  let corpo: Record<string, unknown> = {};
  try {
    corpo = await req.json();
  } catch (_) {
    return json({ error: 'invalid_body' }, 400);
  }

  const admin = createClient(supabaseUrl, serviceKey);

  // ── Modo servidor: a ronda de limpeza ──────────────────────────────────────
  if (await chamadaDoServidor(req)) {
    if (corpo?.modo === 'devolucoes') return await rondaDevolucoes(admin);
    if (corpo?.modo !== 'pendentes') return json({ error: 'modo_invalido' }, 400);
    const antes = new Date(Date.now() - 10 * 60 * 1000).toISOString();
    const { data: linhas, error } = await admin
      .from('cartoes_presente')
      .select(COLUNAS)
      .eq('estado', 'por_pagar')
      .lt('criado_em', antes)
      .order('criado_em', { ascending: true })
      .limit(50);
    if (error) return json({ error: 'leitura_falhou', details: error.message }, 500);

    const contagem: Record<string, number> = {};
    for (const c of (linhas ?? []) as Cartao[]) {
      let fim = 'erro';
      try {
        const idade = Date.now() - new Date(c.criado_em).getTime();
        // Sem pagamento ligado há mais de 1 h, ou pagamento por pagar há mais de 24 h: desistir.
        const velho = c.payment_intent_id ? idade > 24 * HORA_MS : idade > HORA_MS;
        fim = await resolver(admin, c, velho, 'expirou_sem_pagamento');
      } catch (e) {
        console.error(`[cartao-presente-confirmar] cartão ${c.id}:`, e instanceof Error ? e.message : String(e));
      }
      contagem[fim] = (contagem[fim] ?? 0) + 1;
    }
    return json({ ok: true, vistos: (linhas ?? []).length, ...contagem });
  }

  // ── Modo app: o comprador confirma (ou desiste de) um cartão seu ───────────
  const user = await utilizadorDoPedido(req);
  if (!user) return json({ error: 'unauthorized' }, 401);
  const cartaoId = typeof corpo?.cartao_id === 'string' ? corpo.cartao_id : '';
  if (!/^[0-9a-f-]{36}$/i.test(cartaoId)) return json({ error: 'missing_cartao_id' }, 400);

  const { data: linha, error: lerErr } = await admin
    .from('cartoes_presente')
    .select(COLUNAS)
    .eq('id', cartaoId)
    .maybeSingle();
  if (lerErr) return json({ error: 'leitura_falhou' }, 500);
  const cartao = linha as Cartao | null;
  if (!cartao || cartao.comprador_id !== user.id) return json({ error: 'nao_encontrado' }, 404);

  try {
    const status = await resolver(admin, cartao, corpo?.action === 'desistir', 'comprador_desistiu');
    return json({ status });
  } catch (e) {
    console.error('[cartao-presente-confirmar] falhou:', e instanceof Error ? e.message : String(e));
    return json({ error: 'confirmar_falhou' }, 502);
  }
});
