// @ts-nocheck
// supabase/functions/notify-washer/index.ts  v1
//
// Push da Lavagem Auto (lavador e cliente).
//
// DATA-ONLY, DE PROPOSITO — esta familia de bug ja mordeu tres vezes
// (notify-admin-urgent, notify-service-provider, notify-partner):
// se o payload FCM levar bloco `notification`, o Android desenha pelo tray,
// o _firebaseMessagingBackgroundHandler do Flutter NAO corre, e a notificacao
// persistente nunca aparece. Por isso NAO existe aqui bloco `notification`:
// o title/body viajam dentro de `data` e e o Dart que desenha, com
// Importance.max no canal urgente.
//
// O molde (notify-cleaner) ainda usa `notification` — foi deliberadamente
// NAO copiado nessa parte.
//
// Body esperado:
//   { targetUserId: uuid, title: string, body: string,
//     kind?: string, bookingId?: string, type?: 'carwash_offer'|'carwash_status' }
//
// Secrets: FIREBASE_PROJECT_ID, FIREBASE_SERVICE_ACCOUNT.
//
// v3 (2026-12-05, missão sons-bora) — sons novos por aparelho (_shared/sons.ts): a oferta
// toca `chamada` no iPhone com a app nova (alerta crítico só com o interruptor ligado); os
// avisos de estado tocam `aviso`, `cancelado` ou `gorjeta`. Aparelho sem `app_build` (app
// antiga) recebe o aviso de sempre, igual byte a byte. Continua DATA-ONLY no Android: a app
// nova escolhe o som pelo `type`/`kind` e leva a mais `data.som`.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { secretKey } from '../_shared/keys.ts'
import { exigirServidorOuAdmin, respostaAoPing } from '../_shared/chaves.ts'
import { alertaCriticoAtivo, nomeDoSom, somAps, somDoAvisoDeTrabalho, temSonsNovos, type Aparelho, type Som } from '../_shared/sons.ts'
import { completarAparelhos, juntarAparelho } from '../_shared/sons_aparelhos.ts'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })
  // 21/10/2026 (auditoria de segurança N4): só o servidor (banco/cron, chave secreta ou a legada
  // confirmada no Auth) ou um admin. Antes bastava qualquer conta com sessão — um cliente podia
  // mandar um push com texto livre a qualquer pessoa. Ver _shared/chaves.ts.
  const bloqueio = await exigirServidorOuAdmin(req, corsHeaders)
  if (bloqueio) return bloqueio
  const pong = await respostaAoPing(req, corsHeaders) // vigia diário das chaves (31/10/2026)
  if (pong) return pong

  const firebaseProjectId   = Deno.env.get('FIREBASE_PROJECT_ID')
  const firebaseServiceAcct = Deno.env.get('FIREBASE_SERVICE_ACCOUNT')
  const supabaseUrl         = Deno.env.get('SUPABASE_URL')!
  const serviceKey          = secretKey()!

  if (!firebaseProjectId || !firebaseServiceAcct) {
    console.warn('[notify-washer] Firebase env vars not set — skipping push')
    return json({ ok: false, reason: 'firebase_not_configured' })
  }

  let payload: any
  try { payload = await req.json() } catch { return json({ ok: false, error: 'Invalid JSON body' }, 400) }

  // aceita targetUserId (novo) e washerUserId (alias defensivo)
  const targetUserId = (payload.targetUserId ?? payload.washerUserId) as string | undefined
  const title        = payload.title      as string | undefined
  const body         = payload.body       as string | undefined
  const kind         = payload.kind       as string | undefined
  const bookingId    = payload.bookingId  as string | undefined
  const notifType    = (payload.type as string | undefined) ?? 'carwash_status'

  if (!targetUserId)  return json({ ok: false, error: 'targetUserId is required' }, 400)
  if (!title || !body) return json({ ok: false, error: 'title/body required' }, 400)

  const supabase = createClient(supabaseUrl, serviceKey)

  // A pessoa quer receber pedidos deste papel hoje?
  //
  // Quem acumula papeis liga e desliga cada um na caixa "O que queres
  // aceitar?". Sem preferencia gravada = sim, que e o comportamento de
  // sempre. Sem esta verificacao o interruptor da caixa era decorativo.

