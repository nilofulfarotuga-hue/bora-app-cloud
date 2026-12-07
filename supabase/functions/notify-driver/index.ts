// @ts-nocheck
// supabase/functions/notify-driver/index.ts
// v47 2026-12-07 (missão fecho-tudo, BLOCO C4) — sem emails escritos no código (o repo é
//     público). Quem não é servidor nem tem app_metadata.role='admin' passa se o banco disser
//     que é admin (RPC is_admin() com o token da pessoa) — a mesma regra do painel. Nada mais mudou.
// v46 2026-12-05 (missão sons-bora) — o iPhone com a app nova toca o som novo da chamada
//     (`bora_chamada.caf`; alerta crítico só com o interruptor `ios_alerta_critico_ativo`).
//     Quem tem a app antiga (aparelho sem `app_build`) recebe o aviso de sempre, igual byte a
//     byte. O Android continua DATA-ONLY (é a app que monta a chamada) e os aparelhos novos
//     levam a mais `data.som`. Reenvio do iPhone, quem é chamado e despacho: nada mudou.
// v45 2026-11-10 (missão pagar-na-loja) — a oferta diz logo o dinheiro, numa frase pronta do
//     servidor (campo `lojaLinha` + no texto do aviso): "Pagas 13,80 € na loja · Cobras 19,71 €"
//     (app + loja parceira + dinheiro), "Já pago — não pagas nem cobras nada" (cartão/MB Way) ou
//     "Fazes a compra" (loja não parceira). Os números vêm de orders.loja_pagamento_estado /
//     loja_pagar_valor (gatilho zzzz_orders_loja_pagamento). Nada mais mudou face ao v44.
// v43 2026-10-10 (missão "a chamada grita sempre") — ANDROID VOLTA A DATA-ONLY.
//     O v40/v41 mandava bloco `notification` no topo + `android.notification`:
//     com isso o Android desenhava ele próprio uma notificação normal (toca uma
//     vez, ou só vibra) e a chamada persistente da app (som em ciclo, ecrã
//     inteiro) nunca arrancava com o telemóvel em descanso. Caso real: Favor
//     d383a09e, 09/10 22:12 UTC, 3 ofertas aceites pelo FCM e o telemóvel calado.
//     Agora é igual ao notify-tvde-driver: Android só `data` (a app monta a
//     chamada que grita), iPhone com `apns.payload.aps.alert` completo + som
//     (o iPhone não depende do bloco do topo), web com `webpush.notification`.
//     Uma só mensagem serve as três plataformas, por isso os tokens antigos sem
//     plataforma (drivers.fcm_token) ficam certos sem adivinhar.
//     O `ttl` passa a ser o tempo que falta à oferta (antes 25 s fixos, com a
//     oferta a durar 60 s). iPhone: `apns-collapse-id` = oferta:<id> e reenvio
//     de ~20 em 20 s enquanto a oferta for deste estafeta. O resultado do envio
//     (aparelhos, enviados, plataformas) vai para a linha da oferta em
//     `ofertas_prestador_log`, para o painel ("o toque foi entregue?").
// v42 2026-10-04 (ronda de correção, agente despacho) — exige a chave de serviço
//     (gatilhos/cron do banco via _dispatch_service_jwt, admin-cancel-order,
//     client_respond_budget_increase) ou o JWT de um admin. Antes era aberta
//     (verify_jwt=false e sem verificação). verify_jwt continua false (igual ao ar).
//     Nada mais mudou face ao v41.
// v41 2026-09-21 — APNs: 'apns-push-type' passa de 'background' para 'alert'.
//     'background' e' push SILENCIOSO para a Apple (sem banner, sem som, e exige
//     prioridade 5) — mesmo com token, o iPhone nunca tocava com a oferta.
//     Publicado pela Claude.ai por MCP a partir do commit 277c65e8 do repo
//     publico (a chave Supabase do PC estava expirada). Nada mais mudou face
//     ao v40: android, webpush, data, guardas e limpeza de tokens ficam iguais.
// v40 2026-09-17 (missão estafeta-web-2026-09-16 · BLOCO 3.4) — a OFERTA vai a
//     TODOS os aparelhos do estafeta (app Android/iPhone + navegador/PWA), não só
//     ao token mais recente. Com um token WEB novo, o v39 deixava de tocar na app.
//     Tokens web levam bloco `webpush` (notificação com ligação que abre a oferta,
//     TTL curto como o Android). Tokens mortos são limpos um a um sem afectar os
//     outros. Tudo o resto (guarda de oferta stale/expirada, identidade legada
//     id≠user_id, papel `delivery`) é o v39 tal e qual.
// v39 2026-09-12 — stale-offer guard + legacy driver identity fix.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { secretKey } from '../_shared/keys.ts'
import { chamadaDoServidor, chavePublicavel, respostaAoPing, tokenBearer, utilizadorDoPedido } from '../_shared/chaves.ts'
import { alertaCriticoAtivo, nomeDoSom, somAps, temSonsNovos } from '../_shared/sons.ts'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

