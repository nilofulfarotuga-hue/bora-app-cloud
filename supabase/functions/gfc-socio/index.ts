// @ts-nocheck
// supabase/functions/gfc-socio/index.ts  v1  2026-12-03
//
// Formulário "Torna-te sócio" do site do Guarda FC SAD (pedido da Dina, 03/12/2026).
// Recebe a inscrição do site e manda-a por email ao clube (info.guardafcsad@gmail.com),
// com Responder-a = email do candidato, para o clube tratar diretamente com ele.
// NÃO guarda nada em base de dados: os dados pessoais ficam só no email do clube.
// Público (sem JWT): a defesa é a lista de origens, o campo-isco e a validação aqui.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const PARA_CLUBE = 'info.guardafcsad@gmail.com'
const PARA_TESTE = 'boraappbora@gmail.com'
const DE = 'Site Guarda FC <site@boraguarda.com>'
const ORIGENS = ['https://guardafcsad.com', 'https://www.guardafcsad.com', 'https://guarda-fc-v8.pages.dev', 'http://localhost:8765']

function cors(origin: string) {
  const ok = ORIGENS.includes(origin) || /^https:\/\/[a-z0-9-]+\.guarda-fc(-v8)?\.pages\.dev$/.test(origin)
  return {
    'Access-Control-Allow-Origin': ok ? origin : ORIGENS[0],
    'Access-Control-Allow-Headers': 'content-type',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Vary': 'Origin',
  }
}

Deno.serve(async (req) => {
  const origin = req.headers.get('Origin') ?? ''
  const h = cors(origin)
  if (req.method === 'OPTIONS') return new Response('ok', { headers: h })
  const json = (o: any, s = 200) => new Response(JSON.stringify(o), { status: s, headers: { ...h, 'Content-Type': 'application/json' } })
  if (req.method !== 'POST') return json({ ok: false, error: 'metodo' }, 405)
  if (h['Access-Control-Allow-Origin'] !== origin) return json({ ok: false, error: 'origem' }, 403)

  let b: any = {}
  try { b = await req.json() } catch (_e) { return json({ ok: false, error: 'json' }, 400) }

  // campo-isco: robôs preenchem tudo; pessoas não veem este campo
  if (b.empresa) return json({ ok: true })
  // quem envia em menos de 4 s depois de abrir a página é robô
  if (typeof b.t === 'number' && b.t < 4000) return json({ ok: true })

  const s = (v: any, max = 200) => String(v ?? '').replace(/[\u0000-\u001f]/g, ' ').trim().slice(0, max)
  const d = {
    nome: s(b.nome, 120), nacionalidade: s(b.nacionalidade, 60), nascimento: s(b.nascimento, 10),
    morada: s(b.morada, 200), codpostal: s(b.codpostal, 20), localidade: s(b.localidade, 80), pais: s(b.pais, 60),
    email: s(b.email, 120), telefone: s(b.telefone, 30), nif: s(b.nif, 20), mensagem: s(b.mensagem, 600),
    idioma: s(b.idioma, 5), consentimento: b.consentimento === true,
  }
  const falta = ['nome', 'nacionalidade', 'nascimento', 'morada', 'codpostal', 'localidade', 'email', 'telefone'].filter((k) => !d[k])
  if (falta.length) return json({ ok: false, error: 'campos', campos: falta }, 422)
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(d.email)) return json({ ok: false, error: 'email' }, 422)
  if (!/^\d{4}-\d{2}-\d{2}$/.test(d.nascimento)) return json({ ok: false, error: 'nascimento' }, 422)
  if (!d.consentimento) return json({ ok: false, error: 'consentimento' }, 422)

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!)
  let key = Deno.env.get('RESEND_API_KEY') ?? null
  if (!key) { const { data: k } = await admin.rpc('get_resend_key'); if (k && String(k).trim()) key = String(k).trim() }
  if (!key) return json({ ok: false, error: 'envio' }, 500)

  const teste = b.teste === true
  const [y, m, dd] = d.nascimento.split('-')
  const linhas: [string, string][] = [
    ['Nome completo', d.nome], ['Nacionalidade', d.nacionalidade], ['Data de nascimento', `${dd}/${m}/${y}`],
    ['Morada', d.morada], ['Código postal', d.codpostal], ['Localidade', d.localidade], ['País', d.pais || '—'],
    ['Email', d.email], ['Telemóvel', d.telefone], ['NIF', d.nif || '—'], ['Mensagem', d.mensagem || '—'],
    ['Idioma do site', d.idioma || 'pt'], ['Consentimento de dados', 'Sim'],
  ]
  const esc = (x: string) => x.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
  const quando = new Date().toLocaleString('pt-PT', { timeZone: 'Europe/Lisbon' })
  const html = `<div style="font-family:Arial,sans-serif;max-width:560px">
<h2 style="color:#c8102e;margin:0 0 6px">Nova inscrição de sócio</h2>
<p style="margin:0 0 16px;color:#555">Recebida pelo site a ${esc(quando)}. Quota: 150 € por ano.${teste ? ' <b>(TESTE — ignorar)</b>' : ''}</p>
<table style="border-collapse:collapse;width:100%">${linhas.map(([k, v]) => `<tr><td style="padding:7px 10px;border-bottom:1px solid #eee;color:#666;width:42%">${k}</td><td style="padding:7px 10px;border-bottom:1px solid #eee"><b>${esc(v)}</b></td></tr>`).join('')}</table>
<p style="margin-top:18px;color:#555">Para responder ao candidato, basta carregar em Responder: o email vai diretamente para ${esc(d.email)}.</p></div>`
  const r = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      from: DE, to: [teste ? PARA_TESTE : PARA_CLUBE], reply_to: d.email,
      subject: `${teste ? '[TESTE] ' : ''}Nova inscrição de sócio — ${d.nome}`, html,
    }),
  })
  if (!r.ok) return json({ ok: false, error: 'envio' }, 502)
  return json({ ok: true })
})
