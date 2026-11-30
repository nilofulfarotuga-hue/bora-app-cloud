// Missão cancelar-escolha-reserva-2026-11-30 (B1 b): o robô do suporte grava para onde o cliente quer o dinheiro.
// Correr: deno test --no-lock --allow-read=. destino_reembolso_test.ts
import { comDestinoDoReembolso, destinoNoMotivo, lerDestino } from './destino_reembolso.ts';

function igual(a: unknown, b: unknown, msg: string) {
  if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${msg}: ${JSON.stringify(a)} != ${JSON.stringify(b)}`);
}
function verdade(c: boolean, msg: string) {
  if (!c) throw new Error(msg);
}

Deno.test('campo próprio: carteira e meio, com os nomes que o robô pode usar', () => {
  igual(lerDestino('carteira'), 'carteira', 'carteira');
  igual(lerDestino('SALDO BORA'), 'carteira', 'saldo bora');
  igual(lerDestino('wallet'), 'carteira', 'wallet');
  igual(lerDestino('meio'), 'meio', 'meio');
  igual(lerDestino('Cartão'), 'meio', 'cartão');
  igual(lerDestino('MB Way'), 'meio', 'mb way');
  igual(lerDestino('banco'), null, 'desconhecido');
  igual(lerDestino(''), null, 'vazio');
  igual(lerDestino(undefined), null, 'sem campo');
});

Deno.test('escolha escrita no motivo (playbook CANCEL_PRE_PURCHASE v2)', () => {
  igual(destinoNoMotivo('client_request: engano. DINHEIRO PARA: SALDO BORA'), 'carteira', 'saldo');
  igual(destinoNoMotivo('client_request: engano. DINHEIRO PARA: CARTAO'), 'meio', 'cartao');
  igual(destinoNoMotivo('client_request: engano. Dinheiro para: cartão'), 'meio', 'minúsculas e acento');
  igual(destinoNoMotivo('client_request: engano. DINHEIRO PARA: MB WAY'), 'meio', 'mb way');
  igual(destinoNoMotivo('client_request: quero o dinheiro'), null, 'sem a marca');
  igual(destinoNoMotivo('DINHEIRO PARA: LUA'), null, 'destino estranho');
});

Deno.test('o caso da Isabel: a proposta fica com o destino para o painel o mostrar', () => {
  const p = comDestinoDoReembolso({
    order_id: 'def452f4-0000-0000-0000-000000000000',
    reason: 'client_request: já não preciso. DINHEIRO PARA: SALDO BORA',
  });
  igual(p.refund_destination, 'carteira', 'lido do motivo');
  igual(p.order_id, 'def452f4-0000-0000-0000-000000000000', 'o resto fica igual');
});

Deno.test('o campo próprio manda sobre o motivo; valor estranho nunca passa', () => {
  igual(comDestinoDoReembolso({ reason: 'DINHEIRO PARA: CARTAO', refund_destination: 'carteira' }).refund_destination, 'carteira', 'campo manda');
  igual(comDestinoDoReembolso({ reason: 'DINHEIRO PARA: CARTAO', refund_destination: 'lua' }).refund_destination, 'meio', 'estranho → motivo');
  verdade(!('refund_destination' in comDestinoDoReembolso({ reason: 'engano', refund_destination: 'lua' })), 'estranho e sem motivo → tirado');
  verdade(!('refund_destination' in comDestinoDoReembolso({ reason: 'engano' })), 'sem escolha → vazio (o painel decide)');
});

Deno.test('o index.ts usa o módulo, a ferramenta pede o destino e o prazo do MB Way está certo', async () => {
  const src = await Deno.readTextFile(new URL('./index.ts', import.meta.url));
  verdade(src.includes("from './destino_reembolso.ts'"), 'import em falta');
  verdade(src.includes('comDestinoDoReembolso('), 'a proposta não passa pelo módulo');
  verdade(src.includes('refund_destination'), 'a ferramenta não fala do destino');
  // O erro dito à cliente: "MB Way demora 5 a 10 dias". Nenhuma frase pode juntar MB Way a esse prazo.
  for (const linha of src.split('\n')) {
    if (/5 a 10 dias/i.test(linha) && /MB ?Way/i.test(linha)) {
      verdade(/na hora/i.test(linha), `frase diz que o MB Way demora dias: ${linha.trim().slice(0, 140)}`);
    }
  }
});