const WEB_URL = 'https://bora-app-web.pages.dev'

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })

  const firebaseProjectId = Deno.env.get('FIREBASE_PROJECT_ID')
  const firebaseServiceAcct = Deno.env.get('FIREBASE_SERVICE_ACCOUNT')
  const supabaseUrl = Deno.env.get('SUPABASE_URL')!
  const serviceKey = secretKey()!

  // v42 (04/10) — só a chave de serviço (gatilhos do banco, outras Edge) ou um admin.
  // Antes qualquer pessoa na internet podia mandar "Novo pedido!" a um estafeta.
  const autorizado = await autorizar(req, supabaseUrl, serviceKey)
  if (!autorizado.ok) {
    console.warn(`[notify-driver v43] 403 motivo=${autorizado.reason}`)
    return json({ ok:false, error:'forbidden' }, 403)
  }
  const pong = await respostaAoPing(req, corsHeaders)
  if (pong) return pong

  console.log('[notify-driver v43] INVOKED firebase=', !!firebaseProjectId)
  if (!firebaseProjectId || !firebaseServiceAcct) return json({ ok:false, reason:'firebase_not_configured' })

  let driverId = '', orderId = '', vendorName = 'Pedido', total = 0
  try {
    const body = await req.json()
    driverId = String(body?.driverId ?? '')
    orderId = String(body?.orderId ?? '')
    vendorName = String(body?.vendorName ?? 'Pedido')
    total = Number(body?.total ?? 0)
  } catch (_) { return json({ ok:false, error:'Invalid JSON body' }, 400) }
  if (!driverId || !orderId) return json({ ok:false, error:'driverId and orderId are required' }, 400)

  const supabase = createClient(supabaseUrl, serviceKey)

  const { data: quer } = await supabase.rpc('aceita_papel', { p_user_id: driverId, p_papel: 'delivery' })
  if (quer === false) return json({ ok:false, reason:'papel_desligado' })

  // Guard against stale async pg_net invocations: only send if this driver STILL owns the offer.
  const { data: order, error: orderErr } = await supabase
    .from('orders')
    .select('status,current_driver_offer_id,driver_offer_expires_at,distance_km,driver_earnings,loja_pagamento_estado,loja_pagar_valor,payment_method,cash_total_due,final_total,price,debt_collected_cents')
    .eq('id', orderId)
    .maybeSingle()
  if (orderErr) return json({ ok:false, reason:'order_lookup_error' })
  if (!order || order.status !== 'callingDriver' || String(order.current_driver_offer_id ?? '') !== driverId) {
    console.log(`[notify-driver v43] stale offer skipped order=${orderId} driver=${driverId}`)
    return json({ ok:false, reason:'stale_offer' })
  }
  const expiresAtMs = order.driver_offer_expires_at ? Date.parse(order.driver_offer_expires_at) : 0
  if (!expiresAtMs || expiresAtMs <= Date.now()) {
    console.log(`[notify-driver v43] expired offer skipped order=${orderId} driver=${driverId}`)
    return json({ ok:false, reason:'expired_offer' })
  }

  // Legacy-safe lookup: current_driver_offer_id is auth uid (= drivers.user_id), while some old rows have drivers.id != user_id.
  const { data: driver, error: driverErr } = await supabase
    .from('drivers')
    .select('id,user_id,fcm_token,name')
    .or(`id.eq.${driverId},user_id.eq.${driverId}`)
    .limit(1)
    .maybeSingle()
  if (driverErr) return json({ ok:false, reason:'db_error' })

  // v40 — TODOS os aparelhos: drivers.fcm_token (legado, 1 aparelho) + todos os
  // driver_push_tokens activos (multi-aparelho, inclui web). Dedup por token.
  // v43 — driver_push_tokens primeiro: assim o token legado, quando também lá
  // está, fica com a plataforma conhecida (precisa-se dela para o reenvio iOS).
  type Tok = { token:string; source:string; rowId?:string; platform?:string; app_build?:number|null }
  const toks = new Map<string, Tok>()
  const uid = driver?.user_id ?? driverId
  const { data: pushRows } = await supabase
    .from('driver_push_tokens')
    .select('id,fcm_token,platform,app_build')
    .eq('user_id', uid)
    .eq('active', true)
    .order('last_used_at', { ascending:false })
  for (const r of pushRows ?? []) {
    if (r.fcm_token && !toks.has(r.fcm_token)) {
      toks.set(r.fcm_token, { token: r.fcm_token, source: 'driver_push_tokens', rowId: r.id, platform: r.platform ?? undefined, app_build: r.app_build ?? null })
    }
  }
  if (driver?.fcm_token && !toks.has(driver.fcm_token)) {
    toks.set(driver.fcm_token, { token: driver.fcm_token, source: 'drivers.fcm_token' })
  }
  if (toks.size === 0) return json({ ok:false, reason:'no_fcm_token' })

  let accessToken: string
  try { accessToken = await getFirebaseAccessToken(JSON.parse(firebaseServiceAcct)) }
  catch (_) { return json({ ok:false, reason:'firebase_auth_error' }) }

  const km = Number(order.distance_km ?? 0)
  const earnings = Number(order.driver_earnings ?? 0)
  const distanceKm = Number.isFinite(km) && km > 0 ? km.toFixed(1) : '0'
  const driverEarnings = Number.isFinite(earnings) && earnings > 0 ? earnings.toFixed(2) : '0.00'
  // Regra de ouro (PADRAO 1.13): o número grande é o que o estafeta GANHA.
  const partes = [vendorName]
  if (driverEarnings !== '0.00') partes.unshift(`Ganhas €${driverEarnings}`)
  else partes.push(`€${total.toFixed(2)}`)
  if (distanceKm !== '0') partes.push(`${distanceKm}km`)
  // v45 — o dinheiro numa frase (mesma redacção da app do estafeta).
  const lojaLinha = linhaDinheiroOferta(order)
  if (lojaLinha) partes.push(lojaLinha)
  const headsUpBody = partes.join(' • ')
  const titulo = '🛵 Novo pedido!'

  // v43 — o push vive o tempo que falta à oferta (mín. 5 s, máx. 120 s).
  const segundosRestantes = Math.max(5, Math.min(120, Math.floor((expiresAtMs - Date.now()) / 1000)))

  const fcmUrl = `https://fcm.googleapis.com/v1/projects/${firebaseProjectId}/messages:send`
  const data = {
    orderId:String(orderId), type:'new_order_offer', vendorName,
    total:total.toFixed(2), distanceKm, driverEarnings,
    offerExpiresAt:String(order.driver_offer_expires_at ?? ''),
    lojaLinha,
    title:titulo, body:headsUpBody,
    url:`${WEB_URL}/#/driver?offer=${orderId}`,
  }
  // v46 — sons novos: só para o aparelho com a app nova (com `app_build`). O token legado
  // (drivers.fcm_token) que não esteja em driver_push_tokens conta como app antiga.
  const dataNova = { ...data, som: nomeDoSom('chamada') }
  const critico = await alertaCriticoAtivo(supabase)

  const montar = (t: Tok, ttlS: number) => ({
      message: {
        token: t.token,
        // v43 — SEM bloco `notification` no topo e SEM `android.notification`:
        // no Android é DATA-ONLY e a app monta a chamada que grita.
        data: temSonsNovos(t) ? dataNova : data,
        android: { priority:'high', ttl:`${ttlS}s` },
        // iPhone: o alerta completo vai aqui (texto + som + time-sensitive);
        // content-available acorda a app também. O collapse-id junta os
        // reenvios da mesma oferta num só aviso.
        apns: {
          headers: {
            'apns-priority':'10', 'apns-push-type':'alert',
            'apns-expiration': String(Math.floor(expiresAtMs/1000)),
            'apns-collapse-id': `oferta:${orderId}`,
          },
          payload: { aps: { alert: { title:titulo, body:headsUpBody }, 'content-available':1, sound: somAps('chamada', t, 'bora_alert.wav', { critico }), 'interruption-level':'time-sensitive' } },
        },
        // v40 — navegador/PWA: o SDK web desenha a notificação com estes campos e
        // o toque abre a oferta (o ecrã do estafeta faz polling e mostra o cartão).
        webpush: {
          headers: { TTL:String(ttlS), Urgency:'high' },
          notification: {
            title:titulo, body:headsUpBody,
            icon:'icons/Icon-192.png', badge:'icons/Icon-192.png',
            requireInteraction:true, renotify:true, tag:`oferta:${orderId}`,
            vibrate:[300,100,300,100,300],
          },
          fcm_options: { link: data.url },
        },
      },
  })

  const results = await Promise.allSettled([...toks.values()].map(async (t) => {
    const isWeb = (t.platform ?? '').toLowerCase().startsWith('web')
    const message = montar(t, segundosRestantes)
    const res = await fetch(fcmUrl, {
      method:'POST',
      headers:{ Authorization:`Bearer ${accessToken}`, 'Content-Type':'application/json' },
      body:JSON.stringify(message),
    })
    const body = await res.json().catch(() => ({}))
    if (!res.ok) {
      const errorCode = body?.error?.details?.[0]?.errorCode ?? body?.error?.status ?? ''
      console.error(`[notify-driver v43] FCM ${res.status} ${t.source}${isWeb ? ' (web)' : ''}: ${JSON.stringify(body).slice(0,300)}`)
      let cleaned = false
      if (errorCode === 'UNREGISTERED' || errorCode === 'INVALID_ARGUMENT') {
        if (t.source === 'driver_push_tokens' && t.rowId) {
          await supabase.from('driver_push_tokens').update({ active:false, last_fail_at: new Date().toISOString() }).eq('id', t.rowId)
          cleaned = true
        } else if (t.source === 'drivers.fcm_token' && driver?.id) {
          await supabase.from('drivers').update({ fcm_token:null }).eq('id', driver.id)
          cleaned = true
        }
      }
      return { ok:false, source:t.source, platform:t.platform ?? null, errorCode, cleaned }
    }
    return { ok:true, source:t.source, platform:t.platform ?? null }
  }))

  const flat = results.map((r) => r.status === 'fulfilled' ? r.value : { ok:false, error:String(r.reason) })
  const sent = flat.filter((r) => r.ok).length
  console.log(`[notify-driver v43] order=${orderId} driver=${driverId} tokens=${flat.length} sent=${sent} expires=${order.driver_offer_expires_at}`)

  // v43 — "o toque foi entregue?" para o painel: escreve na linha da oferta em
  // ofertas_prestador_log (aberta pelo gatilho do despacho). Se a coluna ainda
  // não existir, o erro fica só no log — nunca impede o envio.
  try {
    const plats = flat.map((r: any) => `${r.platform ?? r.source ?? '?'}:${r.ok ? 'ok' : (r.errorCode || 'erro')}`).join(', ')
    const { error: logErr } = await supabase.from('ofertas_prestador_log')
      .update({ push_aparelhos: flat.length, push_enviados: sent, push_em: new Date().toISOString(), push_detalhe: plats.slice(0, 500) })
      .eq('pedido_ref', orderId).eq('user_id', uid).is('desfecho', null)
    if (logErr) console.warn(`[notify-driver v43] registo do toque: ${logErr.message}`)
  } catch (e) { console.warn('[notify-driver v43] registo do toque falhou:', e) }

  // v43 — iPhone: o alerta toca uma vez; reenvia-se de ~20 em 20 s enquanto a
  // oferta for deste estafeta e estiver viva (collapse-id = um só aviso).
  const iosToks = [...toks.values()].filter((t) => (t.platform ?? '').toLowerCase().startsWith('ios'))
  if (sent > 0 && iosToks.length > 0) {
    const reenviar = async () => {
      for (let volta = 1; volta <= 5; volta++) {
        await new Promise((r) => setTimeout(r, 20000))
        const { data: o } = await supabase.from('orders')
          .select('status,current_driver_offer_id,driver_offer_expires_at').eq('id', orderId).maybeSingle()
        const mesma = o && o.status === 'callingDriver' && String(o.current_driver_offer_id ?? '') === driverId
          && o.driver_offer_expires_at && Date.parse(o.driver_offer_expires_at) === expiresAtMs
        const falta = Math.floor((expiresAtMs - Date.now()) / 1000)
        if (!mesma || falta < 5) return
        for (const t of iosToks) {
          try {
            await fetch(fcmUrl, {
              method:'POST',
              headers:{ Authorization:`Bearer ${accessToken}`, 'Content-Type':'application/json' },
              body:JSON.stringify(montar(t, falta)),
            })
          } catch (_) {}
        }
        console.log(`[notify-driver v43] reenvio iOS ${volta} order=${orderId} driver=${driverId} faltam=${falta}s`)
      }
    }
    try { EdgeRuntime.waitUntil(reenviar()) } catch (_) { /* sem waitUntil: só o 1.º envio */ }
  }

  if (sent === 0) return json({ ok:false, reason:'fcm_error', detail:flat })
  return json({ ok:true, tokens:flat.length, sent, detail:flat })
})

