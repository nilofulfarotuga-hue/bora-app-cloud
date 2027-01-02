// @ts-nocheck
// supabase/functions/weekly-closeout-digest/index.ts
// F3 — camada de comunicacao do fecho semanal. Le settlements ja fechados (via
// RPC weekly_closeout_compile) e comunica. NAO calcula dinheiro.
// v3 (2026-09-05): dominio de envio passou de boraapp.com (nunca existiu) para
// boraguarda.com, o dominio real do Danilo. Adicionado <meta charset=utf-8> nos
// emails para os acentos nao sairem partidos.
// v4 (2026-09-05): a razao de um envio falhado passa a ficar escrita na coluna
// weekly_digest_log.email_error — antes so ficava a palavra 'failed' e a causa
// perdia-se na consola (a falha de 31/08 so se explicou por deducao). E quem
// fica 'skipped' por nao ter email valido passa a aparecer no aviso ao Danilo,
// em vez de desaparecer em silencio. Textos do recibo passam a PT-PT com acentos.
// v5 (2026-09-07): CAUSA REAL da falha de sempre encontrada — o projeto NUNCA
// teve RESEND_API_KEY nas variaveis de ambiente das Edge Functions (confirmado:
// 19 variaveis, nenhuma de email), por isso nenhum recibo saiu desde que o fecho
// existe. A chave passa a poder vir tambem do vault (RPC get_resend_key), para
// poder ser gravada por SQL sem ida ao painel. Ordem: env primeiro, vault depois.
// v6 (2026-09-07): idempotente — quem ja tem email_status='sent' NAO recebe outra
// vez em execucoes seguintes, a nao ser que o pedido traga force:true (e o que o
// botao 'Reenviar recibos' do painel manda, via admin_resend_weekly_digest).
// v7 (2026-09-07): REPOE a verificacao de enderecos mortos. O repo tinha-a desde
// a v4; as v5 e v6 foram publicadas a partir de outro sitio e deitaram-na fora
// sem ninguem dar por isso. A cicatriz que a originou (06/09: sete de quinze
// envios devolvidos, um endereco na lista negra da Resend) nao desapareceu por
// o codigo ter desaparecido — por isso volta, junto com tudo o que a v6 traz.
// v8 (2026-09-14, painel-admin-limpo): DEMO FORA DO FECHO. O servidor ja nao cria
// acerto nem linha de digest a contas de demonstracao (triggers); aqui, antes de
// enviar, confirma-se por RPC is_demo_email e lista-se no aviso ao Danilo quem
// ficou de fora e porque (RPC weekly_closeout_excluidos). Publicada a 14/09 a
// partir do repo, que ja tinha a v7 por publicar (producao estava na v6).
// v9 (15/11/2026, missão recibos-verdes-15-11, R1b; base = v17 no ar, igual ao repo): TRAVA DO
// RECIBO VERDE. Em cada linha em que a Bora paga (estafeta, limpeza, lavagem), pergunta ao servidor
// se a pessoa está retida (prestador_recibo_trava). Se a linha fica mesmo guardada — a mesma regra
// da chave "retido" das listas do painel: não foi solta à mão (recibo_retencao_solturas) e não é só
// acerto de dívida (saldo da semana > 0) — o recibo mantém o valor "A receber da Bora" e diz
// "O teu pagamento desta semana fica guardado até anexares o recibo verde de [mês] na app, em Ganhos."
// em vez de "a transferência é feita na segunda-feira", e vai um push à pessoa (notify-admin-message,
// um por pessoa). NENHUM valor muda. Se a trava ainda não existir no servidor (SQL R1a por aplicar)
// ou a pergunta falhar, o recibo sai exatamente como antes.

