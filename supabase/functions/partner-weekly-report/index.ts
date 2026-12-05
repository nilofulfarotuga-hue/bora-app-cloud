// @ts-nocheck
// supabase/functions/partner-weekly-report/index.ts
// Missão parceiros-fidelidade-relatorio-2026-12-05, BLOCO A (ordem do Danilo, 05/12/2026 08:29 e
// 08:47): todas as segundas de manhã cada loja parceira ativa recebe o resumo da semana anterior
// (pedidos, vendas, acerto, prato mais vendido, hora mais forte e UMA dica tirada dos números).
//
// Não calcula dinheiro: lê a RPC partner_weekly_report_data (mesmas contas da app do parceiro) e
// escreve o texto em ./logica.ts (PT-PT ou inglês, por restaurants.partner_lang).
//
// CANAL. 1.º seria o WhatsApp (restaurants.whatsapp), mas hoje o único envio proativo de WhatsApp
// é a fila whatsapp_saida, PARADA por ordem do Danilo — esta função NUNCA lhe escreve. Por isso o
// relatório vai por email (Resend, o mesmo caminho do weekly-closeout-digest e do
// monthly-partner-statement: remetente fecho@boraguarda.com, contas demo e endereços mortos nunca
// recebem, platform_settings.weekly_digest_emails_enabled manda). O texto de WhatsApp fica gravado
// no registo para o dia em que houver um canal.
//
// Registo: partner_weekly_report_log (uma linha por tentativa; o painel admin mostra a última).
//
// Corpo aceite (service_role do pg_cron, ou um admin com sessão a partir do painel):
//   { cron: true }                         só corre à segunda às 9h de Lisboa (pg_cron às 08 e 09 UTC)
//   { partner_id }                         só esta loja
//   { week_start }                         qualquer instante dentro da semana (por defeito: a semana passada)
//   { modo: 'envio' | 'previa' | 'teste' } previa = só monta e grava, não envia;
//                                          teste = envia ao email do admin (boraappbora@gmail.com) com [TESTE]
//   { force: true }                        reenvia mesmo já enviado (botão "Reenviar" do painel)

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { secretKey } from '../_shared/keys.ts'
import { exigirServidorOuAdmin, respostaAoPing, utilizadorDoPedido } from '../_shared/chaves.ts'
import { deveEnviar, horaDoEnvio, mensagem } from './logica.ts'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

const ADMIN_EMAIL = 'boraappbora@gmail.com'
const EMAIL_FROM = 'Bora App <fecho@boraguarda.com>'

const TERMINACOES_MORTAS = ['.test', '.invalid', '.example', '.localhost', '.local',
  'example.com', 'example.org', 'example.net']
const CAIXAS_INVENTADAS = ['test', 'teste', 'testes', 'testing', 'newuser', 'demo',
  'exemplo', 'example', 'noreply', 'no-reply', 'asdf', 'qwerty']
const FORNECEDORES_GRANDES = ['gmail.com', 'hotmail.com', 'outlook.com', 'outlook.pt',
  'live.com', 'yahoo.com', 'icloud.com', 'sapo.pt']

function enderecoMorto(email) {
  const e = String(email || '').trim().toLowerCase()
  if (!e.includes('@')) return true
  if (TERMINACOES_MORTAS.some((f) => e.endsWith(f))) return true
  const [caixa, dominio] = e.split('@')
  return FORNECEDORES_GRANDES.includes(dominio) && CAIXAS_INVENTADAS.includes(caixa.split('+')[0])
}

function json(body, status = 200) {
  return new Response(JSON.stringify(body),
    { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })
}

