// deno test supabase/functions/vendas-whatsapp/logica_test.ts
import { assert, assertEquals } from 'https://deno.land/std@0.224.0/assert/mod.ts';
import * as L from './logica.ts';

Deno.test('número da resposta: só o número, a palavra ou "o 2"', () => {
  assertEquals(L.numeroDaResposta('2'), 2);
  assertEquals(L.numeroDaResposta(' 3. '), 3);
  assertEquals(L.numeroDaResposta('o 4'), 4);
  assertEquals(L.numeroDaResposta('dois'), 2);
  assertEquals(L.numeroDaResposta('a primeira'), 1);
  assertEquals(L.numeroDaResposta('quero 2 pães'), null);
});

Deno.test('escolher opção pelo número ou pela palavra', () => {
  assertEquals(L.escolherOpcao('1', L.CATEGORIAS)?.valor, 'supermarket');
  assertEquals(L.escolherOpcao('farmácia', L.CATEGORIAS)?.valor, 'pharmacy');
  assertEquals(L.escolherOpcao('Ovos', L.CATEGORIAS)?.valor, 'ovos');
  assertEquals(L.escolherOpcao('9', L.CATEGORIAS), null);
});

Deno.test('vontade de comprar vs. assuntos da equipa e perguntas', () => {
  assert(L.eVontadeDeComprar('quero 60 ovos'));
  assert(L.eVontadeDeComprar('preciso de pão e leite'));
  assert(L.eVontadeDeComprar('[áudio transcrito] queria encomendar uma pizza'));
  assert(!L.eVontadeDeComprar('o meu pedido não chegou'));
  assert(!L.eVontadeDeComprar('quero falar com uma pessoa'));
  assert(!L.eVontadeDeComprar('a que horas abre o continente?'));
  assert(!L.eVontadeDeComprar('quero trabalhar como estafeta'));
  assert(L.eSaudacao('Olá!'));
  assert(L.eSaudacao('boa tarde'));
  assert(!L.eSaudacao('olá quero ovos'));
});

Deno.test('lista de compras: vírgulas, "e", linhas e bullets', () => {
  assertEquals(L.itensDaLista('quero pão, leite e 6 ovos'), ['pão', 'leite', '6 ovos']);
  assertEquals(L.itensDaLista('- arroz\n- 2 massas\n• azeite'), ['arroz', '2 massas', 'azeite']);
  assertEquals(L.itensDaLista('quero 60 ovos'), ['60 ovos']);
});

Deno.test('pede só a categoria vs. produtos', () => {
  assert(L.soPedeCategoria('quero ir ao mercado'));
  assert(L.soPedeCategoria('farmácia'));
  assert(!L.soPedeCategoria('quero 60 ovos'));
  assert(!L.soPedeCategoria('preciso de pão e leite'));
});

Deno.test('quantidade e embalagem', () => {
  assertEquals(L.quantidadeETexto('6 ovos'), { qtd: 6, numeroNoTexto: 6, texto: 'ovos' });
  assertEquals(L.quantidadeETexto('dois pães'), { qtd: 2, numeroNoTexto: 2, texto: 'pães' });
  assertEquals(L.quantidadeETexto('leite x3'), { qtd: 3, numeroNoTexto: 3, texto: 'leite' });
  assertEquals(L.quantidadeETexto('pão').qtd, null);
  assert(L.numeroEEmbalagem(60, 'Ovos grandes (classe L) — 60 ovos'));
  assert(!L.numeroEEmbalagem(6, 'Ovos grandes (classe L) — 60 ovos'));
  assert(!L.numeroEEmbalagem(2, 'Leite meio gordo 1L'));
});

