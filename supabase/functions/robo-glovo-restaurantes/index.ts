// robo-glovo-restaurantes — missão robo-glovo-mcdonalds-2026-12-01.
//
// Mantém o catálogo de um restaurante não-parceiro (hoje: McDonald's da Guarda) igual ao do Glovo,
// só com produtos que existem no balcão. Corre só no servidor: o pg_cron chama esta função
// (segunda 15:30 de Lisboa, com a loja aberta; a 21/12 passou das 06:30 porque o menu vinha vazio com a
// loja fechada) e o "Atualizar agora" do painel também. A configuração de cada loja
// está em robo_glovo_rest_config (loja do Glovo, site oficial, divisor do preço): para pôr o
// Burger King ou o KFC basta uma linha nova.
//
// Fases de uma corrida (o progresso fica em robo_glovo_corridas.progresso; se o tempo acabar, o
// tick de minuto a minuto chama outra vez e continua):
//   fotos   → produtos da loja com a foto ainda no endereço do Glovo passam a ter a foto no Storage
//   glovo   → lê o menu da loja no Glovo, secção a secção (1 pedido a cada 1,5 s por causa do 429)
//   site    → tenta ler o site oficial da marca e guarda os nomes em robo_glovo_balcao; se o site
//             recusar (o mcdonalds.pt recusa servidores com 403), usa a última lista guardada
//   aplicar → preço (só sobe, divisor), esgotado/saiu, produtos novos (só com prova no balcão)
//
// Regras (detalhe e testes em regras.ts / regras_test.ts):
// - preço: decide-o o servidor, numa função só para todas as fontes (robo_precos_aplicar, regra única de
//   21/12): base = o maior valor cujo ×1,15 não passa a Glovo; nunca baixa; > 50% fica por confirmar;
// - menu do Glovo vazio = tenta outra vez 20 minutos depois (até 3 vezes) antes de dar erro;
// - ENSAIO (robo_glovo_rest_config.ensaio): a 1.ª corrida só conta, não grava nada;
// - não pisa o que foi mudado à mão no painel (preço, à venda);
// - saiu do Glovo ou esgotado: is_available=false com removal_reason; só volta o que o robô escondeu;
// - produto novo só entra se o nome existir no site oficial; senão vai para "por confirmar";
// - combos/promoções só de internet ("2x1", "à escolha") e o "Saco de Transporte" nunca entram;
// - leitura com menos de 80% dos produtos conhecidos = não aplica nada e avisa no Telegram;
// - não mexe nos produtos "Prémio Bora Todo Dia" nem em categorias fora do mapa da loja.
//
// Só o servidor (service role) pode chamar. Responde logo e trabalha em segundo plano.

import { createClient, type SupabaseClient } from 'jsr:@supabase/supabase-js@2'
import { chamadaDoServidor } from '../_shared/chaves.ts'
import * as R from './regras.ts'

const ORCAMENTO_MS = 100_000
const COBERTURA_MIN = 0.8
const MAX_NOVOS = 15 // mais do que isto de uma vez = algo mudou no Glovo; vão para "por confirmar"
const MAX_429 = 6
const MENU_TENTATIVAS = 3 // menu vazio: 3 tentativas …
const MENU_ESPERA_MIN = 20 // … de 20 em 20 minutos (o relógio mata a corrida aos 90)
const BUCKET = 'product-images'
const INTERVALO_MS = 1_500
const UA_GLOVO =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
const UA_SITE = 'BoraRoboCatalogo/1.0 (+https://boraguarda.com)'

type Cfg = {
  loja: string
  nome: string
  ligado: boolean
  ensaio?: boolean // 21/12: a 1.ª corrida de cada loja só conta, não grava
  glovo_store_id: string
  glovo_address_id: string
  glovo_slug: string
  glovo_cidade: string
  glovo_lat: string
  glovo_lng: string
  site_base: string | null
  site_paginas: string[]
  site_campanhas: boolean
  site_excluir: string[]
  divisor: number
  so_sobe: boolean
  salto_max: number
  prefixo_id: string
  pasta_fotos: string
  mapa_seccoes: Record<string, string>
  seccoes_meta: string[]
  seccoes_excluir: string[]
}

type Prog = {
  fase?: 'fotos' | 'glovo' | 'site' | 'aplicar' | 'feito'
  fotos?: { copiadas: number; falhas: string[] }
  fila?: { p: string; sc: string }[]
  i?: number
  lidos?: R.LidoGlovo[]
  falhas?: { s: string; st: number }[]
  pedidos?: number
  r429?: number
  tentativasMenu?: number
  site?: { paginas: string[]; i: number; lidas: number; recusadas: number; titulos: [string, string][]; nota?: string }
}

const dormir = (ms: number) => new Promise((r) => setTimeout(r, ms))
let ultimoPedido = 0
const SESSAO = crypto.randomUUID()

