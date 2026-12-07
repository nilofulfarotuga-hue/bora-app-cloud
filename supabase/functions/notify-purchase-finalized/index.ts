// @ts-nocheck
// supabase/functions/notify-purchase-finalized/index.ts
//
// 5G — Push ao cliente quando estafeta finaliza compra storeShopping v2.
// Multi-device via client_push_tokens (Deciso A). Decisao I: corre sempre.
//
// FIX 2026-09-09 (caso Cristina/Continente): em pagamento a DINHEIRO o item em
// falta e descontado do valor a pagar na porta, nao creditado na carteira.
// A mensagem tem de dizer isso, senao o cliente pensa que paga o total cheio.
//
// 05/12/2026 (missão sons-bora-2026-12-05): o aviso leva o som 'bora_aviso' no aparelho que já
// tem a app nova (app_build gravado em client_push_tokens); os outros recebem o de sempre.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { exigirCallerOk, secretKey } from '../_shared/keys.ts'
import { canalESomAndroid, somAps } from '../_shared/sons.ts'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })
  // 16/10/2026: verificação própria de quem chama — servidor com a chave secreta (ou a legada confirmada
  // no Auth) ou utilizador com sessão válida. Antes esta função aceitava qualquer chamada. Ver _shared/keys.ts.
  const bloqueio = await exigirCallerOk(req, corsHeaders)
  if (bloqueio) return bloqueio

  const firebaseProjectId   = Deno.env.get('FIREBASE_PROJECT_ID')
  const firebaseServiceAcct = Deno.env.get('FIREBASE_SERVICE_ACCOUNT')
  const supabaseUrl         = Deno.env.get('SUPABASE_URL')!
  const serviceKey          = secretKey()!

  if (!firebaseProjectId || !firebaseServiceAcct) {
    return json({ ok: false, reason: 'firebase_not_configured' })
  }

  let orderId, unavailableCents
  try {
    const body = await req.json()
    orderId = String(body.order_id ?? '')
    unavailableCents = Number(body.unavailable_credit_cents ?? 0)
  } catch {
    return json({ ok: false, error: 'invalid_json' }, 400)
  }
  if (!orderId) return json({ ok: false, error: 'order_id required' }, 400)

  const supabase = createClient(supabaseUrl, serviceKey)

  const { data: order } = await supabase
    .from('orders')
    .select('id, user_id, vendor_name, payment_method')
    .eq('id', orderId)
    .maybeSingle()
  if (!order || !order.user_id) return json({ ok: false, reason: 'no_recipient' })

  const isCash = order.payment_method === 'cash'

  const { data: items } = await supabase
    .from('order_purchase_items_v2')
    .select('status')
    .eq('order_id', orderId)

  const counts = { purchased: 0, unavailable: 0, replaced: 0, added: 0 }
  for (const i of items ?? []) {
    if (counts[i.status] != null) counts[i.status]++
  }

  const vendorPart = order.vendor_name ? ` em ${order.vendor_name}` : ''
  let bodyText = `🛍 Compra concluída${vendorPart}. Estafeta a caminho!`
  if (counts.unavailable > 0) {
    const valor = (unavailableCents / 100).toFixed(2)
    const plural = counts.unavailable === 1 ? 'item indisponível' : 'itens indisponíveis'
    bodyText = isCash
      ? `🛍 ${counts.unavailable} ${plural} — €${valor} já descontados do total a pagar. Estafeta a caminho!`
      : `🛍 ${counts.unavailable} ${plural} — €${valor} creditados na carteira. Estafeta a caminho!`
  }

  // 07/12/2026 (missão acerto-compra-07-12, autorizo do Danilo e2e_log 25068): o
  // finalizar_talao_nao_parceiro novo faz a conta única da compra e grava o texto em
  // order_purchase_acerto.resumo ANTES de chamar esta função. Quando existe, é esse o texto
  // do aviso (diz o que faltou, o que mudou e se devolvemos ao saldo, cobramos no cartão ou
  // paga em dinheiro). Sem linha (pedido antigo), fica a mensagem de sempre acima.
  try {
    const { data: acerto } = await supabase
      .from('order_purchase_acerto')
      .select('resumo')
      .eq('order_id', orderId)
      .maybeSingle()
    const resumo = String(acerto?.resumo ?? '').trim()
    if (resumo) bodyText = `🛍 Compra concluída${vendorPart}. ${resumo} Estafeta a caminho!`
  } catch (_e) {
    // sem a conta final, segue com o texto antigo
  }

  const { data: tokens } = await supabase
    .from('client_push_tokens')
    .select('fcm_token, platform, app_build')
    .eq('user_id', order.user_id)
    .eq('active', true)

  const tokenList = tokens ?? []
  if (tokenList.length === 0) return json({ ok: true, sent: 0, reason: 'no_tokens' })

  let accessToken
  try {
    accessToken = await getFirebaseAccessToken(JSON.parse(firebaseServiceAcct))
  } catch (e) {
    return json({ ok: false, reason: 'firebase_auth_error' })
  }

  const fcmUrl = `https://fcm.googleapis.com/v1/projects/${firebaseProjectId}/messages:send`
  let sent = 0, cleaned = 0
  const results = await Promise.allSettled(tokenList.map(async (t) => {
    const payload = {
      message: {
        token: t.fcm_token,
        notification: { title: 'Compra finalizada ✅', body: bodyText },
        data: { type: 'purchase_finalized', order_id: orderId },
        android: { priority: 'high', notification: canalESomAndroid('aviso', t, { channel_id: 'bora_orders' }) },
        apns: { headers: { 'apns-priority': '10' }, payload: { aps: { sound: somAps('aviso', t, 'default'), badge: 1 } } },
      },
    }
    const r = await fetch(fcmUrl, { method: 'POST', headers: { 'Authorization': `Bearer ${accessToken}`, 'Content-Type': 'application/json' }, body: JSON.stringify(payload) })
    return { token: t.fcm_token, status: r.status, body: await r.json().catch(()=>({})) }
  }))
  for (const r of results) {
    if (r.status !== 'fulfilled') continue
    const { token, status, body: resp } = r.value
    if (status >= 200 && status < 300) { sent++; continue }
    const errCode = resp?.error?.details?.[0]?.errorCode ?? resp?.error?.status ?? ''
    if (['UNREGISTERED','INVALID_ARGUMENT','NOT_FOUND'].includes(errCode)) {
      try { await supabase.rpc('mark_token_failed', { p_table: 'client_push_tokens', p_token: token, p_reason: `fcm_${String(errCode).toLowerCase()}` }); cleaned++ } catch (_e) {}
    }
  }
  return json({ ok: true, sent, total: tokenList.length, cleaned })
})

