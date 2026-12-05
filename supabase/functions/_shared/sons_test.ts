// supabase/functions/_shared/sons_test.ts
// Testes dos sons do Bora (missão sons-bora-2026-12-05). Sem rede:
//   deno test supabase/functions/_shared/sons_test.ts
//
// A regra que estes testes guardam: aparelho SEM `app_build` (app antiga) recebe
// exactamente o que recebia antes — o valor "legado" sai tal e qual, byte a byte.
import {
  _esquecerCacheCritico, alertaCriticoAtivo, canalAndroid, canalESomAndroid, eSom, ficheiroIos,
  nomeDoSom, somAps, somDaMarcacao, somDaMensagemDoAdmin, somDoAvisoAoCliente, somDoAvisoAoEstafeta,
  somDoAvisoAoParceiro, somDoAvisoDeTrabalho, somDoEstadoDoPedido, SONS, temSonsNovos,
} from './sons.ts'
import { completarAparelhos, juntarAparelho } from './sons_aparelhos.ts'

function igual(a: unknown, b: unknown, msg = ''): void {
  const x = JSON.stringify(a), y = JSON.stringify(b)
  if (x !== y) throw new Error(`${msg} esperado ${y}, veio ${x}`)
}

const ANDROID_NOVO = { platform: 'android', app_build: 412 }
const IOS_NOVO = { platform: 'ios', app_build: 131 }
const ANTIGOS = [
  null, undefined, {}, { platform: 'android' }, { platform: 'ios', app_build: null },
  { platform: 'android', app_build: 0 }, { platform: 'ios', app_build: 'abc' },
  { platform: 'web', app_build: 500 }, { platform: 'web_chrome', app_build: 500 }, { app_build: 500 },
]

Deno.test('os 8 sons: nomes, canais e ficheiros', () => {
  igual(SONS.length, 8)
  igual(nomeDoSom('chamada'), 'bora_chamada')
  igual(canalAndroid('ja_esta'), 'bora_ja_esta_v1')
  igual(ficheiroIos('chamada_parceiro'), 'bora_chamada_parceiro.caf')
  igual(eSom('gorjeta'), true)
  igual(eSom('bora_alert'), false)
  igual(eSom(null), false)
})

Deno.test('temSonsNovos: só Android/iPhone com app_build', () => {
  igual(temSonsNovos(ANDROID_NOVO), true)
  igual(temSonsNovos(IOS_NOVO), true)
  igual(temSonsNovos({ platform: 'iOS', app_build: '7' }), true)
  for (const a of ANTIGOS) igual(temSonsNovos(a as any), false, JSON.stringify(a))
})

Deno.test('canalESomAndroid: app antiga recebe o bloco de hoje, o MESMO objecto', () => {
  const hoje = { channel_id: 'bora_orders', sound: 'default' }
  for (const a of ANTIGOS) {
    const r = canalESomAndroid('cancelado', a as any, hoje)
    if (r !== hoje) throw new Error(`app antiga recebeu outro bloco: ${JSON.stringify(a)}`)
  }
  // O iPhone novo ignora o bloco android, mas leva o canal novo na mesma (não faz mal).
  igual(canalESomAndroid('cancelado', ANDROID_NOVO, hoje), { channel_id: 'bora_cancelado_v1', sound: 'bora_cancelado' })
  igual(
    canalESomAndroid('aviso', ANDROID_NOVO, { title: 'T', body: 'B', channel_id: 'bora_orders', tag: 'x' }),
    { title: 'T', body: 'B', channel_id: 'bora_aviso_v1', tag: 'x', sound: 'bora_aviso' },
  )
  igual(hoje, { channel_id: 'bora_orders', sound: 'default' }, 'o bloco de hoje não pode ser alterado')
})

Deno.test('somAps: app antiga, web e Android recebem o valor de hoje', () => {
  for (const a of [...ANTIGOS, ANDROID_NOVO]) {
    igual(somAps('chamada', a as any, 'bora_alert.wav', { critico: true }), 'bora_alert.wav', JSON.stringify(a))
    igual(somAps('gorjeta', a as any, undefined), undefined, JSON.stringify(a))
  }
  igual(somAps('pronto', IOS_NOVO, 'bora_alert.wav'), 'bora_pronto.caf')
  igual(somAps('gorjeta', IOS_NOVO, undefined), 'bora_gorjeta.caf')
})

