// Prova do servidor `ferramentas` no ar. Uso: node teste_servidor.mjs <codigo6> <bilhete32hex>
// (bilhetes criados por SQL com a sessão simulada de uma conta @boraapp.test).
import crypto from 'node:crypto';
const FN = 'https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/ferramentas';
const [codigo, bilhete] = process.argv.slice(2);
const nova = () => crypto.randomBytes(32).toString('hex');
const ok = [], falhou = [];
const passo = (nome, cond, extra = '') => { (cond ? ok : falhou).push(nome); console.log(cond ? 'OK  ' : 'FALHOU', nome, extra); };
async function chama(corpo) {
  const t0 = Date.now();
  const r = await fetch(FN, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(corpo) });
  const j = await r.json().catch(() => ({}));
  return { status: r.status, j, ms: Date.now() - t0 };
}

const e1 = nova(), e2 = nova(), e3 = nova();
let r = await chama({ action: 'estado', entrada: e1 });
passo('sem conta -> sem_conta', r.j.motivo === 'sem_conta');
r = await chama({ action: 'entrar_codigo', entrada: e1, codigo: '000000' });
passo('codigo errado recusado', r.j.ok === false && r.j.motivo === 'bilhete');
r = await chama({ action: 'entrar_codigo', entrada: e1, codigo });
passo('entrar por codigo', r.j.ok === true && r.j.professora?.limite_segundos === 600, JSON.stringify({ nome: r.j.nome, prof: r.j.professora, poup: r.j.tradutor_poupanca, pagar: r.j.pagar_tokens, pacote: r.j.pacote, convite: r.j.convite?.ligado }));
r = await chama({ action: 'entrar_codigo', entrada: e2, codigo });
passo('codigo nao serve duas vezes', r.j.ok === false);
r = await chama({ action: 'entrar_bilhete', entrada: e3, bilhete });
passo('entrar por bilhete (link do Bora App)', r.j.ok === true);
r = await chama({ action: 'estado', entrada: e1 });
passo('estado com conta', r.j.ok === true);
r = await chama({ action: 'traduzir', entrada: e1, texto: 'Olá, onde fica a estação de comboios?', de: 'pt-PT', para: 'en' });
passo('poupanca traduz pt->en', r.j.ok === true && /station/i.test(r.j.traducao || ''), `${r.ms} ms "${r.j.traducao}" uso=${JSON.stringify(r.j.uso)}`);
r = await chama({ action: 'traduzir', entrada: e1, texto: 'Where can I buy a train ticket?', de: 'auto', para: 'pt-PT' });
passo('poupanca deteta e traduz en->pt', r.j.ok === true && r.j.traducao?.length > 5, `${r.ms} ms "${r.j.traducao}" de=${r.j.de_detectado}`);
r = await chama({ action: 'progresso_guardar', entrada: e1, ferramenta: 'professora', dados: { teste: true, atualizado_em: Date.now() } });
passo('guardar progresso', r.j.ok === true);
r = await chama({ action: 'progresso_ler', entrada: e3, ferramenta: 'professora' });
passo('ler progresso noutro aparelho da mesma conta', r.j.ok === true && r.j.dados?.teste === true);
r = await chama({ action: 'token', entrada: e1, ferramenta: 'professora' });
passo('token Gemini Live da professora', r.j.ok === true && /^auth_tokens\//.test(r.j.token || ''), JSON.stringify({ modelo: r.j.modelo, sessao_segundos: r.j.sessao_segundos, restante: r.j.restante_segundos }));
const sessao = r.j.sessao;
r = await chama({ action: 'pulso', entrada: e1, sessao, segundos: 30 });
passo('pulso conta o tempo', r.j.ok === true, JSON.stringify(r.j));
r = await chama({ action: 'pagar_tokens', entrada: e1, ferramenta: 'professora', minutos: 10 });
passo('pagar com tokens desligado', r.j.ok === false && r.j.motivo === 'desligado', JSON.stringify(r.j));
r = await chama({ action: 'sair', entrada: e3 });
r = await chama({ action: 'estado', entrada: e3 });
passo('sair revoga a entrada', r.j.motivo === 'sem_conta');
console.log(`\n${ok.length} verdes, ${falhou.length} vermelhos`, falhou);