function cabecalhosGlovo(c: Cfg): Record<string, string> {
  return {
    'User-Agent': UA_GLOVO,
    Accept: 'application/json, text/plain, */*',
    'Accept-Language': 'pt-PT,pt;q=0.9',
    'glovo-api-version': '14',
    'glovo-app-platform': 'web',
    'glovo-app-type': 'customer',
    'glovo-location-country-code': 'PT',
    'glovo-location-city-code': c.glovo_cidade,
    'glovo-location-latitude': c.glovo_lat,
    'glovo-location-longitude': c.glovo_lng,
    'glovo-language-code': 'pt',
    'Glovo-Perseus-Session-Id': SESSAO,
    Origin: 'https://glovoapp.com',
    Referer: `https://glovoapp.com/pt/pt/guarda/stores/${c.glovo_slug}`,
  }
}

async function glovo(c: Cfg, caminho: string): Promise<{ status: number; json: any; text: string }> {
  const espera = ultimoPedido + INTERVALO_MS - Date.now()
  if (espera > 0) await dormir(espera)
  ultimoPedido = Date.now()
  const url = caminho.startsWith('http') ? caminho : 'https://api.glovoapp.com' + caminho
  try {
    const ctl = new AbortController()
    const t = setTimeout(() => ctl.abort(), 20_000)
    const r = await fetch(url, { headers: cabecalhosGlovo(c), signal: ctl.signal })
    const text = await r.text()
    clearTimeout(t)
    let json: any = null
    if (r.status === 200) {
      try {
        json = R.parseGlovo(text)
      } catch (_) { /* fica null */ }
    }
    return { status: r.status, json, text: text.slice(0, 300) }
  } catch (e) {
    return { status: 0, json: null, text: String(e).slice(0, 200) }
  }
}

async function site(c: Cfg, caminho: string): Promise<{ status: number; html: string }> {
  try {
    const ctl = new AbortController()
    const t = setTimeout(() => ctl.abort(), 15_000)
    const r = await fetch(c.site_base + caminho, {
      headers: { 'User-Agent': UA_SITE, 'Accept-Language': 'pt-PT', Accept: 'text/html' },
      signal: ctl.signal,
    })
    const html = await r.text()
    clearTimeout(t)
    return { status: r.status, html: r.status === 200 ? html : '' }
  } catch (_) {
    return { status: 0, html: '' }
  }
}

async function todos<T>(sb: SupabaseClient, tabela: string, colunas: string, coluna: string, valor: string): Promise<T[]> {
  const out: T[] = []
  for (let de = 0; ; de += 1000) {
    const { data, error } = await sb.from(tabela).select(colunas).eq(coluna, valor).range(de, de + 999)
    if (error) throw new Error(`${tabela}: ${error.message}`)
    out.push(...((data ?? []) as T[]))
    if (!data || data.length < 1000) break
  }
  return out
}

async function avisar(sb: SupabaseClient, texto: string) {
  const { error } = await sb.rpc('robo_glovo_avisar', { p_texto: texto })
  if (error) console.error('aviso telegram falhou:', error.message)
}

async function gravar(sb: SupabaseClient, id: number, campos: Record<string, unknown>) {
  const { error } = await sb.from('robo_glovo_corridas').update(campos).eq('id', id)
  if (error) throw new Error('gravar corrida: ' + error.message)
}

/** Copia uma foto (do Glovo) para o Storage e devolve o endereço público. */
async function copiarFoto(sb: SupabaseClient, c: Cfg, id: string, url: string): Promise<string> {
  const r = await fetch(url, { headers: { 'User-Agent': UA_GLOVO } })
  const buf = new Uint8Array(await r.arrayBuffer())
  const tipo = r.status === 200 ? R.tipoImagem(buf) : null
  if (!tipo) throw new Error(`foto ilegível (HTTP ${r.status})`)
  const caminho = `${c.pasta_fotos}/${id}.${tipo.ext}`
  const up = await sb.storage.from(BUCKET).upload(caminho, buf, { contentType: tipo.type, upsert: true, cacheControl: '31536000' })
  if (up.error) throw new Error('upload: ' + up.error.message)
  return sb.storage.from(BUCKET).getPublicUrl(caminho).data.publicUrl
}

