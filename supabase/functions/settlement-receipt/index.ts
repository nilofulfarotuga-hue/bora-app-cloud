// @ts-nocheck
// supabase/functions/settlement-receipt/index.ts
// F3 — comprovativo automatico do fecho semanal + cobranca de quem deve.
//
// Porque existe: ate 2026-09-07 o Danilo marcava "pago" no painel e a outra
// pessoa nao sabia de nada — tinha de lhe mandar o comprovativo a mao pelo
// Gmail. Aqui isso passa a ser automatico.
//
// Dois modos, um so sitio:
//   (sem mode) → despacha a fila `settlement_receipts` (comprovativos).
//   mode=reminders → lembra quem ficou a dever a Bora e avisa o Danilo.
//
// v2 (2026-09-07, pedido do Danilo): a cobranca deixa de ser uma mensagem so,
// sempre igual. Passa a SUBIR DE TOM conforme os dias que passam, e a falar
// diferente a um ESTAFETA e a um PARCEIRO, porque o que cada um deve e o risco
// que corre nao sao a mesma coisa:
//   nivel 1 (ate 10 dias)  — lembrete simpatico, so a dizer que falta.
//   nivel 2 (11 a 20 dias) — firme, ja diz que a conta pode ser limitada.
//   nivel 3 (21+ dias)     — ultimo aviso, conta em risco de suspensao.
// A cobranca repete-se sozinha nos dias marcados (hoje quarta e sexta) ate a
// pessoa pagar; assim que paga, o comprovativo sai e ela sai desta lista.
// Quem deve menos do que o piso settlement_reminder_min_cents nunca entra aqui.
//
// v3 (2026-11-09): o comprovativo e o push dizem o meio REAL do pagamento
// (settlement_receipts.payment_reference, copiado do acerto pelo gatilho). Antes diziam
// sempre "MB Way" — a Boom recebeu por transferencia e o email dizia MB Way. Sem meio
// claro: "Pagamento efetuado", sem inventar.
//
// Esta funcao NAO calcula dinheiro: le valores ja fechados e comunica-os.
//
// Chave do Resend: env primeiro, vault depois (mesmo padrao da v5 do
// weekly-closeout-digest — o projeto nunca teve a chave no env).
//
// Push: DATA-ONLY, sempre. Com bloco `notification` o Android desenha a notif
// pelo tray e o handler Flutter nao corre (cicatriz de 31/07 e 04/09).
//
// v4 (2026-12-05, missao sons-bora): cada push com o seu som nos aparelhos com a app nova
// (com `app_build`): comprovativo = `gorjeta`, cobranca = `aviso` (_shared/sons.ts). Continua
// DATA-ONLY; a app nova leva a mais `data.som` e, no iPhone, o som no `aps`. Aparelho com a
// app antiga recebe o push de sempre, igual byte a byte.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { exigirServidor, respostaAoPing } from '../_shared/chaves.ts'
import { secretKey } from '../_shared/keys.ts'
import { nomeDoSom, somAps, temSonsNovos } from '../_shared/sons.ts'
import { completarAparelhos, juntarAparelho } from '../_shared/sons_aparelhos.ts'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

