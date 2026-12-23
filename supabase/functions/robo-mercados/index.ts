// robo-mercados — missão robo-precos-2026-12-21 (ordem do Danilo 21/12 09:32 e 09:34).
//
// O mesmo motor para os mercados não-parceiros que estão na Glovo da Guarda (Continente, Auchan):
// lê a loja na Glovo com a loja aberta, a 1 pedido a cada 1,5 s, e PÁRA à primeira recusa (429).
// Liga cada produto pelo código da loja (id = prefixo + externalId); sem código, só com nome E
// tamanho iguais. O preço decide-o o servidor, numa função só (robo_precos_aplicar, regra única):
// base = o maior valor cujo ×1,15 não passa a Glovo; nunca baixa; só sobe; > 50% fica por confirmar;
// cópia antes de gravar; registo em catalog_price_updates com a fonte.
//
// A 1.ª corrida de cada loja é ENSAIO (robo_mercados_config.ensaio): só conta, não grava preços.
// Leu zero, ou falharam todas as categorias = corrida em erro + aviso no Telegram, nunca "ok".
//
// Corre só no servidor: robo_mercados_iniciar (relógio ou "Atualizar agora" no painel) cria a corrida
// (estado a_ler) e o relógio robo-mercados-tick chama esta função de minuto a minuto até acabar.

import { createClient, type SupabaseClient } from 'jsr:@supabase/supabase-js@2'
import { chamadaDoServidor } from '../_shared/chaves.ts'
import { ligar, type ProdutoBora } from './regras.ts'
import { caminhoMenu, glovo, lerCategoria, type Loja, montarFila, type Progresso } from './leitura.ts'

const ORCAMENTO_MS = 95_000 // trabalho por chamada (a Edge tem 150 s)
const LOTE_RPC = 1000

type Cfg = {
  loja: string
  nome: string
  fonte: string
  ligado: boolean
  ensaio: boolean
  glovo_store_id: string
  glovo_address_id: string
  glovo_slug: string
  prefixos: string[]
}

async function avisar(sb: SupabaseClient, texto: string) {
  const { error } = await sb.rpc('robo_glovo_avisar', { p_texto: texto })
  if (error) console.error('aviso telegram falhou:', error.message)
}

async function gravar(sb: SupabaseClient, id: number, campos: Record<string, unknown>) {
  const { error } = await sb.from('robo_glovo_corridas').update(campos).eq('id', id)
  if (error) throw new Error('gravar corrida: ' + error.message)
}

async function produtosDaLoja(sb: SupabaseClient, loja: string): Promise<(ProdutoBora & { is_available: boolean })[]> {
  const out: (ProdutoBora & { is_available: boolean })[] = []
  for (let de = 0; ; de += 1000) {
    const { data, error } = await sb.from('products').select('id,name,is_available,peso_medio_kg,variable_weight').eq('restaurant_id', loja).order('id').range(de, de + 999)
    if (error) throw new Error('products: ' + error.message)
    out.push(...((data ?? []) as any[]))
    if (!data || data.length < 1000) break
  }
  return out
}

async function falhar(sb: SupabaseClient, c: any, cfg: Cfg, motivo: string, prog?: Progresso) {
  await gravar(sb, c.id, {
    estado: 'erro', erro: motivo, terminada_em: new Date().toISOString(), lock_ate: null,
    lidos: Object.keys(prog?.produtos ?? {}).length, pedidos_glovo: prog?.pedidos ?? 0, falhas: prog?.falhas?.length ?? 0,
    progresso: { fase: 'feito', falhas: (prog?.falhas ?? []).slice(0, 30) },
  })
  await avisar(sb, `⚠️ Robô de preços — ${cfg.nome} (Glovo): ${motivo}. Nada foi mudado.`)
  return { erro: motivo }
}

