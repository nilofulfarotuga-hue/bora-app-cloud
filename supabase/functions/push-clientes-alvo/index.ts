// @ts-nocheck
// push-clientes-alvo v1 (2026-09-08)
// Push FCM para uma LISTA fechada de clientes (user_ids), em vez de um segmento inteiro.
// Le os tokens de client_push_tokens (active=true) com recurso a users.fcm_token,
// porque a maioria dos clientes NAO tem users.fcm_token preenchido — mesma familia
// do bug ja corrigido no notify-driver (drivers.fcm_token vs driver_push_tokens).
// Data-only NAO: aqui queremos que o Android desenhe a notificacao mesmo com a app
// fechada, e nao ha handler proprio para este tipo.
// Body: { user_ids: string[], title: string, body: string, type?: string, categoria?: string, extra?: { [chave]: texto } }
// v2 (05/12/2026, nota-90 B12 — notificações à escolha): quando o push é de marketing (pelo `type`
// ou pela `categoria` do corpo), pergunta à base quem o quer receber (filtrar_quem_pode_receber_push,
// que usa a função única pode_receber_push) e só envia a esses. Pedidos e avisos operacionais nunca
// são filtrados. A decisão está em ./categoria.ts (com testes).

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { chamadaDoServidor, respostaAoPing } from '../_shared/chaves.ts'
import { secretKey } from '../_shared/keys.ts'
import { categoriaDoPush, decidirEnvio } from './categoria.ts'
import { canalESomAndroid, somAps, type Aparelho } from '../_shared/sons.ts'

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })

  const url = Deno.env.get('SUPABASE_URL')!
  const key = secretKey()!
  const fbProject = Deno.env.get('FIREBASE_PROJECT_ID')
  const fbSa = Deno.env.get('FIREBASE_SERVICE_ACCOUNT')
  if (!fbProject || !fbSa) return json({ ok: false, error: 'firebase_not_configured' }, 500)

  // 31/10/2026 (chaves-varredura): só o servidor, pela regra da casa (_shared/chaves.ts) — sem ler o
  // papel do JWT à mão; a service_role legada passa confirmada no Auth.
  if (!(await chamadaDoServidor(req))) return json({ ok: false, error: 'forbidden' }, 403)
  const pong = await respostaAoPing(req, cors)
  if (pong) return pong

  const b = await req.json().catch(() => ({}))
  const pedidos: string[] = Array.isArray(b?.user_ids) ? b.user_ids : []
  const title = String(b?.title ?? '')
  const body = String(b?.body ?? '')
  const type = String(b?.type ?? 'admin_message')
  // 08/11/2026 (m6, restaurante do dia): campos extra no `data` do FCM (ex.: restaurant_id para o toque abrir a
  // loja). Só chaves simples e textos curtos; nunca passam por cima de `type` nem `origem`.
  const extra: Record<string, string> = {}
  if (b?.extra && typeof b.extra === 'object' && !Array.isArray(b.extra)) {
    for (const [k, v] of Object.entries(b.extra)) {
      if (/^[a-z_]{1,40}$/.test(k) && k !== 'type' && k !== 'origem' && v != null) extra[k] = String(v).slice(0, 200)
    }
  }
  if (!pedidos.length || !title || !body) return json({ ok: false, error: 'user_ids, title e body sao obrigatorios' }, 400)

  const sb = createClient(url, key, { auth: { autoRefreshToken: false, persistSession: false } })

  // Notificações à escolha: marketing só a quem o quer receber.
  const categoria = categoriaDoPush(type, b?.categoria)
  let permitidos: unknown = null
  let erroPrefs: { code?: string | null; message?: string | null } | null = null
  if (categoria !== null) {
    const r = await sb.rpc('filtrar_quem_pode_receber_push', { p_user_ids: pedidos, p_categoria: categoria })
    permitidos = r.data
    erroPrefs = r.error
  }
  const decisao = decidirEnvio({ categoria, pedidos, permitidos, erro: erroPrefs })
  if (!decisao.enviar) {
    console.error(`[push-clientes-alvo] ${decisao.erro} categoria=${categoria}: ${erroPrefs?.code ?? ''} ${erroPrefs?.message ?? ''}`)
    return json({ ok: false, error: decisao.erro, categoria }, 503)
  }
  if (decisao.motivo === 'preferencias_por_aplicar') {
    console.warn(`[push-clientes-alvo] filtrar_quem_pode_receber_push ainda não existe; categoria=${categoria} segue sem filtro`)
  }
  const userIds = decisao.userIds
  const filtro = { categoria, filtrados_por_preferencia: decisao.filtrados }
  if (!userIds.length) return json({ ok: true, alvos: 0, tokens: 0, enviados: 0, falhados: 0, ...filtro })

  const { data: rows } = await sb.from('client_push_tokens')
    .select('user_id, fcm_token, platform, app_build').in('user_id', userIds).eq('active', true)
  const { data: legacy } = await sb.from('users')
    .select('id, fcm_token').in('id', userIds).not('fcm_token', 'is', null)

  const porToken = new Map<string, string>()
  for (const r of rows ?? []) if (r.fcm_token) porToken.set(r.fcm_token, r.user_id)
  for (const r of legacy ?? []) if (r.fcm_token) porToken.set(r.fcm_token, r.id)
  // [sons-bora 05/12/2026] Que aparelho é cada token (só os de client_push_tokens têm app_build).
  // Quem tem a app nova recebe o som 'bora_aviso'; os outros recebem o canal e o som de sempre.
  const aparelhoDe = new Map<string, Aparelho>()
  for (const r of rows ?? []) if (r.fcm_token) aparelhoDe.set(r.fcm_token, r)

  if (porToken.size === 0) return json({ ok: true, alvos: userIds.length, tokens: 0, enviados: 0, falhados: 0, ...filtro })

  let accessToken: string
  try { accessToken = await getFirebaseToken(JSON.parse(fbSa)) }
  catch (e) { return json({ ok: false, error: 'firebase auth: ' + e }, 500) }

  const fcmUrl = `https://fcm.googleapis.com/v1/projects/${fbProject}/messages:send`
  const tokens = [...porToken.keys()]
  let enviados = 0, falhados = 0
  const erros: string[] = []
  const pessoasOk = new Set<string>()

  for (let i = 0; i < tokens.length; i += 20) {
    const lote = tokens.slice(i, i + 20)
    const res = await Promise.allSettled(lote.map(async (t) => {
      const msg = {
        message: {
          token: t,
          notification: { title, body },
          data: { ...extra, type, origem: 'push-clientes-alvo' },
          android: { priority: 'high', notification: canalESomAndroid('aviso', aparelhoDe.get(t), { channel_id: 'bora_general', sound: 'default' }) },
          apns: { headers: { 'apns-priority': '10' }, payload: { aps: { sound: somAps('aviso', aparelhoDe.get(t), 'default'), badge: 1 } } },
        },
      }
      const r = await fetch(fcmUrl, {
        method: 'POST',
        headers: { 'Authorization': 'Bearer ' + accessToken, 'Content-Type': 'application/json' },
        body: JSON.stringify(msg),
      })
      if (!r.ok) {
        const txt = await r.text().catch(() => '')
        throw new Error(r.status + ': ' + txt.slice(0, 160))
      }
      return t
    }))
    for (const r of res) {
      if (r.status === 'fulfilled') { enviados++; pessoasOk.add(porToken.get(r.value)!) }
      else { falhados++; if (erros.length < 5) erros.push(String(r.reason).slice(0, 200)) }
    }
  }

  return json({ ok: true, alvos: userIds.length, tokens: tokens.length, enviados, falhados, pessoas_tocadas: pessoasOk.size, erros, ...filtro })
})

function json(o: unknown, s = 200) {
  return new Response(JSON.stringify(o), { status: s, headers: { ...cors, 'Content-Type': 'application/json' } })
}

async function getFirebaseToken(sa: any): Promise<string> {
  const now = Math.floor(Date.now() / 1000)
  const b64u = (s: string) => btoa(unescape(encodeURIComponent(s))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '')
  const b64uB = (b: Uint8Array) => btoa(String.fromCharCode(...b)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '')
  const sigIn = `${b64u(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))}.${b64u(JSON.stringify({ iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: 'https://oauth2.googleapis.com/token', exp: now + 3600, iat: now }))}`
  const kb = Uint8Array.from(atob(sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s/g, '')), (c) => c.charCodeAt(0))
  const k = await crypto.subtle.importKey('pkcs8', kb, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign'])
  const sig = b64uB(new Uint8Array(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', k, new TextEncoder().encode(sigIn))))
  const r = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${sigIn}.${sig}` }),
  })
  const d = await r.json()
  if (!d.access_token) throw new Error(JSON.stringify(d))
  return d.access_token
}