const EMAIL_FROM = 'Bora App <fecho@boraguarda.com>'
const META = '<meta charset="utf-8">'
const GREEN = '#16A34A'
const MAX_TENTATIVAS = 6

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
function dataHoraPt(iso) {
  const d = new Date(iso)
  const p = (n) => String(n).padStart(2, '0')
  return p(d.getUTCDate()) + '/' + p(d.getUTCMonth() + 1) + '/' + d.getUTCFullYear() +
    ' as ' + p(d.getUTCHours()) + ':' + p(d.getUTCMinutes())
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })

  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const serviceKey = secretKey()

  // 31/10/2026 (chaves-varredura): só o servidor, pela regra da casa (_shared/chaves.ts) — a
  // service_role legada passa confirmada no Auth; sem ler o papel do JWT à mão.
  const bloqueio = await exigirServidor(req, corsHeaders)
  if (bloqueio) return bloqueio
  // O ping do vigia tem de responder ANTES de tudo: um corpo vazio manda os recibos a sério.
  const pong = await respostaAoPing(req, corsHeaders)
  if (pong) return pong
  // Avisos ao admin (notify-admin-urgent) vão com a chave de servidor DESTA função, em Bearer e em
  // apikey — antes reencaminhava o cabeçalho de quem chamou.
  const authHeader = `Bearer ${serviceKey}`

  let modo = 'receipts'
  let ensaio = false
  try {
    const b = await req.json()
    if (b?.mode === 'reminders') modo = 'reminders'
    if (b?.ensaio === true || b?.dry_run === true) ensaio = true
  } catch (_e) {}

  const supabase = createClient(supabaseUrl, serviceKey)

  // Chave do Resend: env primeiro, vault depois.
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
      console.error('[settlement-receipt] falhou ler a chave do vault:', e)
    }
  }

  const { data: mbwayRow } = await supabase.from('platform_settings')
    .select('value').eq('key', 'bora_mbway_phone').maybeSingle()
  const boraMbway = (typeof mbwayRow?.value === 'string' ? mbwayRow.value : '') || ''

  const fcm = ensaio ? null : await prepararFcm(supabase)

  if (modo === 'reminders') {
    return await correrLembretes(supabase, supabaseUrl, authHeader, resendKey, resendKeyOrigem, boraMbway, fcm, ensaio)
  }
  return await despacharFila(supabase, resendKey, resendKeyOrigem, boraMbway, fcm, supabaseUrl, authHeader)
})

// ---------------------------------------------------------------- comprovativos

async function despacharFila(supabase, resendKey, resendKeyOrigem, boraMbway, fcm, supabaseUrl, authHeader) {
  const { data: fila } = await supabase.from('settlement_receipts')
    .select('*').in('status', ['pending', 'failed']).lt('attempts', MAX_TENTATIVAS)
    .order('created_at', { ascending: true }).limit(50)

  let enviados = 0, semEmail = 0, falhados = 0, esgotados = 0
  const problemas = []

  for (const r of fila ?? []) {
    const html = comprovativoHtml(r, boraMbway)
    const tentativas = (r.attempts ?? 0) + 1
    const assunto = r.kind === 'paid'
      ? 'Comprovativo de pagamento · Bora'
      : 'Recebemos o seu pagamento de ' + eur(r.amount_cents) + ' · Bora'

    let status = 'failed'
    let erro = null

    const to = r.to_email && String(r.to_email).includes('@') ? String(r.to_email) : null
    if (!to) {
      status = 'skipped'
      erro = 'sem email valido'
      semEmail++
      problemas.push({ nome: r.subject_name, tipo: r.subject_type, motivo: erro, cents: r.amount_cents })
    } else {
      const res = await sendResend(resendKey, to, assunto, html)
      if (res.ok) { status = 'sent'; enviados++ } else {
        erro = res.error
        falhados++
        if (tentativas >= MAX_TENTATIVAS) {
          esgotados++
          problemas.push({ nome: r.subject_name, tipo: r.subject_type, motivo: 'desistiu apos ' + tentativas + ' tentativas: ' + erro, cents: r.amount_cents })
        }
      }
    }

    await supabase.from('settlement_receipts').update({
      status, attempts: tentativas, last_error: erro, html,
      sent_at: status === 'sent' ? new Date().toISOString() : null,
    }).eq('id', r.id)

    // Reforco no telemovel — data-only. Nunca trava o envio do email.
    if (status === 'sent' || status === 'skipped') {
      try {
        const titulo = r.kind === 'paid' ? 'Pagamento efetuado' : 'Pagamento recebido'
        // 09/11: antes "A Bora transferiu-lhe ..." — dizia o meio sem o saber.
        const corpo = corpoPushComprovativo(r)
        await empurrarParaPessoa(supabase, fcm, r.subject_type, r.subject_id, {
          type: 'settlement_receipt', title: titulo, body: corpo,
          kind: String(r.kind), week_start: String(r.week_start_at).slice(0, 10),
        })
      } catch (e) { console.error('[settlement-receipt] push falhou:', e) }
    }
  }

  // Se alguem ficou mesmo sem comprovativo, o Danilo tem de saber.
  if (problemas.length > 0) {
    await avisarDanilo(supabaseUrl, authHeader, 'Comprovativos por entregar',
      problemas.map((p) => '• ' + p.nome + ' ' + eur(p.cents) + ' — ' + p.motivo).join('\n'))
  }

  return new Response(JSON.stringify({
    ok: true, modo: 'receipts', na_fila: (fila ?? []).length,
    enviados, sem_email: semEmail, falhados, esgotados, problemas,
    resend_key_present: !!resendKey, resend_key_origem: resendKeyOrigem,
  }), { status: 200, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })
}

