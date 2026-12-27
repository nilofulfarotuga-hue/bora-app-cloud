// @ts-nocheck
// v42 (27/12/2026, pedido do Danilo): pedido agendado de restaurante fica guardado e só toca perto da hora
//   (pedido_agendado_guardado, 60 min antes da entrega). Se a pergunta falhar, toca (melhor cedo do que nunca).
// v41 (20/12/2026, missão fecho-20-12): pedido novo por pagar (cartão/MB WAY sem paid/authorized) não toca na loja:
//   devolve {ok:false, reason:'aguarda_pagamento'}. Dinheiro toca logo. Resto igual à v40.
// v30 (07/12/2026, missão fecho-tudo-2026-12-07, bloco E2): a chamada da loja toca SÓ nos
//   aparelhos da loja. Caso: o telemóvel do Danilo entrou a 28/10 com a conta do dono da
//   Boom! Burger e ficou inscrito; a 07/12 tocava a chamada do parceiro. Agora os destinos são
//   os aparelhos ativos das contas da loja — as DUAS colunas de dono (user_ e user_id) e a
//   equipa ativa com permissão de pedidos (restaurant_members, com feature_equipa_lojas ligado).
//   O token antigo restaurants.fcm_token só serve de recurso se não estiver ativo noutra conta.
//   No servidor, o gatilho trg_push_token_um_dono desliga o aparelho das contas antigas quando
//   outra conta entra nele (migração 20261207212736). O resto: igual à v29.
// v29 (05/12/2026, missão sons-bora-2026-12-05): cada aviso ao parceiro leva o som do Bora
//   (tabela em _shared/sons.ts) no iPhone que já tem a app nova (app_build gravado). Quem não
//   tem app_build recebe o 'bora_alert.wav' de sempre. No Android o aviso continua data-only:
//   é a app que escolhe o canal pelo `type`. Pedido novo (e reaviso): alerta crítico do iPhone
//   só com o interruptor ios_alerta_critico_ativo ligado. Quem recebe e o resto: igual à v28.
// v28 (03/12/2026, missão pedido-agendado-pronto-2026-12-03): no aviso de pedido novo de um
//   pedido AGENDADO, o texto leva as duas horas — "Entrega ao cliente às 20:00 · Ter PRONTO às
//   19:45". A hora de pronto vem de pedido_agendado_pronto_em (a mesma que chama o estafeta);
//   se a função ainda não existir no servidor, faz a mesma conta aqui.
//   Ponto de partida: a v27 que estava no ar (o repo tinha ficado na v24).
// v27 (17/11/2026, Claude.ai): iPhone recebe 'apns-collapse-id' = id do pedido, para o reaviso de
//   20 em 20 s (cron parceiro-reaviso-pedido-por-aceitar) substituir o aviso anterior em vez de
//   empilhar 40 avisos iguais — cada um volta a tocar.
// v26 (17/11/2026, Claude.ai — caso Farmácia da Sé): o aviso de pedido novo vai para TODOS os
//   telemóveis ativos da loja (partner_push_tokens ativos), não só para o último que abriu a app.
//   Causa: a Sé tem 2 iPhones na mesma conta; a v25 mandava só ao mais recente e o outro
//   só via o pedido ao desbloquear e abrir a app.
// v24 (04/10/2026, agente parceiro):
//  - iPhone: o aviso de pedido novo passa a ser um ALERTA com som (apns-push-type
//    alert, prioridade 10, time-sensitive).
//  - Android: continua data-only (a app toca o som em ciclo até alguém aceitar),
//    prioridade alta, ttl 10 min.
//  - Quem pode pedir: chave de serviço, admin, dono da loja, ou o cliente do pedido
//    daquela loja.
//  - Aceita customTitle/customBody (reservas) e restaurant_id/title/body.
// v21 fix: partner_push_tokens usa 'partner_id' nao 'user_id'
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { secretKey } from '../_shared/keys.ts'
import { chamadaDoServidor, respostaAoPing, tokenBearer, utilizadorDoPedido } from '../_shared/chaves.ts'
import { alertaCriticoAtivo, somAps, somDoAvisoAoParceiro, type Aparelho, type Som } from '../_shared/sons.ts'
import { contasDaLojaParaChamar, tokenEstaNoutraConta } from '../_shared/contas_da_loja.ts'
import { lojaPodeSerAvisada } from '../_shared/pagamento_loja.ts'