// v10 (01/01/2027, fecho-2-semanas B-2): o aviso ao Danilo mandava pagar a uma loja por "MB Way" para
// o telefone FIXO dela. Agora: MB Way só para telemóvel; sem MB Way mostra o IBAN (o campo "iban" vem
// de weekly_closeout_compile, PROPOSTA_20270101_fecho_semanal_iban_em_vez_de_fixo.sql); sem nenhum dos
// dois diz para ver a ficha. Só texto: NENHUM valor muda.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { secretKey } from '../_shared/keys.ts'
import { exigirServidor, respostaAoPing } from '../_shared/chaves.ts'
import { blocoReceberHtml, comoPagar, fraseRetido, linhaRetida, podeSerRetida, saldoDaSemanaCents, segundaLisboa } from './logica.ts'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

const ADMIN_EMAIL = 'boraappbora@gmail.com'
const EMAIL_FROM = 'Bora App <fecho@boraguarda.com>'
const META = '<meta charset="utf-8">'
const GREEN = '#16A34A'
// v8: quebra de linha sem barra invertida no codigo — o deploy por MCP nao a mastiga.
const NL = String.fromCharCode(10)

function eur(cents) {
  return '€' + (Math.abs(cents ?? 0) / 100).toFixed(2).replace('.', ',')
}
function escapeHtml(s) {
  return String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;')
    .replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;')
}
function ddmm(iso) {
  const d = new Date(iso)
  const p = (n) => String(n).padStart(2, '0')
  return p(d.getUTCDate()) + '/' + p(d.getUTCMonth() + 1)
}


// Enderecos que NUNCA recebem correio, e que por isso nunca devem sair daqui.
//
// `.test`, `.invalid`, `.example` e `.localhost` estao reservadas por norma
// (RFC 2606 e RFC 6761): nao existem na internet. As caixas inventadas nos
// fornecedores grandes (test@gmail.com e afins) tambem nao recebem.
//
// Porque e que isto importa aqui: este digest manda a partir de
// `fecho@boraguarda.com`, que e o MESMO dominio que o Em Dia usa para mandar o
// codigo de entrada. Cada devolucao gasta a reputacao desse dominio para toda
// a gente. A 6 de setembro de 2026 sete de quinze envios do Em Dia foram
// devolvidos por causa de dois enderecos inventados, e um deles acabou na
// lista negra da Resend. As fixtures E2E do Bora usam `@boraapp.test`; basta
// uma delas chegar a `weekly_digest_log` para o mesmo acontecer por aqui.
const TERMINACOES_MORTAS = ['.test', '.invalid', '.example', '.localhost', '.local',
  'example.com', 'example.org', 'example.net']
const CAIXAS_INVENTADAS = ['test', 'teste', 'testes', 'testing', 'newuser', 'demo',
  'exemplo', 'example', 'noreply', 'no-reply', 'asdf', 'qwerty']
const FORNECEDORES_GRANDES = ['gmail.com', 'hotmail.com', 'outlook.com', 'outlook.pt',
  'live.com', 'yahoo.com', 'icloud.com', 'sapo.pt']

