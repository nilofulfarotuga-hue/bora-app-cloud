// @ts-nocheck
// supabase/functions/notify-client/index.ts  v23
//
// v23 (24/12/2026, missão seguir-so-apos-compra, regra do Danilo): em loja NÃO parceira em que
//   o estafeta faz a compra (restaurant / storeShopping), o cliente só fica a saber do estafeta
//   depois de a compra estar finalizada (orders.is_purchase_finalized). O push automático de
//   'driverAccepted' ("Estafeta a caminho…") NÃO sai nesses pedidos: o cliente continua a ver
//   "Em preparação" e o aviso seguinte é o de 'pickedUp' (já depois da compra). Parceiros,
//   Favores, takeaway e entrega própria: iguais. Espelho de OrderModel.clientCanSeeDriver e de
//   public.cliente_ve_estafeta(). Também com título e corpo explícitos (aviso da fila).
//
// v22 (05/12/2026, missão sons-bora-2026-12-05): cada aviso ao cliente leva o som do Bora
//   (tabela em _shared/sons.ts): entregue = 'bora_ja_esta', cancelado = 'bora_cancelado', o
//   resto = 'bora_aviso'. Só para o aparelho que já tem a app nova (app_build gravado em
//   client_push_tokens); quem não tem recebe o canal e o som de sempre. O toque da aprovação
//   do Favor (ring) fica como estava. Quem recebe e a ordem: iguais à v21.
//
// Sends a FCM push to the CLIENT.
// Supports order lifecycle, reservation status AND appointment status.
//
// v21 (2026-09-08): BUG DE FAMILIA CONHECIDA. A funcao lia o telemovel do cliente
//   SO em users.fcm_token. Medido na producao a 08/09: apenas 4 de 79 clientes tem
//   esse campo preenchido, enquanto 23 tem telemovel activo em client_push_tokens
//   — ou seja 19 clientes com a app instalada nunca recebiam "pedido aceite",
//   "a caminho" ou "entregue": a funcao devolvia no_fcm_token em silencio.
//   E exactamente o mesmo bug ja corrigido no notify-driver a 16/08 (drivers.id vs
//   drivers.user_id / driver_push_tokens).
//   CORRECCAO ADITIVA: users.fcm_token continua a ser lido primeiro (retrocompat
//   total); client_push_tokens entra como fonte adicional. Envia para todos os
//   aparelhos activos do cliente. Token morto (UNREGISTERED/INVALID_ARGUMENT) e
//   desligado na origem certa. Nada mais foi tocado.
// v18 (2026-07-28): pass-through de data.type.
// v15: reservationId/reservation_status.
//
// Required Supabase secrets: FIREBASE_PROJECT_ID, FIREBASE_SERVICE_ACCOUNT

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { secretKey } from '../_shared/keys.ts'
import { exigirServidorOuUtilizador, respostaAoPing, type UtilizadorDoPedido } from '../_shared/chaves.ts'
import { canalESomAndroid, somAps, somDoAvisoAoCliente, type Aparelho } from '../_shared/sons.ts'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

const ADMIN_EMAILS = ['nilofulfarotuga@gmail.com', 'nilofulfaro@gmail.com']

/** O utilizador pode avisar este cliente? Ele próprio, admin, ou a loja / o estafeta do pedido dele. */
// deno-lint-ignore no-explicit-any
async function utilizadorPodeAvisar(supabase: any, u: UtilizadorDoPedido | null, clientId: string, orderId?: string): Promise<boolean> {
  if (!u) return false
  if (u.id === clientId) return true
  if (u.app_metadata?.role === 'admin' || ADMIN_EMAILS.includes(String(u.email ?? '').toLowerCase())) return true
  if (!orderId) return false
  const { data: o } = await supabase.from('orders')
    .select('user_id, restaurant_id, assigned_driver_id, driver_id').eq('id', String(orderId)).maybeSingle()
  if (!o || String(o.user_id) !== String(clientId)) return false
  const estafetas = [o.assigned_driver_id, o.driver_id].filter((x: unknown) => x != null && String(x) !== '').map(String)
  if (estafetas.length) {
    const { data: ds } = await supabase.from('drivers').select('id').in('id', estafetas).eq('user_id', u.id).limit(1)
    if (ds && ds.length) return true
    // contas antigas em que drivers.id = user_id
    if (estafetas.includes(u.id)) return true
  }
  if (o.restaurant_id) {
    const { data: r } = await supabase.from('restaurants').select('user_id, user_').eq('id', o.restaurant_id).maybeSingle()
    if (r && (r.user_id === u.id || r.user_ === u.id)) return true
  }
  return false
}