// ── Autenticação (v44, 31/10/2026 chaves-varredura) ────────────────────────
// Regra da casa (_shared/chaves.ts): servidor = chave secreta nova em apikey ou Bearer, ou a
// service_role legada confirmada no Auth; senão só um admin com sessão confirmada no Auth.
// Antes comparava o Bearer com a variável de ambiente e lia o papel do JWT à mão: recusava a
// chave nova vinda só em apikey e qualquer chave secreta com outro nome.
// v47 (07/12/2026, fecho-tudo C4): a lista de emails de admin saiu do código (repo público).
// A pergunta "é admin?" passa a ser a do banco — is_admin(), a mesma do painel e das RLS —
// feita com o token da própria pessoa (só depois de a sessão estar confirmada no Auth).
async function autorizar(req:Request, supabaseUrl:string, _serviceKey:string): Promise<{ ok:boolean, reason?:string }> {
  if (await chamadaDoServidor(req)) return { ok:true }
  const u = await utilizadorDoPedido(req)
  if (!u) return { ok:false, reason:'sem_sessao_valida' }
  if (u.app_metadata?.role === 'admin') return { ok:true }
  if (await eAdminNoBanco(req, supabaseUrl)) return { ok:true }
  return { ok:false, reason:'papel_sem_permissao' }
}

