// Regras puras do robô Glovo dos restaurantes (missão robo-glovo-mcdonalds-2026-12-01).
// Sem rede nem base: tudo o que decide o que muda num produto está aqui e tem testes em
// regras_test.ts (deno test). O index.ts só lê a Glovo e o site oficial e grava.
//
// Diferenças para o robô das farmácias (que não muda):
// - o preço guardado é o de BALCÃO: preço Bora = round(preço Glovo / divisor; 2) (McDonald's: 1,15);
// - no McDonald's o preço SÓ SOBE (regra do Danilo de 23/10): mais baixo regista-se e não se aplica;
// - produto novo só entra se existir no balcão (nome encontrado no site oficial da marca);
// - promoções e combos só de internet ("2x1", "à escolha") nunca entram (regra de 24/09);
// - os ids da Bora não são os da Glovo: o produto liga-se à Glovo pelo nome (e depois pelo id guardado).

export type Produto = {
  id: string
  name: string
  price: number | string | null
  is_available: boolean
  removal_reason?: string | null
}

export type Estado = {
  product_id: string
  loja: string
  glovo_id: string
  ultimo_preco_robo: number | string | null
  ultimo_disp_robo: boolean | null
  robo_esgotou: boolean
  ignorar?: boolean
  motivo_ignorar?: string | null
  ultima_vez_visto?: string | null
}

/** Uma linha lida da Glovo (o mesmo produto pode aparecer em várias secções e com ids diferentes). */
export type LidoGlovo = {
  id: string
  n: string // nome na Glovo
  p: number | null // preço na Glovo
  o: boolean // esgotado na Glovo
  img?: string | null
  sc: string // secção do menu da Glovo
  promo?: string[] // títulos das promoções da Glovo ("2x1", ...)
}

/** O mesmo produto da Glovo, juntando as linhas com o mesmo nome. */
export type Grupo = {
  chave: string
  nome: string
  ids: string[]
  p: number | null // o MAIOR preço visto (o 2x1 às vezes vem 10 cêntimos abaixo)
  o: boolean // esgotado em todas as linhas
  img: string | null
  secs: string[]
  combo: boolean // todas as linhas são promoção/combo só de internet
}

export type ConfigRegras = {
  divisor: number
  so_sobe: boolean
  salto_max: number
  mapa_seccoes: Record<string, string> // secção da Glovo → categoria da Bora
  seccoes_meta: string[] // secções que repetem produtos (Promoções, Mais vendidos, Novidades)
}

export type Decisao = {
  upd: Record<string, unknown>
  estado: Estado
  conta: 'preco' | 'esgotou' | 'voltou' | 'desapareceu' | null
  precoMudou: boolean
  /** O preço do Glovo dá uma base acima da nossa: vai para o servidor (robo_precos_aplicar), que decide. */
  sobe: boolean
  naoBaixou: boolean // a Glovo está mais barata: não baixa (só sobe), só regista
  precoNovo: number | null // o preço que a Glovo daria (para o registo)
  maoPreco: boolean
  maoDisp: boolean
  suspeito: boolean
}

export function cents(v: unknown): number | null {
  if (v === null || v === undefined || v === '') return null
  const n = typeof v === 'number' ? v : Number(String(v).replace(',', '.'))
  if (!Number.isFinite(n)) return null
  return Math.round(n * 100)
}

/**
 * Preço de balcão a partir do preço da Glovo (regra única de 21/12): o MAIOR valor cujo ×divisor,
 * arredondado ao cêntimo, não passa o preço da Glovo. Igual a public.preco_base_da_plataforma.
 * (Antes era round(Glovo / divisor; 2), que às vezes punha o cliente 1 cêntimo acima da Glovo.)
 */
export function precoBora(glovo: number, divisor: number): number {
  if (!(divisor > 0)) throw new Error('divisor inválido')
  const c = Math.round(glovo * 100)
  const m = Math.round(divisor * 100)
  let b = Math.floor((c * 100) / m)
  if (Math.floor(((b + 1) * m + 50) / 100) <= c) b += 1 // round(x, 2) do Postgres: 0,5 para cima
  return b / 100
}

/** Nome limpo da Glovo: tira o sufixo da taxa de depósito (" - Dep. volta NS*") e espaços a mais. */
export function limparNome(s: string): string {
  return (s ?? '')
    .replace(/\s*-\s*Dep\.?\s*volta.*$/i, '')
    .replace(/\s{2,}/g, ' ')
    .trim()
}