function enderecoMorto(email: string): boolean {
  const e = String(email || '').trim().toLowerCase()
  if (!e.includes('@')) return true
  if (TERMINACOES_MORTAS.some((f) => e.endsWith(f))) return true
  const [caixa, dominio] = e.split('@')
  return FORNECEDORES_GRANDES.includes(dominio) &&
    CAIXAS_INVENTADAS.includes(caixa.split('+')[0])
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })

  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const serviceKey = secretKey()

  // 31/10/2026 (chaves-varredura): só o servidor, pela regra da casa (_shared/chaves.ts) — a
  // service_role legada passa confirmada no Auth; sem ler o papel do JWT à mão.
  const bloqueio = await exigirServidor(req, corsHeaders)
  if (bloqueio) return bloqueio
  // Um corpo vazio manda o resumo a sério: o ping do vigia responde antes de tudo.
  const pong = await respostaAoPing(req, corsHeaders)
  if (pong) return pong
  // O aviso ao admin (notify-admin-urgent) vai com a chave de servidor DESTA função (Bearer + apikey).
  const authHeader = `Bearer ${serviceKey}`

  let weekStart = null
  let force = false
  try {
    const b = await req.json()
    weekStart = b?.week_start ? String(b.week_start) : null
    force = b?.force === true
  } catch (_e) {}

  const supabase = createClient(supabaseUrl, serviceKey)

  // v5: env primeiro; se faltar, tenta o vault. Assim a chave pode ser posta
  // por SQL, sem ida ao painel — foi como se desbloqueou o envio a 07/09.
  let resendKey = Deno.env.get('RESEND_API_KEY') ?? null
  let resendKeyOrigem = resendKey ? 'env' : null
  if (!resendKey) {
    try {
      const { data: vaultKey } = await supabase.rpc('get_resend_key')
      if (vaultKey && String(vaultKey).trim().length > 0) {
        resendKey = String(vaultKey).trim()
        resendKeyOrigem = 'vault'
      }
    } catch (e) {
      console.error('[weekly-closeout] falhou ler a chave do vault:', e)
    }
  }

  const { data: summary, error: compErr } = await supabase
    .rpc('weekly_closeout_compile', { p_week_start: weekStart })
  if (compErr) {
    return new Response(JSON.stringify({ ok: false, error: 'compile_failed', detail: compErr.message }),
      { status: 500, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })
  }
  const ws = summary?.week_start ?? null
  if (!ws) {
    return new Response(JSON.stringify({ ok: true, note: 'sem settlements para compilar', summary }),
      { status: 200, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })
  }

  const { data: gateRow } = await supabase.from('platform_settings')
    .select('value').eq('key', 'weekly_digest_emails_enabled').maybeSingle()
  const emailsEnabled = gateRow?.value === true || gateRow?.value === 'true'
  const { data: mbwayRow } = await supabase.from('platform_settings')
    .select('value').eq('key', 'bora_mbway_phone').maybeSingle()
  const boraMbway = (typeof mbwayRow?.value === 'string' ? mbwayRow.value : '') || ''

  const { data: weekRowsRaw } = await supabase.from('weekly_digest_log')
    .select('*').gte('week_start_at', ws + 'T00:00:00Z').lte('week_start_at', ws + 'T23:59:59Z')
  const weekRows = weekRowsRaw ?? []

  // v8: quem ficou de fora do fecho por ser demo (o servidor ja nao lhes cria
  // acerto nem linha de digest; aqui so se diz ao Danilo quem e porque).
  let excluidos = []
  try {
    const { data: ex } = await supabase.rpc('weekly_closeout_excluidos', { p_week_start: ws })
    if (Array.isArray(ex)) excluidos = ex
  } catch (e) { console.error('[weekly-closeout] excluidos falhou:', e) }

  // v9: a trava do recibo verde, linha a linha (só leitura; nunca parte o envio do recibo).
  const travas = new Map()
  const retidos = []
  const pushRetido = new Set()
  async function retencaoDaLinha(r) {
    if (!podeSerRetida(r)) return null
    try {
      const { data: uid, error: uErr } = await supabase.rpc('settlement_subject_user_id',
        { p_type: String(r.subject_type), p_subject_id: String(r.subject_id) })
      if (uErr || !uid) return null
      const pessoa = String(uid)
      if (!travas.has(pessoa)) {
        const { data: t, error: tErr } = await supabase.rpc('prestador_recibo_trava', { p_user_id: pessoa })
        if (tErr) console.error('[weekly-closeout] prestador_recibo_trava:', tErr.message)
        travas.set(pessoa, tErr ? null : t)
      }
      const trava = travas.get(pessoa)
      if (!trava?.retido) return null
      const semana = segundaLisboa(r.week_start_at)
      const { data: solta } = await supabase.from('recibo_retencao_solturas').select('motivo')
        .eq('user_id', pessoa).eq('semana', semana).maybeSingle()
      const [vista, casa] = await Promise.all([
        supabase.from('v_acerto_semanal_unificado').select('total_cents').eq('user_id', pessoa).eq('semana', semana),
        supabase.from('casa_acertos_semanais').select('direction,net_payout_cents,status,week_start_at').eq('user_id', pessoa),
      ])
      const saldo = vista.error || casa.error ? null : saldoDaSemanaCents(vista.data, casa.data, semana)
      if (!linhaRetida(r, trava, { solto: !!solta, saldoCents: saldo })) return null
      return { user_id: pessoa, semana, frase: fraseRetido(trava), motivo: trava.motivo ?? null }
    } catch (e) {
      console.error('[weekly-closeout] trava do recibo falhou:', e)
      return null
    }
  }

  let sent = 0, queued = 0, skipped = 0, jaEnviados = 0
  // v4: quem ficou de fora, e porque. Vai no aviso ao Danilo la em baixo, em
  // vez de ficar so uma palavra na tabela que ninguem le.
  const problemas = []
  for (const r of weekRows) {
    // v6: recibo ja enviado nao vai outra vez (so com force:true). Sem isto,
    // uma segunda passagem na mesma semana manda o recibo duas vezes.
    if (r.email_status === 'sent' && !force) { jaEnviados++; continue }
    const emailBruto = r.subject_email ? String(r.subject_email) : ''
    // Um endereco que nao recebe e pior do que nenhum: manda-se, volta para
    // tras, e a devolucao fica no registo do dominio.
    let to = emailBruto.includes('@') && !enderecoMorto(emailBruto) ? emailBruto : null
    // v8: endereco de conta de demonstracao NUNCA recebe recibo — o servidor
    // (is_demo_email, platform_settings.admin_demo_email_patterns) e quem
    // decide o que e demo; a lista nao vive aqui.
    let motivoDemo = null
    if (to) {
      try {
        const { data: demo } = await supabase.rpc('is_demo_email', { p_email: to })
        if (demo === true) { motivoDemo = 'conta de demonstracao (' + to + ') — sem recibo'; to = null }
      } catch (e) { console.error('[weekly-closeout] is_demo_email falhou:', e) }
    }
    // v9: a linha fica guardada pela trava do recibo verde? (o valor nunca muda, só o texto)
    const retido = await retencaoDaLinha(r)
    if (retido) {
      retidos.push({ name: r.subject_name, type: r.subject_type, amount_cents: r.net_cents,
                     user_id: retido.user_id, semana: retido.semana, motivo: retido.motivo })
    }
    const html = buildReceiptHtml(r, boraMbway, retido?.frase ?? null)
    let status = r.email_status
    let erro = null
    if (motivoDemo) {
      status = 'skipped'; skipped++
      erro = motivoDemo
      excluidos.push({ name: r.subject_name, type: r.subject_type, motivo: erro,
                       amount_cents: r.net_cents, n: null })
    } else if (!to) {
      status = 'skipped'; skipped++
      erro = emailBruto.includes('@')
        ? 'endereco que nao recebe correio (' + emailBruto + ') — nao enviei para nao gastar a reputacao do dominio'
        : 'sem email valido'
      problemas.push({ name: r.subject_name, type: r.subject_type, motivo: erro,
                       amount_cents: r.net_cents, mbway: r.subject_phone })
    } else if (emailsEnabled || to.toLowerCase() === ADMIN_EMAIL.toLowerCase()) {
      const res = await sendResend(resendKey, to,
        'O seu fecho da semana ' + ddmm(r.week_start_at) + '-' + ddmm(r.week_end_at) + ' · Bora', html)
      status = res.ok ? 'sent' : 'failed'
      if (res.ok) {
        sent++
      } else {
        erro = res.error
        problemas.push({ name: r.subject_name, type: r.subject_type, motivo: 'envio falhou: ' + erro,
                         amount_cents: r.net_cents, mbway: r.subject_phone })
      }
    } else {
      status = 'aguarda_dominio'; queued++
      erro = 'envio de emails desligado em platform_settings'
      problemas.push({ name: r.subject_name, type: r.subject_type, motivo: erro,
                       amount_cents: r.net_cents, mbway: r.subject_phone })
    }
    await supabase.from('weekly_digest_log').update({
      email_html: html, email_to: to, email_status: status, email_error: erro,
      email_sent_at: status === 'sent' ? new Date().toISOString() : null,
    }).eq('id', r.id)
    // v9: o mesmo aviso no telemóvel (uma vez por pessoa; contas demo nunca). Nunca trava o recibo.
    if (retido && !motivoDemo && !pushRetido.has(retido.user_id)) {
      pushRetido.add(retido.user_id)
      try {
        const res = await fetch(supabaseUrl + '/functions/v1/notify-admin-message', {
          method: 'POST',
          headers: { 'Authorization': authHeader, 'apikey': secretKey(), 'Content-Type': 'application/json' },
          body: JSON.stringify({
            targetUserId: retido.user_id, title: 'Falta o teu recibo verde', body: retido.frase,
            kind: 'recibo_verde', relatedId: 'recibo-retido-' + retido.semana,
          }),
        })
        if (!res.ok) console.error('[weekly-closeout] push do recibo retido: HTTP ' + res.status)
      } catch (e) { console.error('[weekly-closeout] push do recibo retido falhou:', e) }
    }
  }

  const toPay = (summary.to_pay ?? [])
  const toReceive = (summary.to_receive ?? [])
  const zeroCount = summary.zero_count ?? 0
  const per = ddmm(ws) + '-' + ddmm(summary.week_end ?? ws)

  const linhas = (arr, boraPaga) => arr.map((x) => {
    const como = comoPagar(x, boraPaga)
    return '• ' + x.name + ' ' + eur(x.amount_cents) + (como ? ' (' + como + ')' : '')
  }).join(NL)
  const linhasProb = problemas.map((x) =>
    '• ' + x.name + ' ' + eur(x.amount_cents) + ' — ' + x.motivo +
    (x.mbway ? ' (tel: ' + x.mbway + ')' : '')).join(NL)
  const linhasExcl = excluidos.map((x) =>
    '• ' + x.name + ' ' + eur(x.amount_cents) + ' — ' + x.motivo).join(NL)
  const pushBody =
    'A PAGAR (Bora paga): ' + (toPay.length ? NL + linhas(toPay, true) : 'ninguem') + NL + NL +
    'A RECEBER (devem a Bora): ' + (toReceive.length ? NL + linhas(toReceive, false) : 'ninguem') + NL + NL +
    'Zerados: ' + zeroCount +
    (problemas.length ? NL + NL + 'NAO RECEBERAM O EMAIL (' + problemas.length + '):' + NL + linhasProb : '') +
    (excluidos.length ? NL + NL + 'FORA DO FECHO POR SEREM DEMO (' + excluidos.length + '):' + NL + linhasExcl : '')

  let adminPush = false
  try {
    // Reencaminha o MESMO JWT de entrada (ja validado como service_role acima).
    const res = await fetch(supabaseUrl + '/functions/v1/notify-admin-urgent', {
      method: 'POST',
      headers: { 'Authorization': authHeader, 'apikey': secretKey(), 'Content-Type': 'application/json' },
      body: JSON.stringify({
        kind: 'generic',
        title: 'Fecho da semana ' + per,
        body: pushBody.slice(0, 900),
        route: '/admin/acertos-semana',
        ref: 'weekly_closeout_' + ws,
      }),
    })
    adminPush = res.ok
  } catch (e) { console.error('[weekly-closeout] admin push falhou:', e) }

  let adminEmail = false
  if (resendKey) {
    const res = await sendResend(resendKey, ADMIN_EMAIL,
      'Fecho da semana ' + per + ' - acertos',
      buildAdminSummaryHtml(per, toPay, toReceive, zeroCount, boraMbway, problemas, excluidos))
    adminEmail = res.ok
  }

  return new Response(JSON.stringify({
    ok: true, week_start: ws, week_end: summary.week_end,
    subjects: weekRows.length, emails_sent: sent, emails_ja_enviados_antes: jaEnviados,
    emails_aguarda_dominio: queued, emails_skipped: skipped, force,
    problemas, excluidos, retidos,
    admin_push: adminPush, admin_email: adminEmail,
    to_pay: toPay.length, to_receive: toReceive.length, zero: zeroCount,
    emails_enabled: emailsEnabled, resend_key_present: !!resendKey, resend_key_origem: resendKeyOrigem,
  }), { status: 200, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })
})

