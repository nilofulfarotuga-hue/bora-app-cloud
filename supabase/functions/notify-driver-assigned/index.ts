// @ts-nocheck
// supabase/functions/notify-driver-assigned/index.ts
//
// v1 (2026-09-16, missão estafeta-web-2026-09-16 · BLOCO 4) — aviso DATA-ONLY ao
// estafeta quando lhe passam / reservam / retiram um pedido, ou quando o sistema o
// põe desligado por falta de sinal.
//
// Padrão: notify-partner v21 e notify-service-provider v3 — SEM bloco `notification`
// (o handler Flutter monta a notificação local no canal `bora_orders_urgent_v3`),
// FCM HTTP v1 com OAuth2 da service account.
//
// Diferença para o notify-driver (que só serve OFERTAS e exige current_driver_offer_id):
//   • envia para TODOS os aparelhos do estafeta: drivers.fcm_token +
//     driver_push_tokens (active) + provider_push_tokens (role=driver, active),
//     incluindo tokens WEB (platform web_*) com bloco `webpush`;
//   • valida que o pedido é mesmo dele:
//       order_reassigned  → orders.assigned_driver_id = driverId
//       order_preassigned → orders.preassigned_driver_id = driverId
//       order_unassigned  → sem validação (o pedido já não é dele)
//       driver_offline    → sem pedido
//       driver_wake       → sem pedido (24/10/2026: ligado mas sem sinal — o
//                           banco chama-o aos 10 min, de 30 em 30 min até 6 h,
//                           depois de 6 em 6 h; o painel tem "Enviar aviso agora")
//   • identidade: driverId é o user_id (regra fixada a 16/08); aceita drivers.id
//     por compatibilidade e resolve para user_id.
//
// Auth: verify_jwt=true (a plataforma valida a assinatura do JWT) + a função
// descodifica o payload e exige role='service_role' — o MESMO padrão do
// notify-admin-urgent v15. (Comparar a chave byte a byte com o env
// SUPABASE_SERVICE_ROLE_KEY dá 403 falso: a chave do vault é um JWT válido mas
// não é idêntica ao env injectado — medido a 16/09.) É chamado pelo banco via
// pg_net: admin_reassign_order, admin_release_order_driver,
// expire_stale_driver_presence.
//
// Secrets (já existem): FIREBASE_PROJECT_ID, FIREBASE_SERVICE_ACCOUNT,
// SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY.
//
// v2 (2026-12-05, missão sons-bora) — cada aviso com o seu som (_shared/sons.ts,
// `somDoAvisoAoEstafeta`) nos aparelhos com a app nova (com `app_build`); quem tem a
// app antiga recebe o aviso de sempre, igual byte a byte. Dois tipos novos:
//   • order_ready  → "Pedido pronto na <loja>" (som `pronto`); só segue se o pedido
//                    estiver atribuído a este estafeta;
//   • tip_received → "Recebeste uma gorjeta de X €" (som `gorjeta`); pedido opcional.
// Os dois vão como notificação normal (bloco `notification` no Android, sem ciclo):
// a app antiga não conhece estes tipos e só assim os mostra.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { chamadaDoServidor, respostaAoPing } from '../_shared/chaves.ts'
import { secretKey } from '../_shared/keys.ts'
import { canalESomAndroid, nomeDoSom, somAps, somDoAvisoAoEstafeta, temSonsNovos } from '../_shared/sons.ts'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const TYPES = new Set(['order_reassigned', 'order_preassigned', 'order_unassigned', 'driver_offline', 'driver_wake', 'order_ready', 'tip_received'])
// Avisos sem pedido: não exigem orderId e abrem o ecrã do estafeta.
const SEM_PEDIDO = new Set(['driver_offline', 'driver_wake', 'tip_received'])
const WEB_URL = 'https://bora-app-web.pages.dev'