type OrderContext = {
  service_type: string | null
  vendor_name: string | null
  is_partner_store: boolean | null
  is_purchase_finalized: boolean | null
  takeaway_pickup_code: string | null
  takeaway_prep_minutes: number | null
  takeaway_is_curbside: boolean | null
  takeaway_curbside_info: string | null
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders })
  }
  // 16/10/2026 (chave nova): verify_jwt passa a false — quem chama tem de ser o servidor (chave secreta,
  // ou a legada confirmada no Auth) ou um utilizador com sessão válida. Ver _shared/keys.ts.
  const quem = await exigirServidorOuUtilizador(req, corsHeaders)
  if (quem.resposta) return quem.resposta
  const pong = await respostaAoPing(req, corsHeaders) // vigia diário das chaves (31/10/2026)
  if (pong) return pong

  const firebaseProjectId   = Deno.env.get('FIREBASE_PROJECT_ID')
  const firebaseServiceAcct = Deno.env.get('FIREBASE_SERVICE_ACCOUNT')
  const supabaseUrl         = Deno.env.get('SUPABASE_URL')!
  const serviceKey          = secretKey()!

  if (!firebaseProjectId || !firebaseServiceAcct) {
    console.warn('[notify-client] Firebase env vars not set — skipping push')
    return json({ ok: false, reason: 'firebase_not_configured' })
  }

  let payload: any
  try {
    payload = await req.json()
  } catch {
    return json({ ok: false, error: 'Invalid JSON body' }, 400)
  }

  // 31/10/2026 (chaves-varredura): refund, cancel-order-with-choice e execute-cancellation mandam
  // `user_id` (e o pedido em data.order_id) — davam SEMPRE 400 "clientId is required" e o cliente
  // nunca sabia do reembolso/cancelamento. Aceitam-se os dois nomes.
  const clientId       = (payload.clientId ?? payload.user_id ?? payload.userId) as string | undefined
  const orderId        = (payload.orderId ?? payload.order_id ?? payload.data?.order_id) as string | undefined
  const reservationId  = payload.reservationId as string | undefined
  const appointmentId  = payload.appointmentId as string | undefined
  const status         = payload.status        as string | undefined
  const kind           = payload.kind          as string | undefined
  const notifType      = payload.type          as string | undefined
  // M1 08/11/2026: { ring: true, ring_seconds } → canal de alarme das ofertas (bora_offers_alarm_v4,
  // som bora_alert) e o mesmo pedido de toque no payload de dados. Só para a aprovação do Favor.
  const tocar          = payload.ring === true || payload.ring === 'true'
  const tocarSegundos  = Math.min(600, Math.max(10, Number(payload.ring_seconds ?? 180) || 180))
  let title            = payload.title         as string | undefined
  let body             = payload.body          as string | undefined

  if (!clientId) {
    return json({ ok: false, error: 'clientId is required' }, 400)
  }

  const supabase = createClient(supabaseUrl, serviceKey)

  // 02/11/2026 (chaves-varredura) — FALHA FECHADA: qualquer conta com sessão mandava um aviso com
  // título e texto livres a QUALQUER cliente. Um utilizador (não o servidor) só avisa: a si próprio;
  // ou o cliente de um pedido em que é a loja ou o estafeta; ou se for admin.
  if (!quem.servidor && !(await utilizadorPodeAvisar(supabase, quem.utilizador, clientId, orderId))) {
    console.warn(`[notify-client] 403 utilizador=${quem.utilizador?.id} cliente=${clientId} pedido=${orderId ?? '-'}`)
    return json({ ok: false, error: 'forbidden' }, 403)
  }

  // DB query só para pushes de order (takeaway-aware). Skip para reserva/marcação.
  const isOrderPush = !notifType || notifType === 'order_status'
  let orderCtx: OrderContext | null = null
  if (orderId && isOrderPush) {
    const { data: orderRow, error: orderErr } = await supabase
      .from('orders')
      .select(
        'service_type, vendor_name, is_partner_store, is_purchase_finalized, ' +
        'takeaway_pickup_code, takeaway_prep_minutes, takeaway_is_curbside, takeaway_curbside_info'
      )
      .eq('id', orderId)
      .maybeSingle()

    if (orderErr) {
      console.error('[notify-client] order fetch error:', JSON.stringify(orderErr))
    } else if (orderRow) {
      orderCtx = orderRow as OrderContext
    }
  }

  // Mensagem automática via status — só para o fluxo de order (o delivery de sempre).
  // v23 (24/12/2026): não parceiro com a compra por fazer → o cliente ainda não "tem" estafeta.
  // Vale para qualquer aviso de 'driverAccepted', mesmo com título/corpo explícitos (ex.: o da
  // fila "O seu pedido já tem estafeta"). Sem a linha do pedido lida, fecha-se (não se arrisca).
  if (isOrderPush && status === 'driverAccepted' && !clienteVeEstafeta(orderCtx)) {
    console.log(`[notify-client v23] driverAccepted escondido ate a compra: pedido=${orderId} cliente=${clientId}`)
    return json({ ok: true, enviados: 0, falhados: 0, skipped: 'estafeta_escondido_ate_compra' })
  }

  if (isOrderPush && status && (!title || !body)) {
    const msg = statusMessage(
      status,
      orderCtx,
      payload.vendorName as string | undefined,
      payload.driverName as string | undefined,
      payload.etaMinutes as number | undefined,
      // 16/12/2026 entrega própria (Ovos Fulfaro): a loja entrega ela própria,
      // nunca "estafeta a caminho". Vem do gatilho fn_push_cliente_fase_pedido.
      payload.entregaPropria === true,
    )
    if (msg) {
      title = title ?? msg.title
      body  = body  ?? msg.body
    }
  }

  if (!title || !body) {
    return json({ ok: false, error: 'title/body or recognised status required' }, 400)
  }

  // ---- v21: duas fontes de token, users.fcm_token primeiro (retrocompat) ----
  const { data: user, error: userErr } = await supabase
    .from('users')
    .select('fcm_token, name')
    .eq('id', clientId)
    .maybeSingle()

  if (userErr) {
    console.error('[notify-client] DB error:', JSON.stringify(userErr))
    return json({ ok: false, reason: 'db_error' })
  }

  const alvos: { token: string; origem: 'users' | 'client_push_tokens'; aparelho?: Aparelho | null }[] = []
  if (user?.fcm_token) alvos.push({ token: user.fcm_token, origem: 'users' })

  const { data: extras, error: extrasErr } = await supabase
    .from('client_push_tokens')
    .select('fcm_token, platform, app_build')
    .eq('user_id', clientId)
    .eq('active', true)
  if (extrasErr) {
    console.error('[notify-client] client_push_tokens error:', JSON.stringify(extrasErr))
  }
  for (const e of extras ?? []) {
    // v22: o token antigo (users.fcm_token) é app antiga, salvo se o mesmo token estiver aqui
    // com app_build — nesse caso fica a saber-se que aparelho é, sem mudar a quem se envia.
    const jaEsta = e.fcm_token ? alvos.find((a) => a.token === e.fcm_token) : undefined
    if (jaEsta) { if (!jaEsta.aparelho) jaEsta.aparelho = e }
    else if (e.fcm_token) {
      alvos.push({ token: e.fcm_token, origem: 'client_push_tokens', aparelho: e })
    }
  }

  if (alvos.length === 0) {
    console.log(`[notify-client] No FCM token for client ${clientId} (users + client_push_tokens) — skipping`)
    return json({ ok: false, reason: 'no_fcm_token' })
  }

  let accessToken: string
  try {
    const serviceAccount = JSON.parse(firebaseServiceAcct)
    accessToken = await getFirebaseAccessToken(serviceAccount)
  } catch (e) {
    console.error('[notify-client] Failed to get Firebase access token:', e)
    return json({ ok: false, reason: 'firebase_auth_error' })
  }

  const fcmUrl = `https://fcm.googleapis.com/v1/projects/${firebaseProjectId}/messages:send`

  // Pass-through do type: appointment_status/reservation_status/order_status/custom.
  const dataPayload: Record<string, string> = {
    type: notifType ?? 'order_status',
    ...(orderId       ? { orderId:       String(orderId) }       : {}),
    ...(reservationId ? { reservationId: String(reservationId) } : {}),
    ...(appointmentId ? { appointmentId: String(appointmentId) } : {}),
    ...(status        ? { status:        String(status) }        : {}),
    ...(kind          ? { kind:          String(kind) }          : {}),
    // M1 08/11/2026: aprovação do preço do Favor — a app do cliente toca como as ofertas do
    // estafeta (IncomingJobAlert) durante ring_seconds.
    ...(tocar         ? { ring: 'true', ring_seconds: String(tocarSegundos) } : {}),
  }

  // v22: o som deste aviso (entregue, cancelado ou aviso).
  const som = somDoAvisoAoCliente(notifType, status, kind)

  let enviados = 0
  let falhados = 0
  let ultimoErro: unknown = null

  for (const alvo of alvos) {
    const message = {
      message: {
        token: alvo.token,
        notification: { title, body },
        data: dataPayload,
        android: {
          priority: 'high',
          notification: tocar
            ? { channel_id: 'bora_offers_alarm_v4', sound: 'bora_alert' }
            : canalESomAndroid(som, alvo.aparelho, { channel_id: 'bora_orders', sound: 'default' }),
        },
        apns: {
          headers: { 'apns-priority': '10' },
          payload: { aps: { sound: tocar ? 'default' : somAps(som, alvo.aparelho, 'default'), badge: 1, 'content-available': 1 } },
        },
      },
    }

    const fcmRes = await fetch(fcmUrl, {
      method:  'POST',
      headers: {
        'Authorization': `Bearer ${accessToken}`,
        'Content-Type':  'application/json',
      },
      body: JSON.stringify(message),
    })

    const fcmBody = await fcmRes.json().catch(() => ({}))

    if (fcmRes.ok) {
      enviados++
      continue
    }

    falhados++
    ultimoErro = fcmBody
    console.error(`[notify-client] FCM error ${fcmRes.status} (${alvo.origem}):`, JSON.stringify(fcmBody))
    const errorCode = fcmBody?.error?.details?.[0]?.errorCode ?? fcmBody?.error?.message ?? ''
    if (errorCode === 'UNREGISTERED' || errorCode === 'INVALID_ARGUMENT' || errorCode === 'NotRegistered') {
      // limpa o token morto na fonte certa
      if (alvo.origem === 'users') {
        console.log(`[notify-client] Clearing stale users.fcm_token for client ${clientId}`)
        await supabase.from('users').update({ fcm_token: null }).eq('id', clientId)
      } else {
        console.log(`[notify-client] Deactivating stale client_push_tokens row for client ${clientId}`)
        await supabase.from('client_push_tokens')
          .update({ active: false, last_fail_at: new Date().toISOString() })
          .eq('user_id', clientId).eq('fcm_token', alvo.token)
      }
    }
  }

  const logCtx = notifType === 'reservation_status' ? `reservation=${reservationId}`
              : notifType === 'appointment_status'  ? `appointment=${appointmentId}`
              : `status=${status}`
  console.log(`[notify-client v23] type=${dataPayload.type} client=${clientId} (${logCtx}) aparelhos=${alvos.length} enviados=${enviados} falhados=${falhados}`)

  if (enviados === 0) {
    return json({ ok: false, reason: 'fcm_error', detail: ultimoErro })
  }
  return json({ ok: true, enviados, falhados })
})