Deno.test('somAps: alerta crítico só nas chamadas, só no iPhone novo, só com o interruptor', () => {
  igual(somAps('chamada', IOS_NOVO, 'bora_alert.wav'), 'bora_chamada.caf')
  igual(somAps('chamada', IOS_NOVO, 'bora_alert.wav', { critico: false }), 'bora_chamada.caf')
  igual(somAps('chamada', IOS_NOVO, 'bora_alert.wav', { critico: true }), { critical: 1, name: 'bora_chamada.caf', volume: 1.0 })
  igual(somAps('chamada_parceiro', IOS_NOVO, 'x', { critico: true }), { critical: 1, name: 'bora_chamada_parceiro.caf', volume: 1.0 })
  igual(somAps('cancelado', IOS_NOVO, 'default', { critico: true }), 'bora_cancelado.caf')
})

Deno.test('payload da app antiga fica igual byte a byte (JSON)', () => {
  const hoje = JSON.stringify({ aps: { alert: { title: 'T', body: 'B' }, 'content-available': 1, sound: 'bora_alert.wav', 'interruption-level': 'time-sensitive' } })
  const montar = (t: unknown) => JSON.stringify({ aps: { alert: { title: 'T', body: 'B' }, 'content-available': 1, sound: somAps('chamada', t as any, 'bora_alert.wav', { critico: true }), 'interruption-level': 'time-sensitive' } })
  for (const a of ANTIGOS) igual(montar(a), hoje, JSON.stringify(a))
  // sem som hoje (settlement-receipt): a chave `sound` nem aparece no JSON
  const semSom = JSON.stringify({ aps: { 'content-available': 1 } })
  for (const a of ANTIGOS) igual(JSON.stringify({ aps: { 'content-available': 1, sound: somAps('gorjeta', a as any, undefined) } }), semSom)
  igual(JSON.stringify({ aps: { 'content-available': 1, sound: somAps('gorjeta', IOS_NOVO, undefined) } }), '{"aps":{"content-available":1,"sound":"bora_gorjeta.caf"}}')
})

Deno.test('tabela: estafeta (notify-driver-assigned)', () => {
  igual(somDoAvisoAoEstafeta('order_reassigned'), 'chamada')
  igual(somDoAvisoAoEstafeta('order_preassigned'), 'chamada')
  igual(somDoAvisoAoEstafeta('order_unassigned'), 'cancelado')
  igual(somDoAvisoAoEstafeta('order_ready'), 'pronto')
  igual(somDoAvisoAoEstafeta('tip_received'), 'gorjeta')
  igual(somDoAvisoAoEstafeta('driver_offline'), 'aviso')
  igual(somDoAvisoAoEstafeta('driver_wake'), 'aviso')
  igual(somDoAvisoAoEstafeta(undefined), 'aviso')
})

Deno.test('tabela: prestadores (limpeza, lavagem, casa)', () => {
  igual(somDoAvisoDeTrabalho(true, 'qualquer'), 'chamada')
  igual(somDoAvisoDeTrabalho(true, 'cancelled'), 'chamada')
  igual(somDoAvisoDeTrabalho(false, 'tip_received'), 'gorjeta')
  igual(somDoAvisoDeTrabalho(false, 'booking_cancelled'), 'cancelado')
  igual(somDoAvisoDeTrabalho(false, 'cancelado_pelo_cliente'), 'cancelado')
  igual(somDoAvisoDeTrabalho(false, 'no_show'), 'cancelado')
  igual(somDoAvisoDeTrabalho(false, 'en_route'), 'aviso')
  igual(somDoAvisoDeTrabalho(false, undefined), 'aviso')
})

Deno.test('tabela: cliente, parceiro, marcações e mensagens do admin', () => {
  igual(somDoEstadoDoPedido('delivered'), 'ja_esta')
  igual(somDoEstadoDoPedido('cancelled'), 'cancelado')
  igual(somDoEstadoDoPedido('preparing'), 'aviso')
  igual(somDoAvisoAoCliente('order_status', 'delivered', null), 'ja_esta')
  igual(somDoAvisoAoCliente(undefined, 'onTheWay', null), 'aviso')
  igual(somDoAvisoAoCliente('cancellation', null, null), 'cancelado')
  igual(somDoAvisoAoCliente('cleaning_status', null, 'cancelled'), 'cancelado')
  igual(somDoAvisoAoParceiro('new_order'), 'chamada_parceiro')
  igual(somDoAvisoAoParceiro(undefined), 'chamada_parceiro')
  igual(somDoAvisoAoParceiro('driver_arrived'), 'pronto')
  igual(somDoAvisoAoParceiro('partner_statement'), 'gorjeta')
  igual(somDoAvisoAoParceiro('order_cancelled'), 'cancelado')
  igual(somDoAvisoAoParceiro('outra_coisa'), 'aviso')
  igual(somDaMarcacao('appointment_new'), 'chamada_parceiro')
  igual(somDaMarcacao('appointment_cancelled'), 'cancelado')
  igual(somDaMarcacao('appointment_reminder'), 'aviso')
  igual(somDaMensagemDoAdmin('tvde_cancel_compensation'), null)
  igual(somDaMensagemDoAdmin('tip_received'), 'gorjeta')
  igual(somDaMensagemDoAdmin('order_ready'), 'pronto')
  igual(somDaMensagemDoAdmin('generic'), 'mensagem')
})

