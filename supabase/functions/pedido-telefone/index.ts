// supabase/functions/pedido-telefone/index.ts
// v1 (06/12/2026 — missão nota-90, bloco B38 "Pede por telefone e paga um familiar").
// NÃO PUBLICADA: quem publica é o dono, depois de aplicar as 3 PROPOSTA do B38
// (supabase/migrations/PROPOSTA_20261206_nota90_b38_parte{1,2,3}_*.sql).
// PUBLICAR COM verify_jwt = false: a página do link (web/pagar.html) não tem sessão. Cada ação
// confirma quem chama aqui dentro.
//
// ⚠️ MEXE EM DINHEIRO: cria o PaymentIntent do pedido por telefone. O VALOR vem sempre da base
// (pedido_telefone_reservar_pagamento volta a perguntar à quote_order_pricing oficial e recusa
// se mudou desde a chamada). O pedido nasce pelo caminho de sempre: rascunho em payment_drafts
// + metadata.draft_id → stripe-webhook → finalize-order-from-intent → create_order. Esta função
// NUNCA cria pedidos, nunca mexe em carteiras e nunca toca no stripe-webhook.
//
// Ações (POST JSON):
//   { acao: 'montar', ... }      SERVIDOR (voz-cerebro): conta de quem liga (cria só com o sim
//                                dele e pedido_telefone_criar_conta = true), morada → coordenadas
//                                e distância pela estrada (Google), pedido_telefone_montar + cotar.
//   { acao: 'confirmar', ... }   SERVIDOR (voz-cerebro): pedido_telefone_confirmar + manda o SMS.
//   { acao: 'pagar', codigo }    PÚBLICA (página do link): reserva, rascunho, PaymentIntent.
//   { acao: 'sincronizar' }      SERVIDOR (cron pedido_telefone_cron): pago/entregue/expirado,
//                                vai à Stripe ver os pagamentos parados, manda os SMS.
//
// SMS da Bora pela Zadarma (o mesmo fornecedor do número de voz), só com
// pedido_telefone_sms_ativo = true e os segredos ZADARMA_API_KEY / ZADARMA_API_SECRET
// (opcional ZADARMA_SMS_REMETENTE). Sem isso as mensagens ficam no painel ("sem canal") para a
// equipa mandar à mão. NUNCA pela fila whatsapp_saida.

import Stripe from 'https://esm.sh/stripe@14.21.0?target=deno';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeaders } from '../_shared/cors.ts';
import { secretKey } from '../_shared/keys.ts';
import { chamadaDoServidor } from '../_shared/chaves.ts';
import {
  alertarContaStripe,
  chavePublicavel,
  stripeDaLinha,
  stripeParaNovoPagamento,
} from '../_shared/stripe_contas.ts';
import { alertarPagoSemPedido, assinaturaZadarma, codigoValido, expiraRascunho, numeroZadarma, telefonePt } from './logica.ts';

const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });

// deno-lint-ignore no-explicit-any
type Sb = any;

// ── Google (a mesma chave do places-proxy, em server_config) ────────────────
let chaveGoogle: string | null = null;
async function obterChaveGoogle(admin: Sb): Promise<string | null> {
  if (chaveGoogle) return chaveGoogle;
  const env = Deno.env.get('GOOGLE_MAPS_SERVER_KEY');
  if (env) return (chaveGoogle = env);
  const { data } = await admin.from('server_config').select('valor').eq('chave', 'google_maps_server_key').maybeSingle();
  chaveGoogle = (data?.valor as string | undefined) ?? null;
  return chaveGoogle;
}

async function geocodificar(admin: Sb, morada: string): Promise<{ lat: number; lng: number; formatada: string } | null> {
  const chave = await obterChaveGoogle(admin);
  if (!chave) return null;
  const url = `https://maps.googleapis.com/maps/api/geocode/json?address=${encodeURIComponent(morada)}` +
    `&components=country:PT&region=pt&language=pt-PT&bounds=40.45,-7.40|40.62,-7.15&key=${chave}`;
  try {
    const r = await fetch(url);
    const d = await r.json();
    const g = d?.results?.[0];
    const loc = g?.geometry?.location;
    if (typeof loc?.lat !== 'number' || typeof loc?.lng !== 'number') return null;
    return { lat: loc.lat, lng: loc.lng, formatada: String(g.formatted_address ?? morada) };
  } catch (_) {
    return null;
  }
}

