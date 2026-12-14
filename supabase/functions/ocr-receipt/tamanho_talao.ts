// Missão estafeta-nao-se-engana (14/12/2026, pedido be861155 — Intermarché).
//
// A cliente pediu "Pantene - Champô Nutri-Plex Anticaspa, 225ml" e o talão diz
// "PANT.CH A.CASP.500" (8,59 € em vez de 3,87 €). O robô do talão passa a avisar
// quando o tamanho impresso não bate com o do pedido.
//
// Como: o modelo que já lê o talão diz, para cada artigo do pedido com tamanho,
// qual é a linha do talão e o tamanho impresso nela (ligarItensAoTalao, em
// index.ts). A COMPARAÇÃO é feita aqui, em código, sem modelo: os números do
// tamanho do pedido (de public.tamanho_do_produto) contra os do talão.
//
// Fora do alarme: produtos ao peso (variable_weight — o carapau ao quilo) e
// tamanhos sem número (PEQUENO/MÉDIO/GRANDE).

export type Quantidade = { valor: number; base: number | null; dim: 'vol' | 'massa' | null }

const UNIDADES: Record<string, { dim: 'vol' | 'massa'; fator: number }> = {
  ml: { dim: 'vol', fator: 1 },
  cl: { dim: 'vol', fator: 10 },
  dl: { dim: 'vol', fator: 100 },
  l: { dim: 'vol', fator: 1000 },
  lt: { dim: 'vol', fator: 1000 },
  lts: { dim: 'vol', fator: 1000 },
  litro: { dim: 'vol', fator: 1000 },
  litros: { dim: 'vol', fator: 1000 },
  g: { dim: 'massa', fator: 1 },
  gr: { dim: 'massa', fator: 1 },
  grs: { dim: 'massa', fator: 1 },
  kg: { dim: 'massa', fator: 1000 },
  kgs: { dim: 'massa', fator: 1000 },
}

/** Os números de um tamanho ("225 ml", "6 x 33 cl", "50CL", "500", "1,5L"), com a unidade em base (ml, g). */
export function quantidades(texto: string | null | undefined): Quantidade[] {
  const s = String(texto ?? '').toLowerCase()
  const out: Quantidade[] = []
  const re = /(\d+(?:[.,]\d+)?)\s*([a-z]+)?/g
  let m: RegExpExecArray | null
  while ((m = re.exec(s)) !== null) {
    const valor = Number(m[1].replace(',', '.'))
    if (!Number.isFinite(valor) || valor <= 0) continue
    const u = m[2] ? UNIDADES[m[2]] : undefined
    out.push({ valor, base: u ? Math.round(valor * u.fator * 100) / 100 : null, dim: u ? u.dim : null })
  }
  return out
}

function perto(a: number, b: number): boolean {
  return Math.abs(a - b) <= Math.max(0.011, Math.abs(b) * 0.01)
}

/**
 * true = o tamanho do talão bate com o do pedido; false = não bate (alarme);
 * null = não dá para saber (sem números de um dos lados).
 *
 * Um número do talão bate quando é igual a um número do pedido (500 vs 500 ml) ou,
 * com unidade dos dois lados, quando dá a mesma quantidade (1L vs 1000 ml).
 */
export function tamanhoBate(pedido: string | null | undefined, talao: string | null | undefined): boolean | null {
  const p = quantidades(pedido)
  const t = quantidades(talao)
  if (p.length === 0 || t.length === 0) return null
  for (const qt of t) {
    for (const qp of p) {
      if (qt.dim && qp.dim) {
        if (qt.dim === qp.dim && qt.base != null && qp.base != null && perto(qt.base, qp.base)) return true
        continue
      }
      if (perto(qt.valor, qp.valor)) return true
      if (qp.base != null && perto(qt.valor, qp.base)) return true
    }
  }
  return false
}

/** Um artigo do pedido que entra na comparação. */
export type ItemTamanho = {
  i: number
  product_id: string
  nome: string
  tamanho: string | null
  ao_peso: boolean
  qty: number
  base_cents: number | null
}

/** O que o modelo devolve: artigo i ↔ linha do talão e o tamanho impresso nela. */
export type Ligacao = { i: number; linha: string | null; tamanho_talao: string | null }

export type AlertaTamanho = {
  item: string
  product_id: string
  pedido: string
  talao: string
  linha: string
  diferenca_cents: number | null
}

/** Só estes vão ao modelo: com tamanho com número e que não são ao peso. */
export function itensParaComparar(itens: ItemTamanho[]): ItemTamanho[] {
  return itens.filter((it) => !it.ao_peso && quantidades(it.tamanho).length > 0)
}

type LinhaComPreco = { name: string; qty: number; unit_price_cents: number }

/** As ligações do modelo → alertas (só quando o tamanho NÃO bate de certeza). */
export function alertasTamanho(
  itens: ItemTamanho[],
  ligacoes: Ligacao[],
  linhas: LinhaComPreco[] = [],
): AlertaTamanho[] {
  const porI = new Map(itensParaComparar(itens).map((it) => [it.i, it]))
  const out: AlertaTamanho[] = []
  const vistos = new Set<number>()
  for (const l of ligacoes ?? []) {
    const it = porI.get(Number(l?.i))
    if (!it || vistos.has(it.i)) continue
    const linha = typeof l.linha === 'string' ? l.linha.trim() : ''
    const tt = typeof l.tamanho_talao === 'string' ? l.tamanho_talao.trim() : ''
    if (!linha || !tt) continue
    if (tamanhoBate(it.tamanho, tt) !== false) continue
    vistos.add(it.i)
    const doTalao = linhas.find((x) => x.name.trim() === linha)
    const diferenca = doTalao && it.base_cents != null
      ? Math.round((doTalao.unit_price_cents - it.base_cents) * it.qty)
      : null
    out.push({
      item: it.nome,
      product_id: it.product_id,
      pedido: it.tamanho!,
      talao: unidadeDoTalao(tt, it.tamanho!),
      linha,
      diferenca_cents: diferenca,
    })
  }
  return out
}

/** "500" com o pedido em ml → "500 ml" (para o aviso ao estafeta se ler bem). */
export function unidadeDoTalao(talao: string, pedido: string): string {
  if (/[a-z]/i.test(talao)) return talao
  const u = String(pedido).match(/\d+(?:[.,]\d+)?\s*([A-Za-zçãé]+)\s*$/)
  return u ? `${talao} ${u[1]}` : talao
}

/** O texto que se manda ao modelo com os artigos e as linhas (sem nomes de pessoas nem preços). */
export function pedidoAoModelo(itens: ItemTamanho[], linhas: { name: string }[]): string {
  const a = itensParaComparar(itens).map((it) => ({ i: it.i, artigo: it.nome, tamanho_pedido: it.tamanho }))
  const t = linhas.map((l) => l.name)
  return JSON.stringify({ artigos_do_pedido: a, linhas_do_talao: t })
}
