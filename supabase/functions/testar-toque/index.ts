// @ts-nocheck
// supabase/functions/testar-toque/index.ts
// v1 2026-10-10 (missão "a chamada grita sempre") — botão "Testar o toque".
//
// Manda aos aparelhos de QUEM CHAMA um aviso exactamente como o de uma oferta:
// Android só `data` (a app monta a chamada no canal v4 do alarme, em ciclo,
// ecrã inteiro), iPhone com `apns.payload.aps.alert` + som + time-sensitive,
// navegador com `webpush.notification`. Dura 30 s. Não há pedido, nem botões,
// nem nada a aceitar: serve para a pessoa ver que o telemóvel grita em Vibrar
// e com o ecrã apagado, num passo só.
//
// Quem pode: qualquer sessão — mas só toca nos aparelhos da própria conta.
// Com a chave de serviço (prova técnica) pode indicar `userId` ou um `token`.
//
// v2 2026-12-05 (missão sons-bora): o painel admin ("Sons do app") passa a
// poder testar QUALQUER dos 8 sons no telemóvel de um estafeta, prestador,
// parceiro ou cliente: ADMIN (ou servidor) + `userId` + `som`. Uma conta
// normal continua a só testar o toque de oferta nos seus próprios aparelhos.
//  - aparelho com a app nova (coluna app_build): recebe o som pedido
//    (`data.som` no Android, o .caf no iPhone);
//  - aparelho com a app antiga: o toque de oferta sai como sempre saiu; um som
//    curto NÃO é enviado (a app antiga tocava-o como uma oferta de 30 s) e a
//    resposta diz `app_antiga`;
//  - sem `som` no pedido, cada aparelho recebe exactamente o aviso da v1.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { secretKey } from '../_shared/keys.ts'
import { chamadaDoServidor, respostaAoPing, utilizadorDoPedido } from '../_shared/chaves.ts'
import { alertaCriticoAtivo, eSom, nomeDoSom, somAps, temSonsNovos, type Som } from '../_shared/sons.ts'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