async function kmEstrada(admin: Sb, de: [number, number], para: [number, number]): Promise<number | null> {
  const chave = await obterChaveGoogle(admin);
  if (!chave) return null;
  const url = `https://maps.googleapis.com/maps/api/distancematrix/json?origins=${de[0]},${de[1]}` +
    `&destinations=${para[0]},${para[1]}&mode=driving&language=pt-PT&key=${chave}`;
  try {
    const r = await fetch(url);
    const d = await r.json();
    const m = d?.rows?.[0]?.elements?.[0]?.distance?.value;
    return typeof m === 'number' ? Math.round(m / 10) / 100 : null;
  } catch (_) {
    return null;
  }
}

// ── SMS da Bora (Zadarma) ───────────────────────────────────────────────────
async function enviarSms(numero: string, texto: string): Promise<{ ok: boolean; erro?: string }> {
  const chave = Deno.env.get('ZADARMA_API_KEY') ?? '';
  const segredo = Deno.env.get('ZADARMA_API_SECRET') ?? '';
  if (!chave || !segredo) return { ok: false, erro: 'sem_chave_zadarma' };
  const metodo = '/v1/sms/send/';
  const params: Record<string, string> = { message: texto, number: numeroZadarma(numero) };
  const remetente = Deno.env.get('ZADARMA_SMS_REMETENTE');
  if (remetente) params.caller_id = remetente;
  const { corpo, assinatura } = assinaturaZadarma(metodo, params, segredo);
  try {
    const r = await fetch(`https://api.zadarma.com${metodo}`, {
      method: 'POST',
      headers: { Authorization: `${chave}:${assinatura}`, 'Content-Type': 'application/x-www-form-urlencoded' },
      body: corpo,
    });
    const d = await r.json().catch(() => ({}));
    if (r.ok && d?.status === 'success') return { ok: true };
    return { ok: false, erro: `zadarma ${r.status} ${String(d?.message ?? '').slice(0, 120)}` };
  } catch (e) {
    return { ok: false, erro: `zadarma ${String(e).slice(0, 120)}` };
  }
}

async function enviarPendentes(admin: Sb): Promise<number> {
  const { data: ligado } = await admin.from('platform_settings').select('value').eq('key', 'pedido_telefone_sms_ativo').maybeSingle();
  if (String(ligado?.value) !== 'true') return 0;
  if (!Deno.env.get('ZADARMA_API_KEY') || !Deno.env.get('ZADARMA_API_SECRET')) {
    console.warn('[pedido-telefone] SMS ligado mas sem segredos da Zadarma: nada enviado');
    return 0;
  }
  const { data: msgs } = await admin.rpc('pedido_telefone_mensagens_por_enviar', { p_limite: 20 });
  let enviadas = 0;
  for (const m of (msgs ?? []) as Array<{ id: number; telefone: string; texto: string }>) {
    const r = await enviarSms(m.telefone, m.texto);
    await admin.rpc('pedido_telefone_mensagem_resultado', { p_id: m.id, p_ok: r.ok, p_erro: r.erro ?? null });
    if (r.ok) enviadas++;
  }
  return enviadas;
}

// ── Contas ──────────────────────────────────────────────────────────────────
// Conta de quem liga: a que já tem este número; senão (só com o sim dele e o interruptor
// pedido_telefone_criar_conta) uma conta nova de cliente, sem palavra-passe, com o número.
async function contaDeQuemLiga(admin: Sb, tel: string, nome: string, aceita: boolean): Promise<
  { user_id: string; criada: boolean } | { erro: string }> {
  const { data: q } = await admin.rpc('voz_identificar', { p_tel: tel });
  if (q?.user_id) return { user_id: String(q.user_id), criada: false };
  if (!aceita) return { erro: 'sem_conta_pedir_sim' };
  const { data: s } = await admin.from('platform_settings').select('value').eq('key', 'pedido_telefone_criar_conta').maybeSingle();
  if (String(s?.value) !== 'true') return { erro: 'criar_conta_desligado' };
  const digitos = tel.replace(/\D/g, '');
  const { data, error } = await admin.auth.admin.createUser({
    email: `tel${digitos}@telefone.boraguarda.com`,
    email_confirm: true,
    phone: tel,
    phone_confirm: true,
    user_metadata: { bora_name: nome || 'Cliente por telefone', bora_phone: tel, bora_role: 'client', origem: 'pedido_telefone' },
  });
  if (error || !data?.user?.id) {
    console.error('[pedido-telefone] criar conta falhou:', error?.message);
    return { erro: 'criar_conta_falhou' };
  }
  return { user_id: data.user.id, criada: true };
}

