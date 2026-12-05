// supabase/functions/cartao-presente-pagamento/index.ts
// v1 (2026-12-05 — missão nota-90, bloco B14). NÃO PUBLICADA: quem publica é o dono,
// depois de aplicar a PROPOSTA_20261205_nota90_b14_presente_cartao.sql.
//
// ⚠️ MEXE EM DINHEIRO: cria a cobrança (cartão ou MB WAY) de um cartão-presente Bora.
//
// O que faz, por ordem:
//   1. confirma a sessão de quem compra;
//   2. pede à base o cartão 'por_pagar' (cartao_presente_criar): é lá que estão TODAS as
//      travas (interruptor, mínimo e máximo, compras por conta por dia, teto do dia);
//   3. cria o PaymentIntent na conta Stripe certa (_shared/stripe_contas.ts) e liga-o ao cartão;
//   4. devolve o segredo do pagamento à app.
// Esta função NUNCA marca o cartão como pago nem mexe em carteiras: quem confirma é a
// cartao-presente-confirmar, que vai ler o estado à Stripe.
//
// O stripe-webhook NÃO foi tocado (zona protegida). Para ele este pagamento é "sem etiqueta"
// (não tem draft_id nem order_id) e só gera um aviso no painel; por isso os metadados
// usam 'comprador_id' (e não 'user_id') e nunca levam chaves de liquidação de dívida.
//
// Corpo: { valor_cents, payment_method: 'card' | 'mbway', mbway_phone?, para_nome?, mensagem? }
// Resposta 200: { cartao_id, clientSecret, paymentIntentId, mode, codigo, url, valor_cents,
//                 validade_meses, stripe_account, publishable_key }
// Recusa 409: { error: <motivo da base>, ... }  (desligado, valor_invalido, limite_diario, ...)