async function eAdminNoBanco(req:Request, supabaseUrl:string): Promise<boolean> {
  const token = tokenBearer(req)
  if (!token || !supabaseUrl) return false
  try {
    const sb = createClient(supabaseUrl, chavePublicavel(), {
      global: { headers: { Authorization: `Bearer ${token}` } },
      auth: { persistSession: false },
    })
    const { data, error } = await sb.rpc('is_admin')
    return !error && data === true
  } catch (_) {
    return false
  }
}

// v45 (10/11/2026, pagar-na-loja) — a frase do dinheiro da oferta, igual à da app
// (lib/widgets/payments/loja_pagamento.dart, linhaDinheiroEstafeta). '' = pedido sem loja.
// Cobrar = cash_total_due ?? final_total ?? price + dívida antiga (= totalToCollectCash da app).
function linhaDinheiroOferta(o:any): string {
  const eur = (v:number) => `${(Number.isFinite(v) ? v : 0).toFixed(2).replace('.', ',')} €`
  const cobrar = Number(o?.cash_total_due ?? o?.final_total ?? o?.price ?? 0) + Number(o?.debt_collected_cents ?? 0) / 100
  switch (o?.loja_pagamento_estado) {
    case 'pagar_loja': return `Pagas ${eur(Number(o?.loja_pagar_valor ?? 0))} na loja · Cobras ${eur(cobrar)}`
    case 'ja_pago': return 'Já pago — não pagas nem cobras nada'
    case 'fazer_compra': return 'Fazes a compra'
    case 'parceiro_chamou': return `Pagas ${eur(cobrar)} na loja · Cobras ${eur(cobrar)}`
    default: return ''
  }
}

