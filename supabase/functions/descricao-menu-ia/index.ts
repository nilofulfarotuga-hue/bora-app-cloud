// @ts-nocheck
// supabase/functions/descricao-menu-ia/index.ts  v1  2026-12-06
//
// nota-90-2026-12-05, bloco B17 "IA de menu": o parceiro pede uma DESCRIÇÃO e as ETIQUETAS
// (vegetariano, picante, sem glúten) de um prato. A IA só SUGERE: a sugestão fica em
// public.menu_ia_sugestoes com estado 'sugerido' (o cliente nunca a vê). O parceiro corrige e aprova
// na app (RPC menu_ia_aprovar); só aí products.description / diet_tags mudam.
//
// Quem chama: utilizador com sessão que é admin ou dono da loja do prato. Nunca um cliente.
// Interruptor: platform_settings.feature_menu_ia_descricoes (desligado -> { ok:false, reason:'desligado' }).
// Ração: platform_settings.menu_ia_racao_diaria por loja e por dia (RPC menu_ia_pode_pedir); cada
// chamada ao Claude gasta 1 ANTES de chamar (RPC menu_ia_reservar, tabela menu_ia_pedidos).
//
// IA: SÓ o Claude (claudePrimeiro, robô 'edge-descricao-menu', Claude Haiku). Fala com pessoas
// (o parceiro, e o texto vai para o cliente): nunca motores grátis. O porteiro ia_claude_pode decide
// e cada chamada fica em public.ia_gastos (claude.ts). Sem Claude: { ok:false, reason:'ia_indisponivel' }.
//
// Foto: esta função NUNCA lê nem mexe na foto do prato (retoque por decidir: b17/POR-DECIDIR.md).
// Não toca em preços, opções, alergénios nem stock.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { claudePrimeiro, extrairJson } from '../_shared/claude.ts'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  })

const PROMPT =
  'Escreves descrições de pratos para o menu de um restaurante em português de Portugal (PT-PT). ' +
  'Recebes o nome do prato, a descrição atual (pode estar vazia) e a categoria. Devolves JSON ESTRITO ' +
  '(sem markdown) com este formato: {"descricao": "...", "tags": ["vegetariano"|"picante"|"sem_gluten", ...]}. ' +
  'Regras da descrição: 1 ou 2 frases, no máximo 220 caracteres, apetitosa mas honesta; só ingredientes ' +
  'que estão no nome ou na descrição atual ou que são parte óbvia do prato; nunca inventes preços, ' +
  'quantidades, prémios, origem ou promessas de saúde; sem emojis, sem maiúsculas a gritar. ' +
  'Regras das etiquetas: "vegetariano" só se é claro que não leva carne nem peixe; "picante" só se o ' +
  'nome ou a descrição dizem picante/piri-piri/malagueta; "sem_gluten" SÓ se o texto diz expressamente ' +
  '"sem glúten" (segurança alimentar). Na dúvida, não ponhas a etiqueta.'

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })
  if (req.method !== 'POST') return json({ ok: false, error: 'metodo' }, 405)

  const url = Deno.env.get('SUPABASE_URL')!
  const anon = Deno.env.get('SUPABASE_ANON_KEY')!
  const servico = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? Deno.env.get('SUPABASE_SECRET_KEY')
  if (!url || !anon || !servico) return json({ ok: false, error: 'env_em_falta' }, 500)

  // 1) Quem é: sessão obrigatória.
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
  const produtoId = typeof corpo?.product_id === 'string' ? corpo.product_id : null
  if (!produtoId) return json({ ok: false, error: 'falta_product_id' }, 400)

  const bd = createClient(url, servico, { auth: { persistSession: false } })

  // 2) Interruptor do painel.
  const { data: cfg } = await bd.from('platform_settings').select('value')
    .eq('key', 'feature_menu_ia_descricoes').maybeSingle()
  if (cfg?.value !== true && cfg?.value !== 'true') return json({ ok: false, reason: 'desligado' })

  // 3) O prato e a permissão (dono da loja ou admin), pela mesma regra da base.
  const { data: prato } = await bd.from('products')
    .select('id, name, description, category, restaurant_id')
    .eq('id', produtoId).maybeSingle()
  if (!prato) return json({ ok: false, error: 'produto_nao_existe' }, 404)
  const { data: pode } = await comoUtilizador.rpc('menu_ia_pode_pedir', { p_restaurant_id: prato.restaurant_id })
  if (!pode || pode.motivo === 'nao_e_a_tua_loja') return json({ ok: false, error: 'nao_e_a_tua_loja' }, 403)
  if (pode.pode !== true) return json({ ok: false, reason: pode.motivo ?? 'racao_esgotada', usadas: pode.usadas, racao: pode.racao })

  // 4) Claude (Haiku). Sem reserva grátis: texto que vai ao cliente e conversa com o parceiro.
  const nome = String(prato.name ?? '').slice(0, 200)
  if (nome.trim().length < 2) return json({ ok: false, reason: 'sem_nome' })
  // Gasta 1 da ração ANTES do Claude: cada chamada paga conta, mesmo que a
  // resposta não sirva ou a gravação falhe (o botão não fica a gastar sem fim).
  const { data: reserva, error: erroReserva } = await bd.rpc('menu_ia_reservar', { p_product_id: prato.id })
  if (erroReserva || reserva?.ok !== true) {
    return json({ ok: false, reason: reserva?.motivo ?? 'racao_esgotada', usadas: reserva?.usadas, racao: reserva?.racao })
  }
  const diag = { erro: null, http: null, modelo: null }
  const r = await claudePrimeiro({
    robo: 'edge-descricao-menu',
    prioridade: 2,
    modelo: 'claude-haiku-5-5',
    system: PROMPT,
    messages: [{
      role: 'user',
      content: `Nome: ${nome}\nDescrição atual: ${String(prato.description ?? '').slice(0, 600)}\nCategoria: ${String(prato.category ?? '').slice(0, 80)}`,
    }],
    maxTokens: 1024,
    utilizadorId: uid,
    diagnostico: diag,
  })
  if (!r) return json({ ok: false, reason: 'ia_indisponivel', detalhe: diag.erro })
  let saida: any = null
  try { saida = extrairJson(r.texto) } catch { saida = null }
  const descricao = typeof saida?.descricao === 'string' ? saida.descricao.trim().slice(0, 600) : ''
  if (!descricao) return json({ ok: false, reason: 'ia_sem_texto' })
  const tags = Array.isArray(saida?.tags) ? saida.tags.map((t: unknown) => String(t)) : []

  // 5) Guarda como SUGERIDO (a função filtra as etiquetas e volta a ver a ração).
  const { data: guardado, error } = await bd.rpc('menu_ia_guardar_sugestao', {
    p_product_id: prato.id,
    p_descricao: descricao,
    p_etiquetas: tags,
    p_motor: r.modelo,
  })
  if (error || guardado?.ok !== true) {
    return json({ ok: false, reason: guardado?.motivo ?? 'gravar' })
  }
  return json({ ok: true, sugestao: { id: guardado.id, descricao: guardado.descricao, etiquetas: guardado.etiquetas } })
})