// ── Ações ───────────────────────────────────────────────────────────────────
// deno-lint-ignore no-explicit-any
async function acaoMontar(admin: Sb, b: Record<string, any>) {
  const tel = telefonePt(b.telefone);
  if (!tel) return json({ ok: false, erro: 'telefone_invalido' });
  const conta = b.user_id
    ? { user_id: String(b.user_id), criada: false }
    : await contaDeQuemLiga(admin, tel, String(b.nome ?? ''), b.aceita_criar_conta === true);
  if ('erro' in conta) return json({ ok: false, erro: conta.erro });

  const { data: loja } = await admin.from('restaurants').select('id, name, lat, lng').eq('id', String(b.loja_id ?? '')).maybeSingle();
  if (!loja) return json({ ok: false, erro: 'loja_nao_disponivel' });

  let lat = Number(b.lat), lng = Number(b.lng), morada = String(b.morada ?? '').slice(0, 300);
  if (!Number.isFinite(lat) || !Number.isFinite(lng)) {
    if (morada.length < 5) return json({ ok: false, erro: 'falta_morada' });
    const g = await geocodificar(admin, /guarda/i.test(morada) ? morada : `${morada}, Guarda`);
    if (!g) return json({ ok: false, erro: 'morada_nao_encontrada' });
    lat = g.lat; lng = g.lng; morada = g.formatada;
  }
  const km = loja.lat != null ? await kmEstrada(admin, [loja.lat, loja.lng], [lat, lng]) : null;

  const { data: m, error } = await admin.rpc('pedido_telefone_montar', {
    p_dados: {
      id: b.pedido_id ?? null, chamada_id: b.chamada_id ?? null, telefone: tel, user_id: conta.user_id,
      conta_criada: conta.criada, nome: b.nome ?? null, loja_id: loja.id, itens: b.itens ?? [],
      morada, lat, lng, distancia_km: km, notas: b.notas ?? null, teste: b.teste === true,
    },
  });
  if (error) return json({ ok: false, erro: 'montar_falhou', detalhe: error.message }, 500);
  if (!m?.ok) return json(m);
  const { data: c, error: cErr } = await admin.rpc('pedido_telefone_cotar', { p_id: m.id });
  if (cErr) return json({ ok: false, erro: 'cotar_falhou', detalhe: cErr.message }, 500);
  return json({ ...c, id: m.id, loja: m.loja, itens: m.itens, morada, conta_criada: conta.criada });
}

// deno-lint-ignore no-explicit-any
async function acaoConfirmar(admin: Sb, b: Record<string, any>) {
  const { data, error } = await admin.rpc('pedido_telefone_confirmar', {
    p_id: b.pedido_id, p_confirmado: b.confirmado === true, p_resumo_lido: String(b.resumo_lido ?? '').slice(0, 1000),
    p_pagador: b.pagador, p_pagador_nome: b.pagador_nome ?? null, p_pagador_telefone: b.pagador_telefone ?? null,
    p_avisar_entrega: b.avisar_entrega !== false,
  });
  if (error) return json({ ok: false, erro: 'confirmar_falhou', detalhe: error.message }, 500);
  if (data?.ok) await enviarPendentes(admin);
  // O link não volta à atendente: ela não o lê em voz alta (vai por SMS ou pela equipa).
  return json(data?.ok ? { ok: true, sms: data.sms, cobrar_cents: data.cobrar_cents, pagador: data.pagador, expira_em: data.expira_em } : data);
}