/** Chave de comparação: sem acentos, sem ®/™, minúsculas, só letras e números. */
export function chave(s: string): string {
  return limparNome(s)
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .replace(/[®™*]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .trim()
}

/** Chave solta: tira o "Mc" do início das palavras (Snack McWrap ↔ Snack Wrap). Só serve se for única. */
export function chaveSolta(s: string): string {
  return chave(s)
    .split(' ')
    .map((t) => (t.length > 4 && t.startsWith('mc') ? t.slice(2) : t))
    .join(' ')
}

const COMBO = /\b2\s*x\s*1\b|\b\d+\s*por\s*\d|[àa]\s+escolha|\bescolhe\b|\bcombo\b/i

/** Promoção ou combo só de internet ("2x1", "à escolha"): nunca entra como produto. */
export function eCombo(nome: string, promos: string[] = []): boolean {
  if (COMBO.test(nome ?? '')) return true
  return promos.some((p) => COMBO.test(p ?? '') || /2\s*x\s*1/i.test(p ?? ''))
}

/** Junta as linhas da Glovo pelo nome limpo. */
export function agrupar(lidos: LidoGlovo[], cfg: Pick<ConfigRegras, 'seccoes_meta'>): Map<string, Grupo> {
  const g = new Map<string, Grupo>()
  const meta = new Set(cfg.seccoes_meta)
  for (const l of lidos) {
    const k = chave(l.n)
    if (!k) continue
    const combo = eCombo(l.n, l.promo ?? [])
    const cur = g.get(k)
    if (!cur) {
      g.set(k, { chave: k, nome: limparNome(l.n), ids: [l.id], p: l.p, o: l.o, img: l.img ?? null, secs: [l.sc], combo })
      continue
    }
    if (!cur.ids.includes(l.id)) cur.ids.push(l.id)
    if (!cur.secs.includes(l.sc)) cur.secs.push(l.sc)
    if (l.p !== null && (cur.p === null || l.p > cur.p)) cur.p = l.p
    cur.o = cur.o && l.o
    cur.img = cur.img ?? l.img ?? null
    cur.combo = cur.combo && combo
  }
  // secção principal primeiro (as "meta" repetem produtos de outras secções)
  for (const x of g.values()) x.secs.sort((a, b) => Number(meta.has(a)) - Number(meta.has(b)))
  return g
}

/** Secção da Glovo → categoria da Bora. A primeira secção conhecida que não é "meta" ganha. */
export function categoriaDe(secs: string[], cfg: Pick<ConfigRegras, 'mapa_seccoes' | 'seccoes_meta'>): string | null {
  const meta = new Set(cfg.seccoes_meta)
  for (const s of secs) {
    if (meta.has(s)) continue
    const c = cfg.mapa_seccoes[s.trim()]
    if (c) return c
  }
  return null
}

/**
 * Liga cada produto da Bora a um produto da Glovo:
 * 1) pelo id da Glovo guardado da última vez; 2) pelo nome; 3) pela chave solta, se for única dos dois lados.
 */
export function casar(db: Produto[], estados: Map<string, Estado>, grupos: Map<string, Grupo>): Map<string, string> {
  const res = new Map<string, string>()
  const usados = new Set<string>()
  const porId = new Map<string, string>()
  for (const g of grupos.values()) for (const id of g.ids) porId.set(id, g.chave)
  for (const p of db) {
    const gid = estados.get(p.id)?.glovo_id
    const k = gid ? porId.get(gid) : undefined
    if (k && !usados.has(k)) { res.set(p.id, k); usados.add(k) }
  }
  for (const p of db) {
    if (res.has(p.id)) continue
    const k = chave(p.name)
    if (grupos.has(k) && !usados.has(k)) { res.set(p.id, k); usados.add(k) }
  }
  const soltaG = new Map<string, string[]>()
  for (const g of grupos.values()) if (!usados.has(g.chave)) soltaG.set(chaveSolta(g.nome), [...(soltaG.get(chaveSolta(g.nome)) ?? []), g.chave])
  const soltaP = new Map<string, string[]>()
  for (const p of db) if (!res.has(p.id)) soltaP.set(chaveSolta(p.name), [...(soltaP.get(chaveSolta(p.name)) ?? []), p.id])
  for (const [s, ks] of soltaG) {
    const ps = soltaP.get(s)
    if (ks.length === 1 && ps?.length === 1) { res.set(ps[0], ks[0]); usados.add(ks[0]) }
  }
  return res
}

/**
 * Decide o que muda num produto que já existe.
 * - Primeira vez (sem estado): o que está na base conta como o último que o robô pôs.
 * - Preço mudado à mão no painel (base ≠ último do robô): não se pisa.
 * - O preço já não se grava aqui: quando a base da Glovo fica acima da nossa, d.sobe = true e o
 *   index.ts manda-o ao servidor (robo_precos_aplicar), que só sobe, guarda cópia e põe saltos
 *   acima de 50% em "por confirmar". Mais barato na Glovo = não baixa, só se regista.
 * - Esgotado/saiu da Glovo: is_available=false com removal_reason; só volta o que o robô escondeu.
 */
export function decidir(
  p: Produto,
  e: Estado | null | undefined,
  g: Grupo | null,
  semFalhas: boolean,
  loja: string,
  agoraIso: string,
  dataPt: string,
  cfg: Pick<ConfigRegras, 'divisor' | 'so_sobe' | 'salto_max'>,
): Decisao {
  const est: Estado = e
    ? { ...e }
    : { product_id: p.id, loja, glovo_id: g?.ids[0] ?? '', ultimo_preco_robo: p.price, ultimo_disp_robo: p.is_available, robo_esgotou: false }
  const d: Decisao = {
    upd: {}, estado: est, conta: null, precoMudou: false, sobe: false, naoBaixou: false, precoNovo: null,
    maoPreco: false, maoDisp: false, suspeito: false,
  }
  if (est.ignorar) return d
  if (g && !est.glovo_id) est.glovo_id = g.ids[0]
  if (g && est.glovo_id && !g.ids.includes(est.glovo_id)) est.glovo_id = g.ids[0]

  const base = cents(p.price)
  d.maoPreco = !!e && base !== cents(e.ultimo_preco_robo)
  d.maoDisp = !!e && e.ultimo_disp_robo !== null && p.is_available !== e.ultimo_disp_robo

  if (g) {
    est.ultima_vez_visto = agoraIso
    const novo = g.p === null ? null : cents(precoBora(g.p, cfg.divisor))
    d.precoNovo = novo === null ? null : novo / 100
    if (novo !== null && base !== null && novo !== base && !d.maoPreco) {
      if (novo < base) {
        d.naoBaixou = true // nunca baixa (regra única, 21/12), seja qual for o so_sobe da loja
      } else {
        d.sobe = true
        d.suspeito = (novo - base) / Math.max(base, 1) > cfg.salto_max // o servidor deixa-o por confirmar
      }
    }
    if (!d.maoDisp) {
      if (g.o && p.is_available) {
        d.upd.is_available = false
        d.upd.removal_reason = `esgotado no Glovo (robô, ${dataPt})`
        est.ultimo_disp_robo = false
        est.robo_esgotou = true
        d.conta = d.conta ?? 'esgotou'
      } else if (!g.o && !p.is_available && est.robo_esgotou) {
        d.upd.is_available = true
        d.upd.removal_reason = null
        est.ultimo_disp_robo = true
        est.robo_esgotou = false
        d.conta = d.conta ?? 'voltou'
      }
    }
  } else if (semFalhas && !d.maoDisp && p.is_available) {
    d.upd.is_available = false
    d.upd.removal_reason = `saiu do Glovo (robô, ${dataPt})`
    est.ultimo_disp_robo = false
    est.robo_esgotou = true
    d.conta = 'desapareceu'
  }
  return d
}

// ---------- prova no balcão: o site oficial da marca ----------

const ENT: Record<string, string> = { amp: '&', quot: '"', apos: "'", lt: '<', gt: '>', nbsp: ' ' }
export function decodificar(s: string): string {
  return (s ?? '')
    .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Number(n)))
    .replace(/&#x([0-9a-f]+);/gi, (_, n) => String.fromCodePoint(parseInt(n, 16)))
    .replace(/&([a-z]+);/gi, (m, n) => ENT[n.toLowerCase()] ?? m)
}

