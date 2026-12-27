// @ts-nocheck
// v41 (20/12/2026, missão fecho-20-12): pedido novo por pagar (cartão/MB WAY sem paid/authorized) não toca na loja:
//   devolve {ok:false, reason:'aguarda_pagamento'}. Dinheiro toca logo. Resto igual à v40 (v30 no código).
// v30 (07/12/2026): a chamada da loja toca SÓ nos aparelhos da loja (donos user_/user_id + equipa ativa com pedidos).
// v29: som do Bora por aviso. v28: pedido agendado leva as duas horas. v27: apns-collapse-id. v26: todos os telemóveis da loja.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { secretKey } from '../_shared/keys.ts'
import { chamadaDoServidor, respostaAoPing, tokenBearer, utilizadorDoPedido } from '../_shared/chaves.ts'
import { alertaCriticoAtivo, somAps, somDoAvisoAoParceiro, type Aparelho, type Som } from '../_shared/sons.ts'
import { contasDaLojaParaChamar, tokenEstaNoutraConta } from '../_shared/contas_da_loja.ts'
import { lojaPodeSerAvisada } from '../_shared/pagamento_loja.ts'

const SOM_LOCAL: Record<string, Som> = { personalizado_novo: 'chamada_parceiro' }
const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}
const json = (body, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })

const horaLisboa = (d: Date) =>
  d.toLocaleTimeString('pt-PT', { timeZone: 'Europe/Lisbon', hour: '2-digit', minute: '2-digit', hour12: false })

