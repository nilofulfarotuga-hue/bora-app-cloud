import { deComentariosInstagram, deComentariosPagina, deConversas, eSpam, limpar } from './index.ts';
const eq = (a: unknown, b: unknown) => { if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${JSON.stringify(a)} != ${JSON.stringify(b)}`); };
const P = '1230974540107256';
Deno.test('junta as mensagens seguidas da pessoa e guarda o que veio antes', () => {
  const l = deConversas({ data: [{ id: 't1', link: '/x', messages: { data: [
    { id: 'm4', from: { id: '9', name: 'Ana' }, message: 'e ovos?', created_time: 'x' }, { id: 'm3', from: { id: '9' }, message: 'têm sushi?' },
    { id: 'm2', from: { id: P }, message: 'Olá' }, { id: 'm1', from: { id: '9' }, message: 'oi' }] } }] }, 'facebook_messenger');
  eq(l.length, 1); eq(l[0].texto, 'têm sushi?\ne ovos?'); eq(l[0].detalhe.antes, [['user', 'oi'], ['assistant', 'Olá']]);
});
Deno.test('conversa em que a última é nossa não se responde', () => {
  eq(deConversas({ data: [{ id: 't', messages: { data: [{ id: 'a', from: { id: P }, message: 'ok' }] } }] }, 'facebook_messenger'), []);
  eq(deConversas({ data: [{ id: 't', messages: { data: [{ id: 'a', from: { id: '7', username: 'boraappbora' }, message: 'ok' }] } }] }, 'instagram_dm'), []);
});
Deno.test('comentário nosso ou já respondido fica de fora', () => {
  const d = { data: [{ id: 'p', message: 'post', comments: { data: [{ id: '1', from: { id: P }, message: 'x' }, { id: '2', from: { id: '5' }, message: 'quanto?', comments: { data: [{ from: { id: P } }] } }, { id: '3', from: { id: '6' }, message: 'fazem entregas?' }] } }] };
  eq(deComentariosPagina(d).map((x) => x.id_externo), ['3']);
  eq(deComentariosInstagram({ data: [{ id: 'p', comments: { data: [{ id: '1', username: 'boraappbora', text: 'x' }, { id: '2', username: 'ana', text: 'olá', replies: { data: [{ username: 'boraappbora' }] } }, { id: '3', username: 'rui', text: 'preço?' }] } }] }).map((x) => x.id_externo), ['3']);
});
Deno.test('spam e limpeza', () => {
  eq(eSpam('ganhe dinheiro em casa todos os dias'), true); eq(eSpam('https://www.boraguarda.com/baixar'), false); eq(eSpam('Quanto custa a entrega?'), false);
  eq(limpar('<thinking>a</thinking><response>Olá</response>'), 'Olá');
});