const TIPO = 'teste_toque_oferta'
const DURACAO_S = 30

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })

  const firebaseProjectId = Deno.env.get('FIREBASE_PROJECT_ID')
  const firebaseServiceAcct = Deno.env.get('FIREBASE_SERVICE_ACCOUNT')
  const supabaseUrl = Deno.env.get('SUPABASE_URL')!
  const serviceKey = secretKey()!
  const supabase = createClient(supabaseUrl, serviceKey)

  const quem = await identificar(req, supabaseUrl, serviceKey, supabase)
  if (!quem.ok) {
    console.warn(`[testar-toque v2] 403 motivo=${quem.reason}`)
    return json({ ok: false, error: 'forbidden' }, 403)
  }
  const pong = await respostaAoPing(req, corsHeaders)
  if (pong) return pong
  if (!firebaseProjectId || !firebaseServiceAcct) return json({ ok: false, reason: 'firebase_not_configured' })

  let body: any = {}
  try { body = await req.json() } catch (_) { body = {} }

  // Alvos: os aparelhos da conta (ou, só com a chave de serviço, um token/uma conta).
  // v2: o admin também pode indicar a conta (`userId`) e o som.
  type Tok = { token: string, origem: string, platform?: string, app_build?: number | null }
  const toks = new Map<string, Tok>()
  let uid: string | null = quem.uid ?? null
  const podeEscolher = !!quem.servico || !!quem.admin
  if (quem.servico) {
    if (typeof body?.token === 'string' && body.token.length > 20) {
      toks.set(body.token, { token: body.token, origem: 'pedido', platform: body?.platform ?? undefined })
    }
  }
  if (podeEscolher && typeof body?.userId === 'string' && body.userId) {
    // O id entra num filtro (`or`) mais abaixo: só se aceita um UUID.
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(body.userId)) {
      return json({ ok: false, error: 'userId_invalido' }, 400)
    }
    uid = body.userId
  }
  // Som: só o servidor e o admin escolhem; os outros testam o toque de oferta.
  const somPedido: Som | null = podeEscolher && eSom(body?.som) ? body.som : null
  const som: Som = somPedido ?? 'chamada'
  const emCiclo = som === 'chamada' || som === 'chamada_parceiro'
  if (uid) {
    const juntar = (rows: any[] | null, origem: string) => {
      for (const r of rows ?? []) {
        if (!r?.fcm_token) continue
        const ja = toks.get(r.fcm_token)
        if (!ja) {
          toks.set(r.fcm_token, { token: r.fcm_token, origem, platform: r.platform ?? undefined, app_build: r.app_build ?? null })
        } else {
          // O mesmo aparelho noutra tabela: aproveita a plataforma e o build que faltarem.
          if (!ja.platform && r.platform) ja.platform = r.platform
          if (ja.app_build == null && r.app_build != null) ja.app_build = r.app_build
        }
      }
    }
    const [d1, d2, d3, d4] = await Promise.all([
      supabase.from('driver_push_tokens').select('fcm_token,platform,app_build').eq('user_id', uid).eq('active', true),
      supabase.from('provider_push_tokens').select('fcm_token,platform,app_build').eq('user_id', uid).eq('active', true),
      supabase.from('partner_push_tokens').select('fcm_token,platform,app_build').eq('partner_id', uid).eq('active', true),
      supabase.from('drivers').select('fcm_token').eq('user_id', uid),
    ])
    juntar(d1.data, 'driver_push_tokens')
    juntar(d2.data, 'provider_push_tokens')
    juntar(d3.data, 'partner_push_tokens')
    // v2: o painel também testa no telemóvel de um CLIENTE e na loja do parceiro.
    if (podeEscolher) {
      const [c1, c2, c3] = await Promise.all([
        supabase.from('client_push_tokens').select('fcm_token,platform,app_build').eq('user_id', uid).eq('active', true),
        supabase.from('restaurants').select('fcm_token').or(`user_id.eq.${uid},user_.eq.${uid}`),
        supabase.from('users').select('fcm_token').eq('id', uid),
      ])
      juntar(c1.data, 'client_push_tokens')
      juntar(c2.data, 'restaurants.fcm_token')
      juntar(c3.data, 'users.fcm_token')
    }
    juntar(d4.data, 'drivers.fcm_token')
  }
  if (toks.size === 0) return json({ ok: true, aparelhos: 0, enviados: 0, reason: 'sem_aparelhos', som: nomeDoSom(som) })

  let accessToken: string
  try { accessToken = await getFirebaseAccessToken(JSON.parse(firebaseServiceAcct)) }
  catch (_) { return json({ ok: false, reason: 'firebase_auth_error' }) }

  const fim = new Date(Date.now() + DURACAO_S * 1000)
  const titulo = emCiclo ? '🔔 Teste do toque' : '🔔 Teste de som'
  const texto = emCiclo
    ? 'É assim que uma oferta vai tocar. Pára sozinho daqui a 30 segundos.'
    : 'É assim que este aviso do Bora vai tocar.'
  const fcmUrl = `https://fcm.googleapis.com/v1/projects/${firebaseProjectId}/messages:send`
  // Alerta crítico do iPhone: só nos toques em ciclo e só com o interruptor ligado.
  const critico = emCiclo ? await alertaCriticoAtivo(supabase) : false

  const resultados = await Promise.all([...toks.values()].map(async (t) => {
    const plat = String(t.platform ?? '').toLowerCase()
    const web = plat.startsWith('web')
    const novo = temSonsNovos(t)
    const somRecebido = web ? 'web' : (novo ? 'novo' : 'antigo')
    // App antiga + som curto: não se envia (ela tocava-o como uma oferta de 30 s).
    if (!emCiclo && !novo && !web) {
      return { ok: false, origem: t.origem, platform: t.platform ?? null, erro: 'app_antiga', somRecebido: 'nao_enviado' }
    }
    const data: Record<string, string> = { type: TIPO, title: titulo, body: texto, offerExpiresAt: fim.toISOString() }
    if (somPedido) data.som = nomeDoSom(som)
    const aps: Record<string, unknown> = { alert: { title: titulo, body: texto }, 'content-available': 1, sound: somAps(som, t, 'bora_alert.wav', { critico }) }
    if (emCiclo) aps['interruption-level'] = 'time-sensitive'
    const message = {
      message: {
        token: t.token,
        data,
        android: { priority: 'high', ttl: `${DURACAO_S}s` },
        apns: {
          headers: {
            'apns-priority': '10', 'apns-push-type': 'alert',
            'apns-expiration': String(Math.floor(fim.getTime() / 1000)),
            'apns-collapse-id': 'teste-toque',
          },
          payload: { aps },
        },
        webpush: {
          headers: { TTL: String(DURACAO_S), Urgency: 'high' },
          notification: { title: titulo, body: texto, icon: 'icons/Icon-192.png', requireInteraction: emCiclo, tag: 'teste-toque' },
        },
      },
    }
    try {
      const res = await fetch(fcmUrl, {
        method: 'POST',
        headers: { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
        body: JSON.stringify(message),
      })
      const b = await res.json().catch(() => ({}))
      const erro = res.ok ? '' : (b?.error?.details?.[0]?.errorCode ?? b?.error?.status ?? String(res.status))
      return { ok: res.ok, origem: t.origem, platform: t.platform ?? null, erro, somRecebido }
    } catch (e) {
      return { ok: false, origem: t.origem, platform: t.platform ?? null, erro: String(e), somRecebido }
    }
  }))

  const enviados = resultados.filter((r) => r.ok).length
  // Quantos aparelhos receberam, por plataforma (o painel mostra isto).
  const plataformas: Record<string, number> = {}
  for (const r of resultados) {
    if (!r.ok) continue
    const p = String(r.platform ?? 'desconhecida').toLowerCase().startsWith('web') ? 'web' : String(r.platform ?? 'desconhecida').toLowerCase()
    plataformas[p] = (plataformas[p] ?? 0) + 1
  }
  console.log(`[testar-toque v2] uid=${uid ?? '-'} servico=${!!quem.servico} admin=${!!quem.admin} som=${nomeDoSom(som)} aparelhos=${resultados.length} enviados=${enviados} ` +
    resultados.map((r) => `${r.platform ?? r.origem}:${r.ok ? 'ok' : r.erro}:${r.somRecebido}`).join(','))
  return json({ ok: true, aparelhos: resultados.length, enviados, som: nomeDoSom(som), plataformas, detalhe: resultados })
})