/** Produto novo: foto do Glovo para o Storage, linha em products e estado do robô. */
async function inserir(
  sb: SupabaseClient,
  c: Cfg,
  d: { nome: string; gids: string[]; precoGlovo: number; categoria: string; img: string | null; disp: boolean },
): Promise<string> {
  if (!d.img) throw new Error('sem foto no Glovo')
  const id = c.prefixo_id + crypto.randomUUID()
  const foto = await copiarFoto(sb, c, id, d.img)
  const preco = R.precoBora(d.precoGlovo, c.divisor)
  const agora = new Date().toISOString()
  const { error } = await sb.from('products').insert({
    id,
    restaurant_id: c.loja,
    name: d.nome,
    name_original: d.nome,
    price: preco,
    category: d.categoria,
    photo_url: foto,
    is_available: d.disp,
    source: 'glovo-robo',
    image_source: 'storage_mirror',
    needs_photo: false,
    sort_order: 900,
    last_updated: agora.slice(0, 10),
  })
  if (error) throw new Error('insert: ' + error.message.slice(0, 120))
  await sb.from('robo_glovo_estado').upsert({
    product_id: id, loja: c.loja, glovo_id: d.gids[0] ?? '', ultimo_preco_robo: preco, ultimo_disp_robo: d.disp,
    robo_esgotou: false, ignorar: false, motivo_ignorar: null, ultima_vez_visto: agora,
  }, { onConflict: 'product_id' })
  return id
}

/** Os "por confirmar" aprovados no painel entram agora. */
async function inserirAprovados(sb: SupabaseClient, c: Cfg): Promise<string[]> {
  const { data } = await sb.from('robo_glovo_por_confirmar').select('*').eq('loja', c.loja).eq('estado', 'aprovado').is('product_id', null).limit(20)
  const feitos: string[] = []
  for (const r of data ?? []) {
    try {
      if (r.preco_glovo === null) throw new Error('sem preço no Glovo')
      const id = await inserir(sb, c, {
        nome: r.nome, gids: r.glovo_ids ?? [], precoGlovo: Number(r.preco_glovo), categoria: r.categoria, img: r.img, disp: true,
      })
      await sb.from('robo_glovo_por_confirmar').update({ estado: 'inserido', product_id: id, nota: null }).eq('id', r.id)
      feitos.push(r.nome)
    } catch (e) {
      await sb.from('robo_glovo_por_confirmar').update({ estado: 'falhou', nota: String(e instanceof Error ? e.message : e).slice(0, 200) }).eq('id', r.id)
    }
  }
  return feitos
}

// ---------- fases ----------

async function faseFotos(sb: SupabaseClient, c: Cfg, prog: Prog, t0: number) {
  prog.fotos = prog.fotos ?? { copiadas: 0, falhas: [] }
  const { data, error } = await sb.from('products').select('id,name,photo_url,image_source').eq('restaurant_id', c.loja).not('photo_url', 'is', null)
  if (error) throw new Error('fotos: ' + error.message)
  const pend = (data ?? []).filter((p) => !String(p.photo_url).includes('/storage/v1/object/public/') && !prog.fotos!.falhas.includes(p.id))
  for (const p of pend) {
    if (Date.now() - t0 > ORCAMENTO_MS) return false
    try {
      const url = await copiarFoto(sb, c, p.id, p.photo_url)
      const { error: e2 } = await sb.from('products').update({ photo_url: url, image_source: 'storage_mirror', needs_photo: false }).eq('id', p.id).eq('restaurant_id', c.loja)
      if (e2) throw new Error(e2.message)
      prog.fotos.copiadas++
    } catch (e) {
      prog.fotos.falhas.push(p.id)
      console.error('foto', p.id, String(e))
    }
  }
  return true
}

function precoDe(v: unknown): number | null {
  const c = R.cents(v)
  return c === null ? null : c / 100
}

function lerElementos(body: any[], sc: string, prog: Prog) {
  for (const b of body ?? []) {
    if (b?.type !== 'LIST' && b?.type !== 'GRID') continue
    for (const el of b.data?.elements ?? []) {
      const d = el?.data ?? {}
      if (!d.name || d.id === undefined || d.id === null) continue
      const img = d.imageUrl
        ? String(d.imageUrl)
        : d.imageId
        ? 'https://glovo.dhmedia.io/image/' + String(d.imageId).replace(/^dh:/, '')
        : null
      prog.lidos!.push({
        id: String(d.id),
        n: String(d.name),
        p: precoDe(d.price),
        o: !!d.outOfStock,
        img,
        sc,
        promo: (d.promotions ?? []).map((x: any) => String(x?.title ?? x?.type ?? '')),
      })
    }
  }
}

