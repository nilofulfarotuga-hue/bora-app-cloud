// node ferramentas/whatsapp-loja/tests/test_mesmo_texto.mjs -- a bolha do WhatsApp Web vem sem os emojis
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const src = readFileSync(new URL('../vigia-whatsapp-bora/content.js', import.meta.url), 'utf8');
const linhas = ['const norm =', 'const semEspacos =', 'const soLetras =', 'const mesmoInicio =', 'const mesmoTexto =']
  .map((i) => src.split(/\r?\n/).find((l) => l.trim().startsWith(i))).filter(Boolean);
const mesmoTexto = new Function(linhas.join('\n') + '\nreturn mesmoTexto;')();
assert(mesmoTexto('Olá Teste!  O que precisas hoje?1 Mercado · 2 Comida', 'Olá Teste! 👋 O que precisas hoje?\n1 Mercado · 2 Comida'));
assert(mesmoTexto('Juntei 1x Ovos · 7,90 € Mais alguma coisa?', 'Juntei 1x Ovos · 7,90 € ✅\nMais alguma coisa?'));
assert(mesmoTexto('app:• Parceiros', 'app:\n\n• Parceiros'));
assert(!mesmoTexto('Quantos?', 'Qual?'));
assert(!mesmoTexto('', '👍'), 'só emoji não confirma com uma bolha vazia');
console.log('mesmoTexto: 5 ok');

// v12a: antes de qualquer envio le-se a conversa
const corpo = src.slice(src.indexOf('function jaNaConversa('), src.indexOf('// Devolve {ok, msg_id, estado, erro}. ok SO quando'));
const ja = new Function(linhas.join('\n') + '\n' + corpo + '\nreturn jaNaConversa;')();
const s1 = { id: 'a', dir: 'saida', texto: 'Juntei 1x Ovos · 7,90 € Mais alguma coisa?' }, e1 = { id: 'b', dir: 'entrada', texto: 'Duplicou' };
const T = 'Juntei 1x Ovos · 7,90 € ✅\nMais alguma coisa?';
assert.equal(ja([e1, s1], T, false)?.id, 'a', 'ultima bolha nossa igual: nao se envia');
assert.equal(ja([s1, e1], T, false), null, 'a pessoa escreveu depois: nao e repeticao seguida');
assert.equal(ja([s1, e1], T, true)?.id, 'a', 'num reenvio, estar na conversa chega');
assert.equal(ja([e1], T, true), null);
assert.equal(ja([], T, false), null);
console.log('jaNaConversa: 5 ok');