/**
 * Nomes de produtos numa página do site oficial: títulos (h1-h6) e textos alternativos das imagens.
 * O contexto é o nome da página (ex.: "happy meal" em /produtos/happy-meal): a página Happy Meal
 * diz só "Cheeseburger", e o Glovo chama-lhe "Happy Meal® Cheeseburger".
 */
export function titulosDoHtml(html: string, contexto = ''): string[] {
  const out = new Set<string>()
  const add = (t: string) => {
    t = t.replace(/\s+/g, ' ').trim()
    if (t) out.add(contexto ? `${contexto} › ${t}` : t)
  }
  for (const m of html.matchAll(/<h[1-6][^>]*>([\s\S]{1,200}?)<\/h[1-6]>/gi)) add(decodificar(m[1].replace(/<[^>]+>/g, ' ')))
  for (const m of html.matchAll(/\balt="([^"]{2,160})"/gi)) add(decodificar(m[1]))
  return [...out]
}

/** Contexto de uma página a partir do caminho: /produtos/happy-meal → "happy meal". */
export function contextoDoCaminho(caminho: string): string {
  const seg = caminho.split('/').filter(Boolean).pop() ?? ''
  return seg.replace(/-/g, ' ')
}

/** Páginas de campanha ligadas na página inicial (um só segmento: /sozinho-em-casa, /chicken…). */
export function campanhasDoHtml(html: string, excluir: string[]): string[] {
  const fora = new Set(excluir)
  const out = new Set<string>()
  for (const m of html.matchAll(/href="(\/[a-z0-9-]+)\/?"/gi)) {
    const p = m[1].toLowerCase()
    if (!fora.has(p)) out.add(p)
  }
  return [...out]
}