// ---------------------------------------------------------------- meio de pagamento
// 09/11/2026 (missao pendencias-2026-11-09, Bloco B): o comprovativo dizia SEMPRE "MB Way".
// O meio vem agora do texto que o painel grava em payment_reference no acerto; o gatilho
// _settlement_receipt_enqueue copia-o para settlement_receipts.payment_reference.
// So se diz o meio quando o texto o diz sem duvida: nenhum meio, ou dois meios no mesmo texto
// ("MB Way/transferencia"), da null e o comprovativo diz so "Pagamento efetuado". O texto da
// referencia em si NUNCA vai para o email (pode ter notas internas); so o meio e o numero MB Way.
function meioDoPagamento(ref) {
  const bruto = String(ref ?? '')
  const t = bruto.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
  if (!t.trim()) return null
  const achados = []
  if (/\btransfer|\biban\b|\bsepa\b/.test(t)) achados.push('transferencia')
  if (/\bmb\s*-?\s*way\b|\bmbway\b/.test(t)) achados.push('mbway')
  if (/\bstripe\b/.test(t)) achados.push('stripe')
  if (/\bdinheiro\b|\bnumerario\b|\bcash\b|\bem mao\b/.test(t)) achados.push('dinheiro')
  if (achados.length !== 1) return null
  const tipo = achados[0]
  let numero = null
  if (tipo === 'mbway') {
    // telemovel PT (91/92/93/96 + 7 algarismos), com ou sem +351 e espacos
    const m = bruto.match(/(?:\+?351[\s.]?)?(9[1236]\d(?:[\s.]?\d{3}){2})(?!\d)/)
    if (m) numero = m[1].replace(/[\s.]/g, '')
  }
  return { tipo, numero }
}

// Frase curta do meio, para o email (com HTML) e para o push (texto simples).
function textoDoMeio(meio, html) {
  if (!meio) return null
  const b = (s) => (html ? '<b>' + escapeHtml(s) + '</b>' : s)
  if (meio.tipo === 'transferencia') return 'por ' + b('transferência bancária')
  if (meio.tipo === 'stripe') return 'por ' + b('Stripe')
  if (meio.tipo === 'dinheiro') return 'em ' + b('dinheiro')
  return 'por ' + b('MB Way') + (meio.numero ? ' para ' + b(meio.numero) : '')
}

// Rotulo da linha "Meio" na tabela do comprovativo.
function rotuloDoMeio(meio) {
  if (meio.tipo === 'transferencia') return 'Transferência bancária'
  if (meio.tipo === 'stripe') return 'Stripe'
  if (meio.tipo === 'dinheiro') return 'Dinheiro'
  return 'MB Way' + (meio.numero ? ' ' + meio.numero : '')
}

// Corpo do push do comprovativo (texto simples, PT-PT).
function corpoPushComprovativo(r) {
  const meio = textoDoMeio(meioDoPagamento(r.payment_reference), false)
  return r.kind === 'paid'
    ? 'A Bora pagou-lhe ' + eur(r.amount_cents) + (meio ? ' ' + meio : '') +
      ', referente à semana de ' + ddmm(r.week_start_at) + '.'
    : 'Recebemos o seu acerto de ' + eur(r.amount_cents) + (meio ? ' ' + meio : '') + '. Conta certa, obrigado.'
}