Deno.test('dados do cadastro', () => {
  assertEquals(L.telefoneE164('931 992 662'), '+351931992662');
  assertEquals(L.telefoneE164('+33 6 12 34 56 78'), '+33612345678');
  assertEquals(L.telefoneE164('0034612345678'), '+34612345678');
  assertEquals(L.codigoPostal('Rua Batalha Reis 12, 6300-668 Guarda'), '6300-668');
  assertEquals(L.codigoPostal('Rua X 3 6300668'), '6300-668');
  assertEquals(L.codigoPostal('Rua X 3'), null);
  assertEquals(L.emailValido('Ana@Mail.pt '), 'ana@mail.pt');
  assertEquals(L.nifValido('123456789'), '123456789');
  assertEquals(L.nifValido('123456780'), null);
  assertEquals(L.nomeValido('o meu nome é ana silva'), 'Ana Silva');
  assertEquals(L.nomeValido('912345678'), null);
});

Deno.test('euros e preço da app', () => {
  assertEquals(L.euros(1589), '15,89 €');
  assertEquals(L.eurosDeNumero(14.9), '14,90 €');
  assertEquals(L.precoApp(1.85, false, 0.15), 2.13);
  assertEquals(L.precoApp(14.9, true, 0.15), 14.9);
});

Deno.test('tipo do pedido igual à app (pedidos reais de 45 dias)', () => {
  assertEquals(L.tipoDoPedido('store', true), { service_type: 'restaurant', order_type: 'partnerRestaurant' });
  assertEquals(L.tipoDoPedido('restaurant', false), { service_type: 'restaurant', order_type: 'nonPartnerPurchase' });
  assertEquals(L.tipoDoPedido('supermarket', false), { service_type: 'storeShopping', order_type: 'nonPartnerPurchase' });
  assert(L.lojaComLink('store', true));
  assert(L.lojaComLink('restaurant', false));
  assert(!L.lojaComLink('supermarket', false));
});

Deno.test('máximo 3 linhas e opções numa linha', () => {
  assertEquals(L.tresLinhas(['a', '', 'b', 'c', 'd']), 'a\nb\nd');
  assertEquals(L.listaNumerada(L.CATEGORIAS.slice(0, 3)), '1 Mercado · 2 Comida · 3 Farmácia');
});

Deno.test('janelas da entrega semanal', () => {
  const agora = new Date('2026-12-16T11:00:00Z');
  assertEquals(L.rotuloJanela('2026-12-16', '14:00', '16:00', agora), 'Hoje 14–16h');
  assertEquals(L.rotuloJanela('2026-12-17', '10:00', '12:00', agora), 'Amanhã 10–12h');
  assertEquals(L.rotuloJanela('2026-12-18', '18:30', '20:00', agora), 'Sex 18/12 18:30–20h');
});

Deno.test('hora pedida em Lisboa', () => {
  const agora = new Date('2026-12-16T10:00:00Z');
  const h = L.horaPedida('às 19:30', agora)!;
  assertEquals(L.horaTexto(h), '19:30');
  const m = L.horaPedida('amanhã 12h', agora)!;
  assertEquals(m.toISOString(), '2026-12-17T12:00:00.000Z');
  assertEquals(L.horaPedida('logo', agora), null);
});

Deno.test('"quero fazer um pedido" abre o menu, não procura um produto chamado "pedido"', () => {
  for (const t of ['Quero fazer um pedido', 'queria fazer uma encomenda', 'quero encomendar', 'quero comprar']) {
    assert(L.eVontadeDeComprar(t), t);
    assert(L.soPedeCategoria(t), t);
  }
  assert(!L.soPedeCategoria('quero encomendar uma pizza'));
  assert(!L.soPedeCategoria('quero comprar pão e leite'));
});

Deno.test('"é tudo" fecha o pedido; um produto não', () => {
  for (const t of ['É tudo', 'e tudo', 'só isso', 'É só isso.', 'não, é tudo', 'mais nada', 'Pode fechar', 'fechar', 'fechar o pedido', 'é só', 'é tudo obrigado', 'quero pagar', 'está feito', 'não quero mais nada']) {
    assert(L.eFecharPedido(t), t);
  }
  for (const t of ['2', 'sim', 'ovos', 'quero pão', 'tudo bem', 'queijo', 'isso não', 'Duplicou', 'pão de forma', 'quero encomendar uma pizza']) {
    assert(!L.eFecharPedido(t), t);
  }
});