async function faseGlovo(sb: SupabaseClient, c: Cfg, prog: Prog, t0: number, corridaId: number): Promise<'ok' | 'pausa' | 'continua'> {
  if (!prog.fila) {
    const r = await glovo(c, `/v3/stores/${c.glovo_store_id}/addresses/${c.glovo_address_id}/node/store_menu`)
    prog.pedidos = (prog.pedidos ?? 0) + 1
    if (r.status === 429) {
      await gravar(sb, corridaId, { progresso: prog, lock_ate: new Date(Date.now() + 240_000).toISOString() })
      return 'pausa'
    }
    if (r.status !== 200 || !r.json) throw new Error(`menu do Glovo HTTP ${r.status}: ${r.text.slice(0, 120)}`)
    const fila: { p: string; sc: string }[] = []
    for (const s of r.json?.data?.elements ?? []) {
      const p = s?.action?.data?.path
      const sc = String(s?.name ?? '').trim()
      if (p && !c.seccoes_excluir.includes(sc)) fila.push({ p, sc })
    }
    if (!fila.length) {
      // 21/12: com a loja fechada o Glovo devolve o menu vazio. Tenta outra vez mais tarde antes do erro.
      prog.tentativasMenu = (prog.tentativasMenu ?? 0) + 1
      if (prog.tentativasMenu >= MENU_TENTATIVAS) {
        throw new Error(`menu do Glovo sem secções (${prog.tentativasMenu} tentativas, de ${MENU_ESPERA_MIN} em ${MENU_ESPERA_MIN} minutos)`)
      }
      await gravar(sb, corridaId, { progresso: prog, lock_ate: new Date(Date.now() + MENU_ESPERA_MIN * 60_000).toISOString() })
      return 'pausa'
    }
    Object.assign(prog, { fila, i: 0, lidos: [], falhas: [], r429: 0 })
  }
  while (prog.i! < prog.fila!.length) {
    if (Date.now() - t0 > ORCAMENTO_MS) return 'continua'
    const item = prog.fila![prog.i!]
    const r = await glovo(c, item.p)
    prog.pedidos!++
    if (r.status === 429) {
      prog.r429 = (prog.r429 ?? 0) + 1
      if (prog.r429 > MAX_429) throw new Error(`o Glovo recusou ${prog.r429} vezes (429): parei`)
      await gravar(sb, corridaId, { progresso: prog, lock_ate: new Date(Date.now() + 240_000).toISOString() })
      return 'pausa'
    }
    if (r.status !== 200 || !r.json) {
      prog.falhas!.push({ s: item.sc, st: r.status })
    } else {
      const body = r.json?.data?.body ?? []
      lerElementos(body, item.sc, prog)
      for (const b of body) {
        if (b?.type !== 'CONTENT_PLACEHOLDER' || !b.data?.contentUri) continue
        const pr = await glovo(c, b.data.contentUri)
        prog.pedidos!++
        if (pr.status === 200 && pr.json) lerElementos(pr.json?.data?.body ?? [], item.sc, prog)
        else if (pr.status !== 404) prog.falhas!.push({ s: item.sc + ' (parte)', st: pr.status })
      }
    }
    prog.i = prog.i! + 1
  }
  return 'ok'
}

async function faseSite(sb: SupabaseClient, c: Cfg, prog: Prog, t0: number): Promise<boolean> {
  if (!c.site_base) {
    prog.site = { paginas: [], i: 0, lidas: 0, recusadas: 0, titulos: [], nota: 'loja sem site oficial configurado' }
    return true
  }
  if (!prog.site) {
    const paginas = [...c.site_paginas]
    const home = await site(c, '/')
    if (home.status === 200 && c.site_campanhas) {
      for (const p of R.campanhasDoHtml(home.html, c.site_excluir)) if (!paginas.includes(p)) paginas.push(p)
    }
    prog.site = {
      paginas, i: 0, lidas: home.status === 200 ? 1 : 0, recusadas: home.status === 200 ? 0 : 1, titulos: [],
      nota: home.status === 200 ? undefined : `site oficial respondeu ${home.status} ao servidor`,
    }
    if (home.status === 200) for (const t of R.titulosDoHtml(home.html)) prog.site.titulos.push([t, '/'])
  }
  const s = prog.site
  while (s.i < s.paginas.length) {
    if (Date.now() - t0 > ORCAMENTO_MS) return false
    // o site recusa servidores (403): à segunda recusa seguida sem nenhuma leitura boa, não insiste
    if (s.lidas === 0 && s.recusadas >= 2) break
    const p = s.paginas[s.i]
    const r = await site(c, p)
    if (r.status === 200) {
      s.lidas++
      for (const t of R.titulosDoHtml(r.html, R.contextoDoCaminho(p))) s.titulos.push([t, p])
    } else {
      s.recusadas++
      s.nota = `site oficial respondeu ${r.status} ao servidor`
    }
    s.i++
    await dormir(700)
  }
  if (s.titulos.length) {
    // os títulos que se repetem em 5+ páginas são o menu/rodapé do site, não produtos
    const porTitulo = new Map<string, Set<string>>()
    for (const [t, p] of s.titulos) {
      const nu = t.includes(' › ') ? t.slice(t.indexOf(' › ') + 3) : t
      porTitulo.set(nu, (porTitulo.get(nu) ?? new Set()).add(p))
    }
    const linhas = s.titulos
      .filter(([t]) => (porTitulo.get(t.includes(' › ') ? t.slice(t.indexOf(' › ') + 3) : t)?.size ?? 0) < 5)
      .map(([titulo, pagina]) => ({ loja: c.loja, titulo, pagina, fonte: 'site', visto_em: new Date().toISOString() }))
    const unicas = [...new Map(linhas.map((l) => [l.titulo, l])).values()]
    for (let i = 0; i < unicas.length; i += 500) {
      const { error } = await sb.from('robo_glovo_balcao').upsert(unicas.slice(i, i + 500), { onConflict: 'loja,titulo' })
      if (error) console.error('balcao:', error.message)
    }
  }
  s.titulos = [] // não guardar no progresso (fica na tabela)
  return true
}