function comprovativoHtml(r, boraMbway) {
  const pago = r.kind === 'paid'
  const valor = eur(r.amount_cents)
  const quando = dataHoraPt(r.sent_at ?? new Date().toISOString())
  const referencia = 'fecho ' + ddmm(r.week_start_at)
  const meio = meioDoPagamento(r.payment_reference)
  const meioHtml = textoDoMeio(meio, true)

  const caixa = pago
    ? '<div style="background:#F0FDF4;border:1px solid #BBF7D0;border-radius:10px;padding:14px;margin-top:16px">' +
      '<div style="font-weight:700;color:#166534;font-size:18px">Recebeu ' + valor + '</div>' +
      '<div style="margin-top:6px;color:#14532D">' +
      (meioHtml ? (meio.tipo === 'dinheiro' ? 'Entregue ' : 'Enviado ') + meioHtml + '.' : 'Pagamento efetuado.') +
      '</div></div>'
    : '<div style="background:#F0FDF4;border:1px solid #BBF7D0;border-radius:10px;padding:14px;margin-top:16px">' +
      '<div style="font-weight:700;color:#166534;font-size:18px">Recebemos ' + valor + '</div>' +
      '<div style="margin-top:6px;color:#14532D">' + (meioHtml ? 'Pago ' + meioHtml + '. ' : '') +
      'A sua conta desta semana fica <b>certa</b>. Obrigado.</div></div>'

  const titulo = pago ? 'Comprovativo de pagamento' : 'Pagamento recebido'
  const intro = pago
    ? 'confirmamos o pagamento do seu acerto da semana.'
    : 'confirmamos que recebemos o seu acerto da semana.'

  return META + '<div style="font-family:system-ui,Arial,sans-serif;max-width:560px;margin:auto">' +
    '<div style="background:' + GREEN + ';color:#fff;padding:18px 20px;border-radius:12px 12px 0 0">' +
    '<div style="font-size:20px;font-weight:800">Bora</div>' +
    '<div style="opacity:.9">' + titulo + '</div></div>' +
    '<div style="border:1px solid #eee;border-top:0;border-radius:0 0 12px 12px;padding:20px">' +
    '<p style="margin:0 0 12px">Olá <b>' + escapeHtml(r.subject_name || '') + '</b>, ' + intro + '</p>' +
    caixa +
    '<table style="width:100%;border-collapse:collapse;font-size:14px;margin-top:16px">' +
    '<tr><td style="padding:6px 0;color:#666">Valor</td><td style="padding:6px 0;text-align:right;font-weight:700">' + valor + '</td></tr>' +
    '<tr><td style="padding:6px 0;color:#666">Data</td><td style="padding:6px 0;text-align:right">' + quando + '</td></tr>' +
    '<tr><td style="padding:6px 0;color:#666">Referência</td><td style="padding:6px 0;text-align:right">' + escapeHtml(referencia) + '</td></tr>' +
    // Antes: "Pago para MB Way <numero da Bora>" em TODOS os recebidos, mesmo sem se saber o meio.
    (meio
      ? '<tr><td style="padding:6px 0;color:#666">Meio</td><td style="padding:6px 0;text-align:right">' +
        escapeHtml(rotuloDoMeio(meio)) + '</td></tr>'
      : '') +
    '</table>' +
    '<p style="font-size:12px;color:#777;margin-top:18px">Guarde este email como comprovativo. Se algum valor não bater certo, responda a esta mensagem.</p>' +
    '<p style="font-size:11px;color:#999;margin-top:14px">Bora App · fecho semanal automático</p></div></div>'
}

// ---------------------------------------------------------------- cobranca

// Um parceiro e uma loja; os outros papeis todos andam na rua. O que devem, e
// o que arriscam, sao coisas diferentes — e por isso a mensagem tambem e.
function ehParceiro(tipo) { return tipo === 'partner' }

function nivelDe(dias) {
  if (dias >= 21) return 3
  if (dias >= 11) return 2
  return 1
}