Deno.test('caixas de ovos: procura ovos, não caixas', () => {
  assertEquals(L.quantidadeETexto('uma caixa de 30 ovos'), { qtd: 1, numeroNoTexto: 30, texto: 'ovos', caixas: 1 });
  assertEquals(L.quantidadeETexto('2 tabuleiros de 60 ovos'), { qtd: 2, numeroNoTexto: 60, texto: 'ovos', caixas: 2 });
  assertEquals(L.quantidadeETexto('caixa de 30 ovos'), { qtd: 1, numeroNoTexto: 30, texto: 'ovos', caixas: 1 });
  assertEquals(L.quantidadeETexto('caixa de bombons'), { qtd: null, numeroNoTexto: null, texto: 'caixa de bombons' });
});

Deno.test('janela de entrega dita por palavras', () => {
  const dom = new Date('2026-12-20T20:15:00Z');
  const op = ['Amanhã 10–12h', 'Amanhã 14–16h', 'Amanhã 18–20h', 'Ter 22/12 10–12h', 'Ter 22/12 14–16h', 'Ter 22/12 18–20h']
    .map((rotulo, i) => ({ n: i + 1, rotulo, valor: '' }));
  const n = (t: string) => L.janelasPorPalavras(t, op, dom).map((o) => o.n);
  assertEquals(n('terça às 18h'), [6]);
  assertEquals(n('terça de manhã'), [4]);
  assertEquals(n('amanhã à tarde'), [2]);
  assertEquals(n('amanhã de manhã'), [1]);
  assertEquals(n('segunda às 19h'), [3]);
  assertEquals(n('terça'), [4, 5, 6]);
  assertEquals(n('de manhã'), [1, 4]);
  for (const t of ['hoje', 'sexta', 'terça não', 'tanto faz', '2', 'terça às 22h']) assertEquals(n(t), [], t);
});

Deno.test('queixa vai para uma pessoa; pergunta e compra não', () => {
  for (const t of ['o meu pedido de ontem veio errado', 'faltou a bebida', 'cobraram-me duas vezes', 'quero o reembolso', 'chegou frio']) assertEquals(L.eQueixa(t), true, t);
  for (const t of ['têm estacionamento?', 'Duplicou', 'é tudo', 'quero café frio', 'a loja está aberta?', 'quero uma caixa de 30 ovos']) assertEquals(L.eQueixa(t), false, t);
});

Deno.test('opções ditas numa frase, sem números', () => {
  assertEquals(L.emFrase(['MB Way', 'cartão', 'dinheiro na entrega']), 'MB Way, cartão ou dinheiro na entrega');
  const op = ['Amanhã 10–12h', 'Amanhã 18–20h', 'Ter 22/12 10–12h', 'Ter 22/12 18–20h'].map((rotulo, i) => ({ n: i + 1, rotulo, valor: '' }));
  assertEquals(L.janelasEmFrase(op), 'amanhã ou terça (22/12), das 10 às 12h ou das 18 às 20h');
  assertEquals(L.janelasEmFrase([op[0], op[2]]), 'amanhã ou terça (22/12), das 10 às 12h');
  assertEquals(L.janelasEmFrase([op[0], op[3]]), 'amanhã, das 10 às 12h; ou terça (22/12), das 18 às 20h');
});

Deno.test('a mesma frase nunca sai duas vezes seguidas', () => {
  const antes = [L.paraComparar('Com calma 🙂 Quando souberes, é só dizer.')];
  assertEquals(L.tirarRepetidas(['Com calma! Quando souberes é só dizer', 'Olá', 'Olá!'], antes), ['Olá']);
});

Deno.test('"fechamos" fecha o pedido', () => assertEquals(L.eFecharPedido('fechamos'), true));

Deno.test('link de pagar sem .html', () => {
  assertEquals(L.linkDePagar('https://app.boraguarda.com/pagar.html?c=ab'), 'https://app.boraguarda.com/pagar?c=ab');
  assertEquals(L.linkDePagar('https://app.boraguarda.com/pagar?c=ab'), 'https://app.boraguarda.com/pagar?c=ab');
});