// ── Quem chama ────────────────────────────────────────────────────────────
// 31/10/2026 (chaves-varredura): regra da casa (_shared/chaves.ts) — servidor = chave secreta nova
// em apikey ou Bearer, ou a service_role legada confirmada no Auth; utilizador = sessão confirmada
// no Auth. Antes comparava com a variável de ambiente e lia o papel do JWT à mão.
async function identificar(req: Request, _supabaseUrl: string, _serviceKey: string, _supabase: any):
  Promise<{ ok: boolean, reason?: string, uid?: string, servico?: boolean, admin?: boolean }> {
  if (await chamadaDoServidor(req)) return { ok: true, servico: true }
  const u = await utilizadorDoPedido(req)
  if (!u) return { ok: false, reason: 'sem_sessao_valida' }
  // v2: admin = app_metadata.role 'admin' (a mesma regra de _shared/chaves.ts chamadaDeAdmin).
  return { ok: true, uid: String(u.id), servico: false, admin: u.app_metadata?.role === 'admin' }
}

function json(obj: any, status = 200): Response {
  return new Response(JSON.stringify(obj), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })
}

async function getFirebaseAccessToken(serviceAccount: any): Promise<string> {
  const now = Math.floor(Date.now() / 1000)
  const header = { alg: 'RS256', typ: 'JWT' }
  const payload = {
    iss: serviceAccount.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token', exp: now + 3600, iat: now,
  }
  const signingInput = `${b64url(JSON.stringify(header))}.${b64url(JSON.stringify(payload))}`
  const pemBody = serviceAccount.private_key
    .replace(/-----BEGIN PRIVATE KEY-----/g, '')
    .replace(/-----END PRIVATE KEY-----/g, '')
    .replace(/\s/g, '')
  const keyBytes = Uint8Array.from(atob(pemBody), (c) => c.charCodeAt(0))
  const cryptoKey = await crypto.subtle.importKey('pkcs8', keyBytes, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign'])
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', cryptoKey, new TextEncoder().encode(signingInput))
  const jwt = `${signingInput}.${b64urlBytes(new Uint8Array(sig))}`
  const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: jwt }),
  })
  const tokenData = await tokenRes.json()
  if (!tokenData.access_token) throw new Error('Google token exchange failed')
  return tokenData.access_token
}
function b64url(str: string): string { return btoa(unescape(encodeURIComponent(str))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '') }
function b64urlBytes(bytes: Uint8Array): string { return btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '') }