function textoLembrete(d) {
  const nivel = nivelDe(d.dias ?? 0)
  const loja = ehParceiro(d.subject_type)
  const valor = eur(d.cents)
  const semana = ddmm(d.week_start_at)

  // De onde vem o dinheiro, na lingua de cada um.
  const origem = loja
    ? 'Este valor é dos pedidos que os clientes pagaram em dinheiro e ficaram na caixa da loja.'
    : 'Este valor é do dinheiro que recebeu dos clientes em mão e ainda não entregou.'

  if (nivel === 1) {
    return {
      assunto: 'Falta acertar ' + valor + ' da semana de ' + semana + ' · Bora',
      faixa: 'Acerto por regularizar',
      cor: { fundo: '#FFF7ED', borda: '#FED7AA', texto: '#9A3412', escuro: '#7C2D12' },
      abertura: 'o acerto da semana de ' + semana + ' ainda está por regularizar.',
      destaque: 'Falta pagar ' + valor,
      corpo: origem + ' Quando puder, é só enviar e fica tudo certo.',
      push: 'Faltam ' + valor + ' da semana de ' + semana + '.',
    }
  }
  if (nivel === 2) {
    return {
      assunto: '2.º aviso — ' + valor + ' por regularizar · Bora',
      faixa: '2.º aviso de acerto',
      cor: { fundo: '#FFF7ED', borda: '#FDBA74', texto: '#9A3412', escuro: '#7C2D12' },
      abertura: 'já passaram ' + d.dias + ' dias e o acerto da semana de ' + semana + ' continua por pagar.',
      destaque: 'Em falta: ' + valor,
      corpo: origem + (loja
        ? ' Enquanto não for acertado, a loja pode deixar de receber pedidos novos no Bora.'
        : ' Enquanto não for acertado, pode deixar de receber pedidos no Bora.') +
        ' Se houver alguma coisa errada nas contas, responda a este email que resolvemos.',
      push: '2.º aviso: ' + valor + ' por acertar há ' + d.dias + ' dias.',
    }
  }
  return {
    assunto: 'Último aviso — conta em risco · Bora',
    faixa: 'Último aviso',
    cor: { fundo: '#FEF2F2', borda: '#FECACA', texto: '#991B1B', escuro: '#7F1D1D' },
    abertura: 'este é o último aviso sobre o acerto da semana de ' + semana +
      ', que está por pagar há ' + d.dias + ' dias.',
    destaque: 'Em falta: ' + valor,
    corpo: origem + (loja
      ? ' Se não for acertado nos próximos dias, a loja fica suspensa no Bora e deixa de aparecer aos clientes.'
      : ' Se não for acertado nos próximos dias, a conta fica suspensa e deixa de receber pedidos.') +
      ' Se não conseguir pagar tudo de uma vez, responda a este email e combinamos.',
    push: 'Último aviso: ' + valor + ' por acertar. A conta está em risco.',
  }
}

async function correrLembretes(supabase, supabaseUrl, authHeader, resendKey, resendKeyOrigem, boraMbway, fcm, ensaio) {
  const { data: devedores, error } = await supabase.rpc('settlement_debtors', { p_max_weeks: null })
  if (error) {
    return new Response(JSON.stringify({ ok: false, error: 'debtors_failed', detail: error.message }),
      { status: 500, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })
  }

  let enviados = 0, semEmail = 0
  const linhasDanilo = []
  const detalhe = []

  for (const d of devedores ?? []) {
    const t = textoLembrete(d)
    const valor = eur(d.cents)
    const periodo = ddmm(d.week_start_at)
    const nivel = nivelDe(d.dias ?? 0)

    linhasDanilo.push('• ' + d.subject_name + ' ' + valor + ' — ' + d.dias + ' dias, ' +
      (nivel === 3 ? 'ULTIMO AVISO' : nivel === 2 ? '2.º aviso' : '1.º aviso') +
      (d.subject_phone ? ' (tel: ' + d.subject_phone + ')' : ''))
    detalhe.push({ nome: d.subject_name, tipo: d.subject_type, cents: d.cents, dias: d.dias, nivel, assunto: t.assunto })

    if (ensaio) continue

    const to = d.subject_email && String(d.subject_email).includes('@') ? String(d.subject_email) : null
    if (!to) { semEmail++ } else {
      const res = await sendResend(resendKey, to, t.assunto, lembreteHtml(d, t, boraMbway))
      if (res.ok) enviados++
    }

    try {
      await empurrarParaPessoa(supabase, fcm, d.subject_type, d.subject_id, {
        type: 'settlement_reminder',
        title: nivel === 3 ? 'Conta em risco' : 'Acerto por regularizar',
        body: t.push + (boraMbway ? ' MB Way ' + boraMbway + '.' : ''),
        week_start: String(d.week_start_at).slice(0, 10),
        nivel: String(nivel),
      })
    } catch (e) { console.error('[settlement-receipt] push do lembrete falhou:', e) }
  }

  let avisoDanilo = false
  if (!ensaio && (devedores ?? []).length > 0) {
    avisoDanilo = await avisarDanilo(supabaseUrl, authHeader,
      'Acertos por receber (' + devedores.length + ')', linhasDanilo.join('\n'))
  }

  return new Response(JSON.stringify({
    ok: true, modo: 'reminders', ensaio, devedores: (devedores ?? []).length,
    emails_enviados: enviados, sem_email: semEmail, aviso_danilo: avisoDanilo, detalhe,
    resend_key_present: !!resendKey, resend_key_origem: resendKeyOrigem,
  }), { status: 200, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })
}

