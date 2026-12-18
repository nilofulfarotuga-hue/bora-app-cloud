import { assertEquals } from 'https://deno.land/std@0.224.0/assert/mod.ts'
import { lojaPodeSerAvisada } from './pagamento_loja.ts'

Deno.test('dinheiro toca logo, mesmo pending', () => {
  assertEquals(lojaPodeSerAvisada({ payment_method: 'cash', payment_status: 'pending' }), true)
  assertEquals(lojaPodeSerAvisada({ payment_method: 'dinheiro', payment_status: 'pending' }), true)
  assertEquals(lojaPodeSerAvisada({ payment_method: null, payment_status: null }), true)
})

Deno.test('MB WAY e cartão só tocam depois de pagos', () => {
  for (const metodo of ['mbway', 'card']) {
    for (const estado of ['pending', 'processing', 'requires_action', 'failed', 'cancelled_no_charge', 'cancelled_with_debt', '', null]) {
      assertEquals(lojaPodeSerAvisada({ payment_method: metodo, payment_status: estado }), false, `${metodo}/${estado}`)
    }
    assertEquals(lojaPodeSerAvisada({ payment_method: metodo, payment_status: 'paid' }), true)
    assertEquals(lojaPodeSerAvisada({ payment_method: metodo, payment_status: 'authorized' }), true)
  }
})

Deno.test('maiúsculas e pedido em falta', () => {
  assertEquals(lojaPodeSerAvisada({ payment_method: 'MBWay', payment_status: 'PAID' }), true)
  assertEquals(lojaPodeSerAvisada({ payment_method: 'MBWay', payment_status: 'Requires_Action' }), false)
  assertEquals(lojaPodeSerAvisada(null), false)
})