async function acaoPagar(admin: Sb, codigo: string, tentativa = 0): Promise<Response> {
  if (!codigoValido(codigo)) return json({ ok: false, erro: 'invalido' }, 400);
  const { data: r, error } = await admin.rpc('pedido_telefone_reservar_pagamento', { p_codigo: codigo });
  if (error) return json({ ok: false, erro: 'reservar_falhou' }, 500);
  if (!r?.ok) return json(r, 409);

  if (r.reusar) {
    // Já há um PaymentIntent: reaproveita-o enquanto o rascunho existir e puder ser pago.
    let stripe: Stripe, conta: 'pessoal' | 'empresa';
    try { ({ stripe, conta } = stripeDaLinha({ stripe_account: r.stripe_account })); } catch (_) {
      return json({ ok: false, erro: 'stripe_indisponivel' }, 500);
    }
    const { data: draft } = await admin.from('payment_drafts').select('id, used_at').eq('id', r.draft_id).maybeSingle();
    const pi = await stripe.paymentIntents.retrieve(r.payment_intent_id);
    if (pi.status === 'succeeded' || pi.status === 'processing') return json({ ok: true, pago: true, estado: pi.status });
    const vivo = ['requires_payment_method', 'requires_confirmation', 'requires_action'].includes(pi.status);
    if (draft && !draft.used_at && vivo) {
      return json({ ok: true, clientSecret: pi.client_secret, publishable_key: chavePublicavel(conta),
                    cobrar_cents: r.cobrar_cents, stripe_account: conta });
    }
    // Rascunho apagado (o webhook apaga-o quando o pagamento falha) ou PI morto: cancela o PI para
    // ninguém o conseguir pagar sem pedido, liberta o pedido e tenta uma vez de raiz.
    if (pi.status !== 'canceled') {
      try { await stripe.paymentIntents.cancel(pi.id); } catch (e) { console.error('[pedido-telefone] cancelar PI:', String(e)); return json({ ok: false, erro: 'tente_de_novo' }, 409); }
    }
    await admin.rpc('pedido_telefone_pagamento_falhou', { p_id: r.id, p_payment_intent_id: pi.id });
    return tentativa === 0 ? acaoPagar(admin, codigo, 1) : json({ ok: false, erro: 'tente_de_novo' }, 409);
  }

  // Novo: conta Stripe pelo interruptor (entregas vão para a da empresa).
  const { stripe, conta } = await stripeParaNovoPagamento(admin, { appSabe: true, origem: 'pedido-telefone' });
  const cents = Number(r.cobrar_cents);
  const { data: draftRow, error: dErr } = await admin.from('payment_drafts').insert({
    payment_intent_id: 'pending_' + crypto.randomUUID(),
    user_id: r.user_id,
    payload: r.entrada,
    amount_cents: cents,
    wallet_applied_cents: 0,
    stripe_account: conta,
    // O link vale mais do que os 30 min padrão do rascunho: sem isto o cleanup apagava-o antes.
    expires_at: expiraRascunho(r.link_expira_em, Date.now()),
  }).select('id').single();
  if (dErr || !draftRow) {
    await admin.rpc('pedido_telefone_largar_reserva', { p_id: r.id });
    return json({ ok: false, erro: 'rascunho_falhou' }, 500);
  }
  let pi: Stripe.PaymentIntent;
  try {
    pi = await stripe.paymentIntents.create({
      amount: cents, currency: 'eur',
      automatic_payment_methods: { enabled: true },
      description: String(r.descricao ?? 'Pedido por telefone Bora'),
      metadata: { draft_id: draftRow.id, user_id: String(r.user_id), kind: 'pedido_telefone', pedido_telefone_id: String(r.id) },
    }, { idempotencyKey: `pedido-telefone-${draftRow.id}` });
  } catch (e) {
    console.error('[pedido-telefone] criar PI falhou:', String(e));
    await admin.from('payment_drafts').delete().eq('id', draftRow.id).is('used_at', null);
    await admin.rpc('pedido_telefone_largar_reserva', { p_id: r.id });
    return json({ ok: false, erro: 'pagamento_indisponivel' }, 502);
  }
  const desfazer = async () => {
    try { await stripe.paymentIntents.cancel(pi.id); } catch (_) { /* fica para o sincronizar */ }
    await admin.from('payment_drafts').delete().eq('id', draftRow.id).is('used_at', null);
    await admin.rpc('pedido_telefone_largar_reserva', { p_id: r.id });
  };
  const { error: uErr } = await admin.from('payment_drafts').update({ payment_intent_id: pi.id }).eq('id', draftRow.id);
  if (uErr) { await desfazer(); return json({ ok: false, erro: 'rascunho_falhou' }, 500); }
  const { data: l } = await admin.rpc('pedido_telefone_ligar_pagamento', {
    p_id: r.id, p_draft_id: draftRow.id, p_payment_intent_id: pi.id, p_stripe_account: conta, p_cents: cents,
  });
  if (!l?.ok) { await desfazer(); return json({ ok: false, erro: l?.erro ?? 'ligar_falhou' }, 409); }
  return json({ ok: true, clientSecret: pi.client_secret, publishable_key: chavePublicavel(conta), cobrar_cents: cents, stripe_account: conta });
}

