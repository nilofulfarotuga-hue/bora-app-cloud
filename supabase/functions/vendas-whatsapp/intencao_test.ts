import { assert, assertEquals } from 'https://deno.land/std@0.224.0/assert/mod.ts';
import { conferir, type Contexto, entender, respondeSozinha } from './intencao.ts';
import * as L from './logica.ts';

const OVOS: L.ItemCarrinho = { product_id: 'ovos-l-tabuleiro-30', nome: 'Ovos grandes (classe L) — 30 ovos', qtd: 1, preco: 7.9, preco_base: 7.9 };
const PAO: L.ItemCarrinho = { product_id: 'p', nome: 'Pão de forma', qtd: 1, preco: 1.5, preco_base: 1.5 };
const ctx = (passo: string, carrinho = [OVOS]): Contexto => ({ passo, loja: 'Ovos Fulfaro', carrinho, opcoes: [] });
const nunca = () => { throw new Error('não devia chamar o cérebro'); };

Deno.test('os 2 casos do Danilo (20/12): "Duplicou" e "É tudo" nunca são produto, em passo nenhum', async () => {
  for (const passo of ['categoria', 'loja', 'produtos', 'escolher_produto', 'quantidade', 'mais', 'sugestao', 'resumo', 'mudar', 'tirar',
    'cad_nome', 'cad_morada', 'quando', 'janela', 'marcar_hora', 'pagamento']) {
    assert(!respondeSozinha(passo, 'Duplicou', []), passo);
    assertEquals((await entender('Duplicou', ctx(passo), nunca))?.intencao, 'repetida', passo);
    assertEquals((await entender('É tudo', ctx(passo), nunca))?.intencao, 'fechar', passo);
  }
});

Deno.test('mensagem repetida: só a nossa, nunca dinheiro nem pedido', () => {
  for (const t of ['Duplicou', 'veio repetido', 'mandaste duas vezes', 'a mesma mensagem outra vez', 'repetiste']) assert(L.eMensagemRepetida(t), t);
  for (const t of ['cobraram duas vezes', 'o pedido veio duplicado', 'quero duas vezes batata', 'repetir', 'ovos', '2']) assert(!L.eMensagemRepetida(t), t);
});

Deno.test('mudar a quantidade', async () => {
  assertEquals([L.novaQuantidade('afinal quero 2'), L.novaQuantidade('só uma'), L.novaQuantidade('muda para 3'), L.novaQuantidade('não, são 4 caixas')], [2, 1, 3, 4]);
  for (const t of ['2', 'quero pão', 'quero 2 pães', 'sim', 'quero 60', 'quero segunda']) assertEquals(L.novaQuantidade(t), null, t);
  assertEquals((await entender('afinal quero 2', ctx('mais'), nunca))?.quantidade, 2);
  assertEquals(L.itemDoCarrinho(null, [OVOS]), OVOS);
  assertEquals(L.itemDoCarrinho('os ovos', [OVOS, PAO]), OVOS);
  assertEquals(L.itemDoCarrinho(null, [OVOS, PAO]), null);
  assertEquals(L.itemDoCarrinho('leite', [OVOS]), null);
});

Deno.test('o cérebro só pode dizer uma das intenções; o resto não passa', async () => {
  assertEquals(conferir({ intencao: 'apagar_tudo' }, 'x'), null);
  assertEquals(conferir({ intencao: 'produto', produtos: null }, 'pão e leite')?.produtos, 'pão e leite');
  assertEquals(conferir({ intencao: 'quantidade', quantidade: 500 }, 'x')?.quantidade, null);
  assertEquals((await entender('isto está uma confusão', ctx('mais'), () => Promise.resolve('```json\n{"intencao":"queixa"}\n```')))?.intencao, 'queixa');
  assertEquals(await entender('pão', ctx('mais'), () => Promise.resolve(null)), null);
  assertEquals(await entender('pão', ctx('mais'), () => Promise.resolve('não sei')), null);
  assertEquals(await entender('pão', ctx('mais'), () => Promise.reject(new Error('sem rede'))), null);
});

Deno.test('respostas certas não gastam o cérebro', () => {
  const op = [{ n: 1, rotulo: 'Mercado', valor: 'supermarket' }];
  for (const [p, t] of [['categoria', 'mercado'], ['mais', 'não'], ['mais', 'sim'], ['loja', '1'], ['pagamento', 'dinheiro'], ['cad_email', 'a@b.pt'], ['cad_morada', 'Rua X 3, 6300-001']]) {
    assert(respondeSozinha(p, t, op), `${p}: ${t}`);
  }
  for (const [p, t] of [['mais', 'pão'], ['cad_nome', 'É tudo'], ['resumo', 'quanto custa a entrega?'], ['quantidade', 'uma caixa só']]) {
    assert(!respondeSozinha(p, t, op), `${p}: ${t}`);
  }
});

Deno.test('nome: só o de uma pessoa', () => {
  for (const n of ['Teste Bora', 'teste', 'Cliente', 'user123', '351931992662', 'Bora App', '', null]) assertEquals(L.nomeDePessoa(n), null, String(n));
  for (const n of ['Fátima Ricardo', 'Danilo', 'José', 'Ana-Rita']) assertEquals(L.nomeDePessoa(n), n);
});

Deno.test('resposta por palavras liga à opção mostrada', async () => {
  const c = { ...ctx('janela'), opcoes: ['1 Amanhã 10–12h', '6 Ter 22/12 18–20h'] };
  let pedido = '';
  const i = await entender('terça às 18h', c, (_s, p) => { pedido = p; return Promise.resolve('{"intencao":"resposta","opcao":6}'); });
  assert(pedido.includes('6 Ter 22/12 18–20h'));
  assertEquals(i?.opcao, 6);
  assertEquals(conferir({ intencao: 'resposta', opcao: null }, 'x')?.opcao, null);
  assertEquals(conferir({ intencao: 'produto', opcao: 2 }, 'x')?.opcao, null);
});
