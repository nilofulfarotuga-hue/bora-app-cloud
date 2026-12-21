// Testes das regras do robô Glovo dos restaurantes (missão robo-glovo-mcdonalds-2026-12-01).
// deno test supabase/functions/robo-glovo-restaurantes/regras_test.ts
import { assert, assertEquals } from 'jsr:@std/assert@1'
import {
  agrupar,
  casar,
  categoriaDe,
  chave,
  decidir,
  eCombo,
  type Estado,
  type Grupo,
  precoBora,
  provadoNoBalcao,
  comIgnorar,
  titulosDoHtml,
} from './regras.ts'

const CFG = {
  divisor: 1.15,
  so_sobe: true,
  salto_max: 0.5,
  seccoes_meta: ['Promoções', 'Mais vendidos', 'Novidades'],
  mapa_seccoes: { 'Sanduíches e McMenu': 'Sanduíches e McMenus', 'Acompanhamentos e molhos': 'Acompanhamentos e Molhos' } as Record<string, string>,
}
const AGORA = '2026-12-01T17:00:00Z'
const g = (p: number, o = false): Grupo => ({ chave: 'x', nome: 'X', ids: ['1'], p, o, img: null, secs: ['Sanduíches e McMenu'], combo: false })

Deno.test('divisor 1,15: o maior preço de balcão cujo ×1,15 não passa a Glovo (regra única 21/12)', () => {
  assertEquals(precoBora(7.9, 1.15), 6.87) // McMenu Big Mac
  assertEquals(precoBora(13, 1.15), 11.3) // McMenu Big Arch
  assertEquals(precoBora(1.7, 1.15), 1.48) // Água 0,33
  assertEquals(precoBora(2.3, 1.15), 2)
  assertEquals(precoBora(6.4, 1.15), 5.56) // 5,57 × 1,15 = 6,41: passava a Glovo em 1 cêntimo
  for (let c = 1; c <= 6000; c++) {
    const b = Math.round(precoBora(c / 100, 1.15) * 100)
    assert(Math.floor((b * 115 + 50) / 100) <= c, `Glovo ${c / 100}: base ${b / 100} passa a Glovo`)
    assert(Math.floor(((b + 1) * 115 + 50) / 100) > c, `Glovo ${c / 100}: base ${b / 100} não é a maior`)
  }
})

Deno.test('preço só sobe: Glovo mais barato não baixa, só regista', () => {
  const p = { id: 'mcd-1', name: 'Big Mac®', price: 5.82, is_available: true }
  const d = decidir(p, null, g(6.5), true, 'mcdonalds-guarda', AGORA, '01/12/2026', CFG)
  assertEquals(d.upd, {})
  assert(d.naoBaixou)
  assertEquals(d.precoNovo, 5.65)
})

Deno.test('preço sobe: vai para o servidor (robo_precos_aplicar), não se grava aqui', () => {
  const p = { id: 'mcd-2', name: 'Double Cheeseburger', price: 5.48, is_available: true }
  const d = decidir(p, null, g(6.4), true, 'mcdonalds-guarda', AGORA, '01/12/2026', CFG)
  assert(d.sobe)
  assertEquals(d.precoNovo, 5.56)
  assertEquals(d.upd.price, undefined)
  assertEquals(d.estado.ultimo_preco_robo, 5.48) // só muda quando o servidor aplicar
})

Deno.test('salto acima de 50%: marcado suspeito e o servidor deixa-o por confirmar', () => {
  const p = { id: 'mcd-3', name: 'Ketchup', price: 0.09, is_available: true }
  const d = decidir(p, null, g(0.3), true, 'mcdonalds-guarda', AGORA, '01/12/2026', CFG)
  assertEquals(d.upd, {})
  assert(d.suspeito)
  assert(d.sobe)
})

Deno.test('nunca baixa, mesmo numa loja com so_sobe desligado', () => {
  const p = { id: 'bk-1', name: 'Whopper', price: 6, is_available: true }
  const d = decidir(p, null, g(5), true, 'burgerking-guarda', AGORA, '21/12/2026', { ...CFG, so_sobe: false })
  assertEquals(d.upd, {})
  assert(d.naoBaixou)
  assert(!d.sobe)
})

Deno.test('preço mudado à mão no painel não se pisa', () => {
  const p = { id: 'mcd-4', name: 'CBO®', price: 9.5, is_available: true }
  const e: Estado = { product_id: 'mcd-4', loja: 'mcdonalds-guarda', glovo_id: '1', ultimo_preco_robo: 8.69, ultimo_disp_robo: true, robo_esgotou: false }
  const d = decidir(p, e, g(10.4), true, 'mcdonalds-guarda', AGORA, '01/12/2026', CFG)
  assert(d.maoPreco)
  assertEquals(d.upd.price, undefined)
})

