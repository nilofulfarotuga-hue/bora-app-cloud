// Prova do pacote de 1 hora (1,99 €) em MODO DE TESTE da Stripe (conta @boraapp.test, nunca cobra).
// Uso: node teste_pacote_modo_teste.mjs <codigo6 de uma conta @boraapp.test>
import crypto from 'node:crypto';
const B = 'https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/';
const post = async (fn, corpo) => { const r = await fetch(B + fn, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(corpo) }); return { s: r.status, j: await r.json().catch(() => ({})) }; };
const entrada = crypto.randomBytes(32).toString('hex');
const pedido = 'teste-' + crypto.randomBytes(6).toString('hex');
let r = await post('ferramentas', { action: 'entrar_codigo', entrada, codigo: process.argv[2] });
console.log('entrar', r.j.ok, 'limite professora', r.j.professora?.limite_segundos);
r = await post('ferramentas-pacote', { action: 'criar_cartao', entrada, ferramenta: 'professora', pedido });
console.log('criar_cartao', r.s, JSON.stringify({ ok: r.j.ok, teste: r.j.teste, pi: r.j.payment_intent_id?.slice(0, 8), motivo: r.j.motivo }));
const pi = r.j.payment_intent_id;
r = await post('ferramentas-pacote', { action: 'confirmar', entrada, payment_intent_id: pi });
console.log('confirmar antes de pagar', JSON.stringify(r.j));
r = await post('ferramentas-pacote', { action: 'teste_confirmar_cartao', entrada, payment_intent_id: pi });
console.log('pagar com cartão de teste', JSON.stringify(r.j));
r = await post('ferramentas-pacote', { action: 'confirmar', entrada, payment_intent_id: pi });
console.log('confirmar depois de pagar', r.s, JSON.stringify(r.j));
r = await post('ferramentas-pacote', { action: 'confirmar', entrada, payment_intent_id: pi });
console.log('confirmar outra vez (não pode dar 2 horas)', r.s, JSON.stringify(r.j));
r = await post('ferramentas', { action: 'estado', entrada });
console.log('limite professora depois', r.j.professora?.limite_segundos);
r = await post('ferramentas-pacote', { action: 'confirmar', entrada: crypto.randomBytes(32).toString('hex'), payment_intent_id: pi });
console.log('outra pessoa a usar o mesmo pagamento', r.s, JSON.stringify(r.j));
