// deno test supabase/functions/robo-mercados/regras_test.ts
import { assertEquals } from 'jsr:@std/assert@1'
import { baseDaPlataforma, ligar, mesmoTamanho, normNome, tamanhos } from './regras.ts'

Deno.test('base: o maior valor cujo ×1,15 não passa a plataforma (iguais ao ensaio no servidor)', () => {
  // valores medidos em produção a 21/12 (preco_base_da_plataforma)
  assertEquals(baseDaPlataforma(7.90), 6.87)
  assertEquals(baseDaPlataforma(2.00), 1.74)
  assertEquals(baseDaPlataforma(0.99), 0.86)
  assertEquals(baseDaPlataforma(3.45), 3.00)
  assertEquals(baseDaPlataforma(0), null)
})

Deno.test('base: nunca dá um preço ao cliente acima da plataforma, de 0,01 a 60 €', () => {
  for (let c = 1; c <= 6000; c++) {
    const b = baseDaPlataforma(c / 100)!
    const cliente = Math.floor((Math.round(b * 100) * 115 + 50) / 100)
    if (cliente > c) throw new Error(`plataforma ${c / 100}: base ${b} dá ${cliente / 100}`)
    const seguinte = Math.floor(((Math.round(b * 100) + 1) * 115 + 50) / 100)
    if (seguinte <= c) throw new Error(`plataforma ${c / 100}: base ${b} não é a maior`)
  }
})

Deno.test('tamanhos: gramas, litros, packs e unidades em medidas comuns', () => {
  assertEquals(tamanhos('Camarão Cozido Fresco Continente (emb. 600 gr)'), ['massa:600'])
  assertEquals(tamanhos('Leite Meio Gordo 1L'), ['vol:1000'])
  assertEquals(tamanhos('Água 6 x 1,5 L'), ['vol:9000'])
  assertEquals(tamanhos('Ovos Classe M 12 un'), ['un:12'])
  assertEquals(tamanhos('Ovos 1/2 dz'), ['un:6'])
  assertEquals(tamanhos('Salmão Fumado Auchan 100g'), ['massa:100'])
  assertEquals(tamanhos('Pão de forma'), [])
})

Deno.test('mesmo tamanho: igual liga; diferente ou sem tamanho não liga', () => {
  assertEquals(mesmoTamanho('Arroz Agulha 1 kg', 'arroz agulha 1000 g'), true)
  assertEquals(mesmoTamanho('Ovos 24 un', 'Ovos 18 un'), false)
  assertEquals(mesmoTamanho('Pão de forma', 'Pão de forma'), false)
})

Deno.test('ligar: código primeiro (com os dois prefixos do Continente)', () => {
  const r = ligar(
    { '7539270': { n: 'Camarão Cozido (emb. 600 gr)', p: 8.85, o: false }, '2000022': { n: 'X', p: 1.2, o: false } },
    [{ id: 'cnt-7539270', name: 'Camarão' }, { id: 'cont-2000022', name: 'Outro nome' }],
    ['cnt-', 'cont-'],
  )
  assertEquals(r.porCodigo, 2)
  assertEquals(r.itens.map((i) => [i.id, i.plataforma, i.como]).sort(), [['cnt-7539270', 8.85, 'codigo'], ['cont-2000022', 1.2, 'codigo']])
})

Deno.test('ligar: sem código, só com nome E tamanho iguais; tamanho diferente não liga', () => {
  const r = ligar(
    {
      '111': { n: 'Arroz Agulha Cigala 1 kg', p: 2.1, o: false },
      '222': { n: 'Ovos Classe M 24 un', p: 5.9, o: false },
      '333': { n: 'Pão de Forma', p: 1.5, o: false },
    },
    [
      { id: 'auc-9', name: 'Arroz Agulha Cigala 1 Kg' },
      { id: 'auc-8', name: 'Ovos Classe M 18 un' },
      { id: 'auc-7', name: 'Pão de Forma' },
    ],
    ['auc-'],
  )
  assertEquals(r.itens.map((i) => [i.id, i.como]), [['auc-9', 'nome']])
  assertEquals(r.porNome, 1)
  assertEquals(r.semLigacao, 2)
})

Deno.test('ligar: dois produtos da Bora com o mesmo nome e tamanho = ambíguo, não liga', () => {
  const r = ligar({ '1': { n: 'Leite 1L', p: 0.9, o: false } }, [{ id: 'a-1x', name: 'Leite 1L' }, { id: 'a-2x', name: 'LEITE 1L' }], ['a-'])
  assertEquals(r.itens.length, 0)
  assertEquals(r.ambiguos, 1)
})

Deno.test('ligar: produto sem preço na Glovo não entra', () => {
  const r = ligar({ '1': { n: 'X 1L', p: null, o: true } }, [{ id: 'a-1', name: 'X 1L' }], ['a-'])
  assertEquals(r.itens.length, 0)
  assertEquals(r.semPreco, 1)
})

Deno.test('normNome: acentos, vírgulas e espaços', () => {
  assertEquals(normNome('  Água  Luso 1,5L '), 'agua luso 1.5l')
})

Deno.test('ligar: o mesmo código com cnt- e cont- liga os dois', () => {
  const r = ligar({ '4517263': { n: 'Picanha', p: 38.27, o: false } }, [{ id: 'cnt-4517263', name: 'Picanha' }, { id: 'cont-4517263', name: 'Picanha (emb.)' }], ['cnt-', 'cont-'])
  assertEquals(r.itens.map((i) => i.id).sort(), ['cnt-4517263', 'cont-4517263'])
  assertEquals(r.porCodigo, 2)
})

Deno.test('ligar: peça ao quilo (peso médio) nunca liga, nem por código nem por nome', () => {
  const r = ligar(
    { '2076563': { n: 'Melão Verde Continente (~2 kg)', p: 9.77, o: false }, '999': { n: 'Melancia (~4 kg)', p: 6, o: false } },
    [{ id: 'cont-2076563', name: 'Melão Verde Continente (~2 kg)', peso_medio_kg: '2.000' }, { id: 'cnt-1', name: 'Melancia (~4 kg)', peso_medio_kg: 4 }],
    ['cnt-', 'cont-'],
  )
  assertEquals(r.itens.length, 0)
  assertEquals(r.aoQuilo, 1)
})

Deno.test('ligar: produto ao peso (variable_weight, €/kg na Bora) nunca liga ao preço da peça', () => {
  const r = ligar({ '2002097': { n: 'Pepino Continente', p: 0.64, o: false } }, [{ id: 'cnt-2002097', name: 'Pepino Continente', variable_weight: true }], ['cnt-'])
  assertEquals(r.itens.length, 0)
  assertEquals(r.aoQuilo, 1)
})
