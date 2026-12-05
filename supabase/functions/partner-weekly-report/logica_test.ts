// deno test --no-check --no-lock supabase/functions/partner-weekly-report/logica_test.ts
// Relatório semanal ao parceiro (missão parceiros-fidelidade-relatorio-2026-12-05) — sem rede.
import { assert, assertEquals, assertStringIncludes } from 'https://deno.land/std@0.224.0/assert/mod.ts'
import { type DadosSemana, deveEnviar, dicaDaSemana, horaDoEnvio, mensagem, pratoMaisVendido } from './logica.ts'

function base(extra: Partial<DadosSemana> = {}, loja: Partial<DadosSemana['loja']> = {}): DadosSemana {
  return {
    ok: true,
    loja: {
      id: 'boom-burger-guarda', nome: 'Boom! Burger', idioma: 'pt', email: 'x@y.pt', whatsapp: '+351966810585',
      is_partner: true, ativa: true, relatorio_ligado: true, ...loja,
    },
    semana: { inicio: '2026-11-30T00:00:00Z', fim: '2026-12-06T23:59:59Z', inicio_txt: '30/11', fim_txt: '06/12' },
    pedidos: 3,
    pedidos_reais: 3,
    pedidos_semana_anterior: 0,
    vendas: 159.7,
    parte_loja: 136.88,
    acerto_liquido: 142.88,
    acerto_sentido: 'bora_pays_partner',
    pratos: [
      { nome: 'Boom! Cheddar Lovers', pedidos: 4, vistas: 9, em_destaque: false },
      { nome: 'Boom! Café de Paris', pedidos: 1, vistas: 3, em_destaque: true },
    ],
    hora_pico: { hora: 20, pedidos: 2 },
    ...extra,
  }
}

Deno.test('semana sem pedidos entregues não manda nada', () => {
  assertEquals(deveEnviar(base({ pedidos: 0, pedidos_reais: 0 })).enviar, false)
  // só pedidos de teste: também não
  assertEquals(deveEnviar(base({ pedidos: 2, pedidos_reais: 0 })).enviar, false)
  assertEquals(deveEnviar(base()).enviar, true)
})

Deno.test('loja desligada, inativa ou não parceira não recebe', () => {
  assertEquals(deveEnviar(base({}, { relatorio_ligado: false })).enviar, false)
  assertEquals(deveEnviar(base({}, { ativa: false })).enviar, false)
  assertEquals(deveEnviar(base({}, { is_partner: false })).enviar, false)
  assertEquals(deveEnviar({ ok: false, error: 'loja_inexistente' } as DadosSemana).enviar, false)
})

Deno.test('português: números iguais aos da RPC e o acerto no sentido certo', () => {
  const m = mensagem(base())
  assertEquals(m.lingua, 'pt')
  assertStringIncludes(m.assunto, 'A tua semana na Bora (30/11–06/12)')
  assertStringIncludes(m.texto, 'Pedidos entregues: 3')
  assertStringIncludes(m.texto, 'Vendas: 159,70 €')
  assertStringIncludes(m.texto, 'A Bora paga-te no acerto: 142,88 €')
  assertStringIncludes(m.texto, 'Prato mais vendido: Boom! Cheddar Lovers (4)')
  assertStringIncludes(m.texto, 'Hora com mais pedidos: 20h')
  assertStringIncludes(m.texto, 'Dica: ')
  assertStringIncludes(m.html, '#16A34A')
  assert(!m.texto.includes('Orders'))
})

Deno.test('inglês (Jyosmi Sushi, partner_lang = en): tudo em inglês', () => {
  const m = mensagem(base({ pratos: [{ nome: 'Sushi Mix 24', pedidos: 3, vistas: 5 }] },
    { id: 'jyosmi-sushi-guarda', nome: 'Jyosmi Sushi', idioma: 'en' }))
  assertEquals(m.lingua, 'en')
  assertStringIncludes(m.assunto, 'Your week on Bora (30/11–06/12) · Jyosmi Sushi')
  assertStringIncludes(m.texto, 'Hi Jyosmi Sushi!')
  assertStringIncludes(m.texto, 'Orders delivered: 3')
  assertStringIncludes(m.texto, 'Sales: 159,70 €')
  assertStringIncludes(m.texto, 'Bora pays you at settlement: 142,88 €')
  assertStringIncludes(m.texto, 'Best seller: Sushi Mix 24 (3)')
  assertStringIncludes(m.texto, 'Tip: ')
  assert(!m.texto.includes('Pedidos'))
  assert(!m.texto.includes('Dica'))
})

Deno.test('acerto ao contrário: a loja entrega à Bora', () => {
  const m = mensagem(base({ acerto_liquido: -12.5, acerto_sentido: 'partner_pays_bora' }))
  assertStringIncludes(m.texto, 'Entregas à Bora no acerto: 12,50 €')
})

Deno.test('dica 1: prato muito visto e nunca pedido', () => {
  const d = base({ pratos: [{ nome: 'Boom! Bombástico', pedidos: 0, vistas: 14 }, { nome: 'X', pedidos: 3, vistas: 3 }] })
  assertStringIncludes(dicaDaSemana(d, 'pt'), 'Boom! Bombástico foi visto 14 vezes e ninguém o pediu')
  assertStringIncludes(dicaDaSemana(d, 'en'), 'viewed 14 times')
})

Deno.test('dica 2: menos pedidos que na semana anterior', () => {
  const d = base({ pedidos: 3, pedidos_semana_anterior: 5 })
  assertStringIncludes(dicaDaSemana(d, 'pt'), 'menos 2 pedidos que na semana anterior (5)')
})

Deno.test('dica 3: o mais pedido ainda não está em destaque', () => {
  assertStringIncludes(dicaDaSemana(base(), 'pt'), 'O Boom! Cheddar Lovers foi o mais pedido')
})

Deno.test('dica 4: hora mais forte quando o mais pedido já está em destaque', () => {
  const d = base({ pratos: [{ nome: 'Boom! Café de Paris', pedidos: 3, vistas: 2, em_destaque: true }] })
  assertStringIncludes(dicaDaSemana(d, 'pt'), 'às 20h')
  assertStringIncludes(dicaDaSemana(d, 'en'), '20:00')
})

Deno.test('prato mais vendido ignora pratos só vistos', () => {
  assertEquals(pratoMaisVendido(base({ pratos: [{ nome: 'A', pedidos: 0, vistas: 50 }] })), null)
})

Deno.test('hora do envio: só segunda às 9h de Lisboa', () => {
  assertEquals(horaDoEnvio(new Date('2026-12-07T09:10:00Z')), true) // inverno: Lisboa = UTC
  assertEquals(horaDoEnvio(new Date('2026-12-07T08:10:00Z')), false)
  assertEquals(horaDoEnvio(new Date('2026-12-08T09:10:00Z')), false) // terça
  assertEquals(horaDoEnvio(new Date('2027-06-07T08:10:00Z')), true) // verão: Lisboa = UTC+1
})