// v4: devolve {ok, error} em vez de um booleano seco, para a causa da falha
// poder ser escrita na tabela e mostrada ao Danilo.
async function sendResend(key, to, subject, html) {
  if (!key) {
    console.log('[weekly-closeout] RESEND_API_KEY em falta')
    return { ok: false, error: 'RESEND_API_KEY em falta' }
  }
  try {
    const res = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: { 'Authorization': 'Bearer ' + key, 'Content-Type': 'application/json' },
      body: JSON.stringify({ from: EMAIL_FROM, to: [to], subject, html }),
    })
    if (res.ok) return { ok: true, error: null }
    const detalhe = await res.text().catch(() => '')
    console.error('[weekly-closeout] resend ' + res.status + ': ' + detalhe)
    return { ok: false, error: 'resend ' + res.status + ': ' + detalhe.slice(0, 300) }
  } catch (e) {
    console.error('[weekly-closeout] resend excecao:', e)
    return { ok: false, error: 'excecao: ' + String(e).slice(0, 300) }
  }
}

// v9: `fraseTrava` (ou null) = a linha fica guardada pela trava do recibo verde (ver logica.ts).
function buildReceiptHtml(r, boraMbway, fraseTrava = null) {
  const isOwe = r.direction === 'owes_bora'
  const isPay = r.direction === 'bora_pays'
  const net = eur(r.net_cents)
  const linhas = (Array.isArray(r.breakdown) ? r.breakdown : []).map((b) => {
    const v = b.value_cents ?? 0
    const sign = v < 0 ? '−' : ''
    const qty = b.qty != null ? ' <span style="color:#888">x' + b.qty + '</span>' : ''
    return '<tr><td style="padding:6px 0;color:#333">' + escapeHtml(b.label) + qty + '</td>' +
      '<td style="padding:6px 0;text-align:right;color:' + (v < 0 ? '#B45309' : '#111') + '">' + sign + eur(v) + '</td></tr>'
  }).join('')
  const cobranca = isOwe ? (
    '<div style="background:#FFF7ED;border:1px solid #FED7AA;border-radius:10px;padding:14px;margin-top:16px">' +
    '<div style="font-weight:700;color:#9A3412">A pagar à Bora: ' + net + '</div>' +
    (boraMbway
      ? '<div style="margin-top:6px;color:#7C2D12">Pague por <b>MB Way</b> para <b>' + escapeHtml(boraMbway) + '</b> · referência: fecho ' + ddmm(r.week_start_at) + '</div>'
      : '<div style="margin-top:6px;color:#7C2D12">Entraremos em contacto para combinar o acerto.</div>') +
    '</div>') : ''
  const receber = isPay ? blocoReceberHtml(net, fraseTrava)
    : '<div style="margin-top:16px;color:#555">Saldo da semana: <b>' + net + '</b></div>'

  return META + '<div style="font-family:system-ui,Arial,sans-serif;max-width:560px;margin:auto">' +
    '<div style="background:' + GREEN + ';color:#fff;padding:18px 20px;border-radius:12px 12px 0 0">' +
    '<div style="font-size:20px;font-weight:800">Bora</div>' +
    '<div style="opacity:.9">Fecho da semana ' + ddmm(r.week_start_at) + '-' + ddmm(r.week_end_at) + '</div></div>' +
    '<div style="border:1px solid #eee;border-top:0;border-radius:0 0 12px 12px;padding:20px">' +
    '<p style="margin:0 0 12px">Olá <b>' + escapeHtml(r.subject_name || '') + '</b>, aqui está o resumo da sua semana.</p>' +
    '<table style="width:100%;border-collapse:collapse;font-size:14px">' + linhas +
    '<tr><td colspan="2" style="border-top:1px solid #eee;padding-top:8px"></td></tr>' +
    '<tr><td style="font-weight:700">Saldo da semana</td>' +
    '<td style="text-align:right;font-weight:800;color:' + (isOwe ? '#B45309' : GREEN) + '">' + (isOwe ? '−' : '') + net + '</td></tr>' +
    '</table>' + (isOwe ? cobranca : receber) +
    '<p style="font-size:11px;color:#999;margin-top:20px">Bora App · fecho semanal automático</p></div></div>'
}