async function faseAplicar(sb: SupabaseClient, c: Cfg, corrida: any, prog: Prog) {
  const agora = new Date().toISOString()
  const dataPt = R.dataLisboa()
  const cats = new Set(Object.values(c.mapa_seccoes))
  const db = await todos<any>(sb, 'products', 'id,name,price,is_available,category,removal_reason', 'restaurant_id', c.loja)
  const geridos: R.Produto[] = db.filter((p) =>
    cats.has(p.category) && !String(p.id).startsWith('premio') && !String(p.name ?? '').startsWith('Prémio')
  )
  const est = await todos<R.Estado>(sb, 'robo_glovo_estado', '*', 'loja', c.loja)
  const estMap = new Map(est.map((e) => [e.product_id, e]))
  const excl = new Set(c.seccoes_excluir)
  const grupos = R.agrupar(prog.lidos ?? [], c)
  for (const [k, g] of grupos) if (g.secs.every((s) => excl.has(s))) grupos.delete(k)
  const casados = R.casar(geridos, estMap, grupos)

  const conhecidosL = geridos.filter((p) => (p.is_available || estMap.get(p.id)?.robo_esgotou) && !estMap.get(p.id)?.ignorar)
  const vistos = conhecidosL.filter((p) => casados.has(p.id)).length
  const conhecidos = conhecidosL.length
  const cobertura = conhecidos ? vistos / conhecidos : 0
  const falhas = prog.falhas ?? []
  const base = {
    lidos: grupos.size,
    conhecidos,
    cobertura: Math.round(cobertura * 1000) / 10,
    pedidos_glovo: prog.pedidos ?? 0,
    falhas: falhas.length,
  }
  const siteInfo = {
    paginas_lidas: prog.site?.lidas ?? 0,
    paginas_recusadas: prog.site?.recusadas ?? 0,
    nota: prog.site?.nota ?? null,
  }
  if (cobertura < COBERTURA_MIN) {
    const msg = `Leitura do Glovo com ${base.cobertura}% dos produtos (mínimo 80%): ${vistos} de ${conhecidos}. Nada foi mudado.`
    await gravar(sb, corrida.id, {
      ...base, estado: 'abortada', erro: msg, terminada_em: new Date().toISOString(), lock_ate: null,
      progresso: { fase: 'feito', pedidos: prog.pedidos, falhas: falhas.slice(0, 30), fotos: prog.fotos, site: siteInfo },
    })
    await avisar(sb, `⚠️ Robô Glovo — ${c.nome}: ${msg}`)
    return
  }

  const semFalhas = falhas.length === 0
  // 1.ª corrida de cada loja = ENSAIO: conta tudo, não grava nada (nem preços, nem esgotados, nem novos)
  const ensaio = !!c.ensaio
  const paraServidor: { id: string; plataforma: number; nome: string }[] = []
  const updates: { id: string; upd: Record<string, unknown> }[] = []
  const estados: R.Estado[] = []
  const conta = { preco: 0, esgotou: 0, voltou: 0, desapareceu: 0, mao: 0, suspeitos: 0, naoBaixou: 0 }
  const ex = {
    precos: [] as any[], esgotados: [] as any[], voltaram: [] as any[], suspeitos: [] as any[], novos: [] as any[],
    nao_baixou: [] as any[], por_confirmar: [] as any[], combos: [] as string[],
  }
  for (const p of geridos) {
    const k = casados.get(p.id)
    const g = k ? grupos.get(k)! : null
    const d = R.decidir(p, estMap.get(p.id), g, semFalhas, c.loja, agora, dataPt, c)
    if (d.maoPreco || d.maoDisp) conta.mao++
    if (d.suspeito) {
      conta.suspeitos++
      ex.suspeitos.push({ id: p.id, nome: p.name, base: Number(p.price), glovo: g?.p, daria: d.precoNovo })
    }
    if (d.naoBaixou) {
      conta.naoBaixou++
      ex.nao_baixou.push({ id: p.id, nome: p.name, base: Number(p.price), daria: d.precoNovo })
    }
    if (d.sobe && g && g.p !== null) paraServidor.push({ id: p.id, plataforma: g.p, nome: g.nome })
    if (d.upd.is_available === false) {
      if (d.conta === 'desapareceu') conta.desapareceu++
      else conta.esgotou++
      ex.esgotados.push({ id: p.id, nome: p.name, porque: d.upd.removal_reason })
    }
    if (d.upd.is_available === true) {
      conta.voltou++
      ex.voltaram.push({ id: p.id, nome: p.name })
    }
    if (Object.keys(d.upd).length) updates.push({ id: p.id, upd: d.upd })
    // só guarda estado de quem está ligado ao Glovo ou já tinha estado (os escondidos antes ficam de fora)
    if (g || estMap.has(p.id) || d.conta === 'desapareceu') estados.push(d.estado)
  }

  // Preços: a função única do servidor (regra única 21/12) — só sobe, cópia antes, > 50% por confirmar,
  // registo em catalog_price_updates com a fonte. Em ensaio só conta.
  let precos: any = { subiram: 0, por_confirmar: 0, aplicados: [], exemplos: [] }
  if (paraServidor.length) {
    const { data, error } = await sb.rpc('robo_precos_aplicar', {
      p_fonte: 'glovo', p_loja: c.loja, p_itens: paraServidor, p_ensaio: ensaio, p_corrida: corrida.id,
    })
    if (error) throw new Error('robo_precos_aplicar: ' + error.message)
    precos = data
  }
  const aplicados = new Map<string, number>((precos.aplicados ?? []).map((a: any) => [String(a.id), Number(a.para)]))
  for (const e of estados) if (aplicados.has(e.product_id)) e.ultimo_preco_robo = aplicados.get(e.product_id)!
  conta.preco = aplicados.size
  for (const x of precos.exemplos ?? []) ex.precos.push({ id: x.id, nome: x.nome, de: Number(x.de), para: Number(x.para) })

  if (ensaio) {
    await gravar(sb, corrida.id, {
      ...base, estado: 'ensaio', ensaio: true, mudou_preco: 0, suspeitos: conta.suspeitos, mao: conta.mao,
      esgotou: conta.esgotou + conta.desapareceu, voltou: conta.voltou,
      exemplos: { ...ex, mais_baratos_na_glovo: conta.naoBaixou, nada_gravado: true, site: siteInfo },
      terminada_em: new Date().toISOString(), lock_ate: null,
      progresso: { fase: 'feito', pedidos: prog.pedidos, falhas: falhas.slice(0, 30) },
    })
    await avisar(
      sb,
      `🧪 Robô Glovo — ${c.nome} (ENSAIO, nada gravado): li ${grupos.size} produtos, cobertura ${base.cobertura}%. ` +
        `Subiriam ${precos.subiram ?? 0}${precos.media_subida_pct != null ? ` (média ${precos.media_subida_pct}%, máximo ${precos.max_subida_pct}%)` : ''}, ` +
        `por confirmar ${precos.por_confirmar ?? 0}, mais baratos no Glovo (não baixa) ${conta.naoBaixou}, ` +
        `esgotariam ${conta.esgotou + conta.desapareceu}, voltariam ${conta.voltou}. Para ligar a sério: painel › Robôs de preços.`,
    )
    return
  }

  let erros = 0
  for (let i = 0; i < updates.length; i += 10) {
    const lote = updates.slice(i, i + 10)
    const res = await Promise.all(lote.map((u) => sb.from('products').update(u.upd).eq('id', u.id).eq('restaurant_id', c.loja)))
    for (const r of res) if (r.error) erros++
  }
  for (let i = 0; i < estados.length; i += 500) {
    const { error } = await sb.from('robo_glovo_estado').upsert(estados.slice(i, i + 500).map(R.comIgnorar), { onConflict: 'product_id' })
    if (error) throw new Error('estado: ' + error.message)
  }

  // "por confirmar" que entretanto já existem no catálogo
  const usadas = [...new Set(casados.values())]
  if (usadas.length) {
    await sb.from('robo_glovo_por_confirmar').update({ estado: 'ja_existe' }).eq('loja', c.loja).eq('estado', 'pendente').in('chave', usadas)
  }

  // produtos novos
  const { data: pcRows } = await sb.from('robo_glovo_por_confirmar').select('chave,estado').eq('loja', c.loja)
  const pcEstado = new Map((pcRows ?? []).map((r: any) => [r.chave, r.estado]))
  const { data: balcaoRows } = await sb.from('robo_glovo_balcao').select('titulo').eq('loja', c.loja).limit(5000)
  const titulos = (balcaoRows ?? []).map((r: any) => r.titulo as string)
  const usadasSet = new Set(usadas)
  const novos = [...grupos.values()].filter((g) => !usadasSet.has(g.chave) && !['ignorado', 'inserido'].includes(pcEstado.get(g.chave) ?? ''))
  const pc: Record<string, unknown>[] = []
  const porConfirmar = (g: R.Grupo, motivo: string, categoria: string | null) => {
    pc.push({
      loja: c.loja, chave: g.chave, nome: g.nome, glovo_ids: g.ids, preco_glovo: g.p,
      preco_bora: g.p === null ? null : R.precoBora(g.p, c.divisor), seccao: g.secs[0], categoria, img: g.img, motivo, visto_em: agora,
    })
    ex.por_confirmar.push({ nome: g.nome, motivo })
  }
  let novosFeitos = 0
  for (const g of novos) {
    if (g.combo) { ex.combos.push(g.nome); continue }
    const categoria = R.categoriaDe(g.secs, c)
    if (!categoria) { porConfirmar(g, `secção do Glovo desconhecida: ${g.secs.join(', ')}`, null); continue }
    if (g.p === null) { porConfirmar(g, 'sem preço no Glovo', categoria); continue }
    const prova = R.provadoNoBalcao(g.nome, titulos)
    if (!prova) { porConfirmar(g, `não está no site oficial (${c.site_base ?? 'sem site'})`, categoria); continue }
    if (novosFeitos >= MAX_NOVOS) { porConfirmar(g, `mais de ${MAX_NOVOS} novos de uma vez`, categoria); continue }
    try {
      const id = await inserir(sb, c, { nome: g.nome, gids: g.ids, precoGlovo: g.p, categoria, img: g.img, disp: !g.o })
      novosFeitos++
      ex.novos.push({ id, nome: g.nome, preco: R.precoBora(g.p, c.divisor), categoria, prova })
    } catch (e) {
      porConfirmar(g, 'não entrou: ' + String(e instanceof Error ? e.message : e).slice(0, 120), categoria)
    }
  }
  if (pc.length) {
    const { error } = await sb.from('robo_glovo_por_confirmar').upsert(pc, { onConflict: 'loja,chave' })
    if (error) console.error('por confirmar:', error.message)
  }
  const aprovados = await inserirAprovados(sb, c)

  const resumo = {
    ...base,
    estado: 'ok',
    mudou_preco: conta.preco,
    por_confirmar: precos.por_confirmar ?? 0,
    esgotou: conta.esgotou + conta.desapareceu,
    voltou: conta.voltou,
    novos: novosFeitos + aprovados.length,
    mao: conta.mao,
    suspeitos: conta.suspeitos,
    erro: erros ? `${erros} produtos não gravaram` : null,
    exemplos: { ...ex, aprovados, desapareceram: conta.desapareceu, fotos: prog.fotos, site: siteInfo },
    terminada_em: new Date().toISOString(),
    lock_ate: null,
    progresso: { fase: 'feito', pedidos: prog.pedidos, falhas: falhas.slice(0, 30) },
  }
  await gravar(sb, corrida.id, resumo)

  const nomes = (l: string[]) => (l.length ? ': ' + l.slice(0, 10).join(', ') + (l.length > 10 ? ` e mais ${l.length - 10}` : '') : '')
  const entraram = [...ex.novos.map((x) => x.nome), ...aprovados]
  const sairam = ex.esgotados.map((x) => x.nome)
  const subiram = ex.precos.map((x) => `${x.nome} ${Number(x.de).toFixed(2)}→${Number(x.para).toFixed(2)} €`)
  const pcNomes = ex.por_confirmar.map((x) => x.nome)
  let txt = `🍔 Robô Glovo — ${c.nome} (${corrida.origem === 'manual' ? 'pedido no painel' : 'semanal'})\n` +
    `Entraram ${entraram.length}${nomes(entraram)}\n` +
    `Saíram ${sairam.length}${nomes(sairam)}\n` +
    `Preços subidos ${subiram.length}${nomes(subiram)}\n` +
    `Por confirmar ${pcNomes.length}${nomes(pcNomes)}`
  if (conta.naoBaixou) txt += `\nMais baratos no Glovo (não baixei, só sobe): ${conta.naoBaixou}`
  if (conta.suspeitos) txt += `\n⚠️ Saltos acima de 50% por confirmar no painel: ${ex.suspeitos.map((x) => x.nome).join(', ')}`
  if (erros) txt += `\n⚠️ ${erros} produtos não gravaram`
  if (siteInfo.nota) txt += `\nSite oficial: ${siteInfo.nota}; usei a lista guardada (${titulos.length} nomes).`
  txt += `\nVer no painel: Parceiros › Robô Glovo — Restaurantes.`
  await avisar(sb, txt)
}