function json(body, status = 200) { return new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } }) }

async function getFirebaseAccessToken(sa) {
  const now = Math.floor(Date.now() / 1000)
  const header  = { alg: 'RS256', typ: 'JWT' }
  const payload = { iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: 'https://oauth2.googleapis.com/token', exp: now + 3600, iat: now }
  const h = b64url(JSON.stringify(header)), p = b64url(JSON.stringify(payload))
  const si = `${h}.${p}`
  const pem = sa.private_key.replace(/\\n/g, '\n')
  const b64 = pem.replace('-----BEGIN PRIVATE KEY-----','').replace('-----END PRIVATE KEY-----','').replace(/\s+/g,'')
  const bin = atob(b64); const bytes = new Uint8Array(bin.length)
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i)
  const ck = await crypto.subtle.importKey('pkcs8', bytes, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign'])
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', ck, new TextEncoder().encode(si))
  const jwt = `${si}.${b64urlBytes(new Uint8Array(sig))}`
  const r = await fetch('https://oauth2.googleapis.com/token', { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: jwt }) })
  const d = await r.json(); if (!d.access_token) throw new Error('token_failed'); return d.access_token
}
function b64url(s) { return btoa(unescape(encodeURIComponent(s))).replace(/\+/g,'-').replace(/\//g,'_').replace(/=/g,'') }
function b64urlBytes(b) { return btoa(String.fromCharCode(...b)).replace(/\+/g,'-').replace(/\//g,'_').replace(/=/g,'') }
