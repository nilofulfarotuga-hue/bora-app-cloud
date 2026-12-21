// Leitura da Glovo para o robô dos mercados (missão robo-precos-2026-12-21). O mesmo caminho do robô
// das farmácias (menu da loja → categoria → partes e secções), com a loja vinda de robo_mercados_config.
// Separado do index.ts para se poder fazer uma leitura de prova sem gravar nada.
import type { LidoMercado } from './regras.ts'

export type Loja = { storeId: string; addressId: string; slug: string }

export const INTERVALO_MS = 1_500 // 1 pedido a cada 1,5 s; a 1.ª recusa (429) pára a corrida
export const UA =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
const SESSAO = crypto.randomUUID()
let ultimoPedido = 0

function cabecalhos(L: Loja): Record<string, string> {
  return {
    'User-Agent': UA,
    Accept: 'application/json, text/plain, */*',
    'Accept-Language': 'pt-PT,pt;q=0.9',
    'glovo-api-version': '14',
    'glovo-app-platform': 'web',
    'glovo-app-type': 'customer',
    'glovo-location-country-code': 'PT',
    'glovo-location-city-code': 'GRD',
    'glovo-location-latitude': '40.5373',
    'glovo-location-longitude': '-7.2674',
    'glovo-language-code': 'pt',
    'Glovo-Perseus-Session-Id': SESSAO,
    Origin: 'https://glovoapp.com',
    Referer: `https://glovoapp.com/pt/pt/guarda/stores/${L.slug}`,
  }
}

export const dormir = (ms: number) => new Promise((r) => setTimeout(r, ms))

export type Resposta = { status: number; json: any; text: string }
export async function glovo(L: Loja, caminho: string): Promise<Resposta> {
  const espera = ultimoPedido + INTERVALO_MS - Date.now()
  if (espera > 0) await dormir(espera)
  ultimoPedido = Date.now()
  const url = caminho.startsWith('http') ? caminho : 'https://api.glovoapp.com' + caminho
  try {
    const ctl = new AbortController()
    const t = setTimeout(() => ctl.abort(), 20_000)
    const r = await fetch(url, { headers: cabecalhos(L), signal: ctl.signal })
    const text = await r.text()
    clearTimeout(t)
    let json: any = null
    if (r.status === 200) {
      try {
        // ids da Glovo com 16+ dígitos perdem precisão como número: lidos como texto
        json = JSON.parse(text.replace(/([:\[,]\s*)(-?\d{16,})(?=\s*[,\]}])/g, '$1"$2"'))
      } catch (_) { /* fica null */ }
    }
    return { status: r.status, json, text: text.slice(0, 300) }
  } catch (e) {
    return { status: 0, json: null, text: String(e).slice(0, 200) }
  }
}

export type Item = { p: string; c: string; subs: { slug: string; sid: string | null }[] }
export type Progresso = {
  fase?: 'categorias' | 'aplicar'
  fila?: Item[]
  i?: number
  produtos?: Record<string, LidoMercado> // chave = código da loja (externalId)
  falhas?: { c: string; s: string; st: number }[]
  pedidos?: number
  categoriasOk?: number
}

function addTile(d: any, prog: Progresso) {
  const codigo = d?.externalId ?? d?.storeProductId
  if (codigo === undefined || codigo === null || codigo === '') return
  const k = String(codigo)
  if (prog.produtos![k]) return
  const p = typeof d.price === 'number' ? d.price : Number(d?.priceInfo?.amount)
  prog.produtos![k] = { n: String(d.name ?? ''), p: Number.isFinite(p) && p > 0 ? Math.round(p * 100) / 100 : null, o: !!d.outOfStock }
}

/** Lê uma categoria (página + partes + secções que faltarem). '429' = a Glovo recusou: parar. */
export async function lerCategoria(L: Loja, item: Item, prog: Progresso): Promise<'ok' | 'falhou' | '429'> {
  const vistas = new Set<string>()
  const addGrid = (grid: any) => {
    const g = grid?.data ?? {}
    if (g.slug) vistas.add(String(g.slug))
    for (const el of g.elements ?? []) if (el?.type === 'PRODUCT_TILE') addTile(el.data, prog)
  }
  const r = await glovo(L, item.p)
  prog.pedidos = (prog.pedidos ?? 0) + 1
  if (r.status === 429) return '429'
  if (r.status === 404 && /no valid products/i.test(r.text)) return 'ok' // categoria vazia na Glovo
  if (r.status !== 200 || !r.json) {
    prog.falhas!.push({ c: item.c, s: '*', st: r.status })
    return 'falhou'
  }
  for (const b of r.json?.data?.body ?? []) {
    if (b?.type === 'GRID') addGrid(b)
    else if (b?.type === 'CONTENT_PLACEHOLDER' && b.data?.contentUri) {
      const pr = await glovo(L, b.data.contentUri)
      prog.pedidos!++
      if (pr.status === 429) return '429'
      if (pr.status !== 200 || !pr.json) {
        if (pr.status !== 404) prog.falhas!.push({ c: item.c, s: String(b.data.slug ?? '?'), st: pr.status })
        continue
      }
      for (const pb of pr.json?.data?.body ?? []) if (pb?.type === 'GRID') addGrid(pb)
    }
  }
  for (const s of item.subs) {
    if (!s.slug || vistas.has(s.slug) || !s.sid) continue
    const pr = await glovo(L, `/v4/stores/${L.storeId}/addresses/${L.addressId}/content/partial?component=section&id=${s.sid}`)
    prog.pedidos!++
    if (pr.status === 429) return '429'
    if (pr.status !== 200 || !pr.json) {
      if (pr.status !== 404) prog.falhas!.push({ c: item.c, s: s.slug, st: pr.status })
      continue
    }
    for (const pb of pr.json?.data?.body ?? []) if (pb?.type === 'GRID') addGrid(pb)
  }
  return 'ok'
}

/** Menu da loja na Glovo → fila de categorias a ler. */
export function montarFila(menu: any): Item[] {
  const fila: Item[] = []
  for (const sc of menu?.data?.elements ?? []) {
    for (const cat of sc?.elements ?? []) {
      const p = cat?.action?.data?.path
      if (!p) continue
      fila.push({
        p,
        c: `${String(sc.name ?? '')} › ${String(cat.name ?? '')}`,
        subs: (cat.elements ?? []).map((s: any) => ({ slug: String(s?.slug ?? ''), sid: s?.tracking?.sectionId ? String(s.tracking.sectionId) : null })),
      })
    }
  }
  return fila
}

export const caminhoMenu = (L: Loja) => `/v3/stores/${L.storeId}/addresses/${L.addressId}/node/store_menu`
