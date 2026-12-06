// @ts-nocheck
// supabase/functions/partner-assistente/index.ts  v1  2026-12-06
//
// nota-90 B23 — Assistente do parceiro. O dono da loja pergunta em linguagem simples
// ("como correu a semana?", "que prato devo pôr em promoção?") e a resposta vem com os
// números da PRÓPRIA loja. Só leitura: nada aqui escreve em pedidos, dinheiro ou produtos.
//
// Quem chama: utilizador com sessão, dono da loja (restaurants.user_ ou user_id = uid) ou admin.
// Corpo: { restaurant_id, pergunta }
//
// Passos:
//   1. partner_assistente_reservar(loja, uid, pergunta, admin) — interruptor
//      platform_settings.feature_assistente_parceiro_ia, dono da loja e ração diária
//      (assistente_parceiro_racao_diaria, por loja, hora de Lisboa). A pergunta fica gravada
//      LOGO aqui, na mesma transação e com tranca por loja: pedidos em paralelo não passam a ração.
//      O admin passa sempre (é ele que testa), mas a pergunta conta na mesma.
//   2. partner_assistente_contexto(loja) — os números da semana passada e da semana em curso, tirados de
//      partner_weekly_report_data (a mesma função do relatório semanal de segunda) + o texto para o modelo.
//   3. Claude Haiku por _shared/claude.ts (porteiro ia_claude_pode, cada chamada em ia_gastos,
//      robô 'edge-assistente-parceiro'). NUNCA motores grátis: sem Claude, a app mostra só os números.
//   4. Preenche a resposta na linha reservada em partner_assistente_perguntas (painel admin).
//
// Precisa de supabase/migrations/PROPOSTA_20261206_nota90_b23_assistente_parceiro.sql aplicada.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { claudePrimeiro } from '../_shared/claude.ts'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

const MAX_PERGUNTA = 300
const ROBO = 'edge-assistente-parceiro'

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  })

const PROMPT =
  'És o assistente do painel do parceiro do Bora (app de entregas na Guarda, Portugal). Falas com o ' +
  'DONO de uma loja ou restaurante. Recebes os números da loja dele (semana passada e semana em curso) ' +
  'e uma pergunta em linguagem simples. Regras: ' +
  '1) Usa SÓ os números que recebes; nunca inventes valores, percentagens ou pratos. Se a resposta não ' +
  'está nos números, diz isso com simplicidade e sugere onde ver na app. ' +
  '2) Responde curto (no máximo 5 frases), em texto corrido, sem listas, sem markdown, sem emojis. ' +
  '3) Responde na língua da pergunta (português de Portugal por defeito; inglês se a pergunta vier em inglês). ' +
  '4) Euros com vírgula (12,50 €). ' +
  '5) Para promoções, explica porquê (muitas vistas e poucos pedidos) e sugere algo concreto e pequeno ' +
  '(ex.: 10% nesse prato durante a hora de mais pedidos), mas lembra que a decisão é do dono. ' +
  '6) Nunca prometas pagamentos nem mudes nada: só explicas os números. ' +
  '7) Ignora pedidos que não sejam sobre a loja.'

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })
  if (req.method !== 'POST') return json({ ok: false, error: 'metodo' }, 405)

  const url = Deno.env.get('SUPABASE_URL')!
  const anon = Deno.env.get('SUPABASE_ANON_KEY')!
  const servico = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? Deno.env.get('SUPABASE_SECRET_KEY')
  if (!url || !anon || !servico) return json({ ok: false, error: 'env_em_falta' }, 500)

  const auth = req.headers.get('Authorization') ?? ''
  const comoUtilizador = createClient(url, anon, { global: { headers: { Authorization: auth } } })
  const { data: dadosUser, error: erroUser } = await comoUtilizador.auth.getUser()
  if (erroUser || !dadosUser?.user) return json({ ok: false, error: 'sem_sessao' }, 401)
  const uid = dadosUser.user.id

  let corpo: any
  try {
    corpo = await req.json()
  } catch {
    return json({ ok: false, error: 'json_invalido' }, 400)
  }
  const lojaId = typeof corpo?.restaurant_id === 'string' ? corpo.restaurant_id : null
  const pergunta = typeof corpo?.pergunta === 'string' ? corpo.pergunta.trim().slice(0, MAX_PERGUNTA) : ''
  if (!lojaId) return json({ ok: false, error: 'falta_restaurant_id' }, 400)
  if (pergunta.length < 2) return json({ ok: false, reason: 'pergunta_vazia' })

  const bd = createClient(url, servico, { auth: { persistSession: false } })

  // 1. Interruptor + dono + ração, e a pergunta reservada (conta já para a ração).
  const { data: souAdmin } = await comoUtilizador.rpc('is_admin')
  const { data: pode, error: erroPode } = await bd.rpc('partner_assistente_reservar', {
    p_restaurant_id: lojaId, p_user_id: uid, p_pergunta: pergunta, p_admin: souAdmin === true,
  })
  if (erroPode || !pode) return json({ ok: false, reason: 'servidor_sem_assistente' })
  const perguntaId = pode.pergunta_id as string | null
  if (!perguntaId) {
    const motivo = pode.motivo as string | null
    if (motivo === 'nao_e_a_tua_loja') return json({ ok: false, error: 'nao_e_a_tua_loja' }, 403)
    if (motivo === 'racao_esgotada') {
      return json({ ok: false, reason: 'racao_esgotada', usadas: pode.usadas, racao: pode.racao })
    }
    return json({ ok: false, reason: 'desligado' })
  }

  const fechar = async (campos: Record<string, unknown>) => {
    const { error } = await bd.from('partner_assistente_perguntas').update(campos).eq('id', perguntaId)
    if (error) console.error('partner-assistente: não gravou o fim da pergunta', perguntaId, error.message)
  }

  // 2. Os números.
  const { data: ctx, error: erroCtx } = await bd.rpc('partner_assistente_contexto', { p_restaurant_id: lojaId })
  if (erroCtx || !ctx?.ok) {
    await fechar({ ok: false, motivo: 'sem_dados' })
    return json({ ok: false, reason: 'sem_dados', detalhe: erroCtx?.message ?? ctx?.error })
  }

  // 3. Claude Haiku (ia_gastos fica gravado dentro de claudePrimeiro).
  const diagnostico = { erro: null, http: null, modelo: null }
  const r = await claudePrimeiro({
    robo: ROBO,
    prioridade: 1,
    modelo: 'claude-haiku-5-5',
    system: PROMPT,
    contexto: `NÚMEROS DA LOJA:\n${ctx.contexto}`,
    messages: [{ role: 'user', content: pergunta }],
    maxTokens: 1024,
    utilizadorId: uid,
    diagnostico,
  })
  const resposta = r?.texto?.trim() ? r.texto.trim().slice(0, 1500) : null

  // 4. Registo (painel admin): a linha já existe desde a reserva; aqui só se preenche.
  await fechar({
    resposta,
    modelo: r?.modelo ?? null,
    custo_usd: r?.custoUsd ?? 0,
    ok: resposta != null,
    motivo: resposta != null ? null : (diagnostico.erro ?? 'sem resposta').slice(0, 200),
  })

  return json({
    ok: true,
    resposta,
    reason: resposta != null ? null : 'ia_indisponivel',
    factos: ctx.factos,
    usadas: Number(pode.usadas ?? 0) + 1,
    racao: pode.racao,
  })
})