// Cliente Supabase de faz-de-conta: devolve as linhas dadas, por tabela.
function falso(tabelas: Record<string, unknown>, contador = { leituras: 0 }) {
  return {
    from(tabela: string) {
      const q: any = {
        select: () => q, eq: () => q, in: () => q, not: () => q,
        maybeSingle: () => { contador.leituras++; const v = tabelas[tabela]; if (v instanceof Error) throw v; return Promise.resolve({ data: v ?? null }) },
        then: (ok: any, ko: any) => {
          contador.leituras++
          const v = tabelas[tabela]
          return (v instanceof Error ? Promise.reject(v) : Promise.resolve({ data: v ?? [], error: null })).then(ok, ko)
        },
      }
      return q
    },
  }
}

Deno.test('alertaCriticoAtivo: nasce falso, lê o interruptor, guarda 60 s, erro = falso', async () => {
  _esquecerCacheCritico()
  igual(await alertaCriticoAtivo(falso({}), 1_000), false)
  _esquecerCacheCritico()
  const c = { leituras: 0 }
  igual(await alertaCriticoAtivo(falso({ platform_settings: { value: true } }, c), 1_000), true)
  igual(await alertaCriticoAtivo(falso({ platform_settings: { value: false } }, c), 30_000), true, 'dentro dos 60 s vale a cópia')
  igual(c.leituras, 1)
  igual(await alertaCriticoAtivo(falso({ platform_settings: { value: 'false' } }, c), 62_000), false)
  _esquecerCacheCritico()
  igual(await alertaCriticoAtivo(falso({ platform_settings: new Error('rede') }), 1_000), false)
  _esquecerCacheCritico()
})

Deno.test('juntarAparelho: mantém a ordem e fica com a primeira versão conhecida', () => {
  const m = new Map()
  juntarAparelho(m, 'A', { platform: 'android', app_build: 400 })
  juntarAparelho(m, 'B')                 // token antigo de um só aparelho: sem versão
  juntarAparelho(m, 'A')                 // repetido sem versão não apaga a que há
  juntarAparelho(m, '', { platform: 'ios', app_build: 1 })
  juntarAparelho(m, null)
  igual([...m.keys()], ['A', 'B'])
  igual(m.get('A'), { platform: 'android', app_build: 400 })
  igual(temSonsNovos(m.get('B')), false)
  juntarAparelho(m, 'B', { platform: 'ios', app_build: 131 })
  igual(m.get('B'), { platform: 'ios', app_build: 131 })
  juntarAparelho(m, 'B', { platform: 'android', app_build: 999 })
  igual(m.get('B'), { platform: 'ios', app_build: 131 }, 'a primeira versão conhecida fica')
})

Deno.test('completarAparelhos: o token antigo só passa a app nova se estiver numa tabela com app_build', async () => {
  const m = new Map()
  juntarAparelho(m, 'LEGADO_NOVO')
  juntarAparelho(m, 'LEGADO_VELHO')
  juntarAparelho(m, 'JA_SABIDO', { platform: 'android', app_build: 400 })
  await completarAparelhos(falso({
    client_push_tokens: [{ fcm_token: 'LEGADO_NOVO', platform: 'ios', app_build: 131 }, { fcm_token: 'DE_OUTRA_PESSOA', platform: 'ios', app_build: 131 }],
    driver_push_tokens: new Error('tabela em baixo'),
  }), m)
  igual([...m.keys()], ['LEGADO_NOVO', 'LEGADO_VELHO', 'JA_SABIDO'], 'não entra token de mais ninguém')
  igual(temSonsNovos(m.get('LEGADO_NOVO')), true)
  igual(temSonsNovos(m.get('LEGADO_VELHO')), false)
  // tudo já sabido: não lê nada
  const c = { leituras: 0 }
  const so = new Map(); juntarAparelho(so, 'X', { platform: 'ios', app_build: 2 })
  await completarAparelhos(falso({}, c), so)
  igual(c.leituras, 0)
})