Deno.test('saiu do Glovo: esconde com razão; só volta o que o robô escondeu', () => {
  const p = { id: 'mcd-5', name: 'McPrego', price: 5.56, is_available: true }
  const d = decidir(p, null, null, true, 'mcdonalds-guarda', AGORA, '01/12/2026', CFG)
  assertEquals(d.upd.is_available, false)
  assertEquals(d.upd.removal_reason, 'saiu do Glovo (robô, 01/12/2026)')
  assert(d.estado.robo_esgotou)
  // voltou ao Glovo e tinha sido o robô: volta
  const p2 = { ...p, is_available: false }
  const d2 = decidir(p2, d.estado, g(6.4), true, 'mcdonalds-guarda', AGORA, '08/12/2026', CFG)
  assertEquals(d2.upd.is_available, true)
  assertEquals(d2.upd.removal_reason, null)
  // escondido à mão (sem estado do robô): não volta sozinho
  const d3 = decidir(p2, null, g(6.4), true, 'mcdonalds-guarda', AGORA, '08/12/2026', CFG)
  assertEquals(d3.upd.is_available, undefined)
})

Deno.test('leitura com falhas: produto que não apareceu não é escondido', () => {
  const p = { id: 'mcd-6', name: 'Sundae Morango', price: 2.61, is_available: true }
  const d = decidir(p, null, null, false, 'mcdonalds-guarda', AGORA, '01/12/2026', CFG)
  assertEquals(d.upd, {})
})

Deno.test('produto sem prova no balcão não entra; com prova entra', () => {
  const titulos = [
    'mcmenu › McShaker® Fries Pizza (médias)',
    'sozinho em casa › McShaker® Fries Pizza',
    'europoupanca › 4 Chicken McNuggets®',
    'happy meal › Cheeseburger',
    'sopas › Creme de Cenoura (200ml)',
  ]
  assertEquals(provadoNoBalcao('Condimento Pizza McShaker Fries', titulos), null)
  assert(provadoNoBalcao('McShaker® Fries Pizza Médias Sozinho em Casa', titulos))
  assert(provadoNoBalcao('McNuggets® 4', titulos))
  assert(provadoNoBalcao('Happy Meal® Cheeseburger', titulos))
  assert(provadoNoBalcao('Creme Cenoura', titulos))
  assertEquals(provadoNoBalcao('Saco de Transporte', titulos), null)
})

Deno.test('combo e 2x1 só de internet nunca entram', () => {
  assert(eCombo('Double Cheeseburger', ['2x1']))
  assert(eCombo('Menu 2x1 Big Mac'))
  assert(eCombo('McMenu à escolha'))
  assert(eCombo('2 por 10€ Wraps'))
  assert(!eCombo('McMenu® Big Mac®'))
  assert(!eCombo('Menu para 2 Chicken Share Box Original'))
  // se o mesmo produto também existe sem promoção, conta como produto normal (com o maior preço)
  const gs = agrupar([
    { id: '1', n: 'Double Cheeseburger', p: 6.3, o: false, sc: 'Promoções', promo: ['2x1'] },
    { id: '2', n: 'Double Cheeseburger', p: 6.4, o: false, sc: 'Items Individuais' },
  ], CFG)
  const d = gs.get('double cheeseburger')!
  assertEquals(d.combo, false)
  assertEquals(d.p, 6.4)
  assertEquals(d.secs[0], 'Items Individuais')
  const so = agrupar([{ id: '3', n: 'Hamburguer', p: 3, o: false, sc: 'Promoções', promo: ['2x1'] }], CFG)
  assertEquals(so.get('hamburguer')!.combo, true)
})

Deno.test('nomes do Glovo: sufixo do depósito e Snack McWrap → Snack Wrap', () => {
  assertEquals(chave('Água 0,33 - Dep. volta NS*'), chave('Água 0,33'))
  const gs = agrupar([{ id: '9', n: 'Snack Wrap Chicken Mayo', p: 3.7, o: false, sc: 'Europoupança' }], CFG)
  const m = casar([{ id: 'mcd-7', name: 'Snack McWrap Chicken Mayo', price: 3.22, is_available: true }], new Map(), gs)
  assertEquals(m.get('mcd-7'), 'snack wrap chicken mayo')
})

Deno.test('secção do Glovo → categoria; meta e desconhecida', () => {
  assertEquals(categoriaDe(['Novidades', 'Acompanhamentos e molhos'], CFG), 'Acompanhamentos e Molhos')
  assertEquals(categoriaDe(['Novidades'], CFG), null)
  assertEquals(categoriaDe(['Secção Nova'], CFG), null)
})

Deno.test('títulos do site oficial com o contexto da página', () => {
  const html = '<h2>Sandu&#237;ches Happy Meal</h2><h3>Cheeseburger</h3><img alt="Logo">'
  assertEquals(titulosDoHtml(html, 'happy meal'), ['happy meal › Sanduíches Happy Meal', 'happy meal › Cheeseburger', 'happy meal › Logo'])
})

Deno.test('estado de produto novo leva sempre ignorar (NOT NULL na base)', () => {
  const novo = comIgnorar({ product_id: 'x-1', loja: 'l', glovo_id: '1', ultimo_preco_robo: 1, ultimo_disp_robo: true, robo_esgotou: false } as never)
  assertEquals([novo.ignorar, novo.motivo_ignorar], [false, null])
  assertEquals(comIgnorar({ ...novo, ignorar: true, motivo_ignorar: 'm' }).ignorar, true)
})