async function passo(sb: SupabaseClient, c: Cfg, corrida: any) {
  const t0 = Date.now()
  const prog: Prog = corrida.progresso ?? {}
  if (!prog.fase) prog.fase = 'fotos'
  if (prog.fase === 'fotos') {
    if (!(await faseFotos(sb, c, prog, t0))) {
      await gravar(sb, corrida.id, { progresso: prog, lock_ate: null })
      return { continua: 'fotos' }
    }
    prog.fase = 'glovo'
  }
  if (prog.fase === 'glovo') {
    const r = await faseGlovo(sb, c, prog, t0, corrida.id)
    if (r === 'pausa') return { pausa: '429' }
    if (r === 'continua') {
      await gravar(sb, corrida.id, { progresso: prog, lock_ate: null, lidos: prog.lidos?.length ?? 0 })
      return { continua: 'glovo' }
    }
    prog.fase = 'site'
  }
  if (prog.fase === 'site') {
    if (!(await faseSite(sb, c, prog, t0))) {
      await gravar(sb, corrida.id, { progresso: prog, lock_ate: null })
      return { continua: 'site' }
    }
    prog.fase = 'aplicar'
    await gravar(sb, corrida.id, { progresso: prog })
  }
  if (prog.fase === 'aplicar') {
    await faseAplicar(sb, c, corrida, prog)
    return { feito: true }
  }
  return { nada: true }
}