Deno.test('corrigir a morada ou o nome antes de pagar', () => {
  assertEquals(L.correcaoDosDados('não, é na Rua do Comércio 10, 6300-123'), { campo: 'morada', valor: 'Rua do Comércio 10, 6300-123' });
  assertEquals(L.correcaoDosDados('Avenida Cidade de Salamanca 5').campo, 'morada');
  assertEquals(L.correcaoDosDados('o nome é Ana Silva'), { campo: 'nome', valor: 'Ana Silva' });
  assertEquals(L.correcaoDosDados('a morada está errada'), { campo: 'morada', valor: null });
  assertEquals(L.correcaoDosDados('o nome'), { campo: 'nome', valor: null });
  assertEquals(L.correcaoDosDados('não'), { campo: null, valor: null });
  assertEquals(L.nomeDePessoa('Teste Bora'), null);
});

Deno.test('mudar a morada não é produto nem conversa', () => {
  for (const t of ['quero mudar a morada', 'tenho outra morada', 'a morada está errada', 'mudei de casa', 'outra morada']) assert(L.querMudarMorada(t) || /errada/.test(t), t);
  for (const t of ['quero ovos', 'morada da loja?', 'hmm']) assert(!L.querMudarMorada(t), t);
  assertEquals(new Set(L.FRASES_CALMA_SEM_CARRINHO.map(L.paraComparar)).size, L.FRASES_CALMA_SEM_CARRINHO.length);
});

// ADENDO 2 (20/12 20:50): "já está pago" nunca se acredita; trocar a forma de pagar reconhece-se.
Deno.test('já pago: reconhece e nunca acredita', () => {
  for (const t of ['Já está pago', 'ja paguei', 'já fiz o pagamento', 'Paguei já', 'recebeste o pagamento?', 'ta pago', 'já transferi']) {
    assertEquals(L.eJaPago(t), true, t);
  }
  for (const t of ['ainda não paguei', 'quero pagar', 'como pago?', 'pago em dinheiro']) assertEquals(L.eJaPago(t), false, t);
  assertEquals(L.respostaJaPago({ existe: true }).startsWith('Ainda não recebemos o pagamento'), true);
  assertEquals(L.respostaJaPago({ existe: true, pago: true, total_cents: 889 }), 'Recebemos o pagamento de 8,89 € ✅ O pedido já seguiu para a loja. Vou avisando por aqui.');
  assertEquals(L.respostaJaPago({ existe: false }).includes('Não encontro'), true);
  assertEquals(L.respostaJaPago({ existe: true, caducou: true }).includes('já não vale'), true);
  assertEquals(L.respostaJaPago({ existe: true, dinheiro: true }).includes('dinheiro na entrega'), true);
});

Deno.test('trocar a forma de pagar', () => {
  for (const t of ['Trocar o modo de pagamento', 'quero mudar a forma de pagamento', 'prefiro pagar em dinheiro', 'afinal pago com cartão',
    'posso pagar com mbway?', 'outra forma de pagar', 'pago na entrega em dinheiro']) assertEquals(L.eTrocarPagamento(t), true, t);
  assertEquals(L.formaDePagar('prefiro pagar em dinheiro'), 'dinheiro');
  assertEquals(L.formaDePagar('afinal mb way'), 'mbway');
  assertEquals(L.formaDePagar('com cartão'), 'cartao');
  assertEquals(L.formaDePagar('Trocar o modo de pagamento'), null);
  assertEquals(L.eProblemaComLink('o link não abre'), true);
  assertEquals(L.eProblemaComLink('manda-me o link outra vez'), true);
});

Deno.test('pergunta a meio da compra vai ao cérebro, "ok?" não (22/12)', () => {
  for (const t of ['Você tá ouvindo aí?', 'estás a ouvir-me?', 'quem és tu?']) assertEquals(L.perguntaNaConversa(t), true, t);
  for (const t of ['ok?', 'hmm', 'espera aí', 'obrigado']) assertEquals(L.perguntaNaConversa(t), false, t);
});