function json(status: number, body: unknown) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  })
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })

  const firebaseProjectId   = Deno.env.get('FIREBASE_PROJECT_ID')
  const firebaseServiceAcct = Deno.env.get('FIREBASE_SERVICE_ACCOUNT')
  const supabaseUrl         = Deno.env.get('SUPABASE_URL')!
  const serviceKey          = secretKey()!

  // ── Auth interna: só o servidor (banco via pg_net). 31/10/2026 (chaves-varredura): regra da
  //    casa (_shared/chaves.ts) — a service_role legada passa confirmada no Auth; sem ler o JWT à mão.
  if (!(await chamadaDoServidor(req))) {
    console.warn('[notify-driver-assigned] 403 — quem chama não é o servidor')
    return json(403, { ok: false, error: 'forbidden' })
  }
  const pong = await respostaAoPing(req, corsHeaders)
  if (pong) return pong

  if (!firebaseProjectId || !firebaseServiceAcct) {
    console.warn('[notify-driver-assigned] Firebase env vars em falta — no-op')
    return json(200, { ok: false, reason: 'firebase_not_configured' })
  }

  let driverId: string, orderId: string | null, type: string, title: string, bodyText: string
  try {
    const body = await req.json()
    driverId = String(body.driverId ?? body.driver_id ?? '')
    orderId  = body.orderId ?? body.order_id ?? null
    type     = String(body.type ?? 'order_reassigned')
    title    = String(body.title ?? '')
    bodyText = String(body.body ?? '')
  } catch (_) {
    return json(400, { ok: false, error: 'Invalid JSON body' })
  }

  if (!UUID_RE.test(driverId)) return json(400, { ok: false, error: 'driverId (uuid) is required' })
  if (!TYPES.has(type))        return json(400, { ok: false, error: `type must be one of ${[...TYPES].join(', ')}` })
  if (!SEM_PEDIDO.has(type) && !orderId) return json(400, { ok: false, error: 'orderId is required for this type' })

  const supabase = createClient(supabaseUrl, serviceKey)

  // ── Estafeta: user_id manda; aceita drivers.id por compatibilidade ────────
  const { data: drv, error: drvErr } = await supabase
    .from('drivers')
    .select('id, user_id, name, fcm_token')
    .or(`user_id.eq.${driverId},id.eq.${driverId}`)
    .limit(1)
    .maybeSingle()
  if (drvErr) console.warn('[notify-driver-assigned] drivers lookup:', JSON.stringify(drvErr))
  if (!drv) return json(200, { ok: false, reason: 'driver_not_found', driverId })
  const uid: string = drv.user_id ?? drv.id

  // ── Validação: o pedido é mesmo dele? ─────────────────────────────────────
  let order: any = null
  if (orderId) {
    const { data: o } = await supabase
      .from('orders')
      .select('id, status, assigned_driver_id, preassigned_driver_id, vendor_name')
      .eq('id', orderId)
      .maybeSingle()
    order = o
    if (type === 'order_reassigned' || type === 'order_ready') {
      const ok = o && (o.assigned_driver_id === uid || o.assigned_driver_id === drv.id)
      if (!ok) {
        console.log(`[notify-driver-assigned] order=${orderId} não está atribuído a ${uid} (está a ${o?.assigned_driver_id}) — skip`)
        return json(200, { ok: false, reason: 'not_assigned_to_driver', assigned_driver_id: o?.assigned_driver_id ?? null })
      }
    } else if (type === 'order_preassigned') {
      const ok = o && (o.preassigned_driver_id === uid || o.preassigned_driver_id === drv.id)
      if (!ok) {
        console.log(`[notify-driver-assigned] order=${orderId} não está reservado a ${uid} — skip`)
        return json(200, { ok: false, reason: 'not_preassigned_to_driver', preassigned_driver_id: o?.preassigned_driver_id ?? null })
      }
    }
  }

  // ── Todos os aparelhos do estafeta (app + web) ────────────────────────────
  type Tok = { token: string; source: string; rowId?: string; platform?: string; app_build?: number | null }
  const toks = new Map<string, Tok>()
  if (drv.fcm_token) toks.set(drv.fcm_token, { token: drv.fcm_token, source: 'drivers.fcm_token' })

  const { data: dpt } = await supabase
    .from('driver_push_tokens')
    .select('id, fcm_token, platform, app_build')
    .eq('user_id', uid)
    .eq('active', true)
  for (const r of dpt ?? []) {
    if (r.fcm_token) toks.set(r.fcm_token, { token: r.fcm_token, source: 'driver_push_tokens', rowId: r.id, platform: r.platform ?? undefined, app_build: r.app_build ?? null })
  }

  const { data: ppt } = await supabase
    .from('provider_push_tokens')
    .select('id, fcm_token, platform, app_build')
    .eq('user_id', uid)
    .eq('role', 'driver')
    .eq('active', true)
  for (const r of ppt ?? []) {
    if (r.fcm_token && !toks.has(r.fcm_token)) {
      toks.set(r.fcm_token, { token: r.fcm_token, source: 'provider_push_tokens', rowId: r.id, platform: r.platform ?? undefined, app_build: r.app_build ?? null })
    } else if (r.fcm_token && r.app_build != null && toks.get(r.fcm_token)?.app_build == null) {
      // v2 — o token legado (drivers.fcm_token) que também está aqui com `app_build`
      // é um aparelho com a app nova: fica a saber-se a versão e a plataforma.
      const t = toks.get(r.fcm_token)!
      t.app_build = r.app_build
      t.platform ??= r.platform ?? undefined
    }
  }

  if (toks.size === 0) {
    console.log(`[notify-driver-assigned] sem tokens para ${uid} (${drv.name}) — skip`)
    return json(200, { ok: false, reason: 'no_fcm_token', driverId: uid })
  }

  // ── Textos por defeito (PT-PT) ────────────────────────────────────────────
  const ref = orderId ? String(orderId).replace(/-/g, '').slice(0, 6).toUpperCase() : ''
  const loja = order?.vendor_name ? ` (${order.vendor_name})` : ''
  if (!title || !bodyText) {
    switch (type) {
      case 'order_reassigned':
        title    ||= '📦 Pedido atribuído a ti'
        bodyText ||= `O suporte atribuiu-te o pedido ${ref}${loja}. Abre para ver os detalhes.`
        break
      case 'order_preassigned':
        title    ||= '📦 Pedido reservado para ti'
        bodyText ||= `O pedido ${ref}${loja} fica para ti. Recebes a oferta assim que a loja o marcar pronto — mantém-te ligado.`
        break
      case 'order_unassigned':
        title    ||= `Pedido ${ref} retirado`
        bodyText ||= `O suporte devolveu o pedido ${ref} à fila geral. Não precisas de fazer nada.`
        break
      case 'driver_offline':
        title    ||= 'Ficaste desligado'
        bodyText ||= 'Ficaste desligado. Abre a Bora para voltares a receber pedidos.'
        break
      case 'driver_wake':
        title    ||= 'Estás ligado, mas sem sinal'
        bodyText ||= 'A Bora não recebe sinal do teu telemóvel. Toca aqui para voltares a receber pedidos.'
        break
      case 'order_ready':
        title    ||= 'Pedido pronto'
        bodyText ||= order?.vendor_name ? `Pedido pronto na ${order.vendor_name}` : `O pedido ${ref} está pronto na loja.`
        break
      case 'tip_received':
        title    ||= 'Gorjeta recebida'
        bodyText ||= 'Recebeste uma gorjeta.'
        break
    }
  }

  // ── OAuth2 Firebase ───────────────────────────────────────────────────────
  let accessToken: string
  try {
    accessToken = await getFirebaseAccessToken(JSON.parse(firebaseServiceAcct))
  } catch (e) {
    console.error('[notify-driver-assigned] Firebase token:', e)
    return json(200, { ok: false, reason: 'firebase_auth_error' })
  }

  const fcmUrl = `https://fcm.googleapis.com/v1/projects/${firebaseProjectId}/messages:send`
  const route  = SEM_PEDIDO.has(type) ? '/driver' : `/driver/order/${orderId}`
  const url    = SEM_PEDIDO.has(type) ? `${WEB_URL}/#/driver` : `${WEB_URL}/#/driver?order=${orderId}`
  // [24/10/2026] "Ligado sem sinal": no Android vai também como notificação do
  // sistema — as versões antigas da app só desenham os tipos que conhecem e
  // este aviso tem de aparecer sempre. A app nova só religa o serviço de fundo
  // (não desenha outra). A mesma etiqueta faz cada aviso substituir o anterior.
  const wake = type === 'driver_wake'
  // v2 (sons-bora) — o som deste aviso e os dois tipos novos (notificação normal).
  const som = somDoAvisoAoEstafeta(type)
  const novoTipo = type === 'order_ready' || type === 'tip_received'
  const etiqueta = type === 'order_ready' ? `bora_pronto_${orderId}` : `bora_gorjeta_${orderId ?? ''}`

  const data: Record<string, string> = {
    type,
    orderId:      orderId ? String(orderId) : '',
    driverId:     uid,
    title,
    body:         bodyText,
    channel:      'bora_orders_urgent_v3',
    click_action: 'FLUTTER_NOTIFICATION_CLICK',
    route,
    url,
    vendorName:   order?.vendor_name ? String(order.vendor_name) : '',
    sentAt:       new Date().toISOString(),
  }

  // Só os aparelhos com a app nova levam `data.som`; os outros levam o `data` de sempre.
  const dataNova: Record<string, string> = { ...data, som: nomeDoSom(som) }

  const results = await Promise.allSettled([...toks.values()].map(async (t) => {
    const isWeb = (t.platform ?? '').toLowerCase().startsWith('web')
    const message = {
      message: {
        token: t.token,
        data: temSonsNovos(t) ? dataNova : data,
        android: wake
          ? { priority: 'high', ttl: '600s',
              notification: canalESomAndroid(som, t, { title, body: bodyText, channel_id: 'bora_orders', tag: 'bora_sem_sinal' }) }
          : novoTipo
          ? { priority: 'high', ttl: '600s',
              notification: canalESomAndroid(som, t, { title, body: bodyText, channel_id: 'bora_orders', tag: etiqueta }) }
          : { priority: 'high', ttl: '600s' },
        // [iPhone 2026-09-21] 'alert' + som + texto: 'background' e' push SILENCIOSO
        // para a Apple (sem banner, sem som; prioridade obrigatoria 5) — com token,
        // o iPhone nunca tocava. content-available fica para acordar a app tambem.
        apns: {
          headers: wake
            ? { 'apns-priority': '10', 'apns-push-type': 'alert', 'apns-collapse-id': 'bora_sem_sinal' }
            : { 'apns-priority': '10', 'apns-push-type': 'alert' },
          // v2 — tipos de sempre: `bora_alert.wav` na app antiga, o som da tabela na nova.
          // Tipos novos (pedido pronto, gorjeta): toque do sistema na app antiga; a
          // gorjeta não fura o modo Foco.
          payload: { aps: type === 'tip_received'
            ? { alert: { title, body: bodyText }, 'content-available': 1, sound: somAps(som, t, 'default') }
            : { alert: { title, body: bodyText }, 'content-available': 1, sound: somAps(som, t, novoTipo ? 'default' : 'bora_alert.wav'), 'interruption-level': 'time-sensitive' } },
        },
        webpush: {
          headers: { Urgency: 'high', TTL: '600' },
        },
      },
    }
    const res  = await fetch(fcmUrl, {
      method:  'POST',
      headers: { 'Authorization': `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
      body:    JSON.stringify(message),
    })
    const body = await res.json().catch(() => ({}))
    if (!res.ok) {
      const errorCode = body?.error?.details?.[0]?.errorCode ?? body?.error?.status ?? ''
      console.error(`[notify-driver-assigned] FCM ${res.status} ${t.source}${isWeb ? ' (web)' : ''}: ${JSON.stringify(body).slice(0, 300)}`)
      let cleaned = false
      if (errorCode === 'UNREGISTERED' || errorCode === 'INVALID_ARGUMENT') {
        if (t.source === 'driver_push_tokens' && t.rowId) {
          await supabase.from('driver_push_tokens').update({ active: false, last_fail_at: new Date().toISOString() }).eq('id', t.rowId)
          cleaned = true
        } else if (t.source === 'provider_push_tokens' && t.rowId) {
          await supabase.from('provider_push_tokens').update({ active: false, last_fail_at: new Date().toISOString() }).eq('id', t.rowId)
          cleaned = true
        } else if (t.source === 'drivers.fcm_token') {
          await supabase.from('drivers').update({ fcm_token: null }).eq('id', drv.id)
          cleaned = true
        }
      }
      return { ok: false, source: t.source, platform: t.platform ?? null, errorCode, cleaned }
    }
    return { ok: true, source: t.source, platform: t.platform ?? null }
  }))

  const flat   = results.map((r) => r.status === 'fulfilled' ? r.value : { ok: false, error: String(r.reason) })
  const sent   = flat.filter((r) => r.ok).length
  const failed = flat.length - sent
  console.log(`[notify-driver-assigned] type=${type} order=${orderId ?? '-'} driver=${uid} (${drv.name}) tokens=${flat.length} sent=${sent} failed=${failed}`)

  return json(200, { ok: sent > 0, type, driverId: uid, orderId, tokens: flat.length, sent, failed, detail: flat })
})

// ── Firebase OAuth2 helpers (iguais ao notify-partner / notify-driver) ───────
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