async function trabalhar(sb: SupabaseClient, corpo: any) {
  if (corpo?.modo === 'aprovados') {
    const { data: c } = await sb.from('robo_glovo_rest_config').select('*').eq('loja', corpo.loja).maybeSingle()
    if (!c) return
    const feitos = await inserirAprovados(sb, { ...c, divisor: Number(c.divisor), salto_max: Number(c.salto_max) } as Cfg)
    if (feitos.length) await avisar(sb, `🍔 Robô Glovo — ${c.nome}: entraram ${feitos.length} aprovados no painel: ${feitos.join(', ')}`)
    return
  }
  let q = sb.from('robo_glovo_corridas').select('*').eq('estado', 'em_curso').order('id').limit(1)
  if (corpo?.corrida_id) q = sb.from('robo_glovo_corridas').select('*').eq('estado', 'em_curso').eq('id', corpo.corrida_id).limit(1)
  const { data: linhas, error } = await q
  if (error) throw new Error(error.message)
  const corrida = linhas?.[0]
  if (!corrida) return
  const agora = new Date().toISOString()
  const { data: tranca } = await sb
    .from('robo_glovo_corridas')
    .update({ lock_ate: new Date(Date.now() + 170_000).toISOString() })
    .eq('id', corrida.id)
    .or(`lock_ate.is.null,lock_ate.lt."${agora}"`)
    .select('id')
  if (!tranca?.length) return
  const { data: c } = await sb.from('robo_glovo_rest_config').select('*').eq('loja', corrida.loja).maybeSingle()
  try {
    if (!c) throw new Error('loja sem configuração: ' + corrida.loja)
    const cfg = { ...c, divisor: Number(c.divisor), salto_max: Number(c.salto_max) } as Cfg
    const r = await passo(sb, cfg, corrida)
    console.log('corrida', corrida.id, JSON.stringify(r))
  } catch (e) {
    const msg = String(e instanceof Error ? e.message : e).slice(0, 400)
    await gravar(sb, corrida.id, { estado: 'erro', erro: msg, terminada_em: new Date().toISOString(), lock_ate: null }).catch(() => {})
    await avisar(sb, `⚠️ Robô Glovo — ${c?.nome ?? corrida.loja}: parou com erro. ${msg.slice(0, 200)}`)
  }
}

declare const EdgeRuntime: { waitUntil(p: Promise<unknown>): void } | undefined

Deno.serve(async (req) => {
  const url = Deno.env.get('SUPABASE_URL') ?? ''
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
  // 23/12/2026: qualquer chave secreta do servidor (nova ou legada confirmada), não só a "default"
  if (!(await chamadaDoServidor(req))) {
    return new Response(JSON.stringify({ erro: 'só o servidor' }), { status: 403, headers: { 'Content-Type': 'application/json' } })
  }
  const sb = createClient(url, serviceKey, { auth: { persistSession: false } })
  const corpo = await req.json().catch(() => ({}))
  const trabalho = trabalhar(sb, corpo).catch((e) => console.error('robo-glovo-restaurantes:', String(e)))
  if (typeof EdgeRuntime !== 'undefined' && EdgeRuntime?.waitUntil) {
    EdgeRuntime.waitUntil(trabalho)
    return new Response(JSON.stringify({ aceite: true }), { status: 202, headers: { 'Content-Type': 'application/json' } })
  }
  await trabalho
  return new Response(JSON.stringify({ feito: true }), { headers: { 'Content-Type': 'application/json' } })
})
