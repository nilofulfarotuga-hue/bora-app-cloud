// Regras puras do robô dos mercados (missão robo-precos-2026-12-21). Sem rede nem base: testes em
// regras_test.ts (deno test). O preço final decide-o o servidor (robo_precos_aplicar, regra única):
// aqui só se liga cada produto lido na Glovo a um produto da Bora.
//
// Ligação: 1.º pelo CÓDIGO da loja (id na Bora = prefixo + externalId da Glovo); sem código, só com o
// NOME igual E o TAMANHO igual. Tamanho diferente (ou sem tamanho num dos lados) nunca liga.

export type LidoMercado = { n: string; p: number | null; o: boolean }
export type ProdutoBora = { id: string; name: string | null; peso_medio_kg?: number | string | null; variable_weight?: boolean | null }
export type ItemPreco = { id: string; plataforma: number; nome: string; como: 'codigo' | 'nome' }

export function normNome(s: string | null | undefined): string {
  return String(s ?? '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/(\d),(\d)/g, '$1.$2')
    .replace(/[^a-z0-9.%/]+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
}

const UNID: Record<string, [string, number]> = {
  kg: ['massa', 1000], g: ['massa', 1], gr: ['massa', 1], grs: ['massa', 1],
  l: ['vol', 1000], lt: ['vol', 1000], lts: ['vol', 1000], cl: ['vol', 10], ml: ['vol', 1],
}

/** Tamanhos de um nome, já em unidades comuns: "massa:600", "vol:1500", "un:6". Ordenados e sem repetidos. */
export function tamanhos(nome: string | null | undefined): string[] {
  const t = normNome(nome)
  const out = new Set<string>()
  const usados: [number, number][] = []
  for (const m of t.matchAll(/(\d+)\s*[x*]\s*(\d+(?:\.\d+)?)\s*(kg|grs|gr|g|ml|cl|lts|lt|l)\b/g)) {
    const [dim, f] = UNID[m[3]]
    out.add(`${dim}:${+(Number(m[1]) * Number(m[2]) * f).toFixed(3)}`)
    usados.push([m.index!, m.index! + m[0].length])
  }
  for (const m of t.matchAll(/(\d+(?:\.\d+)?)\s*(kg|grs|gr|g|ml|cl|lts|lt|l)\b/g)) {
    if (usados.some(([a, b]) => m.index! >= a && m.index! < b)) continue
    const [dim, f] = UNID[m[2]]
    out.add(`${dim}:${+(Number(m[1]) * f).toFixed(3)}`)
  }
  for (const m of t.matchAll(/(\d+)\s*(?:un|unid|unidades|uni)\b/g)) out.add(`un:${Number(m[1])}`)
  for (const m of t.matchAll(/(1\/2|\d+)\s*(?:dz|duzia|duzias)\b/g)) out.add(`un:${m[1] === '1/2' ? 6 : Number(m[1]) * 12}`)
  return [...out].sort()
}

/** Mesmo tamanho = os dois lados têm tamanho e os tamanhos são exatamente os mesmos. */
export function mesmoTamanho(a: string | null | undefined, b: string | null | undefined): boolean {
  const ta = tamanhos(a)
  const tb = tamanhos(b)
  return ta.length > 0 && ta.length === tb.length && ta.every((x, i) => x === tb[i])
}

export type Ligacao = {
  itens: ItemPreco[]
  porCodigo: number
  porNome: number
  semLigacao: number
  ambiguos: number
  semPreco: number
  aoQuilo: number
}

/** Liga o que se leu na Glovo (chave = código da loja) aos produtos da Bora. */
export function ligar(lidos: Record<string, LidoMercado>, produtos: ProdutoBora[], prefixos: string[]): Ligacao {
  // Ao peso não se liga (regra 6, tamanho diferente): peças ao quilo (melão ~2 kg…), cujo preço novo a Bora
  // trata como preço do QUILO (gatilho trg_products_zzz_peca_ao_quilo), e produtos ao peso
  // (variable_weight: na Bora €/kg, na Glovo a peça — Pepino 1,59 €/kg vs 0,64 € a peça, 21/12).
  const aoQuilo = new Set(produtos.filter((p) => Number(p.peso_medio_kg ?? 0) > 0 || p.variable_weight === true).map((p) => p.id))
  produtos = produtos.filter((p) => !aoQuilo.has(p.id))
  const porId = new Map(produtos.map((p) => [p.id, p]))
  const porNomeBora = new Map<string, ProdutoBora[]>()
  for (const p of produtos) {
    const k = normNome(p.name)
    if (!k) continue
    porNomeBora.set(k, [...(porNomeBora.get(k) ?? []), p])
  }
  const usados = new Set<string>()
  const r: Ligacao = { itens: [], porCodigo: 0, porNome: 0, semLigacao: 0, ambiguos: 0, semPreco: 0, aoQuilo: 0 }
  const pendentes: [string, LidoMercado][] = []
  for (const [codigo, g] of Object.entries(lidos)) {
    if (g.p === null || !(g.p > 0)) {
      r.semPreco++
      continue
    }
    if (prefixos.some((pre) => aoQuilo.has(pre + codigo))) {
      r.aoQuilo++
      continue
    }
    // o mesmo código pode existir com os dois prefixos (cnt- e cont-): liga todos
    const ids = prefixos.map((pre) => pre + codigo).filter((x) => porId.has(x) && !usados.has(x))
    if (ids.length) {
      for (const id of ids) {
        usados.add(id)
        r.itens.push({ id, plataforma: g.p, nome: g.n, como: 'codigo' })
        r.porCodigo++
      }
      continue
    }
    if (prefixos.some((pre) => porId.has(pre + codigo))) continue
    pendentes.push([codigo, g])
  }
  for (const [, g] of pendentes) {
    const cands = (porNomeBora.get(normNome(g.n)) ?? []).filter((p) => !usados.has(p.id) && mesmoTamanho(p.name, g.n))
    if (cands.length === 1) {
      usados.add(cands[0].id)
      r.itens.push({ id: cands[0].id, plataforma: g.p!, nome: g.n, como: 'nome' })
      r.porNome++
    } else if (cands.length > 1) {
      r.ambiguos++
    } else {
      r.semLigacao++
    }
  }
  return r
}

/** Espelho de public.preco_base_da_plataforma (só para mostrar e testar; quem decide é o servidor). */
export function baseDaPlataforma(plataforma: number, margem = 0.15): number | null {
  if (!(plataforma > 0) || !(margem >= 0)) return null
  // tudo em cêntimos e inteiros (como o numeric do Postgres): sem erros de vírgula flutuante
  const c = Math.round(plataforma * 100)
  const m = Math.round((1 + margem) * 100) // 115
  let b = Math.floor((c * 100) / m)
  if (Math.floor(((b + 1) * m + 50) / 100) <= c) b += 1 // round(x, 2) do Postgres arredonda 0,5 para cima
  return b / 100
}