/** Regra única (24/12/2026): o cliente pode saber do estafeta? Falso em loja não parceira
 *  (restaurant/storeShopping) enquanto o estafeta não finalizar a compra. Sem contexto do
 *  pedido (linha não lida) responde falso: só é consultado para 'driverAccepted' e aí o
 *  seguro é não avisar. */
function clienteVeEstafeta(orderCtx: OrderContext | null): boolean {
  if (!orderCtx) return false
  const compraDoEstafeta = orderCtx.is_partner_store !== true &&
    (orderCtx.service_type === 'restaurant' || orderCtx.service_type === 'storeShopping')
  return !(compraDoEstafeta && orderCtx.is_purchase_finalized !== true)
}

function statusMessage(
  status: string,
  orderCtx: OrderContext | null,
  vendorNamePayload?: string,
  driverName?: string,
  etaMinutes?: number,
  entregaPropria = false,
): { title: string; body: string } | null {
  const isTakeaway = orderCtx?.service_type === 'takeaway'
  const vendor = (orderCtx?.vendor_name ?? vendorNamePayload ?? '').trim()
  // Entrega própria (16/12/2026): o dono da loja leva o pedido; sem estafeta no texto.
  if (entregaPropria) {
    // Assina Bora, sem o nome de quem entrega (adendo do Danilo 16/12/2026 11:13).
    const produto = /ovo/i.test(vendor) ? 'ovos' : (vendor || 'a loja')
    switch (status) {
      case 'onTheWay':
        return { title: 'Bora', body: `A tua encomenda de ${produto} está a caminho.` }
      case 'delivered':
        return { title: 'Bora', body: `A tua encomenda de ${produto} foi entregue. Obrigado!` }
      case 'callingDriver':
      case 'driverAccepted':
      case 'pickedUp':
        return null
    }
  }
  const driver = (driverName ?? '').trim()
  const pickupCode = (orderCtx?.takeaway_pickup_code ?? '').trim()
  const prepMin = orderCtx?.takeaway_prep_minutes ?? 0
  const isCurbside = orderCtx?.takeaway_is_curbside === true

  switch (status) {
    case 'preparing':
      if (isTakeaway) {
        return {
          title: '📦 Pedido aceite',
          body: prepMin > 0
            ? (vendor ? `${vendor} a preparar — pronto em ${prepMin} min` : `Pedido aceite — pronto em ${prepMin} min`)
            : (vendor ? `${vendor} está a preparar o seu pedido` : 'O parceiro está a preparar o seu pedido'),
        }
      }
      return {
        title: 'Pedido aceite',
        body: vendor ? `👨‍🍳 ${vendor} está a preparar o seu pedido` : '👨‍🍳 O restaurante está a preparar o seu pedido',
      }
    case 'readyForPickup':
      return {
        title: '🎉 Pedido pronto!',
        body: pickupCode
          ? (isCurbside ? `Código ${pickupCode}. Aguarde no carro.` : `Código ${pickupCode}. Apresente no balcão.`)
          : (isCurbside ? 'O seu pedido está pronto — aguarde no carro.' : 'O seu pedido está pronto — apresente-se no balcão.'),
      }
    case 'callingDriver':
      return { title: 'À procura de estafeta', body: '🛵 A procurar o melhor estafeta para o seu pedido…' }
    case 'driverAccepted':
      return { title: 'Estafeta a caminho do restaurante', body: driver ? `✅ ${driver} aceitou o seu pedido` : '✅ Um estafeta aceitou o seu pedido' }
    case 'pickedUp':
      return { title: 'Pedido recolhido', body: '📦 O seu pedido foi recolhido e está a caminho' }
    case 'onTheWay':
      return { title: 'A caminho!', body: etaMinutes && etaMinutes > 0 ? `🛵 A caminho! Chega em ~${etaMinutes} min` : '🛵 O seu pedido está a caminho' }
    case 'delivered':
      if (isTakeaway) {
        return { title: 'Obrigado pela visita! ✨', body: vendor ? `Obrigado pela visita a ${vendor}. Avalie o pedido na app.` : 'Obrigado pelo seu pedido. Avalie a sua experiência na app.' }
      }
      return { title: 'Entregue 🎉', body: 'Como foi a sua experiência? Avalie o pedido e ajude outros clientes.' }
    default:
      return null
  }
}

