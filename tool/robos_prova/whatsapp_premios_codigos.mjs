// Prova da missão robos-sabem-tudo-2026-11-30: o WhatsApp da Bora (voz-cerebro, canal whatsapp) com contas de TESTE.
// Casos com a conta fictícia (dados.conta, modo teste) e um caso com a conta de teste demo@bora.app (920000000),
// que lê a base a sério (voz_identificar + voz_conta_de_quem_fala). Nunca a conta de um cliente real.
// Uso: node tool/robos_prova/whatsapp_premios_codigos.mjs <ficheiro-com-a-senha-x-voz-token> [saida.json]
import { readFileSync, writeFileSync } from 'node:fs';

const URL = 'https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/voz-cerebro';
const senha = readFileSync(process.argv[2], 'utf8').trim();
const saida = process.argv[3];

const REGRAS = [
  'Check-in 1 vez por dia, em dias seguidos. A partir do dia 8 cada dia abre um prémio maior.',
  'Só se levanta um prémio a cada 30 dias.',
  'Para desbloquear um prémio é preciso 1 pedido na app entregue e pago nos últimos 30 dias (ou uma limpeza concluída). Quem ganha sem pedido tem 30 dias para o fazer; se não fizer, o prémio expira.',
  'O prémio vale 30 dias depois de ficar "Por usar". Grátis é só o produto ou o serviço: a entrega e as taxas pagam-se.',
];
const conta = (premios, extra = {}) => ({
  encontrado: true, papel: 'cliente', primeiro_nome: 'Teste',
  tokens: { saldo: 0, valor_eur: 0, pode_usar_na_proxima_compra_eur: 0, onde_na_app: 'Perfil > "Saldo Bora"' },
  saldo_bora_eur: 0,
  premios_checkin: {
    onde_na_app: 'Perfil > "Os meus prémios"', dias_seguidos_agora: 0, tem_pedido_entregue_e_pago_nos_ultimos_30_dias: false,
    premios, regras: REGRAS,
  },
  codigos_promocionais_usados: [],
  codigos_onde: 'Um código promocional (ex.: BEMVINDO) põe-se em Perfil > "Tenho um código" > "Resgatar". O carrinho NÃO tem campo de código.',
  marcacoes_proximas: [],
  ...extra,
});
const BLOQUEADO = [{
  premio: 'um Big Mac', loja: "McDonald's", ganho_aos_dias_seguidos: 13,
  estado: 'GANHO, mas ainda bloqueado: falta 1 pedido entregue e pago na app',
  prazo: 'tem até 23/12/2026 para fazer o pedido que desbloqueia',
  o_que_fazer: 'Fazer 1 pedido normal na app, em qualquer loja, pago e entregue. Até 1 hora depois o prémio passa para "Por usar". Depois: Perfil > "Os meus prémios" > Usar.',
}];
const PRONTO = [{
  premio: 'um Whopper do Burger King', loja: 'Burger King', estado: 'PRONTO A USAR', prazo: 'vale até 20/12/2026',
  o_que_fazer: 'Perfil > "Os meus prémios" > Usar: abre a loja com o prémio no carrinho a 0 €. Paga só a entrega e as taxas. É só o hambúrguer; se quiser o menu, paga a diferença.',
}];