function buildAdminSummaryHtml(per, toPay, toReceive, zero, boraMbway, problemas, excluidos) {
  // v8: quem ficou de fora do fecho por ser demo, com o motivo.
  const excl = (excluidos && excluidos.length)
    ? '<h3 style="color:#6B7280;margin-bottom:4px">FORA DO FECHO POR SEREM DEMO (' + excluidos.length + ')</h3><ul>' +
      excluidos.map((x) => '<li><b>' + escapeHtml(x.name) + '</b> - ' + eur(x.amount_cents) + ' — ' + escapeHtml(x.motivo) + '</li>').join('') + '</ul>'
    : ''
  const li = (arr, boraPaga) => arr.length
    ? arr.map((x) => '<li><b>' + escapeHtml(x.name) + '</b> - ' + eur(x.amount_cents) + (comoPagar(x, boraPaga) ? ' · ' + escapeHtml(comoPagar(x, boraPaga)) : '') + ' <span style="color:#999">(' + x.type + ')</span></li>').join('')
    : '<li style="color:#999">ninguem</li>'
  const probs = (problemas && problemas.length)
    ? '<h3 style="color:#B45309;margin-bottom:4px">NÃO RECEBERAM O EMAIL (' + problemas.length + ')</h3><ul>' +
      problemas.map((x) => '<li><b>' + escapeHtml(x.name) + '</b> - ' + eur(x.amount_cents) +
        ' — ' + escapeHtml(x.motivo) + (x.mbway ? ' · tel ' + escapeHtml(x.mbway) : '') + '</li>').join('') + '</ul>'
    : ''
  return META + '<div style="font-family:system-ui,Arial,sans-serif;max-width:600px;margin:auto">' +
    '<h2 style="color:' + GREEN + '">Fecho da semana ' + per + '</h2>' +
    '<h3 style="color:#166534;margin-bottom:4px">A PAGAR (Bora paga)</h3><ul>' + li(toPay, true) + '</ul>' +
    '<h3 style="color:#9A3412;margin-bottom:4px">A RECEBER (devem à Bora)</h3><ul>' + li(toReceive, false) + '</ul>' +
    probs + excl +
    '<p style="color:#555">Zerados: <b>' + zero + '</b></p>' +
    (boraMbway ? '<p style="font-size:12px;color:#777">MB Way da Bora para cobranças: <b>' + escapeHtml(boraMbway) + '</b></p>' : '<p style="font-size:12px;color:#B45309">Falta definir o MB Way da Bora (Acertos da semana -> configurar).</p>') +
    '<p style="font-size:11px;color:#999;margin-top:20px">Bora App · fecho semanal · lembre-se de marcar os pagos no painel</p></div>'
}