async function sendResend(key, to, subject, html, text) {
  if (!key) return { ok: false, error: 'RESEND_API_KEY em falta' }
  try {
    const res = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: { 'Authorization': 'Bearer ' + key, 'Content-Type': 'application/json' },
      body: JSON.stringify({ from: EMAIL_FROM, to: [to], subject, html, text }),
    })
    const txt = await res.text().catch(() => '')
    if (res.ok) {
      let id = null
      try { id = JSON.parse(txt)?.id ?? null } catch (_e) {}
      return { ok: true, error: null, id }
    }
    return { ok: false, error: 'resend ' + res.status + ': ' + txt.slice(0, 300) }
  } catch (e) {
    return { ok: false, error: 'excecao: ' + String(e).slice(0, 300) }
  }
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })
  const bloqueio = await exigirServidorOuAdmin(req, corsHeaders)
  if (bloqueio) return bloqueio
  const pong = await respostaAoPing(req, corsHeaders)
  if (pong) return pong

  let b = {}
  try { b = await req.json() } catch (_e) {}

  if (b?.cron === true && !horaDoEnvio()) {
    return json({ ok: true, skipped: 'fora da hora (so segunda as 9h de Lisboa)' })
  }

  const modo = ['previa', 'teste'].includes(b?.modo) ? b.modo : 'envio'
  const partnerId = b?.partner_id ? String(b.partner_id) : null
  const weekStart = b?.week_start ? String(b.week_start) : null
  const force = b?.force === true
  let pedidoPor = null
  try { pedidoPor = (await utilizadorDoPedido(req))?.id ?? null } catch (_e) {}

  const supabase = createClient(Deno.env.get('SUPABASE_URL'), secretKey())

  async function setting(key) {
    const { data } = await supabase.from('platform_settings').select('value').eq('key', key).maybeSingle()
    return data?.value
  }
  const geral = await setting('partner_weekly_report_enabled')
  const geralLigado = !(geral === false || geral === 'false')
  if (modo === 'envio' && !geralLigado) {
    return json({ ok: true, skipped: 'relatorio semanal desligado (partner_weekly_report_enabled=false)' })
  }
  const emailsGate = await setting('weekly_digest_emails_enabled')
  const emailsLigados = emailsGate === true || emailsGate === 'true'

  let resendKey = Deno.env.get('RESEND_API_KEY') ?? null
  if (!resendKey) {
    try {
      const { data } = await supabase.rpc('get_resend_key')
      if (data && String(data).trim()) resendKey = String(data).trim()
    } catch (e) { console.error('[partner-weekly-report] vault:', e) }
  }

  let lojas = []
  if (partnerId) {
    lojas = [{ partner_id: partnerId }]
  } else {
    const { data, error } = await supabase.rpc('partner_weekly_report_lojas')
    if (error) return json({ ok: false, error: 'lojas_falhou', detail: error.message }, 500)
    lojas = data ?? []
  }

  async function destino(email) {
    const to = email && !enderecoMorto(email) ? String(email).trim() : null
    if (!to) return { to: null, motivo: email ? 'endereço que não recebe correio (' + email + ')' : 'loja sem email' }
    try {
      const { data: isDemo } = await supabase.rpc('is_demo_email', { p_email: to })
      if (isDemo === true) return { to: null, motivo: 'conta de demonstração (' + to + ')' }
    } catch (e) { console.error('[partner-weekly-report] is_demo_email:', e) }
    if (!emailsLigados) return { to: null, motivo: 'envio de emails desligado (weekly_digest_emails_enabled)' }
    return { to, motivo: null }
  }

  const resultados = []
  for (const l of lojas) {
    const { data: d, error: dErr } = await supabase.rpc('partner_weekly_report_data',
      { p_restaurant_id: l.partner_id, p_week_start: weekStart })
    if (dErr || !d?.ok) {
      resultados.push({ partner_id: l.partner_id, estado: 'falhou', motivo: dErr?.message ?? d?.error ?? 'sem dados' })
      continue
    }
    const m = mensagem(d)
    const linha = {
      partner_id: d.loja.id,
      week_start_at: d.semana.inicio,
      week_end_at: d.semana.fim,
      modo,
      idioma: m.lingua,
      assunto: modo === 'teste' ? '[TESTE] ' + m.assunto : m.assunto,
      texto: m.texto,
      html: m.html,
      dados: d,
      pedido_por: pedidoPor,
      canal: 'nenhum',
      destino: null,
      estado: 'saltado',
      motivo: null,
      resend_id: null,
      enviado_em: null,
    }

    if (modo === 'previa') {
      const r = deveEnviar(d)
      linha.estado = 'previa'
      linha.canal = d.loja.email ? 'email' : 'nenhum'
      linha.destino = d.loja.email ?? null
      linha.motivo = r.enviar ? 'pré-visualização: seria enviado' : 'pré-visualização: não seria enviado — ' + r.motivo
    } else if (modo === 'teste') {
      // Envio de teste REAL: vai ao email do admin, nunca à loja.
      const res = await sendResend(resendKey, ADMIN_EMAIL, linha.assunto, m.html, m.texto)
      linha.canal = 'email'
      linha.destino = ADMIN_EMAIL
      linha.estado = res.ok ? 'enviado' : 'falhou'
      linha.motivo = res.ok ? 'envio de teste ao admin' : res.error
      linha.resend_id = res.id ?? null
      linha.enviado_em = res.ok ? new Date().toISOString() : null
    } else {
      const r = deveEnviar(d)
      if (!r.enviar) {
        linha.motivo = r.motivo
      } else {
        const { data: ja } = await supabase.from('partner_weekly_report_log').select('id')
          .eq('partner_id', d.loja.id).eq('week_start_at', d.semana.inicio)
          .eq('modo', 'envio').eq('estado', 'enviado').limit(1)
        if ((ja ?? []).length && !force) {
          resultados.push({ partner_id: d.loja.id, nome: d.loja.nome, estado: 'ja_enviado' })
          continue
        }
        const v = await destino(d.loja.email)
        linha.canal = 'email'
        linha.destino = v.to
        if (!v.to) {
          linha.motivo = v.motivo
        } else {
          const res = await sendResend(resendKey, v.to, m.assunto, m.html, m.texto)
          linha.estado = res.ok ? 'enviado' : 'falhou'
          linha.motivo = res.ok
            ? (d.loja.whatsapp ? 'email (WhatsApp ainda sem canal de envio)' : null)
            : res.error
          linha.resend_id = res.id ?? null
          linha.enviado_em = res.ok ? new Date().toISOString() : null
        }
      }
    }

    const { error: logErr } = await supabase.from('partner_weekly_report_log').insert(linha)
    resultados.push({
      partner_id: d.loja.id, nome: d.loja.nome, idioma: m.lingua, estado: linha.estado,
      canal: linha.canal, destino: linha.destino, motivo: linha.motivo, resend_id: linha.resend_id,
      assunto: linha.assunto, texto: m.texto, log_erro: logErr?.message ?? null,
    })
  }

  return json({ ok: true, modo, week_start: weekStart, emails_ligados: emailsLigados, resultados })
})