// ── 2026-08-29: O CLIENTE TAMBEM E AVISADO POR AQUI ───────────────────────
// `_carwash_notify_user` manda TUDO por esta funcao, incluindo os avisos
// dirigidos ao CLIENTE ("Lavador a caminho"). Mas ela so procurava
// aparelhos em `provider_push_tokens` com role='washer` — e o cliente nao
// tem nenhum la. Resultado: o cliente nunca recebeu um unico push desta
// categoria; ficava so com o aviso dentro da app, que ele so ve se abrir.
//
// Duas correccoes, ambas dependentes de saber SE o destinatario e prestador:
//   1. o portao "queres receber deste papel?" so faz sentido para prestadores;
//      a um cliente nao se pergunta se aceita lavagens.
//   2. sem aparelho de prestador e nao sendo prestador, procura-se em
//      `client_push_tokens`, que e onde vivem os aparelhos dos clientes.

  const { data: linhaPrestador } = await supabase
    .from('washers').select('id').eq('user_id', targetUserId).maybeSingle()
  const ehPrestador = !!linhaPrestador

  const { data: quer } = ehPrestador
    ? await supabase.rpc('aceita_papel', {
        p_user_id: targetUserId, p_papel: 'washer',
      })
    : { data: null }
  if (quer === false) {
    console.log(`[notify-washer] washer ${targetUserId} tem o papel desligado — nao se envia`)
    return json({ ok: false, reason: 'papel_desligado' })
  }

  // [2026-08-28] Tokens de TODOS os aparelhos deste washer.
  //
  // Antes lia-se so `users.fcm_token`, a coluna antiga de um aparelho unico —
  // e ela esta vazia para os washers que existem, porque nada a preenchia.
  // A funcao devolvia `no_fcm_token` e ninguem era chamado. Agora junta-se a
  // tabela nova `provider_push_tokens`, que guarda um aparelho por linha e
  // por papel, com a coluna antiga como recurso.
  const tokens = new Map<string, Aparelho>() // v3: token → plataforma e versão da app

  const { data: linhas, error: tokensErr } = await supabase
    .from('provider_push_tokens')
    .select('fcm_token,platform,app_build')
    .eq('user_id', targetUserId)
    .eq('role', 'washer')
    .eq('active', true)
  if (tokensErr) {
    console.error('[notify-washer] erro a ler provider_push_tokens:', JSON.stringify(tokensErr))
  } else {
    for (const l of linhas ?? []) if (l?.fcm_token) juntarAparelho(tokens, l.fcm_token, l)
  }

  const { data: user, error: userErr } = await supabase
    .from('users').select('fcm_token').eq('id', targetUserId).maybeSingle()
  if (userErr) {
    console.error('[notify-washer] DB error:', JSON.stringify(userErr))
  } else if (user?.fcm_token) {
    juntarAparelho(tokens, user.fcm_token)
  }

  // Sem aparelho de prestador E nao sendo prestador: e o cliente. Os
  // aparelhos dele vivem noutra tabela.
  if (tokens.size === 0 && !ehPrestador) {
    const { data: doCliente, error: errCliente } = await supabase
      .from('client_push_tokens')
      .select('fcm_token,platform,app_build')
      .eq('user_id', targetUserId)
      .eq('active', true)
    if (errCliente) {
      console.error('[notify-washer] erro a ler client_push_tokens:', JSON.stringify(errCliente))
    } else {
      for (const l of doCliente ?? []) if (l?.fcm_token) juntarAparelho(tokens, l.fcm_token, l)
    }
  }

  if (tokens.size === 0) {
    console.log(`[notify-washer] Sem aparelho registado para washer ${targetUserId}`)
    return json({ ok: false, reason: 'no_fcm_token' })
  }

  let accessToken: string
  try {
    accessToken = await getFirebaseAccessToken(JSON.parse(firebaseServiceAcct))
  } catch (e) {
    console.error('[notify-washer] Firebase auth error:', e)
    return json({ ok: false, reason: 'firebase_auth_error' })
  }

  // Oferta = canal urgente insistente; mudanca de estado = canal normal.
  const isOffer   = notifType === 'carwash_offer'
  const channelId = isOffer ? 'bora_orders_urgent_v3' : 'bora_orders'
  const sound     = isOffer ? 'bora_alert' : 'default'

  // DATA-ONLY: title/body vao DENTRO do data. Sem bloco `notification`.
  const dataPayload: Record<string, string> = {
    type: notifType,
    title: String(title),
    body: String(body),
    channelId,
    sound,
    ...(bookingId ? { bookingId: String(bookingId) } : {}),
    ...(kind ? { kind: String(kind) } : {}),
  }

  // v3 (sons-bora) — o som deste aviso. Oferta = chamada; ao lavador, o estado
  // (cancelado/gorjeta/aviso); ao cliente, cancelado nos cancelamentos e aviso no resto.
  const somDoEstado = somDoAvisoDeTrabalho(false, kind)
  const som: Som = isOffer ? 'chamada' : ehPrestador ? somDoEstado : (somDoEstado === 'cancelado' ? 'cancelado' : 'aviso')
  const dataNova: Record<string, string> = { ...dataPayload, som: nomeDoSom(som) }
  const critico = isOffer ? await alertaCriticoAtivo(supabase) : false
  await completarAparelhos(supabase, tokens)

  // Por aparelho: a app antiga recebe exactamente o de sempre (valores "legado").
  const montar = (t: Aparelho) => ({
      data: temSonsNovos(t) ? dataNova : dataPayload,
      android: { priority: 'high' },
      // [iPhone 2026-09-21] 'alert' + som + texto: 'background' e' push SILENCIOSO
      // para a Apple (sem banner, sem som; prioridade obrigatoria 5) — com token,
      // o iPhone nunca tocava. content-available fica para acordar a app tambem.
      apns: {
        headers: { 'apns-priority': '10', 'apns-push-type': 'alert' },
        payload: { aps: { alert: { title: String(title), body: String(body) }, sound: somAps(som, t, isOffer ? 'bora_alert.wav' : 'default', { critico }), 'content-available': 1 } },
      },
  })

  // Envia a TODOS os aparelhos. Um token morto e desligado sozinho, sem
  // levar os outros a frente — a pessoa pode ter dois telemoveis.
  const fcmUrl = `https://fcm.googleapis.com/v1/projects/${firebaseProjectId}/messages:send`
  let enviados = 0
  const falhas: string[] = []

  for (const [fcmToken, aparelho] of tokens) {
    const message = { message: { ...montar(aparelho), token: fcmToken } }
    const fcmRes = await fetch(fcmUrl, {
      method: 'POST',
      headers: { 'Authorization': `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(message),
    })
    const fcmBody = await fcmRes.json().catch(() => ({}))

    if (fcmRes.ok) { enviados++; continue }

    console.error(`[notify-washer] FCM ${fcmRes.status}:`, JSON.stringify(fcmBody))
    falhas.push(String(fcmBody?.error?.details?.[0]?.errorCode ?? fcmRes.status))
    const errorCode = fcmBody?.error?.details?.[0]?.errorCode ?? ''
    if (errorCode === 'UNREGISTERED' || errorCode === 'INVALID_ARGUMENT') {
      await supabase.from('provider_push_tokens')
        .update({ active: false, last_fail_at: new Date().toISOString() })
        .eq('user_id', targetUserId).eq('role', 'washer').eq('fcm_token', fcmToken)
      await supabase.from('users').update({ fcm_token: null })
        .eq('id', targetUserId).eq('fcm_token', fcmToken)
    }
  }

  if (enviados === 0) {
    return json({ ok: false, reason: 'fcm_error', detail: falhas })
  }
  console.log(`[notify-washer v2] ✓ enviado a ${enviados}/${tokens.size} aparelho(s) de ${targetUserId} (${notifType})`)
  return json({ ok: true, enviados, aparelhos: tokens.size })
})


function json(obj: any, status = 200): Response {
  return new Response(JSON.stringify(obj), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })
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
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign'],
  )
  const sigBuffer = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5', cryptoKey, new TextEncoder().encode(signingInput),
  )
  const signature = b64urlBytes(new Uint8Array(sigBuffer))
  const jwt = `${signingInput}.${signature}`
  const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion:  jwt,
    }),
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