async function aplicar(sb: SupabaseClient, c: any, cfg: Cfg, prog: Progresso) {
  const lidos = prog.produtos ?? {}
  const nLidos = Object.keys(lidos).length
  const nCats = prog.fila?.length ?? 0
  if (nLidos === 0) {
    return await falhar(sb, c, cfg, (prog.categoriasOk ?? 0) === 0 && nCats > 0 ? `falharam todas as ${nCats} categorias` : 'leu zero produtos', prog)
  }
  const db = await produtosDaLoja(sb, cfg.loja)
  const lig = ligar(lidos, db, cfg.prefixos)
  if (!lig.itens.length) return await falhar(sb, c, cfg, `li ${nLidos} produtos mas nenhum ligou a um produto da Bora`, prog)

  const soma = { ligados: 0, subiram: 0, por_confirmar: 0, mais_baratos_na_fonte: 0, iguais: 0, aplicados: 0, somaPct: 0, max: 0 }
  const exemplos: any[] = []
  const exemplosPc: any[] = []
  for (let i = 0; i < lig.itens.length; i += LOTE_RPC) {
    const lote = lig.itens.slice(i, i + LOTE_RPC).map(({ id, plataforma, nome }) => ({ id, plataforma, nome }))
    const { data, error } = await sb.rpc('robo_precos_aplicar', {
      p_fonte: 'glovo', p_loja: cfg.loja, p_itens: lote, p_ensaio: !!c.ensaio, p_corrida: c.id,
    })
    if (error) throw new Error('robo_precos_aplicar: ' + error.message)
    const r = data as any
    soma.ligados += r.ligados
    soma.subiram += r.subiram
    soma.por_confirmar += r.por_confirmar
    soma.mais_baratos_na_fonte += r.mais_baratos_na_fonte
    soma.iguais += r.iguais
    soma.aplicados += (r.aplicados ?? []).length
    soma.somaPct += Number(r.media_subida_pct ?? 0) * r.subiram
    soma.max = Math.max(soma.max, Number(r.max_subida_pct ?? 0))
    for (const e of r.exemplos ?? []) if (exemplos.length < 10) exemplos.push(e)
    for (const e of r.exemplos_por_confirmar ?? []) if (exemplosPc.length < 10) exemplosPc.push(e)
  }
  const media = soma.subiram ? Math.round((soma.somaPct / soma.subiram) * 10) / 10 : null
  const conhecidos = db.filter((p) => p.is_available).length
  await gravar(sb, c.id, {
    estado: c.ensaio ? 'ensaio' : 'ok',
    terminada_em: new Date().toISOString(),
    lock_ate: null,
    lidos: nLidos,
    conhecidos,
    cobertura: conhecidos ? Math.round((soma.ligados / conhecidos) * 1000) / 10 : null,
    pedidos_glovo: prog.pedidos ?? 0,
    falhas: prog.falhas?.length ?? 0,
    ligados: soma.ligados,
    subiram: soma.subiram,
    por_confirmar: soma.por_confirmar,
    media_subida: media,
    max_subida: soma.subiram ? soma.max : null,
    mudou_preco: c.ensaio ? 0 : soma.aplicados,
    exemplos: {
      por_codigo: lig.porCodigo, por_nome: lig.porNome, sem_ligacao: lig.semLigacao, ambiguos: lig.ambiguos, sem_preco: lig.semPreco,
      ao_peso_fora: lig.aoQuilo,
      mais_baratos_na_fonte: soma.mais_baratos_na_fonte, iguais: soma.iguais, subidas: exemplos, por_confirmar: exemplosPc,
    },
    progresso: { fase: 'feito', categorias: nCats, falhas: (prog.falhas ?? []).slice(0, 30) },
  })
  await avisar(
    sb,
    `${c.ensaio ? '🧪' : '🛒'} Robô de preços — ${cfg.nome} (Glovo${c.ensaio ? ', ENSAIO: nada gravado' : ''}): li ${nLidos} em ${nCats} categorias, ` +
      `liguei ${soma.ligados} (${lig.porCodigo} pelo código, ${lig.porNome} por nome e tamanho), ` +
      `${c.ensaio ? 'subiriam' : 'subiram'} ${soma.subiram}${media !== null ? ` (média ${media}%, máximo ${soma.max}%)` : ''}, ` +
      `por confirmar ${soma.por_confirmar}, mais baratos na Glovo (não baixei) ${soma.mais_baratos_na_fonte}. Ver no painel: Robôs de preços.`,
  )
  return { feito: true, lidos: nLidos, ...soma, media }
}