// v29: kinds que chegam aqui e que a tabela de _shared/sons.ts ainda não conhece.
// 'personalizado_novo' é um pedido novo à loja (irmão de 'impressao_nova'); a app já o trata assim.
const SOM_LOCAL: Record<string, Som> = { personalizado_novo: 'chamada_parceiro' }
const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}
const json = (body, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })

// v28: hora de Lisboa "20:00".
const horaLisboa = (d: Date) =>
  d.toLocaleTimeString('pt-PT', { timeZone: 'Europe/Lisbon', hour: '2-digit', minute: '2-digit', hour12: false })

// v28: a mesma conta de pedido_agendado_pronto_em, só para quando a função não responde.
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
  console.log('[notify-partner] v41 INVOKED')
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

  // v41 (20/12/2026, missão fecho-20-12, bloco 1): a loja só recebe o pedido novo DEPOIS de a Stripe aprovar o
  // pagamento (a dinheiro continua como estava). O order_store.dart chama isto logo ao criar pedidos a cartão/MB WAY.
  if (kind === 'new_order' && order && !lojaPodeSerAvisada(order)) {
    console.log('[notify-partner] v41 pedido por pagar, não avisa a loja:', order.id, order.payment_method, order.payment_status)
    return json({ ok: false, reason: 'aguarda_pagamento' })
  }

  // v42: agendado guardado — o partner_reavisar_pedidos_por_aceitar toca sozinho quando chega a hora.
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
  // v30: as contas da loja (dono pelas duas colunas + equipa ativa com pedidos).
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
    // v30: o token antigo só se o aparelho não estiver agora noutra conta.
    if (destinos.length === 0 && !(await tokenEstaNoutraConta(supabase, restaurant.fcm_token, contasDaLoja))) {
      // v29: token antigo da loja = app antiga, salvo se o mesmo token tiver app_build gravado.
      const { data: ap } = await supabase.from('partner_push_tokens')
        .select('platform, app_build').eq('fcm_token', restaurant.fcm_token).not('app_build', 'is', null).limit(1)
      destinos.push({ token: restaurant.fcm_token, rowId: null, aparelho: ap?.[0] ?? null })
    }
  }
  if (destinos.length === 0) {
    console.log('[notify-partner] v30 no fcm token found for restaurant', restaurantId)
    return json({ ok: false, reason: 'no_fcm_token' })
  }
  let accessToken: string
  try { accessToken = await getFirebaseAccessToken(JSON.parse(firebaseServiceAcct)) }
  catch (e) {
    return json({ ok: false, reason: 'firebase_auth_error' })
  }

  const isNew = kind === 'new_order'
  // v29: o som deste aviso e, só no pedido novo, o alerta crítico (interruptor, nasce desligado).
  const som: Som = SOM_LOCAL[String(kind)] ?? somDoAvisoAoParceiro(kind)
  const critico = isNew && await alertaCriticoAtivo(supabase)

  // v28: pedido agendado — as duas horas no aviso.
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
        console.error(`[notify-partner] v30 FCM error: ${JSON.stringify(fcmBody)}`)
        const errorCode = fcmBody?.error?.details?.[0]?.errorCode ?? ''
        if (errorCode === 'UNREGISTERED' || errorCode === 'INVALID_ARGUMENT') {
          if (d.rowId) await supabase.from('partner_push_tokens').update({ active: false }).eq('id', d.rowId)
          else await supabase.from('restaurants').update({ fcm_token: null }).eq('id', restaurantId)
        }
        return false
      }
      return true
    } catch (e) {
      console.error('[notify-partner] v30 FCM fetch failed', String(e))
      return false
    }
  }
  const resultados = await Promise.all(destinos.map(enviarPara))
  const enviados = resultados.filter(Boolean).length
  console.log(`[notify-partner] v30 FCM sent ok ${enviados}/${destinos.length}`)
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
