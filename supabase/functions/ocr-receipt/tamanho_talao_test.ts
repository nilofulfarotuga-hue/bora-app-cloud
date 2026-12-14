// deno test supabase/functions/ocr-receipt/tamanho_talao_test.ts
// Missão estafeta-nao-se-engana (14/12/2026). Caso real lido por SELECT em order_receipts_v2
// e orders (pedido be861155, Intermarché): só artigos, linhas e valores — sem nomes de pessoas.
import {
  alertasTamanho, itensParaComparar, pedidoAoModelo, quantidades, tamanhoBate, unidadeDoTalao,
  type ItemTamanho,
} from './tamanho_talao.ts'

function igual(a: unknown, b: unknown, msg: string) {
  if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${msg}: ${JSON.stringify(a)} != ${JSON.stringify(b)}`)
}

// Itens do pedido be861155 tal como o servidor os vê (tamanho de public.tamanho_do_produto).
const ITENS_BE861155: ItemTamanho[] = [
  { i: 0, product_id: 'int-b323302d-9894-565e-815d-b1ff7598f57a', nome: 'Carapau Médio', tamanho: 'MÉDIO', ao_peso: true, qty: 2, base_cents: null },
  { i: 1, product_id: 'int-5c49bf84-bbc6-4ada-a54b-4baa0e8f7d14', nome: 'Pantene - Champô Nutri-Plex Anticaspa, 225ml', tamanho: '225 ml', ao_peso: false, qty: 1, base_cents: 387 },
]
// Linhas do talão gravadas em order_receipts_v2.receipt_parsed.
const LINHAS_BE861155 = [
  { qty: 1, name: 'PANT.CH A.CASP.500', unit_price_cents: 859 },
  { qty: 1.48, name: 'CARAPAU PEQ. KG', unit_price_cents: 739 },
]

Deno.test('quantidades lê números e unidades', () => {
  igual(quantidades('225 ml').map((q) => q.base), [225], '225 ml')
  igual(quantidades('6 x 33 cl').map((q) => [q.valor, q.base]), [[6, null], [33, 330]], '6x33')
  igual(quantidades('1,5 L')[0].base, 1500, '1,5 L')
  igual(quantidades('MÉDIO'), [], 'sem número')
})

Deno.test('tamanhoBate: igual, diferente e desconhecido', () => {
  igual(tamanhoBate('225 ml', '500'), false, 'Pantene 225 vs 500')
  igual(tamanhoBate('225 ml', '225ML'), true, '225 vs 225ML')
  igual(tamanhoBate('225 ml', '225'), true, '225 vs 225')
  igual(tamanhoBate('1 L', '1000ML'), true, '1 L vs 1000 ml')
  igual(tamanhoBate('1 kg', '500G'), false, '1 kg vs 500 g')
  igual(tamanhoBate('6 x 33 cl', '33CL'), true, 'pack com a lata')
  igual(tamanhoBate('6 x 33 cl', '50CL'), false, '33 vs 50 cl')
  igual(tamanhoBate('MÉDIO', 'PEQ'), null, 'sem número no pedido')
  igual(tamanhoBate('225 ml', null), null, 'sem tamanho no talão')
})

Deno.test('be861155: alarme para o champô, nunca para o carapau ao peso', () => {
  // Só o champô vai ao modelo: o carapau é ao peso e o tamanho dele não tem número.
  igual(itensParaComparar(ITENS_BE861155).map((it) => it.i), [1], 'só o champô')
  // Mesmo que o modelo ligue os dois, o carapau nunca dá alarme.
  const ligacoes = [
    { i: 1, linha: 'PANT.CH A.CASP.500', tamanho_talao: '500' },
    { i: 0, linha: 'CARAPAU PEQ. KG', tamanho_talao: 'PEQ' },
  ]
  const a = alertasTamanho(ITENS_BE861155, ligacoes, LINHAS_BE861155)
  igual(a.length, 1, 'um alarme')
  igual(a[0].product_id, 'int-5c49bf84-bbc6-4ada-a54b-4baa0e8f7d14', 'o do champô')
  igual(a[0].pedido, '225 ml', 'pedido')
  igual(a[0].talao, '500 ml', 'talão com a unidade do pedido')
  igual(a[0].diferenca_cents, 472, 'os 4,72 € de prejuízo')
})

Deno.test('sem alarme quando bate ou quando o modelo não liga', () => {
  igual(alertasTamanho(ITENS_BE861155, [{ i: 1, linha: 'PANT.CH A.CASP.225', tamanho_talao: '225' }], LINHAS_BE861155), [], 'bate')
  igual(alertasTamanho(ITENS_BE861155, [{ i: 1, linha: null, tamanho_talao: null }]), [], 'sem linha')
  igual(alertasTamanho(ITENS_BE861155, []), [], 'sem ligações')
})

Deno.test('o texto ao modelo leva só os artigos a comparar e os nomes das linhas', () => {
  const t = JSON.parse(pedidoAoModelo(ITENS_BE861155, LINHAS_BE861155))
  igual(t.artigos_do_pedido, [{ i: 1, artigo: 'Pantene - Champô Nutri-Plex Anticaspa, 225ml', tamanho_pedido: '225 ml' }], 'artigos')
  igual(t.linhas_do_talao, ['PANT.CH A.CASP.500', 'CARAPAU PEQ. KG'], 'linhas')
  igual(unidadeDoTalao('50CL', '33 cl'), '50CL', 'já tem unidade')
})