// palavras que não distinguem o produto: menu, tamanhos, ligações e unidades
const VAZIAS = new Set([
  'de', 'da', 'do', 'das', 'dos', 'e', 'com', 'para', 'a', 'o', 'em', 'na', 'no', 'the', 'and',
  'menu', 'mcmenu', 'pequena', 'pequeno', 'pequenas', 'pequenos', 'media', 'medio', 'medias', 'medios',
  'grande', 'grandes', 'ml', 'cl', 'l', 'un', 'unid', 'lata',
])

// singular e grafias diferentes da mesma palavra (Glovo "Cheeseburguer", site "Cheeseburger")
function sing(t: string): string {
  t = t.replace(/burguer/g, 'burger')
  return t.length > 3 && t.endsWith('s') ? t.slice(0, -1) : t
}

/** Palavras que têm de estar no nome oficial para o produto da Glovo contar como "existe no balcão". */
export function palavrasProva(nome: string): string[] {
  const s = chave(nome.replace(/\([^)]*\)/g, ' '))
  return [...new Set(s.split(' ').filter((t) => t.length > 1 && !/^\d+(ml|cl|g|kg|l)?$/.test(t) && !VAZIAS.has(t)).map(sing))]
}

function compacto(t: string): string {
  return chave(t.replace(/\([^)]*\)/g, ' ').replace(/›/g, ' '))
    .split(' ')
    .map(sing)
    .join('')
}

/**
 * Existe no balcão? Todas as palavras do nome da Glovo têm de aparecer num MESMO nome do site
 * oficial (ex.: "McNuggets® 4" ⊂ "4 Chicken McNuggets®"; "Condimento Pizza McShaker Fries" não está
 * em nenhum, porque o site não tem "condimento"). Devolve o nome oficial encontrado ou null.
 */
export function provadoNoBalcao(nomeGlovo: string, titulos: string[]): string | null {
  const pal = palavrasProva(nomeGlovo)
  if (!pal.length) return null
  for (const t of titulos) {
    const c = compacto(t)
    if (pal.every((w) => c.includes(w))) return t
  }
  return null
}

// ---------- fotos ----------

/** Tipo da imagem pelos primeiros bytes (a Glovo serve jpeg, png e às vezes webp). */
export function tipoImagem(b: Uint8Array): { ext: string; type: string } | null {
  if (b.length > 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return { ext: 'jpg', type: 'image/jpeg' }
  if (b.length > 8 && b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47) return { ext: 'png', type: 'image/png' }
  if (b.length > 12 && String.fromCharCode(...b.slice(8, 12)) === 'WEBP') return { ext: 'webp', type: 'image/webp' }
  return null
}

/** A Glovo manda ids maiores que 2^53: passam a texto antes do JSON.parse. */
export function parseGlovo(text: string): unknown {
  return JSON.parse(text.replace(/([:\[,]\s*)(-?\d{16,})(?=\s*[,\]}])/g, '$1"$2"'))
}

/** Data de hoje em Lisboa, dd/mm/aaaa (vai no removal_reason). */
export function dataLisboa(d = new Date()): string {
  return new Intl.DateTimeFormat('pt-PT', { timeZone: 'Europe/Lisbon', day: '2-digit', month: '2-digit', year: 'numeric' }).format(d)
}

/**
 * Um lote de upsert com linhas de chaves diferentes grava null nas que faltam, e `ignorar` é NOT NULL
 * (21/12/2026: o McDonald's parou aqui por causa de um produto novo sem estado).
 */
export function comIgnorar(e: Estado): Estado {
  return { ...e, ignorar: e.ignorar ?? false, motivo_ignorar: e.motivo_ignorar ?? null }
}
