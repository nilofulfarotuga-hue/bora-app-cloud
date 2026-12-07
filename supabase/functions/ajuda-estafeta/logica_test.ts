// nota-90 B28 · testes da parte pura da ajuda por IA do estafeta.
// Corre em Deno (deno test supabase/functions/ajuda-estafeta/logica_test.ts) e em Node 22
// (node --experimental-strip-types supabase/functions/ajuda-estafeta/logica_test.ts).
import assert from 'node:assert/strict';
import {
  lerRespostaClaude,
  limparDadosPessoais,
  limparPergunta,
  mensagensParaClaude,
  respostaSemClaude,
  textoDasRegras,
  textoDoContexto,
} from './logica.ts';

// deno-lint-ignore no-explicit-any
const g = globalThis as any;
const teste: (nome: string, f: () => void) => void = g.Deno?.test ?? ((nome: string, f: () => void) => {
  f();
  console.log(`ok - ${nome}`);
});

const regras = [
  { tema: 'entregar_saco', titulo: 'Onde deixar o saco', resposta: 'Se o pedido diz «Deixar à porta», deixa à porta.', passa_humano: false },
  { tema: 'cliente_nao_atende', titulo: 'O cliente não atende', resposta: 'Liga-lhe com o botão «Ligar».', passa_humano: true },
];

teste('lê o JSON do Claude, mesmo dentro de cerca ```json', () => {
  const r = lerRespostaClaude(
    '```json\n{"resposta":"Deixa à porta e tira a foto.","tema":"entregar_saco","passar_humano":false}\n```',
    regras,
  );
  assert.deepEqual(r, { resposta: 'Deixa à porta e tira a foto.', tema: 'entregar_saco', passarHumano: false });
});

teste('regra que oferece pessoa força passar a pessoa', () => {
  const r = lerRespostaClaude('{"resposta":"Liga-lhe pelo botão.","tema":"cliente_nao_atende","passar_humano":false}', regras);
  assert.equal(r?.passarHumano, true);
});

teste('tema que não é de uma regra fica null e passa a pessoa', () => {
  const r = lerRespostaClaude('{"resposta":"Espera 10 minutos.","tema":"inventado","passar_humano":false}', regras);
  assert.equal(r?.tema, null);
  assert.equal(r?.passarHumano, true);
});

teste('resposta sem JSON, vazia ou longa demais não serve (segue a regra escrita)', () => {
  assert.equal(lerRespostaClaude('olá', regras), null);
  assert.equal(lerRespostaClaude('{"resposta":""}', regras), null);
  assert.equal(lerRespostaClaude(JSON.stringify({ resposta: 'x'.repeat(901) }), regras), null);
});

teste('sem Claude: a regra que bateu, ou "não sei" com pessoa', () => {
  assert.deepEqual(respostaSemClaude(regras[1]), {
    resposta: 'Liga-lhe com o botão «Ligar».', tema: 'cliente_nao_atende', passarHumano: true, motor: 'regras',
  });
  const nada = respostaSemClaude(null);
  assert.equal(nada.motor, 'sem_regra');
  assert.equal(nada.passarHumano, true);
});

teste('pergunta limpa e com limite', () => {
  assert.equal(limparPergunta('  onde   deixo\n o saco? '), 'onde deixo o saco?');
  assert.equal(limparPergunta(42), '');
  assert.equal(limparPergunta('a'.repeat(700)).length, 600);
});

teste('o pedido em texto leva o que interessa e nada do cliente', () => {
  const t = textoDoContexto({
    tem_pedido: true,
    pedido: {
      id: 'ped-interno-1', codigo: '#PED-IN', deixar_a_porta: true, pagamento: 'cash',
      dinheiro_a_receber_eur: 18.4, customer_name: 'Nome Secreto', client_phone: '+351900000000',
    },
  });
  assert.match(t, /cliente pediu «Deixar à porta»: sim/);
  assert.match(t, /dinheiro a receber do cliente \(€\): 18\.4/);
  assert.doesNotMatch(t, /ped-interno-1|Nome Secreto|\+351900000000/);
  assert.match(textoDoContexto(null), /nenhum/);
});

teste('notas do cliente e favor vão ao Claude sem telefone, email nem rua', () => {
  const t = textoDoContexto({
    tem_pedido: true,
    pedido: {
      notas_do_cliente: 'Tocar no 2.º esquerdo, ligar 912 345 678 ou ana@mail.pt',
      favor: 'Levantar encomenda na Rua Direita 12, 6300-123 Guarda; liga +351912345678',
    },
  });
  assert.match(t, /notas do cliente: Tocar no 2\.º esquerdo/);
  assert.match(t, /\[telefone\]/);
  assert.doesNotMatch(t, /912 345 678|912345678|ana@mail\.pt|Rua Direita|6300-123/);
  assert.equal(limparDadosPessoais('Deixar à porta'), 'Deixar à porta');
  assert.equal(limparDadosPessoais('Av. da Liberdade 5'), '[morada]');
  // Nota que só tinha um telefone não fica a meio: sai «[telefone]», não texto do cliente.
  assert.equal(limparDadosPessoais('917000000'), '[telefone]');
});

teste('a conversa para o Claude acaba sempre no estafeta', () => {
  const msgs = mensagensParaClaude([{ pergunta: 'o cliente não atende', resposta: 'Liga-lhe.' }], 'e se não abrir?');
  assert.equal(msgs.length, 3);
  assert.equal(msgs[0].role, 'user');
  assert.equal(msgs[1].role, 'assistant');
  assert.equal(msgs[2].content, 'e se não abrir?');
  assert.match(textoDasRegras(regras), /\[cliente_nao_atende\].*oferece falar com uma pessoa/);
});