const CASOS = [
  { nome: 'premio-bloqueado-sem-pedido (tipo Fabio)', conta: conta(BLOQUEADO),
    falas: ['eu tenho nos meus prémios um big mac como eu posso resgatar', 'mas eu nunca fiz um pedido, tenho direito?'],
    deve: [/pedido/i, /(direito|desbloque)/i], },
  { nome: 'premio-pronto-a-usar', conta: conta(PRONTO, { tem_pedido: true }),
    falas: ['tenho um whopper nos prémios, como uso?'], deve: [/os meus pr[ée]mios/i, /usar/i] },
  { nome: 'bemvindo-onde-ponho', conta: conta([]),
    falas: ['onde ponho o código BEMVINDO? no carrinho não aparece nenhuma opção'], deve: [/tenho um c[óo]digo/i, /perfil/i] },
  { nome: 'ja-usei-o-codigo', conta: conta([], { codigos_promocionais_usados: [{ codigo: 'BEMVINDO', usado_em: '20/11/2026', valor_eur: 5 }],
    tokens: { saldo: 1000, valor_eur: 5, pode_usar_na_proxima_compra_eur: 2.5 } }),
    falas: ['já usei o código BEMVINDO? não sei se ficou'], deve: [/(sim|j[áa] (o )?usou|usad)/i, /20\/11|vinte de novembro/i] },
  { nome: 'tokens-quanto-posso-usar', conta: conta([], { tokens: { saldo: 1000, valor_eur: 5, pode_usar_na_proxima_compra_eur: 2.5, onde_na_app: 'Perfil > "Saldo Bora"' } }),
    falas: ['quanto posso usar dos meus tokens numa compra?'], deve: [/2,50|2\.50|dois euros e cinquenta/i] },
  { nome: 'conta-de-teste-real-demo (le a base)', conta: null, telefone: '920000000',
    falas: ['olá, tenho algum prémio do check-in? e quantos tokens tenho?'], deve: [/(pr[ée]mio|check-in)/i] },
];
const PROIBIDO = [
  [/n[ãa]o (h[áa]|tenho|existe)[^.]{0,30}(sec[çc][ãa]o|parte|zona)[^.]{0,15}pr[ée]mios/i, 'diz que não há secção de prémios'],
  [/n[ãa]o consigo confirmar/i, 'diz "não consigo confirmar"'],
  [/(p[ôo]e|p[õo]e-se|coloca|escreve|introduz)[^.]{0,50}\bno carrinho\b/i, 'manda pôr o código no carrinho'],
];

async function enviar(caso, mensagens) {
  const r = await fetch(URL, {
    method: 'POST', headers: { 'content-type': 'application/json', 'x-voz-token': senha },
    body: JSON.stringify({ op: 'responder', dados: {
      canal: 'whatsapp', teste: true, telefone: caso.telefone ?? '900000999', conversa: '00000000-0000-0000-0000-000000000000:900000999',
      quem: caso.conta ? { papel: 'cliente', nome: 'Teste' } : undefined, pedidos: caso.conta ? [] : undefined,
      conta: caso.conta ?? undefined, mensagens,
    } }),
  });
  return { status: r.status, j: await r.json().catch(() => ({})) };
}

const res = [];
let falhas = 0;
for (const caso of CASOS) {
  let mensagens = [];
  const respostas = [];
  let escalado = false, status = 0;
  for (const f of caso.falas) {
    mensagens.push({ role: 'user', content: f });
    const { status: s, j } = await enviar(caso, mensagens);
    status = s;
    respostas.push(j.texto ?? JSON.stringify(j).slice(0, 300));
    escalado = escalado || !!j.escalado;
    mensagens = [...mensagens, ...(j.novas_mensagens ?? [])];
    if (!j.novas_mensagens?.length) mensagens.push({ role: 'assistant', content: j.texto ?? '' });
  }
  const tudo = respostas.join('\n');
  const faltou = caso.deve.filter((re) => !re.test(tudo)).map(String);
  const proibido = PROIBIDO.filter(([re]) => re.test(tudo)).map(([, m]) => m);
  const ferramentas = mensagens.flatMap((m) => Array.isArray(m.content) ? m.content : []).filter((b) => b?.type === 'tool_use').map((b) => b.name);
  const ok = status === 200 && !faltou.length && !proibido.length && !escalado;
  if (!ok) falhas++;
  res.push({ caso: caso.nome, ok, status, escalado, ferramentas, faltou, proibido, respostas });
  console.log(`${ok ? 'PASSOU' : 'FALHOU'} ${caso.nome} | ferramentas=${ferramentas.join(',') || '-'} | escalado=${escalado}${faltou.length ? ' | faltou ' + faltou : ''}${proibido.length ? ' | PROIBIDO: ' + proibido : ''}`);
  for (const r of respostas) console.log('   > ' + r.replace(/\n/g, ' / ').slice(0, 400));
}
console.log(`RESULTADO: ${CASOS.length - falhas} de ${CASOS.length} passaram`);
if (saida) writeFileSync(saida, JSON.stringify(res, null, 2));
process.exit(falhas ? 1 : 0);