function prontoAgendadoLocal(order): Date | null {
  if (!order?.scheduled_for) return null
  if (order.ready_at_promised) return new Date(order.ready_at_promised)
  const km = Number(order.distance_km ?? 0)
  const viagem = km > 0 ? Math.min(Math.max(Math.ceil((Math.round(km * 1000) * 2) / 1000), 3), 60) : 10
  const bruto = new Date(order.scheduled_for).getTime() / 1000 - (viagem + 10) * 60
  return new Date(Math.round(bruto / 300) * 300 * 1000)
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })
  const firebaseProjectId = Deno.env.get('FIREBASE_PROJECT_ID')
  const firebaseServiceAcct = Deno.env.get('FIREBASE_SERVICE_ACCOUNT')
  const supabaseUrl = Deno.env.get('SUPABASE_URL')!
  const serviceKey = secretKey()!
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY') ?? ''
  console.log('[notify-partner] v42 INVOKED')
  const servidor = await chamadaDoServidor(req)
  if (servidor) {
    const pong = await respostaAoPing(req, corsHeaders)
    if (pong) return pong
  }
  let restaurantId, orderId, items, total, customerName, kind, customTitle, customBody
  try {
    const body = await req.json()
    restaurantId = body.restaurantId ?? body.restaurant_id
    orderId = body.orderId ?? body.order_id ?? ''
    items = body.items ?? 'Novo pedido'
    total = Number(body.total ?? 0)
    customerName = body.customerName ?? ''
    kind = body.kind ?? 'new_order'
    customTitle = body.customTitle ?? body.title ?? null
    customBody = body.customBody ?? body.body ?? null
  } catch (e) {
    return json({ ok: false, error: 'Invalid JSON body' }, 400)
  }
  if (!restaurantId || (!orderId && kind === 'new_order')) {
    return json({ ok: false, error: 'restaurantId and orderId are required' }, 400)
  }
  const supabase = createClient(supabaseUrl, serviceKey)

  const token = tokenBearer(req)
  const { data: restaurant } = await supabase.from('restaurants')
    .select('fcm_token, name, user_, user_id').eq('id', restaurantId).maybeSingle()
  if (!restaurant) return json({ ok: false, reason: 'restaurant_not_found' })
  let autorizado = servidor
  let order = null
  if (orderId) {
    const { data } = await supabase.from('orders')
      .select('id, user_id, restaurant_id, customer_name, price, scheduled_for, ready_at_promised, distance_km, payment_method, payment_status')
      .eq('id', String(orderId)).maybeSingle()
    order = data
  }
  if (!autorizado && token) {
    const u = await utilizadorDoPedido(req)
    const uid = u?.id ?? null
    if (uid) {
      if (uid === restaurant.user_ || uid === restaurant.user_id) autorizado = true
      else if (order && order.restaurant_id === restaurantId && order.user_id === uid) autorizado = true
      else {
        try {
          const uc = createClient(supabaseUrl, anonKey, { global: { headers: { Authorization: `Bearer ${token}` } } })
          const { data: isAdmin } = await uc.rpc('is_admin')
          autorizado = isAdmin === true
        } catch (_) { /* fica recusado */ }
      }
    }
  }
  if (!autorizado) return json({ ok: false, reason: 'forbidden' }, 403)

  // v41 (bloco 1, fecho-20-12): a loja só recebe o pedido novo DEPOIS de a Stripe aprovar o pagamento (dinheiro toca logo).
  if (kind === 'new_order' && order && !lojaPodeSerAvisada(order)) {
    console.log('[notify-partner] v41 pedido por pagar, não avisa a loja:', order.id, order.payment_method, order.payment_status)
    return json({ ok: false, reason: 'aguarda_pagamento' })
  }

  // v42 (27/12/2026, pedido do Danilo): agendado de restaurante fica guardado e só toca perto da hora
  // (o partner_reavisar_pedidos_por_aceitar toca sozinho quando chega). Se a pergunta falhar, toca.
  if (kind === 'new_order' && order?.scheduled_for) {
    const { data: guardado, error } = await supabase.rpc('pedido_agendado_guardado', { p_order_id: String(orderId) })
    if (!error && guardado === true) {
      console.log('[notify-partner] v42 agendado guardado, ainda não toca:', order.id, order.scheduled_for)
      return json({ ok: false, reason: 'agendado_guardado' })
    }
  }

  if (!firebaseProjectId || !firebaseServiceAcct) {
    return json({ ok: false, reason: 'firebase_not_configured' })
  }
  if (order) {
    if (order.price != null) total = Number(order.price)
    if (!customerName && order.customer_name) customerName = order.customer_name
  }

  const destinos: { token: string; rowId: string | null; aparelho: Aparelho | null }[] = []
  const vistos = new Set<string>()
  const contasDaLoja = await contasDaLojaParaChamar(supabase, restaurantId, restaurant)
  if (contasDaLoja.length > 0) {
    const { data: pushRows } = await supabase.from('partner_push_tokens')
      .select('id, fcm_token, platform, app_build').in('partner_id', contasDaLoja).eq('active', true)
      .order('last_used_at', { ascending: false }).limit(20)
    for (const r of pushRows ?? []) {
      const t = String(r.fcm_token ?? '')
      if (t && !vistos.has(t)) { vistos.add(t); destinos.push({ token: t, rowId: r.id as string, aparelho: r }) }
    }
  }
  if (restaurant?.fcm_token && !vistos.has(restaurant.fcm_token)) {
    if (destinos.length === 0 && !(await tokenEstaNoutraConta(supabase, restaurant.fcm_token, contasDaLoja))) {
      const { data: ap } = await supabase.from('partner_push_tokens')
        .select('platform, app_build').eq('fcm_token', restaurant.fcm_token).not('app_build', 'is', null).limit(1)
      destinos.push({ token: restaurant.fcm_token, rowId: null, aparelho: ap?.[0] ?? null })
    }
  }
  if (destinos.length === 0) {
    console.log('[notify-partner] v41 no fcm token found for restaurant', restaurantId)
    return json({ ok: false, reason: 'no_fcm_token' })
  }
  let accessToken: string
  try { accessToken = await getFirebaseAccessToken(JSON.parse(firebaseServiceAcct)) }
  catch (e) {
    return json({ ok: false, reason: 'firebase_auth_error' })
  }

  const isNew = kind === 'new_order'
  const som: Som = SOM_LOCAL[String(kind)] ?? somDoAvisoAoParceiro(kind)
  const critico = isNew && await alertaCriticoAtivo(supabase)

  let horasAgendado = ''
  if (isNew && order?.scheduled_for) {
    let pronto: Date | null = null
    try {
      const { data: p, error } = await supabase.rpc('pedido_agendado_pronto_em', { p_order_id: String(orderId) })
      if (!error && p) pronto = new Date(p)
    } catch (_) { /* usa a conta local */ }
    pronto = pronto ?? prontoAgendadoLocal(order)
    const entrega = horaLisboa(new Date(order.scheduled_for))
    horasAgendado = pronto
      ? ` · Entrega ao cliente às ${entrega} · Ter PRONTO às ${horaLisboa(pronto)}`
      : ` · Entrega ao cliente às ${entrega}`
  }

  const title = customTitle ?? (isNew ? 'Novo pedido!' : 'Atualização de pedido')
  const bodyTxt = customBody ?? (isNew
    ? `${customerName ? customerName + ' · ' : ''}€${total.toFixed(2).replace('.', ',')}${horasAgendado} — toca para aceitar`
    : String(items ?? ''))

  const apnsHeaders: Record<string, string> = { 'apns-priority': '10', 'apns-push-type': 'alert' }
  if (isNew && orderId) apnsHeaders['apns-collapse-id'] = ('pedido-' + String(orderId)).slice(0, 64)

  const fcmUrl = `https://fcm.googleapis.com/v1/projects/${firebaseProjectId}/messages:send`
  const enviarPara = async (d: { token: string; rowId: string | null; aparelho: Aparelho | null }) => {
    const message = {
      message: {
        token: d.token,
        data: {
          orderId: String(orderId ?? ''), type: kind,
          restaurantId: String(restaurantId),
          items: String(items), total: total.toFixed(2),
          customerName: String(customerName),
          title: String(title), body: String(bodyTxt),
        },
        android: { priority: 'high', ttl: '600s' },
        apns: {
          headers: apnsHeaders,
          payload: {
            aps: {
              alert: { title: String(title), body: String(bodyTxt) },
              sound: somAps(som, d.aparelho, 'bora_alert.wav', { critico }),
              'interruption-level': 'time-sensitive',
              'content-available': 1,
            },
          },
        },
      },
    }
    try {
      const fcmRes = await fetch(fcmUrl, {
        method: 'POST',
        headers: { 'Authorization': `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
        body: JSON.stringify(message),
      })
      const fcmBody = await fcmRes.json().catch(() => ({}))
      if (!fcmRes.ok) {
        console.error(`[notify-partner] v41 FCM error: ${JSON.stringify(fcmBody)}`)
        const errorCode = fcmBody?.error?.details?.[0]?.errorCode ?? ''
        if (errorCode === 'UNREGISTERED' || errorCode === 'INVALID_ARGUMENT') {
          if (d.rowId) await supabase.from('partner_push_tokens').update({ active: false }).eq('id', d.rowId)
          else await supabase.from('restaurants').update({ fcm_token: null }).eq('id', restaurantId)
        }
        return false
      }
      return true
    } catch (e) {
      console.error('[notify-partner] v41 FCM fetch failed', String(e))
      return false
    }
  }
  const resultados = await Promise.all(destinos.map(enviarPara))
  const enviados = resultados.filter(Boolean).length
  console.log(`[notify-partner] v41 FCM sent ok ${enviados}/${destinos.length}`)
  if (enviados === 0) return json({ ok: false, reason: 'fcm_error', destinos: destinos.length })
  return json({ ok: true, enviados, destinos: destinos.length })
})
async function getFirebaseAccessToken(serviceAccount: any): Promise<string> {
  const now = Math.floor(Date.now() / 1000)
  const header = { alg: 'RS256', typ: 'JWT' }
  const payload = {
    iss: serviceAccount.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    exp: now + 3600, iat: now,
  }
  const encodedHeader = b64url(JSON.stringify(header))
  const encodedPayload = b64url(JSON.stringify(payload))
  const signingInput = `${encodedHeader}.${encodedPayload}`
  const pemBody = serviceAccount.private_key.replace(/-----BEGIN PRIVATE KEY-----/g, '').replace(/-----END PRIVATE KEY-----/g, '').replace(/\s/g, '')
  const keyBytes = Uint8Array.from(atob(pemBody), (c) => c.charCodeAt(0))
  const cryptoKey = await crypto.subtle.importKey('pkcs8', keyBytes, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign'])
  const sigBuffer = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', cryptoKey, new TextEncoder().encode(signingInput))
  const signature = b64urlBytes(new Uint8Array(sigBuffer))
  const jwt = `${signingInput}.${signature}`
  const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: jwt }),
  })
  const tokenData = await tokenRes.json()
  if (!tokenData.access_token) throw new Error(`Google token exchange failed: ${JSON.stringify(tokenData)}`)
  return tokenData.access_token
}
function b64url(str: string): string {
  return btoa(unescape(encodeURIComponent(str))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '')
}
function b64urlBytes(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '')
}
