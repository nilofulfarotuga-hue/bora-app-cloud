// deno test --no-check --no-lock --cached-only supabase/functions/fecho-mensal-contabilista/intermediario_test.ts
// Fecho ao contabilista: Casa, Limpeza e Lavagem como intermediário (fecho-20-12, bloco 6) — sem rede.
import assert from 'node:assert/strict'
import {
  htmlSecaoIntermediario,
  PARAGRAFO_INTERMEDIARIO,
  secaoIntermediario,
  textoSecaoIntermediario,
} from './logica.ts'

const RES = {
  prestadores: [
    { nome: 'Zé Canalizador', categoria: 'casa', servicos: 3, total_cents: 12000, comissao_a_faturar_cents: 1800, recibos_anexados: 3, recibos_em_falta: 0 },
    { nome: 'Ana Limpezas', categoria: 'limpeza', servicos: 2, total_cents: 8000, comissao_a_faturar_cents: 1200, recibos_anexados: 1, recibos_em_falta: 1 },
  ],
}

Deno.test('o parágrafo fixo diz que a Bora só fatura a comissão', () => {
  assert.ok(PARAGRAFO_INTERMEDIARIO.includes('o prestador passa o recibo verde ao cliente pelo total'))
  assert.ok(PARAGRAFO_INTERMEDIARIO.includes('a Bora só fatura a comissão ao prestador'))
})

Deno.test('lista por prestador, total dos serviços e comissão a faturar, ordenados por nome', () => {
  const s = secaoIntermediario(2026, 12, RES, null)
  assert.equal(s.linhas[0].nome, 'Ana Limpezas')
  assert.equal(s.totais.total_cents, 20000)
  assert.equal(s.totais.comissao_cents, 3000)
  assert.equal(s.totais.recibos_em_falta, 1)
  const t = textoSecaoIntermediario(s)
  assert.ok(t.includes(PARAGRAFO_INTERMEDIARIO))
  assert.ok(t.includes('Ana Limpezas (Limpeza): 2 serviços, total 80,00 €, comissão a faturar 12,00 €'))
  assert.ok(t.includes('1 recibos ao cliente em falta'))
  assert.ok(t.includes('comissão a faturar 30,00 €'))
  const h = htmlSecaoIntermediario(s, 11)
  assert.ok(h.includes('11. Casa, Limpeza e Lavagem'))
  assert.ok(h.includes('1 em falta'))
})

Deno.test('sem a migração (erro) ou sem serviços: o parágrafo vai na mesma, sem rebentar', () => {
  const e = secaoIntermediario(2026, 12, null, 'function does not exist')
  assert.equal(e.linhas.length, 0)
  assert.ok(textoSecaoIntermediario(e).includes(PARAGRAFO_INTERMEDIARIO))
  assert.ok(textoSecaoIntermediario(e).includes('não está disponível'))
  const v = secaoIntermediario(2026, 12, { prestadores: [] }, null)
  assert.ok(htmlSecaoIntermediario(v, 11).includes('Nenhum serviço destas categorias'))
})
