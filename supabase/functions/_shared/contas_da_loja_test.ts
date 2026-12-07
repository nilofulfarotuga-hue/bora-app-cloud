// supabase/functions/_shared/contas_da_loja_test.ts
// Missão fecho-tudo-2026-12-07, bloco E2. Sem rede:
//   deno test supabase/functions/_shared/contas_da_loja_test.ts
//
// A regra: a chamada de pedido novo da loja toca SÓ nos aparelhos da loja — o dono (as duas
// colunas user_ e user_id) e a equipa ativa com pedidos; um telemóvel que já é de outra conta
// (o do Danilo, que entrou a 28/10 com a conta do dono da Boom! Burger) não toca.
import { contasDaLojaParaChamar, tokenEstaNoutraConta } from './contas_da_loja.ts'

function igual(a: unknown, b: unknown, msg = ''): void {
  const x = JSON.stringify(a), y = JSON.stringify(b)
  if (x !== y) throw new Error(`${msg} esperado ${y}, veio ${x}`)
}

type Linha = Record<string, unknown>

/** Cliente falso: filtra linhas em memória com eq/in/not(is null)/limit. */
function falso(tabelas: Record<string, Linha[]>) {
  return {
    from(nome: string) {
      let linhas = [...(tabelas[nome] ?? [])]
      const q = {
        select: () => q,
        eq: (c: string, v: unknown) => { linhas = linhas.filter((l) => l[c] === v); return q },
        in: (c: string, vs: unknown[]) => { linhas = linhas.filter((l) => vs.includes(l[c])); return q },
        not: (c: string, _op: string, _v: unknown) => { linhas = linhas.filter((l) => l[c] != null); return q },
        order: () => q,
        limit: (n: number) => { linhas = linhas.slice(0, n); return q },
        maybeSingle: () => Promise.resolve({ data: linhas[0] ?? null, error: null }),
        then: (ok: (r: unknown) => unknown) => Promise.resolve({ data: linhas, error: null }).then(ok),
      }
      return q
    },
  }
}

const LOJA = { user_: 'dono-boom', user_id: 'dono-boom' }

Deno.test('dono pelas duas colunas, sem equipa ligada', async () => {
  const sb = falso({ platform_settings: [{ key: 'feature_equipa_lojas', value: false }] })
  igual(await contasDaLojaParaChamar(sb, 'boom', { user_: 'a', user_id: 'b' }), ['a', 'b'])
})

Deno.test('equipa ligada: entra só o membro ATIVO com permissão de pedidos', async () => {
  const sb = falso({
    platform_settings: [{ key: 'feature_equipa_lojas', value: true }],
    restaurant_members: [
      { restaurant_id: 'boom', user_id: 'func-ok', estado: 'ativo', pode_pedidos: true },
      { restaurant_id: 'boom', user_id: 'func-sem-pedidos', estado: 'ativo', pode_pedidos: false },
      { restaurant_id: 'boom', user_id: 'func-retirado', estado: 'retirado', pode_pedidos: true },
      { restaurant_id: 'boom', user_id: null, estado: 'ativo', pode_pedidos: true },
      { restaurant_id: 'outra', user_id: 'func-outra', estado: 'ativo', pode_pedidos: true },
    ],
  })
  igual(await contasDaLojaParaChamar(sb, 'boom', LOJA), ['dono-boom', 'func-ok'])
})

Deno.test('caso Danilo 07/12: o token antigo da loja está agora noutra conta → não toca', async () => {
  const sb = falso({
    partner_push_tokens: [],
    driver_push_tokens: [{ user_id: 'boraappbora', fcm_token: 'tel-danilo', active: true }],
    client_push_tokens: [{ user_id: 'boraappbora', fcm_token: 'tel-danilo', active: true }],
  })
  igual(await tokenEstaNoutraConta(sb, 'tel-danilo', ['dono-boom']), true)
})

Deno.test('token antigo só do dono da loja → continua a servir de recurso', async () => {
  const sb = falso({
    partner_push_tokens: [{ partner_id: 'dono-boom', fcm_token: 'tablet-boom', active: true }],
    driver_push_tokens: [],
    client_push_tokens: [{ user_id: 'dono-boom', fcm_token: 'tablet-boom', active: true }],
  })
  igual(await tokenEstaNoutraConta(sb, 'tablet-boom', ['dono-boom']), false)
})

Deno.test('linhas desligadas de outras contas não contam', async () => {
  const sb = falso({
    partner_push_tokens: [],
    driver_push_tokens: [{ user_id: 'outra', fcm_token: 'tablet-boom', active: false }],
    client_push_tokens: [],
  })
  igual(await tokenEstaNoutraConta(sb, 'tablet-boom', ['dono-boom']), false)
})