function lembreteHtml(d, t, boraMbway) {
  return META + '<div style="font-family:system-ui,Arial,sans-serif;max-width:560px;margin:auto">' +
    '<div style="background:' + GREEN + ';color:#fff;padding:18px 20px;border-radius:12px 12px 0 0">' +
    '<div style="font-size:20px;font-weight:800">Bora</div>' +
    '<div style="opacity:.9">' + escapeHtml(t.faixa) + '</div></div>' +
    '<div style="border:1px solid #eee;border-top:0;border-radius:0 0 12px 12px;padding:20px">' +
    '<p style="margin:0 0 12px">Olá <b>' + escapeHtml(d.subject_name || '') + '</b>, ' + escapeHtml(t.abertura) + '</p>' +
    '<div style="background:' + t.cor.fundo + ';border:1px solid ' + t.cor.borda + ';border-radius:10px;padding:14px">' +
    '<div style="font-weight:700;color:' + t.cor.texto + ';font-size:18px">' + escapeHtml(t.destaque) + '</div>' +
    (boraMbway
      ? '<div style="margin-top:8px;color:' + t.cor.escuro + '">Pague por <b>MB Way</b> para <b>' + escapeHtml(boraMbway) + '</b>.</div>'
      : '<div style="margin-top:8px;color:' + t.cor.escuro + '">Entraremos em contacto para combinar o acerto.</div>') +
    '<div style="margin-top:6px;color:' + t.cor.escuro + ';font-size:13px">Referência: fecho ' + ddmm(d.week_start_at) + '</div>' +
    '</div>' +
    '<p style="margin-top:16px;color:#444;font-size:14px">' + escapeHtml(t.corpo) + '</p>' +
    '<p style="font-size:12px;color:#777;margin-top:16px">Assim que pagar, recebe o comprovativo por email. Se já pagou, ignore esta mensagem.</p>' +
    '<p style="font-size:11px;color:#999;margin-top:14px">Bora App · fecho semanal automático</p></div></div>'
}

// ---------------------------------------------------------------- envio

async function sendResend(key, to, subject, html) {
  if (!key) {
    console.log('[settlement-receipt] RESEND_API_KEY em falta')
    return { ok: false, error: 'RESEND_API_KEY em falta (nem no env nem no vault)' }
  }
  try {
    const res = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: { 'Authorization': 'Bearer ' + key, 'Content-Type': 'application/json' },
      body: JSON.stringify({ from: EMAIL_FROM, to: [to], subject, html }),
    })
    if (res.ok) return { ok: true, error: null }
    const detalhe = await res.text().catch(() => '')
    console.error('[settlement-receipt] resend ' + res.status + ': ' + detalhe)
    return { ok: false, error: 'resend ' + res.status + ': ' + detalhe.slice(0, 300) }
  } catch (e) {
    console.error('[settlement-receipt] resend excecao:', e)
    return { ok: false, error: 'excecao: ' + String(e).slice(0, 300) }
  }
}

async function avisarDanilo(supabaseUrl, authHeader, titulo, corpo) {
  try {
    const res = await fetch(supabaseUrl + '/functions/v1/notify-admin-urgent', {
      method: 'POST',
      headers: { 'Authorization': authHeader, 'apikey': secretKey(), 'Content-Type': 'application/json' },
      body: JSON.stringify({
        kind: 'generic', title: titulo, body: String(corpo).slice(0, 900),
        route: '/admin/acertos-semana', ref: 'settlement_cobranca',
      }),
    })
    return res.ok
  } catch (e) {
    console.error('[settlement-receipt] aviso ao Danilo falhou:', e)
    return false
  }
}

// ---------------------------------------------------------------- push

async function prepararFcm(supabase) {
  const projectId = Deno.env.get('FIREBASE_PROJECT_ID')
  const raw = Deno.env.get('FIREBASE_SERVICE_ACCOUNT')
  if (!projectId || !raw) return null
  try {
    return { projectId, accessToken: await getFirebaseAccessToken(JSON.parse(raw)) }
  } catch (e) {
    console.error('[settlement-receipt] Firebase auth error:', e)
    return null
  }
}