async function passo(sb: SupabaseClient, c: any, cfg: Cfg) {
  const L: Loja = { storeId: cfg.glovo_store_id, addressId: cfg.glovo_address_id, slug: cfg.glovo_slug }
  const t0 = Date.now()
  const prog: Progresso = c.progresso ?? {}
  if (!prog.fase) {
    const r = await glovo(L, caminhoMenu(L))
    if (r.status === 429) return await falhar(sb, c, cfg, 'a Glovo recusou o menu (429): parei', prog)
    if (r.status !== 200 || !r.json) return await falhar(sb, c, cfg, `menu da Glovo HTTP ${r.status}`, prog)
    const fila = montarFila(r.json)
    if (!fila.length) return await falhar(sb, c, cfg, 'menu da Glovo sem categorias (loja fechada?)', prog)
    Object.assign(prog, { fase: 'categorias', fila, i: 0, produtos: {}, falhas: [], pedidos: 1, categoriasOk: 0 })
  }
  if (prog.fase === 'categorias') {
    while ((prog.i ?? 0) < prog.fila!.length && Date.now() - t0 < ORCAMENTO_MS) {
      const res = await lerCategoria(L, prog.fila![prog.i!], prog)
      if (res === '429') return await falhar(sb, c, cfg, `a Glovo recusou (429) na categoria ${prog.i! + 1} de ${prog.fila!.length}: parei`, prog)
      if (res === 'ok') prog.categoriasOk = (prog.categoriasOk ?? 0) + 1
      prog.i = prog.i! + 1
    }
    if (prog.i! < prog.fila!.length) {
      await gravar(sb, c.id, { progresso: prog, lock_ate: null, lidos: Object.keys(prog.produtos!).length, pedidos_glovo: prog.pedidos })
      return { continua: true, categoria: prog.i, de: prog.fila!.length, produtos: Object.keys(prog.produtos!).length }
    }
    prog.fase = 'aplicar'
    if (Date.now() - t0 > 60_000) {
      await gravar(sb, c.id, { progresso: prog, lock_ate: null, lidos: Object.keys(prog.produtos!).length })
      return { leitura_feita: true }
    }
  }
  if (prog.fase === 'aplicar') return await aplicar(sb, c, cfg, prog)
  return { nada: true }
}

function json(o: unknown, status = 200) {
  return new Response(JSON.stringify(o), { status, headers: { 'Content-Type': 'application/json' } })
}

// Quem chama (cron pelo _order_edit_http) espera só 5 s: responde logo e trabalha em segundo plano
// (o mesmo caminho do robo-glovo-restaurantes).
declare const EdgeRuntime: { waitUntil(p: Promise<unknown>): void } | undefined

async function trabalhar(sb: SupabaseClient, corpo: any): Promise<unknown> {
  let q = sb.from('robo_glovo_corridas').select('*').eq('estado', 'a_ler').order('id').limit(1)
  if (corpo?.corrida_id) q = sb.from('robo_glovo_corridas').select('*').eq('estado', 'a_ler').eq('id', corpo.corrida_id).limit(1)
  const { data: linhas, error } = await q
  if (error) return { erro: error.message }
  const c = linhas?.[0]
  if (!c) return { nada: 'sem corridas por fazer' }

  const { data: cfg } = await sb.from('robo_mercados_config').select('*').eq('loja', c.loja).maybeSingle()
  if (!cfg || cfg.fonte !== 'glovo') return { nada: 'loja sem leitura pela Glovo: ' + c.loja }

  // tranca: uma chamada de cada vez por corrida
  const agora = new Date().toISOString()
  const { data: tranca } = await sb
    .from('robo_glovo_corridas')
    .update({ lock_ate: new Date(Date.now() + 170_000).toISOString() })
    .eq('id', c.id)
    .or(`lock_ate.is.null,lock_ate.lt."${agora}"`)
    .select('id')
  if (!tranca?.length) return { ocupada: c.id }

  try {
    const r = await passo(sb, c, cfg as Cfg)
    return { corrida: c.id, loja: c.loja, ...r }
  } catch (e) {
    const msg = String(e instanceof Error ? e.message : e).slice(0, 400)
    await gravar(sb, c.id, { estado: 'erro', erro: msg, terminada_em: new Date().toISOString(), lock_ate: null }).catch(() => {})
    await avisar(sb, `⚠️ Robô de preços — ${cfg.nome}: parou com erro. ${msg.slice(0, 200)}`)
    return { corrida: c.id, erro: msg }
  }
}

Deno.serve(async (req) => {
  const url = Deno.env.get('SUPABASE_URL') ?? ''
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
  // 23/12/2026: qualquer chave secreta do servidor (nova ou legada confirmada), não só a "default"
  if (!(await chamadaDoServidor(req))) return json({ erro: 'só o servidor' }, 403)
  const sb = createClient(url, serviceKey, { auth: { persistSession: false } })
  const corpo = await req.json().catch(() => ({}))
  const trabalho = trabalhar(sb, corpo)
    .then((r) => console.log('robo-mercados', JSON.stringify(r)))
    .catch((e) => console.error('robo-mercados:', String(e)))
  if (typeof EdgeRuntime !== 'undefined' && EdgeRuntime?.waitUntil) {
    EdgeRuntime.waitUntil(trabalho)
    return json({ aceite: true }, 202)
  }
  await trabalho
  return json({ feito: true })
})
