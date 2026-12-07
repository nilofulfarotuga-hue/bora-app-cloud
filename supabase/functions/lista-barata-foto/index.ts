// @ts-nocheck
// supabase/functions/lista-barata-foto/index.ts  v1  2026-12-06
//
// nota-90 B33 — "Lista mais barata da Guarda": o cliente fotografa a lista de compras (papel ou
// ecrã) e esta função devolve os produtos escritos, para a app os comparar com
// lista_mais_barata(). Só LÊ a foto: não compara, não mexe em carrinho, preços nem dinheiro.
//
// Quem chama: utilizador com sessão (JWT da app). Corpo: { imagem_base64, mime }
//   mime: image/jpeg | image/png | image/webp (até 5 MB).
//
// Passos:
//   1. lista_barata_foto_reservar() com o JWT do cliente — interruptor feature_lista_mais_barata e
//      ração lista_barata_fotos_por_dia (por cliente, hora de Lisboa, com tranca). A foto conta
//      logo aqui, mesmo que o Claude falhe (não se pode gastar duas vezes a mesma vez).
//   2. Claude Haiku por _shared/claude.ts (porteiro ia_claude_pode, cada chamada em ia_gastos,
//      robô 'edge-lista-barata'). NUNCA motores grátis: a lista pode ter o nome ou a morada da
//      pessoa. Sem Claude, a app pede para escrever a lista à mão.
//   3. Devolve { ok, itens: [{ nome, unidades }] } (no máximo 40). A foto não fica guardada.
//
// Precisa de supabase/migrations/PROPOSTA_20261206_nota90_b33_parte1_*.sql e _parte2_*.sql aplicadas.
// Deploy: skill deploy-edge-function (verify_jwt = true).

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { claudePrimeiro, extrairJson } from '../_shared/claude.ts'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

const ROBO = 'edge-lista-barata'
const MIMES = ['image/jpeg', 'image/png', 'image/webp']
const MAX_BYTES = 5 * 1024 * 1024
const MAX_ITENS = 40

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  })

const PROMPT =
  'Lês fotografias de listas de compras de supermercado (escritas à mão ou num ecrã), em Portugal. ' +
  'Devolve SÓ um JSON: {"itens":[{"nome":"...","unidades":1}]}. Regras: ' +
  '1) Um item por produto escrito, pela ordem da lista. ' +
  '2) "nome" em português de Portugal, minúsculas, como a pessoa escreveu (corrige só erros óbvios de ' +
  'leitura); mantém o tamanho se estiver escrito (ex.: "leite meio gordo 1l", "arroz 1kg"). ' +
  '3) "unidades" é a quantidade de embalagens quando está escrita ("2x", "3 pacotes de", "x6"); senão 1; ' +
  'máximo 20. Um número que faz parte do produto ("12 ovos", "6 rolos") fica no nome. ' +
  '4) Ignora nomes de pessoas, moradas, telefones, preços, datas e tudo o que não for um produto. ' +
  '5) Se não houver lista de compras na imagem, devolve {"itens":[]}. Nunca escrevas mais nada.'

/** Limpa o que o modelo devolveu: só nomes de produto curtos e unidades entre 1 e 20. */
export function itensLimpos(bruto: unknown): Array<{ nome: string; unidades: number }> {
  const lista = Array.isArray((bruto as any)?.itens) ? (bruto as any).itens : Array.isArray(bruto) ? bruto : []
  const out: Array<{ nome: string; unidades: number }> = []
  for (const e of lista) {
    const nome = typeof e === 'string' ? e : typeof e?.nome === 'string' ? e.nome : ''
    const limpo = nome.replace(/\s+/g, ' ').trim().slice(0, 80)
    if (limpo.length < 2) continue
    const u = Number.parseInt(String(e?.unidades ?? 1), 10)
    out.push({ nome: limpo, unidades: Number.isFinite(u) ? Math.min(20, Math.max(1, u)) : 1 })
    if (out.length >= MAX_ITENS) break
  }
  return out
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })
  if (req.method !== 'POST') return json({ ok: false, error: 'metodo' }, 405)

  const url = Deno.env.get('SUPABASE_URL')!
  const anon = Deno.env.get('SUPABASE_ANON_KEY')!
  if (!url || !anon) return json({ ok: false, error: 'env_em_falta' }, 500)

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
  const mime = typeof corpo?.mime === 'string' ? corpo.mime.toLowerCase() : ''
  const b64 = typeof corpo?.imagem_base64 === 'string' ? corpo.imagem_base64.replace(/^data:[^,]*,/, '') : ''
  if (!MIMES.includes(mime)) return json({ ok: false, reason: 'formato' })
  if (b64.length < 100 || Math.floor((b64.length * 3) / 4) > MAX_BYTES) return json({ ok: false, reason: 'tamanho' })

  // 1. Interruptor + ração (a foto conta já).
  const { data: pode, error: erroPode } = await comoUtilizador.rpc('lista_barata_foto_reservar')
  if (erroPode || !pode) return json({ ok: false, reason: 'servidor_sem_lista' })
  if (!pode.pode) {
    return json({ ok: false, reason: pode.motivo ?? 'desligado', usadas: pode.usadas, racao: pode.racao })
  }

  // 2. Claude Haiku (ia_gastos fica gravado dentro de claudePrimeiro). Sem motores grátis.
  const diagnostico = { erro: null, http: null, modelo: null }
  const r = await claudePrimeiro({
    robo: ROBO,
    prioridade: 1,
    modelo: 'claude-haiku-5-5',
    system: PROMPT,
    messages: [{
      role: 'user',
      content: [
        { type: 'image', source: { type: 'base64', media_type: mime, data: b64 } },
        { type: 'text', text: 'Lê esta lista de compras.' },
      ],
    }],
    maxTokens: 1024,
    utilizadorId: uid,
    diagnostico,
  })
  if (!r?.texto) {
    console.log(`lista-barata-foto: sem leitura (${diagnostico.erro ?? 'sem resposta'})`)
    return json({ ok: false, reason: 'ia_indisponivel', usadas: pode.usadas, racao: pode.racao })
  }

  // 3. Só os produtos.
  let bruto: unknown = null
  try {
    bruto = extrairJson(r.texto)
  } catch {
    bruto = null
  }
  const itens = itensLimpos(bruto)
  return json({ ok: true, itens, usadas: pode.usadas, racao: pode.racao })
})