// Manda para TODOS os aparelhos da pessoa, seja qual for o papel: quem acumula
// papeis e uma pessoa so, e o comprovativo e dela (PADRAO_BORA 1.25).
async function empurrarParaPessoa(supabase, fcm, tipo, subjectId, dados) {
  if (!fcm) return 0
  const { data: uid } = await supabase.rpc('settlement_subject_user_id',
    { p_type: tipo, p_subject_id: String(subjectId) })
  if (!uid) return 0

  const tokens = new Map() // v4: token → plataforma e versao da app
  const { data: linhas } = await supabase.from('provider_push_tokens')
    .select('fcm_token,platform,app_build').eq('user_id', uid).eq('active', true)
  for (const l of linhas ?? []) if (l?.fcm_token) juntarAparelho(tokens, l.fcm_token, l)
  const { data: user } = await supabase.from('users')
    .select('fcm_token').eq('id', uid).maybeSingle()
  if (user?.fcm_token) juntarAparelho(tokens, user.fcm_token)
  if (tokens.size === 0) return 0

  // v4 (sons-bora): comprovativo e extrato = gorjeta; cobranca e o resto = aviso.
  const som = dados?.type === 'settlement_receipt' || dados?.type === 'partner_statement' ? 'gorjeta' : 'aviso'
  const dadosNovos = { ...dados, som: nomeDoSom(som) }
  await completarAparelhos(supabase, tokens)

  const url = 'https://fcm.googleapis.com/v1/projects/' + fcm.projectId + '/messages:send'
  let enviados = 0
  for (const [token, aparelho] of tokens) {
    // DATA-ONLY de proposito: com bloco `notification` o handler Flutter nao
    // corre e a notificacao desaparece sozinha.
    // v4: na app antiga `sound` fica undefined e nao vai no JSON (push igual ao de sempre).
    const message = {
      message: {
        token,
        data: temSonsNovos(aparelho) ? dadosNovos : dados,
        android: { priority: 'high' },
        apns: { headers: { 'apns-priority': '10' }, payload: { aps: { 'content-available': 1, sound: somAps(som, aparelho, undefined) } } },
      },
    }
    try {
      const res = await fetch(url, {
        method: 'POST',
        headers: { 'Authorization': 'Bearer ' + fcm.accessToken, 'Content-Type': 'application/json' },
        body: JSON.stringify(message),
      })
      if (res.ok) enviados++
      else console.error('[settlement-receipt] FCM ' + res.status + ': ' + (await res.text().catch(() => '')))
    } catch (e) {
      console.error('[settlement-receipt] FCM excecao:', e)
    }
  }
  return enviados
}

async function getFirebaseAccessToken(serviceAccount) {
  const now = Math.floor(Date.now() / 1000)
  const header = { alg: 'RS256', typ: 'JWT' }
  const payloadJwt = {
    iss: serviceAccount.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    exp: now + 3600,
    iat: now,
  }
  const signingInput = b64url(JSON.stringify(header)) + '.' + b64url(JSON.stringify(payloadJwt))
  const pemBody = serviceAccount.private_key
    .replace(/-----BEGIN PRIVATE KEY-----/g, '')
    .replace(/-----END PRIVATE KEY-----/g, '')
    .replace(/\s/g, '')
  const keyBytes = Uint8Array.from(atob(pemBody), (c) => c.charCodeAt(0))
  const cryptoKey = await crypto.subtle.importKey(
    'pkcs8', keyBytes, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign'],
  )
  const sigBuffer = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5', cryptoKey, new TextEncoder().encode(signingInput),
  )
  const jwt = signingInput + '.' + b64urlBytes(new Uint8Array(sigBuffer))
  const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: jwt,
    }),
  })
  const tokenData = await tokenRes.json()
  if (!tokenData.access_token) throw new Error('Google token exchange failed')
  return tokenData.access_token
}

function b64url(str) {
  return btoa(unescape(encodeURIComponent(str))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '')
}
function b64urlBytes(bytes) {
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '')
}

// Para a pre-visualizacao local (docs/acertos/provas-meio-2026-11-09): ler o texto do push e o
// meio sem mandar nada a ninguem. Nao mudam o que a funcao faz no ar.
export { comprovativoHtml, corpoPushComprovativo, meioDoPagamento }
