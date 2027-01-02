// deno test --no-check --no-lock --cached-only supabase/functions/weekly-closeout-digest/como_pagar_test.ts
// Fecho semanal (fecho-2-semanas B-2, 01/01/2027): o aviso nunca manda pagar por MB Way para um
// telefone fixo. Caso real: Churrasqueira do Mileu, 28/12/2026. Os números e o IBAN são inventados.
import { assertEquals } from 'https://deno.land/std@0.224.0/assert/mod.ts'
import { comoPagar } from './logica.ts'

const FIXO = '+351271000000'
const TLM = '+351910000000'
const IBAN = 'PT50000000000000000000000'

Deno.test('loja sem MB Way e com IBAN: mostra o IBAN, nunca o fixo', () => {
  assertEquals(comoPagar({ mbway: FIXO, iban: IBAN }, true), 'IBAN ' + IBAN)
  assertEquals(comoPagar({ mbway: null, iban: IBAN }, true), 'IBAN ' + IBAN)
})

Deno.test('telefone fixo nunca sai como MB Way, escrito de qualquer maneira', () => {
  for (const n of [FIXO, '271000000', '271 000 000', '00351 271 000 000', '351271000000', '210000000', '300000000']) {
    assertEquals(comoPagar({ mbway: n }, true), 'sem MB Way: ver a ficha')
    assertEquals(comoPagar({ mbway: n }, false), '')
  }
})

Deno.test('telemóvel certo continua igual', () => {
  assertEquals(comoPagar({ mbway: TLM }, true), 'MB Way ' + TLM)
  assertEquals(comoPagar({ mbway: '910000000', iban: IBAN }, true), 'MB Way 910000000')
  assertEquals(comoPagar({ mbway: '+34600000000' }, true), 'MB Way +34600000000') // número estrangeiro
  assertEquals(comoPagar({ mbway: TLM }, false), 'MB Way ' + TLM) // quem deve à Bora
})

Deno.test('sem nada: a pagar avisa, a receber fica calado', () => {
  assertEquals(comoPagar({}, true), 'sem MB Way: ver a ficha')
  assertEquals(comoPagar({ iban: IBAN }, false), '') // quem deve não precisa do próprio IBAN
  assertEquals(comoPagar(null, false), '')
})