async function acaoSincronizar(admin: Sb) {
  const { data: s, error } = await admin.rpc('pedido_telefone_sincronizar');
  if (error) return json({ ok: false, erro: error.message }, 500);
  const vistos: unknown[] = [];
  for (const v of (s?.ver_na_stripe ?? []) as Array<{ id: string; payment_intent_id: string; stripe_account: string; motivo: string }>) {
    try {
      const { stripe } = stripeDaLinha({ stripe_account: v.stripe_account });
      const pi = await stripe.paymentIntents.retrieve(v.payment_intent_id);
      if (pi.status === 'succeeded') {
        const { data: d } = await admin.from('payment_drafts').select('id, used_at').eq('payment_intent_id', pi.id).maybeSingle();
        if (d && !d.used_at) {
          // O webhook ainda não criou o pedido: acelera pela mesma função (idempotente).
          const f = await fetch(`${supabaseUrl}/functions/v1/finalize-order-from-intent`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${secretKey()}` },
            body: JSON.stringify({ payment_intent_id: pi.id }),
          });
          vistos.push({ id: v.id, finalize: f.status });
          if (alertarPagoSemPedido(pi.created, Date.now())) {
            await alertarContaStripe(admin, 'pedido-telefone',
              `PAGO SEM PEDIDO: pedido por telefone ${v.id}, PI ${pi.id} (${pi.amount_received} cêntimos) pago há mais de 15 min e o create_order ainda não criou o pedido (finalize ${f.status}). Ver no painel: Pedidos por telefone.`);
          }
        } else if (!d) {
          await alertarContaStripe(admin, 'pedido-telefone',
            `PAGO SEM RASCUNHO: pedido por telefone ${v.id}, PI ${pi.id} (${pi.amount_received} cêntimos). Ver no painel: Pedidos por telefone.`);
          vistos.push({ id: v.id, alerta: 'pago_sem_rascunho' });
        }
      } else if (pi.status === 'canceled' || v.motivo !== 'a_demorar') {
        // Sem rascunho, link expirado ou cancelado: o PI não pode ficar pagável.
        if (pi.status !== 'canceled' && pi.status !== 'processing') await stripe.paymentIntents.cancel(pi.id);
        if (pi.status !== 'processing') {
          await admin.rpc('pedido_telefone_pagamento_falhou', { p_id: v.id, p_payment_intent_id: pi.id });
          vistos.push({ id: v.id, falhou: pi.status });
        }
      }
    } catch (e) {
      console.error('[pedido-telefone] sincronizar PI', v.payment_intent_id, String(e));
    }
  }
  const enviadas = await enviarPendentes(admin);
  return json({ ok: true, ...s, vistos, sms_enviados: enviadas });
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);
  if (!supabaseUrl) return json({ error: 'server_misconfigured' }, 500);
  // deno-lint-ignore no-explicit-any
  let b: Record<string, any>;
  try { b = await req.json(); } catch (_) { return json({ ok: false, erro: 'json_invalido' }, 400); }
  const admin = createClient(supabaseUrl, secretKey(), { auth: { persistSession: false } });
  const acao = String(b?.acao ?? '');

  if (acao === 'pagar') {
    try {
      return await acaoPagar(admin, String(b.codigo ?? ''));
    } catch (e) {
      console.error('[pedido-telefone] pagar:', String(e));
      return json({ ok: false, erro: 'pagamento_indisponivel' }, 500);
    }
  }

  // Tudo o resto só pelo servidor (voz-cerebro, cron).
  if (!(await chamadaDoServidor(req))) return json({ ok: false, erro: 'forbidden' }, 403);
  if (acao === 'montar') return await acaoMontar(admin, b);
  if (acao === 'confirmar') return await acaoConfirmar(admin, b);
  if (acao === 'sincronizar') return await acaoSincronizar(admin);
  return json({ ok: false, erro: 'acao_desconhecida' }, 400);
});