function json(obj: any, status = 200): Response {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  })
}

async function getFirebaseAccessToken(serviceAccount: any): Promise<string> {
  const now = Math.floor(Date.now() / 1000)
  const header     = { alg: 'RS256', typ: 'JWT' }
  const payloadJwt = {
    iss:   serviceAccount.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud:   'https://oauth2.googleapis.com/token',
    exp:   now + 3600,
    iat:   now,
  }
  const encodedHeader  = b64url(JSON.stringify(header))
  const encodedPayload = b64url(JSON.stringify(payloadJwt))
  const signingInput   = `${encodedHeader}.${encodedPayload}`
  const pemBody = serviceAccount.private_key
    .replace(/-----BEGIN PRIVATE KEY-----/g, '')
    .replace(/-----END PRIVATE KEY-----/g, '')
    .replace(/\s/g, '')
  const keyBytes  = Uint8Array.from(atob(pemBody), (c) => c.charCodeAt(0))
  const cryptoKey = await crypto.subtle.importKey(
    'pkcs8', keyBytes,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false, ['sign'],
  )
  const sigBuffer = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5', cryptoKey, new TextEncoder().encode(signingInput),
  )
  const signature = b64urlBytes(new Uint8Array(sigBuffer))
  const jwt = `${signingInput}.${signature}`
  const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
    method:  'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion:  jwt,
    }),
  })
  const tokenData = await tokenRes.json()
  if (!tokenData.access_token) {
    throw new Error(`Google token exchange failed: ${JSON.stringify(tokenData)}`)
  }
  return tokenData.access_token
}

function b64url(str: string): string {
  return btoa(unescape(encodeURIComponent(str)))
    .replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '')
}
function b64urlBytes(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes))
    .replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '')
}