function json(obj:any, status=200): Response {
  return new Response(JSON.stringify(obj), { status, headers:{ ...corsHeaders, 'Content-Type':'application/json' } })
}

async function getFirebaseAccessToken(serviceAccount:any): Promise<string> {
  const now = Math.floor(Date.now()/1000)
  const header = { alg:'RS256', typ:'JWT' }
  const payload = {
    iss:serviceAccount.client_email,
    scope:'https://www.googleapis.com/auth/firebase.messaging',
    aud:'https://oauth2.googleapis.com/token', exp:now+3600, iat:now,
  }
  const encodedHeader = b64url(JSON.stringify(header))
  const encodedPayload = b64url(JSON.stringify(payload))
  const signingInput = `${encodedHeader}.${encodedPayload}`
  const pemBody = serviceAccount.private_key
    .replace(/-----BEGIN PRIVATE KEY-----/g,'')
    .replace(/-----END PRIVATE KEY-----/g,'')
    .replace(/\s/g,'')
  const keyBytes = Uint8Array.from(atob(pemBody), c => c.charCodeAt(0))
  const cryptoKey = await crypto.subtle.importKey('pkcs8', keyBytes, { name:'RSASSA-PKCS1-v1_5', hash:'SHA-256' }, false, ['sign'])
  const sigBuffer = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', cryptoKey, new TextEncoder().encode(signingInput))
  const jwt = `${signingInput}.${b64urlBytes(new Uint8Array(sigBuffer))}`
  const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
    method:'POST', headers:{ 'Content-Type':'application/x-www-form-urlencoded' },
    body:new URLSearchParams({ grant_type:'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion:jwt }),
  })
  const tokenData = await tokenRes.json()
  if (!tokenData.access_token) throw new Error('Google token exchange failed')
  return tokenData.access_token
}
function b64url(str:string): string { return btoa(unescape(encodeURIComponent(str))).replace(/\+/g,'-').replace(/\//g,'_').replace(/=/g,'') }
function b64urlBytes(bytes:Uint8Array): string { return btoa(String.fromCharCode(...bytes)).replace(/\+/g,'-').replace(/\//g,'_').replace(/=/g,'') }