import Stripe from 'https://esm.sh/stripe@14.21.0?target=deno';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeaders } from '../_shared/cors.ts';
import { secretKey } from '../_shared/keys.ts';
import { respostaConta, stripeParaNovoPagamento } from '../_shared/stripe_contas.ts';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });

  const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
  const serviceKey = secretKey() ?? '';
  if (!supabaseUrl || !serviceKey || !anonKey) return json({ error: 'server_misconfigured' }, 500);

  let corpo: Record<string, unknown>;
  try {
    corpo = await req.json();
  } catch (_) {
    return json({ error: 'invalid_body' }, 400);
  }
  const valorCents = Number(corpo?.valor_cents);
  const metodo: 'card' | 'mbway' = corpo?.payment_method === 'mbway' ? 'mbway' : 'card';
  const telefone = typeof corpo?.mbway_phone === 'string' ? corpo.mbway_phone.replace(/\s+/g, '') : '';
  const paraNome = typeof corpo?.para_nome === 'string' ? corpo.para_nome : null;
  const mensagem = typeof corpo?.mensagem === 'string' ? corpo.mensagem : null;

  if (!Number.isInteger(valorCents) || valorCents < 50) {
    return json({ error: 'valor_invalido' }, 400);
  }
  if (metodo === 'mbway' && !/^\+?351\d{9}$/.test(telefone)) {
    return json({ error: 'mbway_phone_required_e164_pt' }, 400);
  }

  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '').trim();
  if (!token) return json({ error: 'missing_token' }, 401);
  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: userData, error: authError } = await userClient.auth.getUser();
  const user = userData?.user;
  if (authError || !user) return json({ error: 'unauthorized' }, 401);

  const admin = createClient(supabaseUrl, serviceKey);

  // 2. O cartão nasce 'por_pagar' na base, com todas as travas.
  const { data: criado, error: criarErr } = await admin.rpc('cartao_presente_criar', {
    p_comprador: user.id,
    p_valor_cents: valorCents,
    p_metodo: metodo,
    p_para_nome: paraNome,
    p_mensagem: mensagem,
  });
  if (criarErr) {
    console.error('[cartao-presente-pagamento] criar falhou:', criarErr.message);
    return json({ error: 'criar_falhou' }, 500);
  }
  if (!criado?.ok) {
    const { ok: _ok, erro, ...resto } = criado ?? {};
    return json({ error: erro ?? 'recusado', ...resto }, 409);
  }
  const cartaoId = String(criado.id);

  // Sem segredo devolvido à app e sem confirmação MB WAY, um pagamento não pode ser pago:
  // por isso, em qualquer falha daqui para a frente, o cartão é anulado sem risco.
  const anular = async (motivo: string, piId?: string, stripe?: Stripe) => {
    if (piId && stripe) {
      try {
        const c = await stripe.paymentIntents.cancel(piId);
        if (c.status !== 'canceled') return; // fica 'por_pagar': a ronda de limpeza resolve
      } catch (e) {
        // Não deu para cancelar na Stripe (pode já ter sido pago): NÃO anular. A ronda resolve.
        console.error('[cartao-presente-pagamento] cancelar PI falhou:', e instanceof Error ? e.message : String(e));
        return;
      }
    }
    const { error } = await admin.rpc('cartao_presente_marcar_cancelado', { p_id: cartaoId, p_motivo: motivo });
    if (error) console.error('[cartao-presente-pagamento] anular falhou:', error.message);
  };

  let stripe: Stripe;
  let conta: 'pessoal' | 'empresa';
  let pi: Stripe.PaymentIntent;
  try {
    const r = await stripeParaNovoPagamento(admin, { body: corpo, origem: 'cartao-presente-pagamento' });
    stripe = r.stripe;
    conta = r.conta;
    pi = await stripe.paymentIntents.create({
      amount: valorCents,
      currency: 'eur',
      payment_method_types: metodo === 'mbway' ? ['mb_way'] : ['card'],
      description: 'Cartão-presente Bora',
      metadata: {
        kind: 'gift_card',
        cartao_presente_id: cartaoId,
        comprador_id: user.id,
        bora_conta: conta,
        source: 'cartao-presente-pagamento',
      },
    }, {
      // Um cartão = um pagamento, mesmo que a chamada se repita.
      idempotencyKey: `giftcard-${cartaoId}`,
    });
  } catch (e) {
    console.error('[cartao-presente-pagamento] stripe create falhou:', e);
    await anular('stripe_criar_falhou');
    return json({ error: 'stripe_pi_create_failed' }, 502);
  }

  // 3. Liga o pagamento ao cartão ANTES de qualquer confirmação.
  const { data: ligado, error: ligarErr } = await admin.rpc('cartao_presente_ligar_pagamento', {
    p_id: cartaoId,
    p_payment_intent_id: pi.id,
    p_stripe_account: conta,
  });
  if (ligarErr || !ligado?.ok) {
    console.error('[cartao-presente-pagamento] ligar falhou:', ligarErr?.message ?? JSON.stringify(ligado));
    await anular('ligar_pagamento_falhou', pi.id, stripe);
    return json({ error: 'ligar_falhou' }, 500);
  }

  if (metodo === 'mbway') {
    const e164 = telefone.startsWith('+') ? telefone : '+' + telefone;
    try {
      await stripe.paymentIntents.confirm(pi.id, {
        payment_method_data: {
          type: 'mb_way',
          billing_details: { phone: e164, email: user.email ?? undefined },
        },
      });
    } catch (e) {
      console.error('[cartao-presente-pagamento] mbway confirm falhou:', e);
      await anular('mbway_confirmar_falhou', pi.id, stripe);
      return json({ error: 'mbway_confirm_failed' }, 502);
    }
  }

  return json({
    cartao_id: cartaoId,
    clientSecret: pi.client_secret,
    paymentIntentId: pi.id,
    mode: metodo,
    codigo: criado.codigo,
    url: criado.url,
    valor_cents: criado.valor_cents,
    validade_meses: criado.validade_meses,
    ...respostaConta(conta), // duas contas: stripe_account + publishable_key
  });
});
